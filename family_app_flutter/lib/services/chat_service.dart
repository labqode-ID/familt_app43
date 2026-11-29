// lib/services/chat_service.dart
// Шпаргалка: Сервис для работы с WebSocket чатом в реальном времени.

import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import 'package:web_socket_channel/status.dart' as status;

class ChatService {
  // Шпаргалка: Базовый URL для WebSocket (wss:// для HTTPS)
  static const String wsBaseUrl =
      'wss://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  WebSocketChannel? _channel;
  Stream<dynamic>? _messageStream;

  // Шпаргалка: Подключение к чату конкретной семьи
  void connect(String token, String familyId) {
    if (_channel != null) disconnect();

    // Токен передаётся в query-параметре (WebSocket не поддерживает заголовки)
    final uri = Uri.parse('$wsBaseUrl/ws/families/$familyId/chat/?token=$token');
    
    _channel = WebSocketChannel.connect(uri);
    _messageStream = _channel!.stream;
  }

  // Шпаргалка: Отправка текстового сообщения.
  // ВАЖНО: Django consumer ждёт ключ 'content', а не 'message'!
  void sendMessage(String text) {
    if (_channel != null) {
      _channel!.sink.add(jsonEncode({'content': text, 'type': 'text'}));
    }
  }

  Stream<dynamic>? get messageStream => _messageStream;

  void disconnect() {
    if (_channel != null) {
      _channel!.sink.close(status.normalClosure);
      _channel = null;
      _messageStream = null;
    }
  }
}