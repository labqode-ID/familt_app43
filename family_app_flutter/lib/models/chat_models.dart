// lib/models/chat_models.dart
// Шпаргалка: Модель сообщения чата.
// ВАЖНО: Добавлено поле readByUserIds для статусов ✓✓.

class ChatMessage {
  final String id;
  final String sender;
  final String senderName;
  final String text;
  final String timestamp;
  final String messageType;
  final List<String> readByUserIds; // Шпаргалка: Кто прочитал

  ChatMessage({
    required this.id,
    required this.sender,
    required this.senderName,
    required this.text,
    required this.timestamp,
    required this.messageType,
    required this.readByUserIds,
  });

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: json['id'] ?? '',
      sender: json['sender_id'] ?? json['sender'] ?? '',
      senderName: json['sender_name'] ?? '',
      text: json['content'] ?? '',
      timestamp: json['created_at'] ?? '',
      messageType: json['message_type'] ?? 'text',
      readByUserIds: List<String>.from(json['read_by_user_ids'] ?? []),
    );
  }
}