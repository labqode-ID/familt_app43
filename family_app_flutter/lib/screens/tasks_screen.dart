// lib/screens/tasks_screen.dart
// Адаптирован под новую модель Task (поле is_done вместо status).

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../models/task_models.dart';

class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  final ApiService _apiService = ApiService();
  List<Task> _tasks = [];
  bool _isLoading = true;
  String? _errorMessage;
  String? _familyId;

  @override
  void initState() {
    super.initState();
    _loadTasks();
  }

  Future<void> _loadTasks() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    _familyId = authProvider.activeFamilyId;

    if (token == null) {
      setState(() { _errorMessage = 'Токен не найден'; _isLoading = false; });
      return;
    }
    if (_familyId == null) {
      setState(() { _errorMessage = 'Семья не найдена'; _isLoading = false; });
      return;
    }

    try {
      final tasks = await _apiService.getTasks(token, _familyId!);
      setState(() { _tasks = tasks; _isLoading = false; });
    } catch (e) {
      setState(() { _errorMessage = e.toString(); _isLoading = false; });
    }
  }

  Future<void> _createTask(String title, String description) async {
    final token = Provider.of<AuthProvider>(context, listen: false).accessToken;
    if (token == null || _familyId == null) return;

    setState(() { _isLoading = true; _errorMessage = null; });

    try {
      await _apiService.createTask(token, _familyId!, title, description);
      await _loadTasks();
    } catch (e) {
      setState(() { _errorMessage = e.toString(); _isLoading = false; });
    }
  }

  Future<void> _toggleStatus(Task task) async {
    final token = Provider.of<AuthProvider>(context, listen: false).accessToken;
    if (token == null || _familyId == null) return;

    final newStatus = task.status == 'done' ? 'pending' : 'done';

    try {
      await _apiService.updateTaskStatus(token, _familyId!, task.id, newStatus);
      await _loadTasks();
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка: $e')));
    }
  }

  void _showCreateDialog() {
    final titleController = TextEditingController();
    final descController = TextEditingController();

    showDialog(context: context, builder: (context) => AlertDialog(
      title: const Text('Новая задача'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        TextField(controller: titleController, decoration: const InputDecoration(labelText: 'Название')),
        const SizedBox(height: 8),
        TextField(controller: descController, decoration: const InputDecoration(labelText: 'Описание'), maxLines: 3),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена')),
        ElevatedButton(onPressed: () {
          if (titleController.text.trim().isNotEmpty) {
            _createTask(titleController.text.trim(), descController.text.trim());
            Navigator.pop(context);
          }
        }, child: const Text('Создать')),
      ],
    ));
  }

  Color _getStatusColor(String status) => status == 'done' ? Colors.green : Colors.grey;
  String _getStatusText(String status) => status == 'done' ? 'Выполнено' : 'В ожидании';

  @override
  Widget build(BuildContext context) {
    if (_isLoading) return const Center(child: CircularProgressIndicator());
    if (_errorMessage != null) {
      return Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Icon(Icons.error_outline, size: 64, color: Theme.of(context).colorScheme.error),
        const SizedBox(height: 16), Text(_errorMessage!, textAlign: TextAlign.center),
        const SizedBox(height: 16), ElevatedButton(onPressed: _loadTasks, child: const Text('Повторить')),
      ]));
    }

    return Scaffold(
      body: _tasks.isEmpty
          ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.task_alt, size: 64, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 16), const Text('Задач пока нет. Создай первую!'),
            ]))
          : RefreshIndicator(onRefresh: _loadTasks, child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _tasks.length,
              itemBuilder: (context, index) {
                final task = _tasks[index];
                return Card(margin: const EdgeInsets.only(bottom: 12), child: ListTile(
                  leading: Checkbox(value: task.status == 'done', onChanged: (_) => _toggleStatus(task)),
                  title: Text(task.title, style: TextStyle(
                    decoration: task.status == 'done' ? TextDecoration.lineThrough : null,
                    fontWeight: task.status == 'done' ? FontWeight.normal : FontWeight.bold,
                  )),
                  subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (task.description.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(task.description)),
                    const SizedBox(height: 4),
                    Row(children: [
                      Icon(Icons.circle, size: 10, color: _getStatusColor(task.status)),
                      const SizedBox(width: 4),
                      Text(_getStatusText(task.status), style: const TextStyle(fontSize: 12)),
                    ]),
                  ]),
                  onTap: () => _toggleStatus(task),
                ));
              },
            )),
      floatingActionButton: FloatingActionButton(onPressed: _showCreateDialog, child: const Icon(Icons.add)),
    );
  }
}