// lib/services/api_service.dart
// Шпаргалка: Сервис для работы с Django REST API.
// ИСПРАВЛЕНО:
// 1. Все запросы через _get/_post/_patch с таймаутом 15с
// 2. Безопасный парсинг JSON (_safeDecode) — не падаем на битом ответе
// 3. Логирование ошибок через debugPrint
// 4. getChatHistory поддерживает поиск (q) — на будущее
// 5. Единая обработка HTTP-ошибок (ApiException)

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/auth_models.dart';
import '../models/membership_models.dart';
import '../models/task_models.dart';
import '../models/event_models.dart';
import '../models/chat_models.dart';

/// Шпаргалка: Кастомное исключение для понятных ошибок API.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  ApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class ApiService {
  static const String baseUrl =
      'https://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  static const Duration _timeout = Duration(seconds: 15);

  // ==========================================
  // ХЕЛПЕРЫ HTTP
  // ==========================================

  Map<String, String> _headers(String? token) {
    final headers = {'Content-Type': 'application/json'};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<http.Response> _get(String path, {String? token}) async {
    try {
      return await http
          .get(Uri.parse('$baseUrl$path'), headers: _headers(token))
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания ответа сервера');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  Future<http.Response> _post(String path,
      {String? token, Object? body}) async {
    try {
      return await http
          .post(Uri.parse('$baseUrl$path'),
              headers: _headers(token), body: jsonEncode(body))
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания ответа сервера');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  Future<http.Response> _patch(String path,
      {String? token, Object? body}) async {
    try {
      return await http
          .patch(Uri.parse('$baseUrl$path'),
              headers: _headers(token), body: jsonEncode(body))
          .timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания ответа сервера');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  /// Шпаргалка: Безопасный парсинг JSON. Не бросает исключение на битом ответе.
  dynamic _safeDecode(String body) {
    try {
      return jsonDecode(body);
    } catch (e) {
      debugPrint('⚠️ Не удалось распарсить JSON: $e\nТело: $body');
      return null;
    }
  }

  /// Шпаргалка: Достаёт список из ответа (учитывает пагинацию DRF: {results: [...]}).
  List<dynamic> _extractList(dynamic data) {
    if (data == null) return [];
    if (data is List) return data;
    if (data is Map && data['results'] is List) return data['results'];
    return [];
  }

  // ==========================================
  // АВТОРИЗАЦИЯ
  // ==========================================

  Future<TokenResponse> login(String email, String password) async {
    final response = await _post(
      '/api/auth/token/',
      body: {'email': email, 'password': password},
    );
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) {
        return TokenResponse.fromJson(data);
      }
      throw ApiException('Некорректный ответ сервера при входе');
    } else {
      throw ApiException('Ошибка входа: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  Future<RegisterResponse> register(
      String email, String password, String firstName) async {
    final response = await _post(
      '/api/auth/register/',
      body: {'email': email, 'password': password, 'first_name': firstName},
    );
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) {
        return RegisterResponse.fromJson(data);
      }
      throw ApiException('Некорректный ответ сервера при регистрации');
    } else {
      throw ApiException('Ошибка регистрации: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  // ==========================================
  // СЕМЬИ
  // ==========================================

  Future<List<dynamic>> getFamilies(String token) async {
    final response = await _get('/api/families/', token: token);
    if (response.statusCode == 200) {
      return _extractList(_safeDecode(response.body));
    } else {
      throw ApiException('Ошибка получения семей: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  Future<Map<String, dynamic>> createFamily(
      String token, String name, String? description) async {
    final body = <String, dynamic>{'name': name};
    if (description != null && description.isNotEmpty) {
      body['description'] = description;
    }
    final response = await _post('/api/families/', token: token, body: body);
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return data;
      throw ApiException('Некорректный ответ сервера при создании семьи');
    } else {
      throw ApiException('Ошибка создания семьи: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  /// Шпаргалка: Берём первую семью пользователя.
  /// Если появятся несколько семей — надо хранить activeFamilyId в AuthProvider.
  Future<String?> getFamilyId(String token) async {
    final families = await getFamilies(token);
    if (families.isNotEmpty) {
      return families[0]['id']?.toString();
    }
    return null;
  }

  // ==========================================
  // УЧАСТНИКИ
  // ==========================================

  Future<List<Membership>> getMembers(String token) async {
    final response = await _get('/api/families/members/', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results
          .whereType<Map<String, dynamic>>()
          .map((json) => Membership.fromJson(json))
          .toList();
    } else {
      throw ApiException('Ошибка получения участников: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  Future<void> inviteMember(String token, String email) async {
    final response = await _post(
      '/api/families/invite/',
      token: token,
      body: {'email': email},
    );
    if (response.statusCode != 200 && response.statusCode != 201) {
      throw ApiException('Ошибка приглашения: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  // ==========================================
  // ЗАДАЧИ
  // ==========================================

  Future<List<Task>> getTasks(String token) async {
    final response = await _get('/api/families/tasks/', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results
          .whereType<Map<String, dynamic>>()
          .map((json) => Task.fromJson(json))
          .toList();
    } else {
      throw ApiException('Ошибка получения задач: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  Future<Task> createTask(
      String token, String title, String description) async {
    final response = await _post(
      '/api/families/tasks/',
      token: token,
      body: {'title': title, 'description': description, 'status': 'pending'},
    );
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Task.fromJson(data);
      throw ApiException('Некорректный ответ сервера при создании задачи');
    } else {
      throw ApiException('Ошибка создания задачи: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  Future<Task> updateTaskStatus(
      String token, String taskId, String status) async {
    final response = await _patch(
      '/api/families/tasks/$taskId/',
      token: token,
      body: {'status': status},
    );
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Task.fromJson(data);
      throw ApiException('Некорректный ответ сервера при обновлении задачи');
    } else {
      throw ApiException('Ошибка обновления задачи: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  // ==========================================
  // СОБЫТИЯ
  // ==========================================

  Future<List<Event>> getEvents(String token) async {
    final response = await _get('/api/families/events/', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results
          .whereType<Map<String, dynamic>>()
          .map((json) => Event.fromJson(json))
          .toList();
    } else {
      throw ApiException('Ошибка получения событий: ${response.body}',
          statusCode: response.statusCode);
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
    final response = await _post(
      '/api/families/events/',
      token: token,
      body: {
        'title': title,
        'description': description,
        'start_date': startDate,
        'end_date': endDate,
        'location': location,
      },
    );
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Event.fromJson(data);
      throw ApiException('Некорректный ответ сервера при создании события');
    } else {
      throw ApiException('Ошибка создания события: ${response.body}',
          statusCode: response.statusCode);
    }
  }

  // ==========================================
  // ЧАТ
  // ==========================================

  /// Шпаргалка: История чата с пагинацией и опциональным поиском.
  /// Возвращает (messages, hasMore).
  Future<ChatHistoryResult> getChatHistory(
    String token, {
    int page = 1,
    String? query,
  }) async {
    final params = <String, String>{'page': page.toString()};
    if (query != null && query.trim().isNotEmpty) {
      params['q'] = query.trim();
    }
    final qs = Uri(queryParameters: params).query;
    final response =
        await _get('/api/families/chat/history/?$qs', token: token);
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      final results = _extractList(data);
      final messages = results
          .whereType<Map<String, dynamic>>()
          .map((json) => ChatMessage.fromJson(json))
          .toList();
      // Если пришло меньше 50 — значит это последняя страница
      final hasMore = results.length >= 50;
      return ChatHistoryResult(messages: messages, hasMore: hasMore);
    } else {
      throw ApiException('Ошибка получения истории чата: ${response.body}',
          statusCode: response.statusCode);
    }
  }
}

// Шпаргалка: Результат запроса истории чата
class ChatHistoryResult {
  final List<ChatMessage> messages;
  final bool hasMore;

  ChatHistoryResult({required this.messages, required this.hasMore});
}