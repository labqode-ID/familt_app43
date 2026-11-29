// lib/screens/home_screen.dart
// Шпаргалка: Главный экран с нижней навигацией по 4 вкладкам.
// Пока вкладки - заглушки, наполним их по очереди.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import 'login_screen.dart';
import 'members_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  // Шпаргалка: Индекс активной вкладки (0 = чат, 1 = задачи, 2 = события, 3 = участники)
  int _currentIndex = 0;

  // Шпаргалка: Заголовки вкладок для AppBar
  final List<String> _titles = ['Чат', 'Задачи', 'События', 'Участники'];

  // Шпаргалка: Список экранов. Вкладка "Участники" уже подключена к API.
  // const убран, т.к. MembersScreen загружает данные и не может быть const.
  final List<Widget> _screens = [
    const _PlaceholderScreen(title: 'Чат'),
    const _PlaceholderScreen(title: 'Задачи'),
    const _PlaceholderScreen(title: 'События'),
    MembersScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_titles[_currentIndex]),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Выйти',
            onPressed: () async {
              final authProvider = Provider.of<AuthProvider>(context, listen: false);
              await authProvider.logout();
              if (context.mounted) {
                Navigator.of(context).pushReplacement(
                  MaterialPageRoute(builder: (_) => const LoginScreen()),
                );
              }
            },
          ),
        ],
      ),
      body: _screens[_currentIndex],
      // Шпаргалка: Нижняя навигация с 4 вкладками
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (index) {
          setState(() {
            _currentIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Чат',
          ),
          NavigationDestination(
            icon: Icon(Icons.task_alt),
            selectedIcon: Icon(Icons.task),
            label: 'Задачи',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_today_outlined),
            selectedIcon: Icon(Icons.calendar_today),
            label: 'События',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people),
            label: 'Участники',
          ),
        ],
      ),
    );
  }
}

// Шпаргалка: Виджет-заглушка для ещё не реализованных вкладок
class _PlaceholderScreen extends StatelessWidget {
  final String title;
  const _PlaceholderScreen({required this.title});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.construction,
            size: 64,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Вкладка: $title',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          const Text('Скоро здесь появится контент 👷'),
        ],
      ),
    );
  }
}