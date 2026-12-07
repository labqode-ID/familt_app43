// lib/services/chat_service.dart
// Шпаргалка: Сервис для работы с WebSocket чатом.
// Поддерживает: сообщения, статусы, typing (start/stop), read.
// НОВОЕ (оптимистичная отправка):
// 1. sendMessage возвращает tempId — экран сразу рисует сообщение
// 2. Очередь исходящих: если WS не подключён — сообщения копятся
// 3. При переподключении очередь автоматически отправляется
// 4. Обработка read_update_bulk (батч с бэка)
// НОВОЕ (личные сообщения):
// 5. sendMessage принимает recipientId — для ЛС
// 6. В очередь кладётся recipient_id — чтобы при реконнекте ЛС не потерялось
// ИСПРАВЛЕНО:
// - disconnect() безопасно вызывается до connect()
// - dispose() не падает при повторном вызове
// - debugPrint вместо print

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

class ChatService {
  static const String wsBaseUrl =
      'wss://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  WebSocketChannel? _channel;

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

  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;
  Stream<Map<String, dynamic>> get statusStream => _statusController.stream;
  Stream<Map<String, dynamic>> get typingStream => _typingController.stream;
  Stream<Map<String, dynamic>> get readStream => _readController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;

  bool get isConnected => _channel != null;

  // Шпаргалка: Очередь сообщений, ожидающих отправки.
  // Храним как Map с temp_id, чтобы экран мог сопоставить.
  // НОВОЕ: сюда же кладём recipient_id, если это ЛС.
  final List<Map<String, dynamic>> _outbox = [];

  /// Шпаргалка: Генерирует временный ID для оптимистичной отправки.
  String _generateTempId() {
    final rand = Random();
    final suffix = rand.nextInt(999999).toString().padLeft(6, '0');
    return 'temp_${DateTime.now().millisecondsSinceEpoch}_$suffix';
  }

  Future<void> connect(String token, String familyId) async {
    if (_channel != null) disconnect();

    final uri =
        Uri.parse('$wsBaseUrl/ws/families/$familyId/chat/?token=$token');
    _channel = WebSocketChannel.connect(uri);

    try {
      await _channel!.ready;
    } catch (e) {
      debugPrint('WebSocket не подключился: $e');
      _channel = null;
      _connectionController.add(false);
      return;
    }

    _connectionController.add(true);

    _channel!.stream.listen(
      (data) {
        try {
          final decoded = jsonDecode(data) as Map<String, dynamic>;
          final type = decoded['type'];

          if (type == 'status_update') {
            _statusController.add(decoded);
          } else if (type == 'typing_update') {
            _typingController.add(decoded);
          } else if (type == 'read_update') {
            _readController.add(decoded);
          } else if (type == 'read_update_bulk') {
            // ФИКС: батч-событие разворачиваем в N одиночных read_update.
            final userId = decoded['user_id']?.toString();
            final ids = (decoded['message_ids'] as List?) ?? const [];
            for (final id in ids) {
              _readController.add({
                'type': 'read_update',
                'message_id': id.toString(),
                'user_id': userId,
              });
            }
          } else {
            _messageController.add(decoded);
          }
        } catch (e) {
          debugPrint('Ошибка парсинга WebSocket: $e');
        }
      },
      onError: (error) {
        debugPrint('WebSocket ошибка: $error');
        _channel = null;
        _connectionController.add(false);
      },
      onDone: () {
        _channel = null;
        _connectionController.add(false);
      },
    );

    // Шпаргалка: при подключении — отправляем накопленную очередь
    _flushOutbox();
  }

  /// Шпаргалка: Отправляет сообщение. Возвращает tempId — по нему экран
  /// найдёт своё «оптимистичное» сообщение, когда придёт эхо от сервера.
  /// НОВОЕ: recipientId — если передан, сообщение уйдёт как ЛС.
  String? sendMessage(String text, {String? recipientId}) {
    final tempId = _generateTempId();
    final payload = <String, dynamic>{
      'type': 'text',
      'content': text,
      'temp_id': tempId, // сервер может вернуть эхо с этим же temp_id
    };
    if (recipientId != null && recipientId.isNotEmpty) {
      payload['recipient_id'] = recipientId;
    }

    if (_channel != null) {
      try {
        _channel!.sink.add(jsonEncode(payload));
        return tempId;
      } catch (e) {
        debugPrint('Ошибка отправки, кладём в очередь: $e');
        _outbox.add(payload);
        return tempId;
      }
    } else {
      debugPrint('WS не подключён, кладём в очередь');
      _outbox.add(payload);
      return tempId;
    }
  }

  /// Шпаргалка: Пытается отправить всё, что накопилось в очереди.
  void _flushOutbox() {
    if (_outbox.isEmpty || _channel == null) return;
    debugPrint('Отправляем очередь: ${_outbox.length} сообщений');
    final pending = List<Map<String, dynamic>>.from(_outbox);
    _outbox.clear();
    for (final payload in pending) {
      try {
        _channel!.sink.add(jsonEncode(payload));
      } catch (e) {
        debugPrint('Не удалось отправить из очереди, возвращаем: $e');
        _outbox.add(payload);
      }
    }
  }

  void setStatus(String newStatus) {
    if (_channel != null && ['online', 'offline', 'dnd'].contains(newStatus)) {
      _channel!.sink
          .add(jsonEncode({'type': 'status_change', 'status': newStatus}));
    }
  }

  void sendTypingStart() {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'type': 'typing_start'}));
    }
  }

  void sendTypingStop() {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'type': 'typing_stop'}));
    }
  }

  void sendRead(String messageId) {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'type': 'read', 'message_id': messageId}));
    }
  }

  void disconnect() {
    if (_channel != null) {
      try {
        _channel!.sink.close(status.normalClosure);
      } catch (_) {
        // уже закрыт — игнорируем
      }
      _channel = null;
    }
  }

  void dispose() {
    disconnect();
    if (!_messageController.isClosed) _messageController.close();
    if (!_statusController.isClosed) _statusController.close();
    if (!_typingController.isClosed) _typingController.close();
    if (!_readController.isClosed) _readController.close();
    if (!_connectionController.isClosed) _connectionController.close();
  }
}