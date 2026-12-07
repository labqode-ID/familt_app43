// lib/screens/chat_screen.dart
// Шпаргалка: Двухколоночный экран чата.
// ИСПРАВЛЕНО (предыдущие этапы):
// - ValueKey(message.id) — фокус не слетает при read_update
// - _loadHistory не забивает _readMessageIds всеми чужими сообщениями
// - Debounce _markVisibleAsRead при скролле
// - Обработка read_update_bulk (через ChatService)
// - Оптимистичная отправка (tempId → id)
// - Фикс логаута (MaterialPageRoute)
// - activeFamilyId из AuthProvider
// НОВОЕ (личные сообщения):
// - Иконка 🔒 в поле ввода → выбор получателя
// - Отрисовка ЛС: жёлтый фон + «Лично для: Имя»
// - Синие ✓✓ только для ЛС, в общем чате — серая ✓
// - Полоска сверху: «🔒 N новых · M ждёт прочтения»
// - Клик по полоске → скролл к первому непрочитанному ЛС
// - Стрелка вниз в кружочке → возврат вниз

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import '../services/chat_service.dart';
import '../models/chat_models.dart';
import '../models/membership_models.dart';
import 'login_screen.dart';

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

  final Map<String, String> _typingUsers = {};
  Timer? _typingTimer;
  Timer? _readDebounce;

  final Set<String> _readMessageIds = {};

  /// НОВОЕ: выбранный получатель ЛС (null — общее сообщение)
  Membership? _selectedRecipient;
  bool _showRecipientPanel = false;

  /// НОВОЕ: показывать ли стрелку вниз (когда пользователь не внизу)
  bool _showScrollToBottom = false;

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
    _readDebounce?.cancel();
    _readDebounce = Timer(const Duration(milliseconds: 300), _markVisibleAsRead);

    // НОВОЕ: показать/скрыть стрелку вниз
    if (_scrollController.hasClients) {
      final atBottom = _scrollController.position.pixels >=
          _scrollController.position.maxScrollExtent - 100;
      if (atBottom && _showScrollToBottom) {
        setState(() => _showScrollToBottom = false);
      } else if (!atBottom && !_showScrollToBottom) {
        setState(() => _showScrollToBottom = true);
      }
    }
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
      final familyId = authProvider.activeFamilyId ??
          await _apiService.getFamilyId(token);
      if (familyId == null) {
        setState(() => _errorMessage = 'Семья не найдена. Создайте семью.');
        return;
      }

      await _loadMembers(token);
      await _loadHistory(token);

      _chatService.messageStream.listen((data) {
        if (!mounted) return;
        final msg = ChatMessage.fromJson(data);

        setState(() {
          final tempId = msg.tempId;
          int existingIndex = -1;
          if (tempId != null) {
            existingIndex = _messages.indexWhere((m) => m.tempId == tempId);
          }
          if (existingIndex == -1) {
            existingIndex = _messages.indexWhere((m) => m.id == msg.id);
          }

          if (existingIndex != -1) {
            _messages[existingIndex] = msg;
          } else {
            _messages.add(msg);
          }
          _isConnected = true;
        });

        if (msg.sender != _currentUserId && !_readMessageIds.contains(msg.id)) {
          _readMessageIds.add(msg.id);
          _chatService.sendRead(msg.id);
        }

        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) _scrollToBottom();
        });
      });

      _chatService.statusStream.listen((data) {
        if (!mounted) return;
        setState(() {
          _updateMemberStatus(data['user_id'], data['status']);
        });
      });

      _chatService.typingStream.listen((data) {
        if (!mounted) return;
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
      });

      _chatService.readStream.listen((data) {
        if (!mounted) return;
        final messageId = data['message_id'].toString();
        final userId = data['user_id'].toString();
        setState(() {
          _applyReadUpdate(messageId, userId);
        });
      });

      await _chatService.connect(token, familyId);
      _chatService.setStatus('online');

      _markAllUnreadAsRead();

      if (mounted) {
        setState(() => _isConnected = true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMessage = 'Ошибка: $e');
      }
    }
  }

  void _applyReadUpdate(String messageId, String userId) {
    final index = _messages.indexWhere((m) => m.id == messageId);
    if (index == -1) return;

    final old = _messages[index];
    if (old.readByUserIds.contains(userId)) return;

    _messages[index] = old.copyWith(
      readByUserIds: [...old.readByUserIds, userId],
      status: 'read',
    );
  }

  void _markVisibleAsRead() {
    _markAllUnreadAsRead();
  }

  void _markAllUnreadAsRead() {
    for (var message in _messages) {
      if (message.sender != _currentUserId &&
          !_readMessageIds.contains(message.id) &&
          !message.id.startsWith('temp_')) {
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
      debugPrint('Ошибка загрузки участников: $e');
    }
  }

  Future<void> _loadHistory(String token) async {
    if (_isLoadingHistory) return;

    setState(() {
      _isLoadingHistory = true;
    });

    try {
      final result = await _apiService.getChatHistory(token, page: _currentPage);

      if (!mounted) return;

      setState(() {
        final reversed = result.messages.reversed.toList();

        if (_currentPage == 1) {
          _messages.clear();
          _messages.addAll(reversed);
        } else {
          for (var msg in reversed) {
            final index = _messages.indexWhere((m) => m.id == msg.id);
            if (index == -1) {
              _messages.insert(0, msg);
            } else {
              _messages[index] = msg;
            }
          }
        }

        for (var m in _messages) {
          if (m.sender != _currentUserId &&
              m.readByUserIds.contains(_currentUserId!)) {
            _readMessageIds.add(m.id);
          }
        }

        _currentPage++;
        _hasMoreHistory = result.hasMore;
        _isLoadingHistory = false;
        _historyLoaded = true;
      });

      for (var m in result.messages) {
        if (m.sender != _currentUserId &&
            !_readMessageIds.contains(m.id) &&
            !m.id.startsWith('temp_')) {
          _readMessageIds.add(m.id);
          _chatService.sendRead(m.id);
        }
      }

      Future.delayed(const Duration(milliseconds: 200), () {
        if (mounted) _scrollToBottom();
      });
    } catch (e) {
      debugPrint('Ошибка загрузки истории: $e');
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

  /// НОВОЕ: скролл к первому непрочитанному ЛС
  void _scrollToFirstUnreadPrivate() {
    final displayMessages = _getFilteredMessages();
    final index = displayMessages.indexWhere((m) =>
        m.isPrivate &&
        ((m.sender != _currentUserId &&
                !m.readByUserIds.contains(_currentUserId ?? '')) ||
            (m.sender == _currentUserId &&
                m.recipientId != null &&
                !m.readByUserIds.contains(m.recipientId!))));

    if (index == -1) {
      // Нет непрочитанных ЛС — просто вниз
      _scrollToBottom();
      return;
    }

    // Примерная высота одного сообщения — 80px. Скроллим к нему.
    // Точный скролл к элементу требует GlobalKey, поэтому используем приближение.
    final targetOffset = (index * 80.0).clamp(
      0.0,
      _scrollController.position.maxScrollExtent,
    );
    _scrollController.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOut,
    );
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

  /// ОПТИМИСТИЧНАЯ ОТПРАВКА + ЛС:
  /// Если выбран получатель — отправляем как ЛС.
  void _sendMessage() {
    final text = _textController.text.trim();
    if (text.isEmpty) return;

    final recipientId = _selectedRecipient?.user;
    final tempId = _chatService.sendMessage(text, recipientId: recipientId);

    if (tempId != null) {
      final optimistic = ChatMessage(
        id: tempId,
        sender: _currentUserId ?? '',
        senderName: 'Вы',
        text: text,
        timestamp: DateTime.now().toIso8601String(),
        messageType: 'text',
        readByUserIds: const [],
        status: 'sending',
        tempId: tempId,
        isPrivate: recipientId != null,
        recipientId: recipientId,
        recipientName: _selectedRecipient != null
            ? _getDisplayName(_selectedRecipient!)
            : null,
      );
      setState(() {
        _messages.add(optimistic);
      });
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) _scrollToBottom();
      });
    }

    _textController.clear();
    _chatService.sendTypingStop();

    // Сбрасываем получателя после отправки ЛС
    if (_selectedRecipient != null) {
      setState(() {
        _selectedRecipient = null;
        _showRecipientPanel = false;
      });
    }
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

  /// НОВОЕ: счётчики ЛС
  int get _unreadPrivateCount {
    return _messages.where((m) =>
        m.isPrivate &&
        m.sender != _currentUserId &&
        !m.readByUserIds.contains(_currentUserId ?? '')).length;
  }

  int get _pendingPrivateCount {
    return _messages.where((m) =>
        m.isPrivate &&
        m.sender == _currentUserId &&
        m.recipientId != null &&
        !m.readByUserIds.contains(m.recipientId!)).length;
  }

  bool get _hasPrivateAlerts => _unreadPrivateCount > 0 || _pendingPrivateCount > 0;

  /// НОВОЕ: панель выбора получателя ЛС
  void _toggleRecipientPanel() {
    setState(() {
      _showRecipientPanel = !_showRecipientPanel;
      if (!_showRecipientPanel) {
        _selectedRecipient = null;
      }
    });
  }

  void _selectRecipient(Membership? member) {
    setState(() {
      _selectedRecipient = member;
      _showRecipientPanel = false;
    });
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
    _readDebounce?.cancel();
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

    if (messageDate == today) return 'Сегодня';
    if (messageDate == yesterday) return 'Вчера';
    const months = [
      'января', 'февраля', 'марта', 'апреля', 'мая', 'июня',
      'июля', 'августа', 'сентября', 'октября', 'ноября', 'декабря'
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'online': return Colors.green;
      case 'dnd': return Colors.red;
      default: return Colors.grey;
    }
  }

  String _statusLabel(String status) {
    switch (status) {
      case 'online': return 'В сети';
      case 'dnd': return 'Не беспокоить';
      default: return 'Не в сети';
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
          const Text('Участники', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Expanded(
            child: ListView(
              children: [
                if (onlineMembers.isNotEmpty) ...[
                  const Text('В сети', style: TextStyle(color: Colors.green, fontWeight: FontWeight.w600)),
                  ...onlineMembers.map((m) => _memberTile(m)),
                ],
                if (otherMembers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  const Text('Не в сети', style: TextStyle(color: Colors.grey, fontWeight: FontWeight.w600)),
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
            right: 0, bottom: 0,
            child: Container(
              width: 12, height: 12,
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
      subtitle: Text(_statusLabel(m.status), style: TextStyle(color: _statusColor(m.status), fontSize: 12)),
      trailing: isMe
          ? IconButton(
              icon: Icon(
                m.status == 'online' ? Icons.circle : m.status == 'dnd' ? Icons.do_not_disturb : Icons.circle_outlined,
                color: _statusColor(m.status), size: 20,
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
        IconButton(icon: Icon(_isSearching ? Icons.close : Icons.search), onPressed: _toggleSearch),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          onSelected: (value) {
            if (value == 'invite') {
              _showInviteDialog();
            } else if (value == 'settings') {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Настройки семьи — в разработке')),
              );
            } else if (value == 'logout') {
              _logout();
            }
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
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Введите email пользователя', style: TextStyle(fontSize: 14)),
            const SizedBox(height: 16),
            TextField(controller: emailController, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email', prefixIcon: Icon(Icons.email), border: OutlineInputBorder())),
          ]),
          actions: [
            TextButton(onPressed: isSending ? null : () => Navigator.pop(dialogContext), child: const Text('Отмена')),
            ElevatedButton(
              onPressed: isSending ? null : () async {
                final email = emailController.text.trim();
                if (email.isEmpty || !email.contains('@')) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(const SnackBar(content: Text('Введите корректный email')));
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
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Приглашение отправлено на $email'), backgroundColor: Colors.green));
                    }
                  }
                } catch (e) {
                  setDialogState(() => isSending = false);
                  ScaffoldMessenger.of(dialogContext).showSnackBar(SnackBar(content: Text('Ошибка: $e'), backgroundColor: Colors.red));
                }
              },
              child: isSending ? const SizedBox(height: 16, width: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Пригласить'),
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
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const LoginScreen()),
      );
    }
  }

  Widget _buildDateSeparator(DateTime date) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Expanded(child: Divider(color: Colors.grey.shade300, thickness: 1)),
          Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Text(_formatDateHeader(date), style: TextStyle(fontSize: 12, color: Colors.grey.shade600, fontWeight: FontWeight.w500))),
          Expanded(child: Divider(color: Colors.grey.shade300, thickness: 1)),
        ],
      ),
    );
  }

  /// ОБНОВЛЕНО: галочки только для ЛС
  Widget _buildMessageStatusIcon(ChatMessage message) {
    if (message.isPending) {
      return const SizedBox(
        width: 12, height: 12,
        child: CircularProgressIndicator(strokeWidth: 1.5),
      );
    }
    if (message.hasError) {
      return const Icon(Icons.error_outline, size: 14, color: Colors.red);
    }
    // В общем чате — только серая ✓
    if (!message.isPrivate) {
      return const Icon(Icons.done, size: 14, color: Colors.grey);
    }
    // В ЛС — серая ✓ или синяя ✓✓
    return Icon(
      message.isRead ? Icons.done_all : Icons.done,
      size: 14,
      color: message.isRead ? Colors.blue : Colors.grey,
    );
  }

  /// НОВОЕ: полоска непрочитанных ЛС
  Widget _buildPrivateAlertsBar() {
    if (!_hasPrivateAlerts) return const SizedBox.shrink();

    final parts = <String>[];
    if (_unreadPrivateCount > 0) {
      parts.add('$_unreadPrivateCount новых');
    }
    if (_pendingPrivateCount > 0) {
      parts.add('$_pendingPrivateCount ждёт прочтения');
    }

    return Material(
      color: Colors.red.shade50,
      child: InkWell(
        onTap: _scrollToFirstUnreadPrivate,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(Icons.lock, size: 16, color: Colors.red.shade700),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  parts.join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.red.shade900,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              Icon(Icons.arrow_upward, size: 16, color: Colors.red.shade700),
            ],
          ),
        ),
      ),
    );
  }

  /// НОВОЕ: панель выбора получателя
  Widget _buildRecipientPanel() {
    final otherMembers =
        _members.where((m) => m.user != _currentUserId).toList();

    return Container(
      color: Colors.grey.shade100,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.lock, size: 16, color: Colors.red),
              const SizedBox(width: 6),
              const Text(
                'Кому отправить личное сообщение?',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: _toggleRecipientPanel,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
          if (otherMembers.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text('Нет других участников', style: TextStyle(fontSize: 12, color: Colors.grey)),
            )
          else
            Wrap(
              spacing: 8,
              children: otherMembers.map((m) {
                final selected = _selectedRecipient?.user == m.user;
                return ChoiceChip(
                  label: Text(_getDisplayName(m)),
                  selected: selected,
                  onSelected: (_) => _selectRecipient(selected ? null : m),
                  avatar: selected ? const Icon(Icons.check, size: 16) : null,
                );
              }).toList(),
            ),
        ],
      ),
    );
  }

  /// НОВОЕ: стрелка вниз
  Widget _buildScrollToBottomButton() {
    if (!_showScrollToBottom) return const SizedBox.shrink();
    return Positioned(
      right: 16,
      bottom: 90,
      child: FloatingActionButton.small(
        onPressed: _scrollToBottom,
        backgroundColor: Colors.white,
        child: Icon(Icons.keyboard_arrow_down, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_errorMessage != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Чат')),
        body: Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(Icons.error_outline, size: 64, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 16),
          Text(_errorMessage!, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          ElevatedButton(onPressed: _initChat, child: const Text('Повторить')),
        ])),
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
              if (isWide) SizedBox(
                width: 260, height: constraints.maxHeight,
                child: Container(decoration: BoxDecoration(color: Colors.grey.shade100, border: Border(right: BorderSide(color: Colors.grey.shade300))), child: _buildMembersList()),
              ),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      color: _isConnected ? Colors.green.shade100 : Colors.orange.shade100,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(_isConnected ? Icons.check_circle : Icons.hourglass_empty, size: 16, color: _isConnected ? Colors.green : Colors.orange),
                        const SizedBox(width: 8),
                        Text(_isConnected ? 'Подключено' : 'Подключение...', style: TextStyle(color: _isConnected ? Colors.green.shade900 : Colors.orange.shade900, fontSize: 12)),
                      ]),
                    ),
                    _buildPrivateAlertsBar(),
                    if (_isLoadingHistory && !_isSearching) const Padding(
                      padding: EdgeInsets.all(8),
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                        SizedBox(width: 8),
                        Text('Загрузка старых сообщений...', style: TextStyle(fontSize: 12, color: Colors.grey)),
                      ]),
                    ),
                    Expanded(
                      child: Stack(
                        children: [
                          _isSearching && displayMessages.isEmpty
                              ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  Icon(Icons.search_off, size: 64, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)),
                                  const SizedBox(height: 16),
                                  Text('Ничего не найдено по запросу "$_searchQuery"'),
                                ]))
                              : displayMessages.isEmpty
                                  ? Center(child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                                      Icon(Icons.chat_bubble_outline, size: 64, color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.5)),
                                      const SizedBox(height: 16),
                                      const Text('Напишите первое сообщение!'),
                                    ]))
                                  : ListView.builder(
                                      controller: _scrollController,
                                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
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
                                          if (prevDate.year != currDate.year || prevDate.month != currDate.month || prevDate.day != currDate.day) {
                                            dateSeparator = _buildDateSeparator(currDate);
                                          }
                                        }

                                        return Column(
                                          key: ValueKey(message.id),
                                          children: [
                                            if (dateSeparator != null) dateSeparator,
                                            Align(
                                              alignment: isMe ? Alignment.centerRight : Alignment.centerLeft,
                                              child: Container(
                                                margin: const EdgeInsets.only(bottom: 4),
                                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                                decoration: BoxDecoration(
                                                  // НОВОЕ: жёлтый фон для ЛС
                                                  color: message.isPrivate
                                                      ? Colors.yellow.shade50
                                                      : Colors.white,
                                                  border: Border.all(
                                                    color: message.isPrivate
                                                        ? Colors.orange.shade300
                                                        : (isMe ? Theme.of(context).colorScheme.primary : Colors.grey.shade300),
                                                    width: 1,
                                                  ),
                                                  borderRadius: BorderRadius.circular(12),
                                                ),
                                                child: Column(
                                                  crossAxisAlignment: CrossAxisAlignment.start,
                                                  children: [
                                                    // НОВОЕ: пометка ЛС
                                                    if (message.isPrivate)
                                                      Padding(
                                                        padding: const EdgeInsets.only(bottom: 4),
                                                        child: Row(
                                                          mainAxisSize: MainAxisSize.min,
                                                          children: [
                                                            Icon(Icons.lock, size: 12, color: Colors.orange.shade800),
                                                            const SizedBox(width: 4),
                                                            Text(
                                                              isMe
                                                                  ? 'Лично для: ${message.recipientName ?? "?"}'
                                                                  : 'Лично от: ${message.senderName}',
                                                              style: TextStyle(
                                                                fontSize: 10,
                                                                fontWeight: FontWeight.bold,
                                                                color: Colors.orange.shade900,
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                      ),
                                                    if (!isMe && !message.isPrivate)
                                                      Text(message.senderName, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.black87)),
                                                    Text(message.text, style: const TextStyle(color: Colors.black87)),
                                                    const SizedBox(height: 4),
                                                    Row(mainAxisSize: MainAxisSize.min, children: [
                                                      Text(_formatTime(message.timestamp), style: TextStyle(fontSize: 10, color: Colors.grey.shade600)),
                                                      if (isMe) ...[
                                                        const SizedBox(width: 4),
                                                        _buildMessageStatusIcon(message),
                                                      ],
                                                    ]),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        );
                                      },
                                    ),
                          _buildScrollToBottomButton(),
                        ],
                      ),
                    ),
                    if (_typingUsers.isNotEmpty && !_isSearching) Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      color: Colors.grey.shade100,
                      child: Row(children: [
                        const SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2)),
                        const SizedBox(width: 8),
                        Text('${_typingUsers.values.join(", ")} печатает...', style: TextStyle(fontSize: 12, color: Colors.grey.shade700)),
                      ]),
                    ),
                    if (!_isSearching) ...[
                      if (_showRecipientPanel) _buildRecipientPanel(),
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.1), blurRadius: 4, offset: const Offset(0, -2))]),
                        child: Row(children: [
                          // НОВОЕ: иконка ЛС
                          IconButton(
                            icon: Icon(
                              Icons.lock,
                              color: _selectedRecipient != null ? Colors.red : Colors.grey,
                            ),
                            tooltip: _selectedRecipient != null
                                ? 'Личное для: ${_getDisplayName(_selectedRecipient!)}'
                                : 'Личное сообщение',
                            onPressed: _toggleRecipientPanel,
                          ),
                          Expanded(
                            child: TextField(
                              controller: _textController,
                              decoration: InputDecoration(
                                hintText: _selectedRecipient != null
                                    ? 'Личное для: ${_getDisplayName(_selectedRecipient!)}'
                                    : 'Напишите сообщение...',
                                border: const OutlineInputBorder(),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                filled: _selectedRecipient != null,
                                fillColor: _selectedRecipient != null ? Colors.yellow.shade50 : null,
                              ),
                              onSubmitted: (_) => _sendMessage(),
                            ),
                          ),
                          const SizedBox(width: 8),
                          IconButton(icon: const Icon(Icons.send), color: Theme.of(context).colorScheme.primary, onPressed: _sendMessage),
                        ]),
                      ),
                    ],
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