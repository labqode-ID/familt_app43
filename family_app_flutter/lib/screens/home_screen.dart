// lib/screens/home_screen.dart
// Главный экран: выбор семьи + вкладки Чат / Задачи / События.
// Если семьи нет — показывает кнопку создания.

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import 'chat_screen.dart';
import 'tasks_screen.dart';
import 'events_screen.dart';
import 'login_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final ApiService _apiService = ApiService();
  List<dynamic> _families = [];
  dynamic _currentFamily;
  int _tab = 0;
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadFamilies();
  }

  Future<void> _loadFamilies() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    if (token == null) return;

    try {
      final families = await _apiService.getFamilies(token);
      if (!mounted) return;
      setState(() {
        _families = families;
        if (families.isNotEmpty) {
          _currentFamily = families.first;
          // Сохраняем в провайдер, чтобы чат знал, какую семью грузить
          authProvider.setActiveFamilyId(families.first['id'].toString());
        } else {
          _currentFamily = null;
        }
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = 'Ошибка загрузки семей: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _createFamily() async {
    final textController = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая семья'),
        content: TextField(controller: textController, autofocus: true, decoration: const InputDecoration(labelText: 'Название семьи')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, textController.text.trim()), child: const Text('Создать')),
        ],
      ),
    );

    if (name != null && name.isNotEmpty) {
      final token = Provider.of<AuthProvider>(context, listen: false).accessToken;
      if (token != null) {
        setState(() => _isLoading = true);
        try {
          // ИСПРАВЛЕНО: добавлен третий аргумент null
          await _apiService.createFamily(token, name, null);
          await _loadFamilies();
        } catch (e) {
          setState(() { _isLoading = false; _errorMessage = e.toString(); });
        }
      }
    }
  }

  Future<void> _logout() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await authProvider.logout();
    if (mounted) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => const LoginScreen()));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator()));
    
    // Если есть ошибка (например, сервер лежит)
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Ошибка'), actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _logout)]),
        body: Center(child: Text(_errorMessage!)),
      );
    }

    // Если семьи нет — показываем экран создания
    if (_currentFamily == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Семья'),
          actions: [IconButton(icon: const Icon(Icons.logout), onPressed: _logout, tooltip: 'Выйти')],
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.family_restroom, size: 64, color: Colors.grey),
              const SizedBox(height: 16),
              const Text('У вас пока нет семьи'),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: _createFamily, child: const Text('Создать семью')),
            ],
          ),
        ),
      );
    }

    // Если семьи есть — обычный экран
    final familyId = _currentFamily['id'].toString();

    return Scaffold(
      appBar: AppBar(
        title: DropdownButton<dynamic>(
          value: _currentFamily,
          underline: const SizedBox(),
          items: _families.map((f) => DropdownMenuItem(value: f, child: Text(f['name']))).toList(),
          onChanged: (v) {
            setState(() { _currentFamily = v; });
            Provider.of<AuthProvider>(context, listen: false).setActiveFamilyId(v['id'].toString());
          },
        ),
        actions: [
          IconButton(icon: const Icon(Icons.logout), onPressed: _logout, tooltip: 'Выйти'),
        ],
      ),
      body: IndexedStack(
        index: _tab,
        children: [
          ChatScreen(key: ValueKey('chat$familyId')),
          TasksScreen(key: ValueKey('tasks$familyId')),
          EventsScreen(key: ValueKey('events$familyId')),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat), label: 'Чат'),
          NavigationDestination(icon: Icon(Icons.checklist), label: 'Задачи'),
          NavigationDestination(icon: Icon(Icons.event), label: 'События'),
        ],
      ),
    );
  }
}