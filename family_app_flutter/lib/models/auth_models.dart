// lib/models/auth_models.dart
// Шпаргалка: Модели данных для работы с API аутентификации

class LoginRequest {
  final String email;
  final String password;

  LoginRequest({required this.email, required this.password});

  Map<String, dynamic> toJson() => {
    'email': email,
    'password': password,
  };
}

class TokenResponse {
  final String access;
  final String refresh;

  TokenResponse({required this.access, required this.refresh});

  factory TokenResponse.fromJson(Map<String, dynamic> json) {
    return TokenResponse(
      access: json['access'],
      refresh: json['refresh'],
    );
  }
}

class User {
  final String id;
  final String email;
  final String firstName;

  User({required this.id, required this.email, required this.firstName});

  factory User.fromJson(Map<String, dynamic> json) {
    return User(
      id: json['id'],
      email: json['email'],
      firstName: json['first_name'] ?? '',
    );
  }
}

class RegisterResponse {
  final User user;
  final String message;

  RegisterResponse({required this.user, required this.message});

  factory RegisterResponse.fromJson(Map<String, dynamic> json) {
    return RegisterResponse(
      user: User.fromJson(json['user']),
      message: json['message'],
    );
  }
}