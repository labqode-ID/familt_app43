// lib/screens/chat_screen.dart
// Шпаргалка: Двухколоночный экран чата.
// Блок 2 финал: исправлены галочки ✓✓ (read_update) и typing.

import 'dart:async';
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
  final TextEditingController _searchController = TextEditingController();

  bool _isConnected = false;
  bool _isLoadingHistory = false;
  String? _errorMessage;
  String? _currentUserId;
  String _myStatus = 'online';
  int _currentPage = 1;
  bool _hasMoreHistory = true;
  bool _historyLoaded = false;

  bool _isSearching = false;
  String _searchQuery = '';

  Map<String, String> _typingUsers = {};
  Timer? _typingTimer;

  final Set<String> _readMessageIds = {};

  @override
  void initState() {
    super.initState();
    _initChat();
    _scrollController.addListener(_onScroll);
    _textController.addListener(_onTextChanged);
  }

  void _onScroll() {
    if (_scrollController.position.pixels <= 50 &&
        _hasMoreHistory &&
        !_isLoadingHistory &&
        _historyLoaded &&
        !_isSearching) {
      _loadMoreHistory();
    }
    _markVisibleAsRead();
  }

  void _onTextChanged() {
    if (_textController.text.isNotEmpty) {
      _chatService.sendTypingStart();
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 3), () {
        _chatService.sendTypingStop();
      });
    } else {
      _typingTimer?.cancel();
      _chatService.sendTypingStop();
    }
  }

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

      await _loadMembers(token);
      await _loadHistory(token);

      _chatService.messageStream.listen((data) {
        if (mounted) {
          setState(() {
            final msg = ChatMessage.fromJson(data);
            _messages.add(msg);
            _isConnected = true;
            if (msg.sender != _currentUserId && !_readMessageIds.contains(msg.id)) {
              _readMessageIds.add(msg.id);
              _chatService.sendRead(msg.id);
            }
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

      _chatService.typingStream.listen((data) {
        if (mounted) {
          setState(() {
            final userId = data['user_id'].toString();
            final userName = data['user_name'];
            final isTyping = data['is_typing'];
            if (userId == _currentUserId) return;
            if (isTyping) {
              _typingUsers[userId] = userName;
            } else {
              _typingUsers.remove(userId);
            }
          });
        }
      });

      // Шпаргалка: read_update — критическое исправление
      // message_id приводим к String, ищем через .toString()
      _chatService.readStream.listen((data) {
        if (mounted) {
          final messageId = data['message_id'].toString();
          final userId = data['user_id'].toString();
          print('📩 read_update: message=$messageId, user=$userId');
          setState(() {
            _updateMessageReadStatus(messageId, userId);
          });
        }
      });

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

  void _updateMessageReadStatus(String messageId, String userId) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1) {
      print('⚠️ Сообщение $messageId не найдено в списке');
      return;
    }
    final old = _messages[index];
    if (old.readByUserIds.contains(userId)) return;

    // Шпаргалка: Создаём новый объект и заменяем в списке —
    // это гарантирует, что ListView.builder увидит изменение
    final updated = ChatMessage(
      id: old.id,
      sender: old.sender,
      senderName: old.senderName,
      text: old.text,
      timestamp: old.timestamp,
      messageType: old.messageType,
      readByUserIds: [...old.readByUserIds, userId],
    );
    _messages[index] = updated;
    print('✅ Галочка обновлена для $messageId: ${updated.readByUserIds}');
  }

  void _markVisibleAsRead() {
    for (var message in _messages) {
      if (message.sender != _currentUserId &&
          !_readMessageIds.contains(message.id)) {
        _readMessageIds.add(message.id);
        _chatService.sendRead(message.id);
      }
    }
  }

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

  Future<void> _loadHistory(String token) async {
    if (_isLoadingHistory) return;

    setState(() {
      _isLoadingHistory = true;
    });

    try {
      final result = await _apiService.getChatHistory(token, page: _currentPage);

      if (mounted) {
        setState(() {
          final reversed = result.messages.reversed.toList();
          _messages.insertAll(0, reversed);
          _currentPage++;
          _hasMoreHistory = result.hasMore;
          _isLoadingHistory = false;
          _historyLoaded = true;
        });

        // Шпаргалка: Отправляем read для всех непрочитанных чужих сообщений
        for (var m in result.messages) {
          if (m.sender != _currentUserId && !_readMessageIds.contains(m.id)) {
            _readMessageIds.add(m.id);
            _chatService.sendRead(m.id);
          }
        }

        Future.delayed(const Duration(milliseconds: 200), () {
          _scrollToBottom();
        });
      }
    } catch (e) {
      print('Ошибка загрузки истории: $e');
      if (mounted) {
        setState(() {
          _isLoadingHistory = false;
          _historyLoaded = true;
        });
      }
    }
  }

  Future<void> _loadMoreHistory() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final token = authProvider.accessToken;
    if (token == null) return;
    await _loadHistory(token);
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
    }
  }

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
    _chatService.sendTypingStop();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) {
        _searchQuery = '';
        _searchController.clear();
      }
    });
  }

  void _onSearchChanged(String value) {
    setState(() {
      _searchQuery = value;
    });
  }

  List<ChatMessage> _getFilteredMessages() {
    if (_searchQuery.isEmpty) return _messages;
    final query = _searchQuery.toLowerCase();
    return _messages
        .where((m) =>
            m.text.toLowerCase().contains(query) ||
            m.senderName.toLowerCase().contains(query))
        .toList();
  }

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
    _searchController.dispose();
    _typingTimer?.cancel();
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

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final messageDate = DateTime(date.year, date.month, date.day);

    if (messageDate == today) {
      return 'Сегодня';
    } else if (messageDate == yesterday) {
      return 'Вчера';
    } else {
      const months = [
        'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
        'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'
      ];
      return '${date.day} ${months[date.month - 1]} ${date.year}';
    }
  }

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
      trailing: isMe
          ? IconButton(
              icon: Icon(
                m.status == 'online'
                    ? Icons.circle
                    : m.status == 'dnd'
                        ? Icons.do_not_disturb
                        : Icons.circle_outlined,
                color: _statusColor(m.status),
                size: 20,
              ),
              tooltip: 'Сменить статус',
              onPressed: _showStatusDialog,
            )
          : null,
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      title: _isSearching
          ? TextField(
              controller: _searchController,
              autofocus: true,
              style: const TextStyle(color: Colors.black87, fontSize: 16),
              cursorColor: Colors.black87,
              decoration: const InputDecoration(
                hintText: 'Поиск по сообщениям...',
                hintStyle: TextStyle(color: Colors.black54),
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
                isDense: true,
              ),
              onChanged: _onSearchChanged,
            )
          : const Text('Чат'),
      actions: [
        IconButton(
          icon: Icon(_isSearching ? Icons.close : Icons.search),
          onPressed: _toggleSearch,
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          onSelected: (value) {
            if (value == 'invite') _showInviteDialog();
            else if (value == 'settings') {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Настройки семьи — в разработке')),
              );
            } else if (value == 'logout') _logout();
          },
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'invite', child: Row(children: [Icon(Icons.person_add, size: 20), SizedBox(width: 12), Text('Пригласить участника')])),
            const PopupMenuItem(value: 'settings', child: Row(children: [Icon(Icons.settings, size: 20), SizedBox(width: 12), Text('Настройки семьи')])),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'logout', child: Row(children: [Icon(Icons.logout, size: 20, color: Colors.red), SizedBox(width: 12), Text('Выйти', style: TextStyle(color: Colors.red))])),
          ],
        ),
      ],
    );
  }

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
                      } catch (e) {
                        setDialogState(() => isSending = false);
                        ScaffoldMessenger.of(dialogContext).showSnackBar(
                          SnackBar(content: Text('Ошибка: ${e.toString().replaceFirst("Exception: ", "")}'), backgroundColor: Colors.red),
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
      Navigator.of(context).pushReplacementNamed('/login');
    }
  }

  Widget _buildDateSeparator(DateTime date) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(child: Divider(color: Colors.grey.shade300, thickness: 1)),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Text(
              _formatDateHeader(date),
              style: TextStyle(
                fontSize: 12,
                color: Colors.grey.shade600,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(child: Divider(color: Colors.grey.shade300, thickness: 1)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Чат')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.error_outline, size: 64, color: Theme.of(context).colorScheme.error),
              const SizedBox(height: 16),
              Text(_errorMessage!, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              ElevatedButton(onPressed: _initChat, child: const Text('Повторить')),
            ],
          ),
        ),
      );
    }

    final displayMessages = _getFilteredMessages();

    return Scaffold(
      appBar: _buildAppBar(),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 600;

          return Row(
            children: [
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

              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      color: _isConnected ? Colors.green.shade100 : Colors.orange.shade100,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_isConnected ? Icons.check_circle : Icons.hourglass_empty,
                              size: 16, color: _isConnected ? Colors.green : Colors.orange),
                          const SizedBox(width: 8),
                          Text(_isConnected ? 'Подключено' : 'Подключение...',
                              style: TextStyle(
                                  color: _isConnected ? Colors.green.shade900 : Colors.orange.shade900,
                                  fontSize: 12)),
                        ],
                      ),
                    ),

                    if (_isLoadingHistory && !_isSearching)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                            SizedBox(width: 8),
                            Text('Загрузка старых сообщений...', style: TextStyle(fontSize: 12, color: Colors.grey)),
                          ],
                        ),
                      ),

                    Expanded(
                      child: _isSearching && displayMessages.isEmpty
                          ? Center(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.search_off, size: 64, color: Theme.of(context).colorScheme.primary.withOpacity(0.5)),
                                  const SizedBox(height: 16),
                                  Text('Ничего не найдено по запросу "$_searchQuery"'),
                                ],
                              ),
                            )
                          : displayMessages.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Icon(Icons.chat_bubble_outline, size: 64, color: Theme.of(context).colorScheme.primary.withOpacity(0.5)),
                                      const SizedBox(height: 16),
                                      const Text('Напишите первое сообщение!'),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  controller: _scrollController,
                                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                  // Шпаргалка: key на основе id + readByUserIds.length
                                  // чтобы ListView перерисовывал при изменении read
                                  itemCount: displayMessages.length,
                                  itemBuilder: (context, index) {
                                    final message = displayMessages[index];
                                    final isMe = message.sender == _currentUserId;

                                    Widget? dateSeparator;
                                    if (index == 0) {
                                      dateSeparator = _buildDateSeparator(DateTime.parse(message.timestamp));
                                    } else {
                                      final prevDate = DateTime.parse(displayMessages[index - 1].timestamp);
                                      final currDate = DateTime.parse(message.timestamp);
                                      if (prevDate.year != currDate.year ||
                                          prevDate.month != currDate.month ||
                                          prevDate.day != currDate.day) {
                                        dateSeparator = _buildDateSeparator(currDate);
                                      }
                                    }

                                    return Column(
                                      key: ValueKey('${message.id}_${message.readByUserIds.length}'),
                                      children: [
                                        if (dateSeparator != null) dateSeparator,
                                        Align(
                                          alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                          child: Container(
                                            margin: const EdgeInsets.only(bottom: 4),
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                            decoration: BoxDecoration(
                                              color: Colors.white,
                                              border: Border.all(
                                                color: isMe ? Theme.of(context).colorScheme.primary : Colors.grey.shade300,
                                                width: 1,
                                              ),
                                              borderRadius: BorderRadius.circular(12),
                                            ),
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                if (!isMe)
                                                  Text(message.senderName,
                                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
                                                Text(message.text, style: const TextStyle(color: Colors.black87)),
                                                const SizedBox(height: 4),
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(_formatTime(message.timestamp),
                                                        style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                                                    if (isMe) ...[
                                                      const SizedBox(width: 4),
                                                      Icon(
                                                        message.readByUserIds.isNotEmpty ? Icons.done_all : Icons.done,
                                                        size: 14,
                                                        color: message.readByUserIds.isNotEmpty ? Colors.blue : Colors.grey,
                                                      ),
                                                    ],
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                    ),

                    if (_typingUsers.isNotEmpty && !_isSearching)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        color: Colors.grey.shade100,
                        child: Row(
                          children: [
                            const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                            const SizedBox(width: 8),
                            Text('${_typingUsers.values.join(", ")} печатает...',
                                style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                          ],
                        ),
                      ),

                    if (!_isSearching)
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 4, offset: const Offset(0, -2))],
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _textController,
                                decoration: const InputDecoration(
                                  hintText: 'Напишите сообщение...',
                                  border: OutlineInputBorder(),
                                  contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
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
      ),
    );
  }
}