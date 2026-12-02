// lib/services/api_service.dart
// Шпаргалка: Сервис для работы с Django REST API

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/auth_models.dart';
import '../models/membership_models.dart';
import '../models/task_models.dart';
import '../models/event_models.dart';
import '../models/chat_models.dart';

class ApiService {
  static const String baseUrl =
      'https://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  Future<TokenResponse> login(String email, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/auth/token/'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'email': email, 'password': password}),
    );
    if (response.statusCode == 200) {
      return TokenResponse.fromJson(jsonDecode(response.body));
    } else {
      throw Exception('Ошибка входа: ${response.body}');
    }
  }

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

  Future<Map<String, dynamic>> createFamily(
      String token, String name, String? description) async {
    final body = {'name': name};
    if (description != null && description.isNotEmpty) {
      body['description'] = description;
    }
    final response = await http.post(
      Uri.parse('$baseUrl/api/families/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );
    if (response.statusCode == 201) {
      return jsonDecode(response.body);
    } else {
      throw Exception('Ошибка создания семьи: ${response.body}');
    }
  }

  Future<String?> getFamilyId(String token) async {
    final families = await getFamilies(token);
    if (families.isNotEmpty) {
      return families[0]['id'];
    }
    return null;
  }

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

  // Шпаргалка: Приглашение участника по email
  Future<void> inviteMember(String token, String email) async {
    final response = await http.post(
      Uri.parse('$baseUrl/api/families/invite/'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
      body: jsonEncode({'email': email}),
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw Exception('Ошибка приглашения: ${response.body}');
    }
  }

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

  Future<Task> updateTaskStatus(
      String token, String taskId, String status) async {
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

  // Шпаргалка: Новый метод для получения истории чата с пагинацией.
  // Возвращает (messages, hasMore) — список сообщений и флаг "есть ли ещё".
  Future<ChatHistoryResult> getChatHistory(String token, {int page = 1}) async {
    final response = await http.get(
      Uri.parse('$baseUrl/api/families/chat/history/?page=$page'),
      headers: {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final List<dynamic> results = data['results'] ?? data;
      final messages = results.map((json) => ChatMessage.fromJson(json)).toList();
      // Если пришло меньше 50 — значит это последняя страница
      final hasMore = results.length >= 50;
      return ChatHistoryResult(messages: messages, hasMore: hasMore);
    } else {
      throw Exception('Ошибка получения истории чата: ${response.body}');
    }
  }
}

// Шпаргалка: Результат запроса истории чата
class ChatHistoryResult {
  final List<ChatMessage> messages;
  final bool hasMore;

  ChatHistoryResult({required this.messages, required this.hasMore});
}