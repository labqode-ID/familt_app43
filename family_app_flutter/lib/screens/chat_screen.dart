// lib/screens/chat_screen.dart
// Шпаргалка: Экран чата с WebSocket в реальном времени.
// ВАЖНО: Django consumer ждёт ключ 'content' (не 'message') и поля
// sender_id, content, created_at в ответе.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../models/chat_models.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ApiService _apiService = ApiService();
  WebSocketChannel? _channel;
  final List<ChatMessage> _messages = [];
  final TextEditingController _textController = TextEditingController();
  bool _isConnected = false;
  String? _errorMessage;
  String? _currentUserId;

  @override
  void initState() {
    super.initState();
    _connectToChat();
  }

  // Шпаргалка: Подключение к WebSocket чату
  Future<void> _connectToChat() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    _currentUserId = authProvider.userId;

    if (token == null) {
      setState(() {
        _errorMessage = 'Токен не найден';
      });
      return;
    }

    try {
      final familyId = await _apiService.getFamilyId(token);

      if (familyId == null) {
        setState(() {
          _errorMessage = 'Семья не найдена. Создайте семью сначала.';
        });
        return;
      }

      final wsUrl =
          'wss://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev/ws/families/$familyId/chat/?token=$token';

      final channel = WebSocketChannel.connect(Uri.parse(wsUrl));

      // Шпаргалка: .ready — Future, который завершается успешно только
      // когда WebSocket реально открыт. Ждём его, чтобы поставить индикатор.
      await channel.ready;

      if (!mounted) return;

      setState(() {
        _channel = channel;
        _isConnected = true;
      });

      // Шпаргалка: Слушаем входящие сообщения
      channel.stream.listen(
        (data) {
          final messageData = jsonDecode(data);
          if (mounted) {
            setState(() {
              _messages.add(ChatMessage.fromJson(messageData));
            });
          }
        },
        onError: (error) {
          if (mounted) {
            setState(() {
              _errorMessage = 'Ошибка подключения: $error';
              _isConnected = false;
            });
          }
        },
        onDone: () {
          if (mounted) {
            setState(() {
              _isConnected = false;
            });
          }
        },
      );
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Ошибка подключения: $e';
          _isConnected = false;
        });
      }
    }
  }

  // Шпаргалка: Отправка сообщения.
  // Ключ 'content' — как ждёт Django consumer.receive_json()
  void _sendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty || _channel == null) return;

    _channel!.sink.add(jsonEncode({'content': text, 'type': 'text'}));
    _textController.clear();
  }

  @override
  void dispose() {
    _channel?.sink.close();
    _textController.dispose();
    super.dispose();
  }

  // Шпаргалка: Форматирование времени из ISO-строки
  String _formatTime(String timestamp) {
    try {
      final date = DateTime.parse(timestamp);
      return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } catch (e) {
      return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline,
                size: 64, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(
                onPressed: _connectToChat, child: const Text('Повторить')),
          ],
        ),
      );
    }

    return Column(
      children: [
        // Шпаргалка: Индикатор подключения
        Container(
          padding: const EdgeInsets.all(8),
          color: _isConnected ? Colors.green.shade100 : Colors.orange.shade100,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                _isConnected ? Icons.check_circle : Icons.hourglass_empty,
                size: 16,
                color: _isConnected ? Colors.green : Colors.orange,
              ),
              const SizedBox(width: 8),
              Text(
                _isConnected ? 'Подключено' : 'Подключение...',
                style: TextStyle(
                  color: _isConnected
                      ? Colors.green.shade900
                      : Colors.orange.shade900,
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),

        // Шпаргалка: Список сообщений
        Expanded(
          child: _messages.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.chat_bubble_outline,
                          size: 64,
                          color: Theme.of(context)
                              .colorScheme
                              .primary
                              .withOpacity(0.5)),
                      const SizedBox(height: 16),
                      const Text('Напишите первое сообщение!'),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: _messages.length,
                  itemBuilder: (context, index) {
                    final message = _messages[index];
                    final isMe = message.sender == _currentUserId;

                    return Align(
                      alignment:
                          isMe ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: isMe
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!isMe)
                              Text(
                                message.senderName,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),
                            Text(
                              message.text,
                              style: TextStyle(
                                color: isMe ? Colors.white : Colors.black87,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _formatTime(message.timestamp),
                              style: TextStyle(
                                fontSize: 10,
                                color: isMe ? Colors.white70 : Colors.black54,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),

        // Шпаргалка: Поле ввода сообщения
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.1),
                blurRadius: 4,
                offset: const Offset(0, -2),
              ),
            ],
          ),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _textController,
                  decoration: const InputDecoration(
                    hintText: 'Напишите сообщение...',
                    border: OutlineInputBorder(),
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  ),
                  onSubmitted: (_) => _sendMessage(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.send),
                color: Theme.of(context).colorScheme.primary,
                onPressed: _sendMessage,
              ),
            ],
          ),
        ),
      ],
    );
  }
}