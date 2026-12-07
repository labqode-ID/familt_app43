// lib/services/chat_service.dart
// Сервис WebSocket-чата: сообщения, статусы, typing, read, очередь отправки.
// ИСПРАВЛЕНО: ключи action/text/tempId под новый бэкенд + добавлена обработка ошибок.

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/status.dart' as status;
import 'package:web_socket_channel/web_socket_channel.dart';

class ChatService {
  static const String wsBaseUrl =
      'wss://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  WebSocketChannel? _channel;
  StreamSubscription? _subscription;
  bool _connecting = false;
  int _connectionEpoch = 0;

  final _random = Random();
  int _tempCounter = 0;

  final StreamController<Map<String, dynamic>> _messageController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _statusController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _typingController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<Map<String, dynamic>> _readController =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<bool> _connectionController =
      StreamController<bool>.broadcast();
  final StreamController<Map<String, dynamic>> _sendErrorController =
      StreamController<Map<String, dynamic>>.broadcast();

  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;
  Stream<Map<String, dynamic>> get statusStream => _statusController.stream;
  Stream<Map<String, dynamic>> get typingStream => _typingController.stream;
  Stream<Map<String, dynamic>> get readStream => _readController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<Map<String, dynamic>> get sendErrorStream => _sendErrorController.stream;

  bool _ready = false;
  bool get isConnected => _ready && _channel != null;

  static const String _stPending = 'pending';
  static const String _stFailed = 'failed';

  final List<Map<String, dynamic>> _outbox = [];

  String _generateTempId() {
    _tempCounter++;
    final suffix = _random.nextInt(999999).toString().padLeft(6, '0');
    return 'temp_${DateTime.now().microsecondsSinceEpoch}_${_tempCounter}_$suffix';
  }

  Future<void> connect(String token, String familyId) async {
    await _teardown();

    final epoch = ++_connectionEpoch;
    _connecting = true;

    final uri = Uri.parse('$wsBaseUrl/ws/family/${Uri.encodeComponent(familyId)}/')
        .replace(queryParameters: {'token': token});

    final channel = WebSocketChannel.connect(uri);
    _channel = channel;

    try {
      await channel.ready;
    } catch (e) {
      debugPrint('WebSocket не подключился: $e');
      if (epoch == _connectionEpoch) {
        _channel = null;
        _ready = false;
        _connecting = false;
        _connectionController.add(false);
      }
      return;
    }

    if (epoch != _connectionEpoch) {
      try {
        await channel.sink.close(status.normalClosure);
      } catch (_) {}
      return;
    }

    _ready = true;
    _connecting = false;
    _connectionController.add(true);

    _subscription = channel.stream.listen(
      (data) => _onData(data, epoch),
      onError: (error) {
        debugPrint('WebSocket ошибка: $error');
        _handleLoss(epoch);
      },
      onDone: () => _handleLoss(epoch),
      cancelOnError: true,
    );

    _flushOutbox(); // При подключении отправляем накопившееся
  }

  void _onData(dynamic data, int epoch) {
    if (epoch != _connectionEpoch) return;
    try {
      final decoded = jsonDecode(data as String);
      if (decoded is! Map<String, dynamic>) return;
      final action = decoded['action'];

      if (action == 'status') {
        _statusController.add({
          'user_id': decoded['user']?.toString(),
          'status': decoded['status'],
        });
      } else if (action == 'typing') {
        _typingController.add({
          'user_id': decoded['user']?.toString(),
          'user_name': decoded['username'],
          'is_typing': decoded['stop'] != true,
        });
      } else if (action == 'read') {
        final ids = (decoded['message_ids'] as List?) ?? const [];
        final userId = decoded['reader_id']?.toString();
        for (final id in ids) {
          _readController.add({
            'type': 'read_update',
            'message_id': id.toString(),
            'user_id': userId,
          });
        }
      } else if (action == 'message') {
        // ИСПРАВЛЕНО: прокидываем tempId внутрь объекта message, чтобы chat_screen его нашел
        final msg = decoded['message'] as Map<String, dynamic>? ?? {};
        msg['temp_id'] = decoded['tempId']; 
        _messageController.add(msg);
      } else {
        _messageController.add(decoded);
      }
    } catch (e) {
      debugPrint('Ошибка парсинга WebSocket: $e');
    }
  }

  void _handleLoss(int epoch) {
    if (epoch != _connectionEpoch) return;
    _ready = false;
    _channel = null;
    _subscription = null;
    _connectionController.add(false);
  }

  String sendMessage(String text, {String? recipientId}) {
    final tempId = _generateTempId();
    final payload = <String, dynamic>{
      'action': 'send',
      'text': text,
      'tempId': tempId,
      'status': _stPending,
    };
    if (recipientId != null && recipientId.isNotEmpty) {
      payload['recipient'] = recipientId;
    }

    if (isConnected) {
      try {
        _channel!.sink.add(jsonEncode(payload));
        return tempId;
      } catch (e) {
        debugPrint('Ошибка отправки, кладём в очередь: $e');
      }
    }

    payload['status'] = _stFailed;
    _outbox.add(payload);
    _emitSendError(tempId, 'Сообщение не отправлено: нет соединения');
    return tempId;
  }

  void _emitSendError(String tempId, String reason) {
    if (_sendErrorController.isClosed) return;
    _sendErrorController.add({
      'temp_id': tempId,
      'reason': reason,
      'at': DateTime.now().toIso8601String(),
    });
  }

  void _flushOutbox() {
    if (_outbox.isEmpty || !isConnected) return;
    debugPrint('Отправляем очередь: ${_outbox.length} сообщений');

    final remaining = <Map<String, dynamic>>[];
    for (final payload in _outbox) {
      final tempId = payload['tempId'] as String?;
      final body = Map<String, dynamic>.from(payload)..remove('status');
      try {
        _channel!.sink.add(jsonEncode(body));
      } catch (e) {
        debugPrint('Не удалось отправить из очереди: $e');
        payload['status'] = _stFailed;
        remaining.add(payload);
        if (tempId != null) {
          _emitSendError(tempId, 'Повторная отправка не удалась');
        }
      }
    }
    _outbox
      ..clear()
      ..addAll(remaining);
  }

  void retryFailed() {
    if (!isConnected) {
      for (final p in _outbox) {
        _emitSendError(p['tempId'] as String? ?? '', 'Нет соединения');
      }
      return;
    }
    _flushOutbox();
  }

  void retryOne(String tempId) {
    final index = _outbox.indexWhere((p) => p['tempId'] == tempId);
    if (index < 0) return;
    if (!isConnected) {
      _emitSendError(tempId, 'Нет соединения');
      return;
    }
    final payload = _outbox[index];
    final body = Map<String, dynamic>.from(payload)..remove('status');
    try {
      _channel!.sink.add(jsonEncode(body));
      _outbox.removeAt(index);
    } catch (e) {
      payload['status'] = _stFailed;
      _emitSendError(tempId, 'Повторная отправка не удалась');
    }
  }

  void setStatus(String newStatus) {
    if (!isConnected) return;
    if (!['online', 'offline', 'dnd'].contains(newStatus)) return;
    _channel!.sink.add(jsonEncode({'action': 'status', 'value': newStatus}));
  }

  void sendTypingStart() {
    if (isConnected) _channel!.sink.add(jsonEncode({'action': 'typing'}));
  }

  void sendTypingStop() {
    if (isConnected) _channel!.sink.add(jsonEncode({'action': 'typing', 'stop': true}));
  }

  void sendRead(String senderId) {
    if (isConnected) {
      _channel!.sink.add(jsonEncode({'action': 'read', 'sender': senderId}));
    }
  }

  Future<void> _teardown() async {
    _connectionEpoch++;
    _ready = false;
    _connecting = false;
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close(status.normalClosure);
      } catch (_) {}
    }
  }

  void disconnect() {
    _teardown();
  }

  Future<void> dispose() async {
    await _teardown();
    _outbox.clear();
    for (final c in [
      _messageController,
      _statusController,
      _typingController,
      _readController,
      _sendErrorController,
    ]) {
      if (!c.isClosed) await c.close();
    }
    if (!_connectionController.isClosed) await _connectionController.close();
  }
}