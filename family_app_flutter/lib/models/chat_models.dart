// lib/models/chat_models.dart
// Шпаргалка: Модель сообщения чата.
// ВАЖНО: Добавлено поле readByUserIds для статусов ✓✓.
// ИСПРАВЛЕНО:
// 1. Безопасный парсинг readByUserIds (строки/числа/UUID-объекты)
// 2. Безопасный парсинг id (toString)
// 3. toString для sender на случай UUID-объектов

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
      id: (json['id'] ?? '').toString(),
      sender: (json['sender_id'] ?? json['sender'] ?? '').toString(),
      senderName: (json['sender_name'] ?? '').toString(),
      text: (json['content'] ?? '').toString(),
      timestamp: (json['created_at'] ?? '').toString(),
      messageType: (json['message_type'] ?? 'text').toString(),
      readByUserIds: _parseIdList(json['read_by_user_ids']),
    );
  }

  /// Безопасно приводит список ID к List<String>.
  /// Поддерживает: null, List<String>, List<int>, List<Map> (объекты с полем id).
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

  /// Удобный хелпер: прочитал ли конкретный пользователь.
  bool isReadBy(String userId) => readByUserIds.contains(userId);

  /// Удобный хелпер: прочитано ли кем-то (для отрисовки ✓✓).
  bool get isRead => readByUserIds.isNotEmpty;

  ChatMessage copyWith({
    String? id,
    String? sender,
    String? senderName,
    String? text,
    String? timestamp,
    String? messageType,
    List<String>? readByUserIds,
  }) {
    return ChatMessage(
      id: id ?? this.id,
      sender: sender ?? this.sender,
      senderName: senderName ?? this.senderName,
      text: text ?? this.text,
      timestamp: timestamp ?? this.timestamp,
      messageType: messageType ?? this.messageType,
      readByUserIds: readByUserIds ?? this.readByUserIds,
    );
  }
}