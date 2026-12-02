// lib/screens/chat_screen.dart
// Шпаргалка: Двухколоночный экран чата с историей сообщений.
// Слева: список участников со статусами (online/offline/dnd).
// Справа: переписка в реальном времени + загрузка истории.
// ВАЖНО: подписку на стримы делаем ДО connect и setStatus,
// иначе событие "online" от сервера теряется.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/chat_service.dart';
import '../models/chat_models.dart';
import '../models/membership_models.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final ApiService _apiService = ApiService();
  final ChatService _chatService = ChatService();

  final List<ChatMessage> _messages = [];
  final List<Membership> _members = [];
  final TextEditingController _textController = TextEditingController();
  final ScrollController _scrollController = ScrollController();

  bool _isConnected = false;
  bool _isLoadingHistory = false;
  String? _errorMessage;
  String? _currentUserId;
  String _myStatus = 'online';
  int _currentPage = 1;
  bool _hasMoreHistory = true;
  bool _historyLoaded = false;

  @override
  void initState() {
    super.initState();
    _initChat();
    _scrollController.addListener(_onScroll);
  }

  // Шпаргалка: Обработчик прокрутки для подгрузки старых сообщений.
  // Когда пользователь докрутил до верха — загружаем следующую страницу.
  void _onScroll() {
    if (_scrollController.position.pixels <= 50 &&
        _hasMoreHistory &&
        !_isLoadingHistory &&
        _historyLoaded) {
      _loadMoreHistory();
    }
  }

  // Шпаргалка: Инициализация — получаем токен, familyId, подключаемся
  Future<void> _initChat() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    _currentUserId = authProvider.userId;

    if (token == null) {
      setState(() => _errorMessage = 'Токен не найден');
      return;
    }

    try {
      final familyId = await _apiService.getFamilyId(token);
      if (familyId == null) {
        setState(() => _errorMessage = 'Семья не найдена. Создайте семью.');
        return;
      }

      // Шпаргалка: Загружаем список участников через REST API
      await _loadMembers(token);

      // Шпаргалка: Загружаем историю сообщений (последние 50)
      await _loadHistory(token);

      // Шпаргалка: СПЕРВА подписываемся на стримы, потом подключаемся!
      _chatService.messageStream.listen((data) {
        if (mounted) {
          setState(() {
            _messages.add(ChatMessage.fromJson(data));
            _isConnected = true;
            // Прокручиваем вниз при новом сообщении
            Future.delayed(const Duration(milliseconds: 100), () {
              _scrollToBottom();
            });
          });
        }
      });

      _chatService.statusStream.listen((data) {
        if (mounted) {
          setState(() {
            _updateMemberStatus(data['user_id'], data['status']);
          });
        }
      });

      // Шпаргалка: Теперь подключаемся (await ждёт открытия канала)
      await _chatService.connect(token, familyId);
      _chatService.setStatus('online');

      if (mounted) {
        setState(() => _isConnected = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Ошибка: $e');
      }
    }
  }

  // Шпаргалка: Загрузка участников через REST API
  Future<void> _loadMembers(String token) async {
    try {
      final members = await _apiService.getMembers(token);
      if (mounted) {
        setState(() {
          _members.clear();
          _members.addAll(members);
        });
      }
    } catch (e) {
      print('Ошибка загрузки участников: $e');
    }
  }

  // Шпаргалка: Загрузка истории сообщений.
  // Сервер отдаёт в обратном порядке (новые сверху),
  // поэтому разворачиваем и вставляем в начало списка.
  Future<void> _loadHistory(String token) async {
    if (_isLoadingHistory) return;

    setState(() {
      _isLoadingHistory = true;
    });

    try {
      final result = await _apiService.getChatHistory(token, page: _currentPage);

      if (mounted) {
        setState(() {
          // Разворачиваем: сервер отдал [новое, ..., старое],
          // нам нужно [старое, ..., новое] в начале списка
          final reversed = result.messages.reversed.toList();
          _messages.insertAll(0, reversed);
          _currentPage++;
          _hasMoreHistory = result.hasMore;
          _isLoadingHistory = false;
          _historyLoaded = true;
        });

        // Прокручиваем вниз после загрузки истории
        Future.delayed(const Duration(milliseconds: 200), () {
          _scrollToBottom();
        });
      }
    } catch (e) {
      print('Ошибка загрузки истории: $e');
      if (mounted) {
        setState(() {
          _isLoadingHistory = false;
          _historyLoaded = true; // Чтобы не блокировать дальнейшие попытки
        });
      }
    }
  }

  // Шпаргалка: Подгрузка старых сообщений при прокрутке вверх
  Future<void> _loadMoreHistory() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;

    if (token == null) return;

    await _loadHistory(token);
  }

  // Шпаргалка: Прокрутка вниз
  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

  // Шпаргалка: Обновление статуса конкретного участника в списке
  void _updateMemberStatus(String userId, String newStatus) {
    final index = _members.indexWhere((m) => m.user == userId);
    if (index != -1) {
      final old = _members[index];
      _members[index] = Membership(
        id: old.id,
        user: old.user,
        userEmail: old.userEmail,
        userDisplayName: old.userDisplayName,
        nickname: old.nickname,
        role: old.role,
        joinedAt: old.joinedAt,
        isActive: old.isActive,
        status: newStatus,
        lastSeen: DateTime.now().toIso8601String(),
      );
    }
  }

  void _sendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;
    _chatService.sendMessage(text);
    _textController.clear();
  }

  // Шпаргалка: Диалог смены своего статуса
  void _showStatusDialog() {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Мой статус'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _statusTile(dialogContext, 'online', 'Онлайн', Icons.circle, Colors.green),
            _statusTile(dialogContext, 'offline', 'Оффлайн', Icons.circle, Colors.grey),
            _statusTile(dialogContext, 'dnd', 'Не беспокоить', Icons.do_not_disturb, Colors.red),
          ],
        ),
      ),
    );
  }

  // Шпаргалка: Плитка статуса — принимает контекст диалога
  Widget _statusTile(BuildContext dialogContext, String value, String label, IconData icon, Color color) {
    final isSelected = _myStatus == value;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label),
      trailing: isSelected ? const Icon(Icons.check, color: Colors.blue) : null,
      onTap: () {
        setState(() => _myStatus = value);
        _chatService.setStatus(value);
        Navigator.pop(dialogContext);
      },
    );
  }

  @override
  void dispose() {
    _chatService.setStatus('offline');
    _chatService.dispose();
    _textController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  String _formatTime(String timestamp) {
    try {
      final date = DateTime.parse(timestamp);
      return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    } catch (e) {
      return '';
    }
  }

  // Шпаргалка: Цвет индикатора статуса
  Color _statusColor(String status) {
    switch (status) {
      case 'online':
        return Colors.green;
      case 'dnd':
        return Colors.red;
      default:
        return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'online':
        return 'В сети';
      case 'dnd':
        return 'Не беспокоить';
      default:
        return 'Не в сети';
    }
  }

  String _getDisplayName(Membership m) {
    if (m.nickname.isNotEmpty) return m.nickname;
    if (m.userDisplayName.isNotEmpty) return m.userDisplayName;
    return m.userEmail;
  }

  // Шпаргалка: Виджет списка участников
  Widget _buildMembersList() {
    final onlineMembers = _members.where((m) => m.status == 'online').toList();
    final otherMembers = _members.where((m) => m.status != 'online').toList();

    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Участники',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                if (onlineMembers.isNotEmpty) ...[
                  const Text('В сети',
                      style: TextStyle(
                          color: Colors.green, fontWeight: FontWeight.w600)),
                  ...onlineMembers.map((m) => _memberTile(m)),
                ],
                if (otherMembers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Не в сети',
                      style: TextStyle(
                          color: Colors.grey, fontWeight: FontWeight.w600)),
                  ...otherMembers.map((m) => _memberTile(m)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _memberTile(Membership m) {
    final name = _getDisplayName(m);
    final isMe = m.user == _currentUserId;
    return ListTile(
      leading: Stack(
        children: [
          CircleAvatar(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
            child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?'),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: _statusColor(m.status),
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: Text(name + (isMe ? ' (вы)' : '')),
      subtitle: Text(_statusLabel(m.status),
          style: TextStyle(color: _statusColor(m.status), fontSize: 12)),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline,
                size: 64, color: Theme.of(context).colorScheme.error),
            const SizedBox(height: 16),
            Text(_errorMessage!, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: _initChat, child: const Text('Повторить')),
          ],
        ),
      );
    }

    // Шпаргалка: Адаптивный layout — на широких экранах две колонки
    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;

        return Row(
          children: [
            // Шпаргалка: Левая колонка — список участников.
            if (isWide)
              SizedBox(
                width: 260,
                height: constraints.maxHeight,
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.grey.shade100,
                    border: Border(right: BorderSide(color: Colors.grey.shade300)),
                  ),
                  child: _buildMembersList(),
                ),
              ),

            // Шпаргалка: Правая колонка — сам чат
            Expanded(
              child: Column(
                children: [
                  // Индикатор подключения
                  Container(
                    padding: const EdgeInsets.all(8),
                    color: _isConnected
                        ? Colors.green.shade100
                        : Colors.orange.shade100,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _isConnected
                              ? Icons.check_circle
                              : Icons.hourglass_empty,
                          size: 16,
                          color: _isConnected ? Colors.green : Colors.orange,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _isConnected ? 'Подключено' : 'Подключение...',
                          style: TextStyle(
                            color: _isConnected
                                ? Colors.green.shade900
                                : Colors.orange.shade900,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Индикатор загрузки истории (вверху списка)
                  if (_isLoadingHistory)
                    const Padding(
                      padding: EdgeInsets.all(8),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          SizedBox(width: 8),
                          Text('Загрузка старых сообщений...',
                              style: TextStyle(fontSize: 12, color: Colors.grey)),
                        ],
                      ),
                    ),

                  // Список сообщений
                  Expanded(
                    child: _messages.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.chat_bubble_outline,
                                    size: 64,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary
                                        .withOpacity(0.5)),
                                const SizedBox(height: 16),
                                const Text('Напишите первое сообщение!'),
                              ],
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            padding: const EdgeInsets.all(16),
                            itemCount: _messages.length,
                            itemBuilder: (context, index) {
                              final message = _messages[index];
                              final isMe = message.sender == _currentUserId;

                              return Align(
                                alignment: isMe
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 12, vertical: 8),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? Theme.of(context).colorScheme.primary
                                        : Colors.grey.shade300,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (!isMe)
                                        Text(message.senderName,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold)),
                                      Text(message.text,
                                          style: TextStyle(
                                              color: isMe
                                                  ? Colors.white
                                                  : Colors.black87)),
                                      const SizedBox(height: 4),
                                      Text(_formatTime(message.timestamp),
                                          style: TextStyle(
                                              fontSize: 10,
                                              color: isMe
                                                  ? Colors.white70
                                                  : Colors.black54)),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),

                  // Поле ввода
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(0.1),
                          blurRadius: 4,
                          offset: const Offset(0, -2),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _textController,
                            decoration: const InputDecoration(
                              hintText: 'Напишите сообщение...',
                              border: OutlineInputBorder(),
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 8),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          ),
                        ),
                        const SizedBox(width: 8),
                        IconButton(
                          icon: const Icon(Icons.send),
                          color: Theme.of(context).colorScheme.primary,
                          onPressed: _sendMessage,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}