// lib/models/chat_models.dart
// Шпаргалка: Модель сообщения чата.
// ВАЖНО: Добавлено поле readByUserIds для статусов ✓✓.
// НОВОЕ (оптимистичная отправка):
// - status: sending | sent | error | read
// - tempId: временный ID до подтверждения от сервера
// - isPending: удобный геттер
// НОВОЕ (личные сообщения):
// - isPrivate: личное или общее
// - recipientId: UUID получателя (для ЛС)
// - recipientName: имя получателя (для UI)

class ChatMessage {
  final String id;
  final String sender;
  final String senderName;
  final String text;
  final String timestamp;
  final String messageType;
  final List<String> readByUserIds;

  /// Шпаргалка: Статус отправки.
  /// sending — сообщение отправляется (часики)
  /// sent    — сервер подтвердил (одна галочка)
  /// read    — прочитано (две синие галочки, только для ЛС)
  /// error   — ошибка отправки (красный восклицательный)
  final String status;

  /// Шпаргалка: Временный ID для оптимистичной отправки.
  /// null — сообщение уже с сервера (реальный id).
  final String? tempId;

  /// Шпаргалка: Личное сообщение (видно только sender и recipient).
  final bool isPrivate;

  /// Шпаргалка: UUID получателя (только для ЛС).
  final String? recipientId;

  /// Шпаргалка: Имя получателя (для UI «Лично для: Мама»).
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

  /// Шпаргалка: Сообщение ещё не подтверждено сервером.
  bool get isPending => status == 'sending';

  /// Шпаргалка: Ошибка отправки.
  bool get hasError => status == 'error';

  /// Шпаргалка: Прочитано ли кем-то (для ✓✓).
  bool get isRead => readByUserIds.isNotEmpty;

  /// Шпаргалка: Прочитал ли конкретный пользователь.
  bool isReadBy(String userId) => readByUserIds.contains(userId);

  factory ChatMessage.fromJson(Map<String, dynamic> json) {
    return ChatMessage(
      id: (json['id'] ?? '').toString(),
      sender: (json['sender_id'] ?? json['sender'] ?? '').toString(),
      senderName: (json['sender_name'] ?? '').toString(),
      text: (json['content'] ?? '').toString(),
      timestamp: (json['created_at'] ?? '').toString(),
      messageType: (json['message_type'] ?? 'text').toString(),
      readByUserIds: _parseIdList(json['read_by_user_ids']),
      status: (json['status'] ?? 'sent').toString(),
      tempId: json['temp_id']?.toString(),
      isPrivate: json['is_private'] == true,
      recipientId: json['recipient']?.toString(),
      recipientName: json['recipient_name']?.toString(),
    );
  }

  /// Шпаргалка: Безопасно приводит список ID к List<String>.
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