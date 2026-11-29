// lib/providers/auth_provider.dart
// Шпаргалка: Provider для управления состоянием аутентификации

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/api_service.dart';
import '../models/auth_models.dart';

class AuthProvider with ChangeNotifier {
  final ApiService _apiService = ApiService();
  
  String? _accessToken;
  String? _refreshToken;
  bool _isLoading = false;
  String? _errorMessage;
  bool _isLoggedIn = false;

  // Геттеры
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isLoggedIn => _isLoggedIn;

  // Проверка, есть ли сохранённый токен
  Future<void> checkAuthStatus() async {
    final prefs = await SharedPreferences.getInstance();
    _accessToken = prefs.getString('access_token');
    _refreshToken = prefs.getString('refresh_token');
    
    if (_accessToken != null) {
      _isLoggedIn = true;
    }
    notifyListeners();
  }

  // Логин
  Future<bool> login(String email, String password) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final tokenResponse = await _apiService.login(email, password);
      
      // Сохраняем токены
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('access_token', tokenResponse.access);
      await prefs.setString('refresh_token', tokenResponse.refresh);
      
      _accessToken = tokenResponse.access;
      _refreshToken = tokenResponse.refresh;
      _isLoggedIn = true;
      _isLoading = false;
      notifyListeners();
      
      return true;
    } catch (e) {
      _errorMessage = e.toString().replaceFirst('Exception: ', '');
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // Выход
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('access_token');
    await prefs.remove('refresh_token');
    
    _accessToken = null;
    _refreshToken = null;
    _isLoggedIn = false;
    notifyListeners();
  }

  // Очистка ошибки
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}