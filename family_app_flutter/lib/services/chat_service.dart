// lib/services/chat_service.dart
// Шпаргалка: Сервис для работы с WebSocket чатом в реальном времени.
// Поддерживает: сообщения, смену статусов, уведомления о статусах других.

import 'dart:async';
import 'dart:convert';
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

  // Шпаргалка: Публичные стримы — экран подписывается на них
  Stream<Map<String, dynamic>> get messageStream => _messageController.stream;
  Stream<Map<String, dynamic>> get statusStream => _statusController.stream;

  bool get isConnected => _channel != null;

  // Шпаргалка: Подключение к чату конкретной семьи.
  // Теперь async — ждём channel.ready перед возвратом.
  Future<void> connect(String token, String familyId) async {
    if (_channel != null) disconnect();

    final uri =
        Uri.parse('$wsBaseUrl/ws/families/$familyId/chat/?token=$token');
    _channel = WebSocketChannel.connect(uri);

    // Шпаргалка: Ждём реального открытия соединения
    await _channel!.ready;

    _channel!.stream.listen(
      (data) {
        try {
          final decoded = jsonDecode(data) as Map<String, dynamic>;
          final type = decoded['type'];

          // Шпаргалка: Разделяем сообщения и обновления статусов
          if (type == 'status_update') {
            _statusController.add(decoded);
          } else {
            // Все остальные события (chat_message и т.д.) — в messages
            _messageController.add(decoded);
          }
        } catch (e) {
          print('Ошибка парсинга WebSocket: $e');
        }
      },
      onError: (error) {
        print('WebSocket ошибка: $error');
      },
      onDone: () {
        _channel = null;
      },
    );
  }

  // Шпаргалка: Отправка текстового сообщения.
  // Django consumer ждёт ключ 'content'
  void sendMessage(String text) {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'content': text, 'type': 'text'}));
    }
  }

  // Шпаргалка: Смена своего статуса (online/offline/dnd)
  void setStatus(String newStatus) {
    if (_channel != null && ['online', 'offline', 'dnd'].contains(newStatus)) {
      _channel!.sink
          .add(jsonEncode({'type': 'status_change', 'status': newStatus}));
    }
  }

  void disconnect() {
    if (_channel != null) {
      _channel!.sink.close(status.normalClosure);
      _channel = null;
    }
  }

  void dispose() {
    disconnect();
    _messageController.close();
    _statusController.close();
  }
}