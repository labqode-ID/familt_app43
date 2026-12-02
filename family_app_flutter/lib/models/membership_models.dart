// lib/models/membership_models.dart
// Шпаргалка: Модели для работы с участниками семьи.
// Добавлены поля status и lastSeen для трекинга присутствия в чате.

class Membership {
  final String id;
  final String user;
  final String userEmail;
  final String userDisplayName;
  final String nickname;
  final String role;
  final String joinedAt;
  final bool isActive;
  final String status; // Шпаргалка: online, offline, dnd
  final String lastSeen; // Шпаргалка: Время последнего визита

  Membership({
    required this.id,
    required this.user,
    required this.userEmail,
    required this.userDisplayName,
    required this.nickname,
    required this.role,
    required this.joinedAt,
    required this.isActive,
    required this.status,
    required this.lastSeen,
  });

  factory Membership.fromJson(Map<String, dynamic> json) {
    return Membership(
      id: json['id'] ?? '',
      user: json['user'] ?? '',
      userEmail: json['user_email'] ?? '',
      userDisplayName: json['user_display_name'] ?? '',
      nickname: json['nickname'] ?? '',
      role: json['role'] ?? '',
      joinedAt: json['joined_at'] ?? '',
      isActive: json['is_active'] ?? false,
      status: json['status'] ?? 'offline',
      lastSeen: json['last_seen'] ?? '',
    );
  }
}