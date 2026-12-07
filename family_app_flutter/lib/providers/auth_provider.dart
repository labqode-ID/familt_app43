// lib/providers/auth_provider.dart
// Шпаргалка: Provider для управления состоянием аутентификации.
// ИСПРАВЛЕНО:
// 1. Храним activeFamilyId — не дёргаем /families/ при каждом открытии чата
// 2. Проверяем срок действия access_token (exp) при checkAuthStatus
// 3. Заготовка refreshToken() — на будущее (подключим к ApiService)
// 4. Корректная обработка ApiException в login
// 5. logout чистит activeFamilyId

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../models/auth_models.dart';

class AuthProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();

  String? _accessToken;
  String? _refreshToken;
  String? _userId;
  String? _activeFamilyId;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isLoggedIn = false;

  // Геттеры
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  String? get userId => _userId;
  String? get activeFamilyId => _activeFamilyId;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoggedIn => _isLoggedIn;

  // ==========================================
  // JWT-ХЕЛПЕРЫ
  // ==========================================

  /// Шпаргалка: Извлекает payload JWT-токена.
  /// JWT = header.payload.signature (разделены точками).
  Map<String, dynamic>? _decodeJwtPayload(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return null;
      final payload =
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      return jsonDecode(payload) as Map<String, dynamic>;
    } catch (e) {
      return null;
    }
  }

  /// Шпаргалка: Извлекает user_id из JWT. SimpleJWT кладёт его в "user_id".
  String? _extractUserId(String token) {
    final payload = _decodeJwtPayload(token);
    return payload?['user_id']?.toString();
  }

  /// Шпаргалка: Проверяет, истёк ли токен (по полю exp).
  /// Если exp нет — считаем валидным (не ломаем старые токены).
  bool _isTokenExpired(String token) {
    final payload = _decodeJwtPayload(token);
    final exp = payload?['exp'];
    if (exp is! int) return false;
    final expiry = DateTime.fromMillisecondsSinceEpoch(exp * 1000);
    return DateTime.now().isAfter(expiry);
  }

  // ==========================================
  // ПРОВЕРКА АВТОРИЗАЦИИ
  // ==========================================

  Future<void> checkAuthStatus() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    _activeFamilyId = prefs.getString('active_family_id');

    if (_accessToken != null) {
      // Шпаргалка: если токен просрочен — пытаемся обновить, иначе разлогиниваем
      if (_isTokenExpired(_accessToken!)) {
        final refreshed = await _tryRefreshToken();
        if (!refreshed) {
          await logout();
          return;
        }
      }
      _isLoggedIn = true;
      _userId = _extractUserId(_accessToken!);

      // Если activeFamilyId ещё не сохранён — подтянем с сервера
      if (_activeFamilyId == null) {
        try {
          _activeFamilyId = await _apiService.getFamilyId(_accessToken!);
          if (_activeFamilyId != null) {
            await prefs.setString('active_family_id', _activeFamilyId!);
          }
        } catch (e) {
          debugPrint('Не удалось получить familyId: $e');
        }
      }
    }
    notifyListeners();
  }

  // ==========================================
  // ЛОГИН
  // ==========================================

  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final tokenResponse = await _apiService.login(email, password);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', tokenResponse.access);
      await prefs.setString('refresh_token', tokenResponse.refresh);

      _accessToken = tokenResponse.access;
      _refreshToken = tokenResponse.refresh;
      _userId = _extractUserId(tokenResponse.access);
      _isLoggedIn = true;
      _isLoading = false;

      // Шпаргалка: сразу подтягиваем familyId, чтобы чат не делал лишний запрос
      try {
        _activeFamilyId = await _apiService.getFamilyId(_accessToken!);
        if (_activeFamilyId != null) {
          await prefs.setString('active_family_id', _activeFamilyId!);
        }
      } catch (e) {
        debugPrint('Не удалось получить familyId после логина: $e');
      }

      notifyListeners();
      return true;
    } on ApiException catch (e) {
      _errorMessage = e.message;
      _isLoading = false;
      notifyListeners();
      return false;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // ==========================================
  // LOGOUT
  // ==========================================

  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
    await prefs.remove('active_family_id');

    _accessToken = null;
    _refreshToken = null;
    _userId = null;
    _activeFamilyId = null;
    _isLoggedIn = false;
    notifyListeners();
  }

  // ==========================================
  // REFRESH TOKEN (заготовка на будущее)
  // ==========================================

  /// Шпаргалка: Пробует обновить access_token через refresh_token.
  /// Пока реализовано локально (без вызова API).
  /// TODO: когда в ApiService появится refreshAccessToken() — вызывать его.
  Future<bool> _tryRefreshToken() async {
    if (_refreshToken == null) return false;
    // Проверяем, что refresh_token тоже не просрочен
    if (_isTokenExpired(_refreshToken!)) return false;

    // TODO: здесь нужно вызвать POST /api/auth/token/refresh/ и получить новый access
    // Пока просто возвращаем false, чтобы пользователь перелогинился,
    // если access истёк. Подключим, когда добавим метод в ApiService.
    return false;
  }

  // ==========================================
  // ОЧИСТКА ОШИБКИ
  // ==========================================

  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // ==========================================
  // ОБНОВЛЕНИЕ ACTIVE FAMILY ID
  // ==========================================

  /// Шпаргалка: Позволяет сменить активную семью (на будущее).
  Future<void> setActiveFamilyId(String familyId) async {
    _activeFamilyId = familyId;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('active_family_id', familyId);
    notifyListeners();
  }
}