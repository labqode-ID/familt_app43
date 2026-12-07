// lib/models/chat_models.dart
// Модель сообщения чата.
// ИСПРАВЛЕНО: Безопасный парсинг sender (строки или объекта) и text/content.

class ChatMessage {
  final String id;
  final String sender;
  final String senderName;
  final String text;
  final String timestamp;
  final String messageType;
  final List<String> readByUserIds;
  final String status;
  final String? tempId;
  final bool isPrivate;
  final String? recipientId;
  final String? recipientName;

  ChatMessage({
    required this.id,
    required this.sender,
    required this.senderName,
    required this.text,
    required this.timestamp,
    required this.messageType,
    required this.readByUserIds,
    this.status = 'sent',
    this.tempId,
    this.isPrivate = false,
    this.recipientId,
    this.recipientName,
  });

  bool get isPending => status == 'sending';
  bool get hasError => status == 'error';
  bool get isRead => readByUserIds.isNotEmpty;
  bool isReadBy(String userId) => readByUserIds.contains(userId);

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    // Бэкенд Опуса может присылать sender как объект (вложенный) или как строку UUID
    String senderId = '';
    String senderName = '';
    
    if (json['sender'] is Map) {
      senderId = (json['sender']['id'] ?? '').toString();
      senderName = (json['sender']['first_name'] ?? json['sender']['email'] ?? '').toString();
    } else {
      senderId = (json['sender_id'] ?? json['sender'] ?? '').toString();
      senderName = (json['sender_name'] ?? '').toString();
    }

    return ChatMessage(
      id: (json['id'] ?? '').toString(),
      sender: senderId,
      senderName: senderName,
      text: (json['text'] ?? json['content'] ?? '').toString(),
      timestamp: (json['created_at'] ?? '').toString(),
      messageType: 'text',
      readByUserIds: _parseIdList(json['read_by_user_ids']),
      status: (json['status'] ?? 'sent').toString(),
      tempId: json['temp_id']?.toString() ?? json['tempId']?.toString(),
      isPrivate: json['is_private'] == true || json['recipient'] != null,
      recipientId: json['recipient']?.toString(),
      recipientName: json['recipient_name']?.toString(),
    );
  }

  static List<String> _parseIdList(dynamic raw) {
    if (raw == null) return const [];
    if (raw is! List) return const [];
    final result = <String>[];
    for (final item in raw) {
      if (item == null) continue;
      if (item is String) {
        result.add(item);
      } else if (item is num) {
        result.add(item.toString());
      } else if (item is Map && item['id'] != null) {
        result.add(item['id'].toString());
      } else {
        result.add(item.toString());
      }
    }
    return result;
  }

  ChatMessage copyWith({
    String? id,
    String? sender,
    String? senderName,
    String? text,
    String? timestamp,
    String? messageType,
    List<String>? readByUserIds,
    String? status,
    String? tempId,
    bool? isPrivate,
    String? recipientId,
    String? recipientName,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      senderName: senderName ?? this.senderName,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      messageType: messageType ?? this.messageType,
      readByUserIds: readByUserIds ?? this.readByUserIds,
      status: status ?? this.status,
      tempId: tempId ?? this.tempId,
      isPrivate: isPrivate ?? this.isPrivate,
      recipientId: recipientId ?? this.recipientId,
      recipientName: recipientName ?? this.recipientName,
    );
  }
}