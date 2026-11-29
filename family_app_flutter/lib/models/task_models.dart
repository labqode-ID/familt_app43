// lib/models/task_models.dart
// Шпаргалка: Модели для задач

class Task {
  final String id;
  final String family;
  final String title;
  final String description;
  final String? assignee;
  final String assigneeName;
  final String createdBy;
  final String createdByName;
  final String status;
  final String? dueDate;
  final String createdAt;
  final String updatedAt;

  Task({
    required this.id,
    required this.family,
    required this.title,
    required this.description,
    this.assignee,
    required this.assigneeName,
    required this.createdBy,
    required this.createdByName,
    required this.status,
    this.dueDate,
    required this.createdAt,
    required this.updatedAt,
  });

  factory Task.fromJson(Map<String, dynamic> json) {
    return Task(
      id: json['id'],
      family: json['family'],
      title: json['title'],
      description: json['description'] ?? '',
      assignee: json['assignee'],
      assigneeName: json['assignee_name'] ?? 'Не назначен',
      createdBy: json['created_by'],
      createdByName: json['created_by_name'] ?? '',
      status: json['status'],
      dueDate: json['due_date'],
      createdAt: json['created_at'],
      updatedAt: json['updated_at'],
    );
  }
}