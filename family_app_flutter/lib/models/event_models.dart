// lib/models/event_models.dart
// Шпаргалка: Модели для событий.
// ВАЖНО: все non-nullable String-поля имеют fallback `?? ''`,
// потому что Django может вернуть null (например, пустое описание).
// Если забыть `?? ''` — будет TypeError: null is not a subtype of String.

class Event {
  final String id;
  final String family;
  final String title;
  final String description;
  final String? location;
  final String startDate;
  final String? endDate;
  final String createdBy;
  final String createdByName;
  final String createdAt;
  final String updatedAt;

  Event({
    required this.id,
    required this.family,
    required this.title,
    required this.description,
    this.location,
    required this.startDate,
    this.endDate,
    required this.createdBy,
    required this.createdByName,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Event.fromJson(Map<String, dynamic> json) {
    return Event(
      id: json['id'] ?? '',
      family: json['family'] ?? '',
      title: json['title'] ?? '',
      description: json['description'] ?? '',
      location: json['location'],
      startDate: json['start_date'] ?? '',
      endDate: json['end_date'],
      createdBy: json['created_by'] ?? '',
      createdByName: json['created_by_name'] ?? '',
      createdAt: json['created_at'] ?? '',
      updatedAt: json['updated_at'] ?? '',
    );
  }
}