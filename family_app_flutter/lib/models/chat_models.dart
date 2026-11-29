// lib/models/chat_models.dart
// Шпаргалка: Модель сообщения чата.
// ВАЖНО: Поля должны совпадать с тем, что шлёт Django consumer:
// sender_id, sender_name, content, created_at

class ChatMessage {
  final String id;
  final String sender;
  final String senderName;
  final String text;
  final String timestamp;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.senderName,
    required this.text,
    required this.timestamp,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] ?? '',
      sender: json['sender_id'] ?? '',
      senderName: json['sender_name'] ?? 'Неизвестно',
      text: json['content'] ?? '',
      timestamp: json['created_at'] ?? '',
    );
  }
}