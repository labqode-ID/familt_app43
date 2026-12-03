// lib/services/chat_service.dart
// Шпаргалка: Сервис для работы с WebSocket чатом.
// Поддерживает: сообщения, статусы, typing (start/stop), read.
// ИСПРАВЛЕНО:
// 1. Обработка read_update_bulk — разворачивается в N одиночных read_update
// 2. disconnect() безопасно вызывается до connect()
// 3. dispose() не падает при повторном вызове
// 4. debugPrint вместо print

import 'dart:async';
import 'dart:convert';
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

  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;
  Stream<Map<String, dynamic>> get statusStream => _statusController.stream;
  Stream<Map<String, dynamic>> get typingStream => _typingController.stream;
  Stream<Map<String, dynamic>> get readStream => _readController.stream;

  bool get isConnected => _channel != null;

  Future<void> connect(String token, String familyId) async {
    if (_channel != null) disconnect();

    final uri =
        Uri.parse('$wsBaseUrl/ws/families/$familyId/chat/?token=$token');
    _channel = WebSocketChannel.connect(uri);

    await _channel!.ready;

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
            // ФИКС: батч-событие разворачиваем в N одиночных read_update,
            // чтобы ChatScreen не пришлось знать про bulk.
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
      },
      onDone: () {
        _channel = null;
      },
    );
  }

  void sendMessage(String text) {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'content': text, 'type': 'text'}));
    }
  }

  void setStatus(String newStatus) {
    if (_channel != null && ['online', 'offline', 'dnd'].contains(newStatus)) {
      _channel!.sink
          .add(jsonEncode({'type': 'status_change', 'status': newStatus}));
    }
  }

  // Шпаргалка: Пользователь начал печатать
  void sendTypingStart() {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'type': 'typing_start'}));
    }
  }

  // Шпаргалка: Пользователь перестал печатать (таймаут 3 сек)
  void sendTypingStop() {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'type': 'typing_stop'}));
    }
  }

  // Шпаргалка: Сообщение прочитано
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
  }
}