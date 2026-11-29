// lib/services/api_service.dart
// Шпаргалка: Сервис для работы с Django REST API

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/auth_models.dart';
import '../models/membership_models.dart';
import '../models/task_models.dart';
import '../models/event_models.dart';

class ApiService {
  // Шпаргалка: URL Django API в Codespaces (публичный HTTPS-домен)
  static const String baseUrl =
      'https://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  // Шпаргалка: Логин — возвращает access + refresh токены
  Future<TokenResponse> login(String email, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/auth/token/'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': password,
      }),
    );

    if (response.statusCode == 200) {
      return TokenResponse.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка входа: ${response.body}');
    }
  }

  // Шпаргалка: Регистрация нового пользователя
  Future<RegisterResponse> register(
      String email, String password, String firstName) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/auth/register/'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'email': email,
        'password': password,
        'first_name': firstName,
      }),
    );

    if (response.statusCode == 201) {
      return RegisterResponse.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка регистрации: ${response.body}');
    }
  }

  // Шпаргалка: Список семей пользователя
  Future<List<dynamic>> getFamilies(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/families/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return data['results'] ?? data;
    } else {
      throw Exception('Ошибка получения семей: ${response.body}');
    }
  }

  // Шпаргалка: Получение ID первой семьи пользователя (для чата)
  Future<String?> getFamilyId(String token) async {
    final families = await getFamilies(token);
    if (families.isNotEmpty) {
      return families[0]['id'];
    }
    return null;
  }

  // Шпаргалка: Список участников семьи
  Future<List<Membership>> getMembers(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/families/members/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List<dynamic> results = data['results'] ?? data;
      return results.map((json) => Membership.fromJson(json)).toList();
    } else {
      throw Exception('Ошибка получения участников: ${response.body}');
    }
  }

  // Шпаргалка: Список задач
  Future<List<Task>> getTasks(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/families/tasks/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List<dynamic> results = data['results'] ?? data;
      return results.map((json) => Task.fromJson(json)).toList();
    } else {
      throw Exception('Ошибка получения задач: ${response.body}');
    }
  }

  // Шпаргалка: Создание задачи
  Future<Task> createTask(String token, String title, String description) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/families/tasks/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'title': title,
        'description': description,
        'status': 'pending',
      }),
    );

    if (response.statusCode == 201) {
      return Task.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка создания задачи: ${response.body}');
    }
  }

  // Шпаргалка: Обновление статуса задачи (pending / in_progress / done)
  Future<Task> updateTaskStatus(String token, String taskId, String status) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/api/families/tasks/$taskId/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'status': status}),
    );

    if (response.statusCode == 200) {
      return Task.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка обновления задачи: ${response.body}');
    }
  }

  // Шпаргалка: Список событий
  Future<List<Event>> getEvents(String token) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/families/events/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );

    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List<dynamic> results = data['results'] ?? data;
      return results.map((json) => Event.fromJson(json)).toList();
    } else {
      throw Exception('Ошибка получения событий: ${response.body}');
    }
  }

  // Шпаргалка: Создание нового события
  Future<Event> createEvent(
    String token,
    String title,
    String description,
    String startDate,
    String? endDate,
    String? location,
  ) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/families/events/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({
        'title': title,
        'description': description,
        'start_date': startDate,
        'end_date': endDate,
        'location': location,
      }),
    );

    if (response.statusCode == 201) {
      return Event.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка создания события: ${response.body}');
    }
  }
}