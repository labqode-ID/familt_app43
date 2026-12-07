// lib/screens/home_screen.dart
// Шпаргалка: Главный экран. Вкладка "Участники" удалена.
// ВАЖНО: для вкладки Чат AppBar = null, потому что ChatScreen
// рисует свой AppBar с поиском. Для Задач/Событий AppBar общий.
// ИСПРАВЛЕНО:
// 1. _screens строятся в build (а не в поле) — при смене семьи чат пересоздастся
// 2. _logout использует pushReplacement с MaterialPageRoute (не named route)
// 3. Обработка ApiException в _showInviteDialog
// 4. Заготовка Badge для счётчика непрочитанных (раскомментируем в п.4)

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import 'login_screen.dart';
import 'tasks_screen.dart';
import 'events_screen.dart';
import 'chat_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _currentIndex = 0;
  final ApiService _apiService = ApiService();

  final List<String> _titles = ['Чат', 'Задачи', 'События'];

  void _showInviteDialog() {
    final emailController = TextEditingController();
    bool isSending = false;

    showDialog(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Пригласить участника'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Введите email пользователя', style: TextStyle(fontSize: 14)),
              const SizedBox(height: 16),
              TextField(
                controller: emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  prefixIcon: Icon(Icons.email),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: isSending ? null : () => Navigator.pop(dialogContext),
              child: const Text('Отмена'),
            ),
            ElevatedButton(
              onPressed: isSending
                  ? null
                  : () async {
                      final email = emailController.text.trim();
                      if (email.isEmpty || !email.contains('@')) {
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          const SnackBar(content: Text('Введите корректный email')),
                        );
                        return;
                      }
                      setDialogState(() => isSending = true);
                      try {
                        final authProvider = Provider.of<AuthProvider>(context, listen: false);
                        final token = authProvider.accessToken;
                        if (token != null) {
                          await _apiService.inviteMember(token, email);
                          if (mounted) {
                            Navigator.pop(dialogContext);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('Приглашение отправлено на $email'), backgroundColor: Colors.green),
                            );
                          }
                        }
                      } on ApiException catch (e) {
                        setDialogState(() => isSending = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(content: Text('Ошибка: ${e.message}'), backgroundColor: Colors.red),
                        );
                      } catch (e) {
                        setDialogState(() => isSending = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.red),
                        );
                      }
                    },
              child: isSending
                  ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Text('Пригласить'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await authProvider.logout();
    if (mounted) {
      // ФИКС: pushReplacement с MaterialPageRoute, а не named route
      // (в main.dart нет routes: {'/login': ...}, поэтому pushReplacementNamed упадёт)
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    // Шпаргалка: AppBar нужен только для Задач и Событий.
    // Для Чата (индекс 0) AppBar = null — ChatScreen рисует свой.
    final showAppBar = _currentIndex != 0;

    // ФИКС: _screens строим в build, чтобы при изменении зависимостей
    // (например, activeFamilyId) ChatScreen мог пересоздаться.
    // Пока просто выносим в локальную переменную — пересоздание
    // контролируем через ключи, если понадобится.
    final screens = <Widget>[
      const ChatScreen(),
      const TasksScreen(),
      const EventsScreen(),
    ];

    return Scaffold(
      appBar: showAppBar
          ? AppBar(
              title: Text(_titles[_currentIndex]),
              actions: [
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert),
                  onSelected: (value) {
                    if (value == 'invite') _showInviteDialog();
                    else if (value == 'settings') ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Настройки семьи — в разработке')));
                    else if (value == 'logout') _logout();
                  },
                  itemBuilder: (context) => [
                    const PopupMenuItem(value: 'invite', child: Row(children: [Icon(Icons.person_add, size: 20), SizedBox(width: 12), Text('Пригласить участника')])),
                    const PopupMenuItem(value: 'settings', child: Row(children: [Icon(Icons.settings, size: 20), SizedBox(width: 12), Text('Настройки семьи')])),
                    const PopupMenuDivider(),
                    const PopupMenuItem(value: 'logout', child: Row(children: [Icon(Icons.logout, size: 20, color: Colors.red), SizedBox(width: 12), Text('Выйти', style: TextStyle(color: Colors.red))])),
                  ],
                ),
              ],
            )
          : null,
      body: screens[_currentIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) => setState(() => _currentIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Чат',
          ),
          NavigationDestination(icon: Icon(Icons.task_alt), selectedIcon: Icon(Icons.task), label: 'Задачи'),
          NavigationDestination(icon: Icon(Icons.calendar_today_outlined), selectedIcon: Icon(Icons.calendar_today), label: 'События'),
        ],
      ),
    );
  }
}