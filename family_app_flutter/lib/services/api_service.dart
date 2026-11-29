// lib/services/api_service.dart
// Шпаргалка: Сервис для работы с Django REST API

import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/auth_models.dart';
import '../models/membership_models.dart';

class ApiService {
  // Шпаргалка: URL твоего Django API в Codespaces
  // Для работы в браузере Codespaces используем публичный HTTPS-домен
  static const String baseUrl =
      'https://bug-free-space-spork-jr9x7656x7vgc56j5-8000.app.github.dev';

  // Регистрация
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

  // Логин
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

  // Получение списка семей (с токеном)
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

  // Получение списка участников семьи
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
}