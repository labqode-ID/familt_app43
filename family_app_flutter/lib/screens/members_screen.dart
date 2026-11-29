// lib/screens/members_screen.dart
// Шпаргалка: Экран со списком участников семьи

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../models/membership_models.dart';

class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key});

  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> {
  final ApiService _apiService = ApiService();
  List<Membership> _members = [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadMembers();
  }

  Future<void> _loadMembers() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;

    if (token == null) {
      setState(() {
        _errorMessage = 'Токен не найден';
        _isLoading = false;
      });
      return;
    }

    try {
      final members = await _apiService.getMembers(token);
      setState(() {
        _members = members;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 64, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _loadMembers, child: const Text('Повторить')),
          ],
        ),
      );
    }

    if (_members.isEmpty) {
      return const Center(child: Text('Участники не найдены'));
    }

    return RefreshIndicator(
      onRefresh: _loadMembers,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _members.length,
        itemBuilder: (context, index) {
          final member = _members[index];
          return Card(
            margin: const EdgeInsets.only(bottom: 12),
            child: ListTile(
              leading: CircleAvatar(
                child: Text(member.userDisplayName[0].toUpperCase()),
              ),
              title: Text(member.userDisplayName),
              subtitle: Text(member.userEmail),
              trailing: Chip(
                label: Text(
                  member.role == 'owner' ? 'Владелец' :
                  member.role == 'admin' ? 'Админ' :
                  member.role == 'parent' ? 'Родитель' :
                  member.role == 'child' ? 'Ребёнок' : member.role,
                ),
                backgroundColor: member.role == 'owner'
                    ? Colors.amber.shade100
                    : Colors.blue.shade50,
              ),
            ),
          );
        },
      ),
    );
  }
}