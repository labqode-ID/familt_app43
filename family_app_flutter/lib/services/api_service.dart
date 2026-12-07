// lib/services/api_service.dart
// Сервис для работы с Django REST API (финальная версия).

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import '../models/auth_models.dart';
import '../models/membership_models.dart';
import '../models/task_models.dart';
import '../models/event_models.dart';
import '../models/chat_models.dart';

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

  Map<String, String> _headers(String? token) {
    final headers = {'Content-Type': 'application/json'};
    if (token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Bearer $token';
    }
    return headers;
  }

  Future<http.Response> _get(String path, {String? token}) async {
    try {
      return await http.get(Uri.parse('$baseUrl$path'), headers: _headers(token)).timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  Future<http.Response> _post(String path, {String? token, Object? body}) async {
    try {
      return await http.post(Uri.parse('$baseUrl$path'), headers: _headers(token), body: jsonEncode(body)).timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  Future<http.Response> _patch(String path, {String? token, Object? body}) async {
    try {
      return await http.patch(Uri.parse('$baseUrl$path'), headers: _headers(token), body: jsonEncode(body)).timeout(_timeout);
    } on TimeoutException {
      throw ApiException('Превышено время ожидания');
    } catch (e) {
      throw ApiException('Ошибка сети: $e');
    }
  }

  dynamic _safeDecode(String body) {
    try { return jsonDecode(body); } catch (e) { return null; }
  }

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
    final response = await _post('/api/auth/token/', body: {'email': email, 'password': password});
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return TokenResponse.fromJson(data);
      throw ApiException('Некорректный ответ');
    } else {
      throw ApiException('Ошибка входа: ${response.body}', statusCode: response.statusCode);
    }
  }

  Future<RegisterResponse> register(String email, String password, String firstName) async {
    final response = await _post('/api/auth/register/', body: {'email': email, 'password': password, 'first_name': firstName});
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return RegisterResponse.fromJson(data);
      throw ApiException('Некорректный ответ');
    } else {
      throw ApiException('Ошибка регистрации: ${response.body}', statusCode: response.statusCode);
    }
  }

  Future<Map<String, dynamic>> getMe(String token) async {
    final response = await _get('/api/auth/me/', token: token);
    if (response.statusCode == 200) return _safeDecode(response.body) as Map<String, dynamic>;
    throw ApiException('Ошибка профиля', statusCode: response.statusCode);
  }

  // ==========================================
  // СЕМЬИ И УЧАСТНИКИ
  // ==========================================
  Future<List<dynamic>> getFamilies(String token) async {
    final response = await _get('/api/families/', token: token);
    if (response.statusCode == 200) return _extractList(_safeDecode(response.body));
    throw ApiException('Ошибка получения семей: ${response.body}', statusCode: response.statusCode);
  }

  Future<Map<String, dynamic>> createFamily(String token, String name, String? description) async {
    final body = <String, dynamic>{'name': name};
    if (description != null && description.isNotEmpty) body['description'] = description;
    final response = await _post('/api/families/', token: token, body: body);
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return data;
      throw ApiException('Некорректный ответ');
    }
    throw ApiException('Ошибка создания семьи: ${response.body}', statusCode: response.statusCode);
  }

  Future<String?> getFamilyId(String token) async {
    final families = await getFamilies(token);
    if (families.isNotEmpty) return families[0]['id']?.toString();
    return null;
  }

  Future<List<Membership>> getMembers(String token, String familyId) async {
    // Бэкенд Опуса: /api/families/<uuid>/members/
    final response = await _get('/api/families/$familyId/members/', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results.whereType<Map<String, dynamic>>().map((json) => Membership.fromJson(json)).toList();
    }
    throw ApiException('Ошибка участников: ${response.body}', statusCode: response.statusCode);
  }

  Future<void> inviteMember(String token, String email) async {
    // В новой модели приглашение по коду. (Заглушка, так как бэкенд Опуса не делает инвайты по email)
    throw ApiException('Приглашение по email отключено в новой версии');
  }

  // ==========================================
  // ЗАДАЧИ
  // ==========================================
  Future<List<Task>> getTasks(String token, String familyId) async {
    // Бэкенд Опуса: /api/families/tasks/?family=<uuid>
    final response = await _get('/api/families/tasks/?family=$familyId', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results.whereType<Map<String, dynamic>>().map((json) => Task.fromJson(json)).toList();
    }
    throw ApiException('Ошибка задач: ${response.body}', statusCode: response.statusCode);
  }

  Future<Task> createTask(String token, String familyId, String title, String description) async {
    final response = await _post('/api/families/tasks/', token: token, body: {
      'family': familyId, 'title': title, 'description': description
    });
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Task.fromJson(data);
      throw ApiException('Некорректный ответ');
    }
    throw ApiException('Ошибка создания задачи: ${response.body}', statusCode: response.statusCode);
  }

  Future<Task> updateTaskStatus(String token, String familyId, String taskId, String status) async {
    final response = await _patch('/api/families/tasks/$taskId/', token: token, body: {'is_done': status == 'done'});
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Task.fromJson(data);
      throw ApiException('Некорректный ответ');
    }
    throw ApiException('Ошибка задачи: ${response.body}', statusCode: response.statusCode);
  }

  // ==========================================
  // СОБЫТИЯ
  // ==========================================
  Future<List<Event>> getEvents(String token, String familyId) async {
    // Бэкенд Опуса: /api/families/events/?family=<uuid>
    final response = await _get('/api/families/events/?family=$familyId', token: token);
    if (response.statusCode == 200) {
      final results = _extractList(_safeDecode(response.body));
      return results.whereType<Map<String, dynamic>>().map((json) => Event.fromJson(json)).toList();
    }
    throw ApiException('Ошибка событий: ${response.body}', statusCode: response.statusCode);
  }

  Future<Event> createEvent(String token, String familyId, String title, String description, String startsAt, String? location) async {
    final response = await _post('/api/families/events/', token: token, body: {
      'family': familyId, 'title': title, 'description': description, 'starts_at': startsAt, 'location': location,
    });
    if (response.statusCode == 201) {
      final data = _safeDecode(response.body);
      if (data is Map<String, dynamic>) return Event.fromJson(data);
      throw ApiException('Некорректный ответ');
    }
    throw ApiException('Ошибка создания события: ${response.body}', statusCode: response.statusCode);
  }

  // ==========================================
  // ЧАТ
  // ==========================================
  Future<ChatHistoryResult> getChatHistory(String token, String familyId, {int page = 1, String? query, String? peer}) async {
    // Бэкенд Опуса: /api/families/messages/?family=<uuid>
    final params = <String, String>{'family': familyId, 'page': page.toString()};
    if (query != null && query.trim().isNotEmpty) params['q'] = query.trim();
    if (peer != null) params['recipient'] = peer;

    final qs = Uri(queryParameters: params).query;
    final response = await _get('/api/families/messages/?$qs', token: token);
    if (response.statusCode == 200) {
      final data = _safeDecode(response.body);
      final results = _extractList(data);
      final messages = results.whereType<Map<String, dynamic>>().map((json) => ChatMessage.fromJson(json)).toList();
      final hasMore = results.length >= 50;
      return ChatHistoryResult(messages: messages, hasMore: hasMore);
    }
    throw ApiException('Ошибка истории чата: ${response.body}', statusCode: response.statusCode);
  }
}

class ChatHistoryResult {
  final List<ChatMessage> messages;
  final bool hasMore;
  ChatHistoryResult({required this.messages, required this.hasMore});
}