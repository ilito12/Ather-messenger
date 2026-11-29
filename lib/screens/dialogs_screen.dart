import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:ather_messenger/widgets/empty_state.dart';
import 'package:ather_messenger/models/chat_folder.dart';
import 'package:ather_messenger/services/folder_service.dart';
import 'package:ather_messenger/screens/archive_screen.dart';
import 'package:ather_messenger/screens/folder_edit_screen.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/app_theme.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/services/account_manager.dart';
import 'package:ather_messenger/services/deeplink_service.dart';
import 'package:ather_messenger/screens/admin/admin_panel_screen.dart'; // Импорт админки
import 'package:ather_messenger/screens/auth_screen.dart';
import 'package:ather_messenger/screens/settings_screen.dart';
import 'package:ather_messenger/screens/search_users_screen.dart';
import 'package:ather_messenger/screens/chat_screen.dart';
import 'package:ather_messenger/screens/favorites_screen.dart';
import 'package:ather_messenger/screens/create_public_chat_screen.dart';
import 'package:ather_messenger/screens/discover_chats_screen.dart';
import 'package:ather_messenger/screens/account_switcher_screen.dart';
import 'package:ather_messenger/screens/community_info_screen.dart';
import 'package:ather_messenger/services/notification_service.dart';
import 'package:ather_messenger/services/crypto_service.dart';
import 'package:ather_messenger/services/feature_flags_service.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/widgets/user_avatar_with_status.dart';

import 'package:ather_messenger/screens/feed/feed_screen.dart';
import 'package:ather_messenger/screens/nearby_radar_screen.dart';
import 'package:ather_messenger/screens/customization_screen.dart';
import 'package:ather_messenger/constants/env.dart';

class DialogsScreen extends StatefulWidget {
  final bool? isRussian;
  final VoidCallback? onLanguageToggle;

  const DialogsScreen({super.key, this.isRussian, this.onLanguageToggle});

  @override
  State<DialogsScreen> createState() => _DialogsScreenState();
}

class _DialogsScreenState extends State<DialogsScreen> {
  SupabaseClient get _supabase => Supabase.instance.client;

  bool _isLoadingChats = true;
  bool _isRefreshingInBackground = false;
  List<Map<String, dynamic>> _chats = [];
  List<Map<String, dynamic>> _filteredChats = [];

  /// SYS//: локальный архив — fallback, если сервер недоступен.
  final Set<String> _archived = {};
  static const String _archivedKey = 'archived_chats_v1';

  List<ChatFolder> _folders = const [];
  String _activeFolder = SystemFolder.all;
  bool _foldersEnabled = true;
  /// SYS//: системные папки, скрытые в настройках.
  Set<String> _hiddenSystemFolders = const {};

  bool _isArchivedChat(Map<String, dynamic> chat) {
    final id = chat['chat_id']?.toString() ?? '';
    return chat['is_archived'] == true || _archived.contains(id);
  }

  List<Map<String, dynamic>> get _archivedChats =>
      _chats.where(_isArchivedChat).toList();

  List<Map<String, dynamic>> get _visibleChats {
    final uid = _supabase.auth.currentUser?.id ?? '';
    return _filteredChats.where((chat) {
      if (_isArchivedChat(chat)) return false;
      return _matchesActiveFolder(chat, uid);
    }).toList();
  }

  bool _matchesActiveFolder(Map<String, dynamic> chat, String uid) {
    if (_activeFolder == SystemFolder.all) return true;

    final system = SystemFolder.defaults.any((f) => f.key == _activeFolder);
    if (system) {
      return SystemFolder.matches(_activeFolder, chat, userId: uid);
    }

    for (final folder in _folders) {
      if (folder.id == _activeFolder) {
        return folder.chatIds.contains(chat['chat_id']?.toString());
      }
    }
    return true; // папку удалили — не прячем чаты
  }
  final TextEditingController _searchQueryController = TextEditingController();
  bool _isSearching = false;

  AdminRole _myRole = AdminRole.unknown;

  RealtimeChannel? _msgChannel;
  Timer? _refreshDebounce;
  final CryptoService _cryptoService = CryptoService();

  int _currentTabIndex = 0;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await AccountManager().init();
      await AccountManager().saveCurrentSession();
    });

    DeepLinkService.onOpenChat = (chatId, title, avatarUrl, recipientId) {
      if (!mounted) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: chatId,
            chatTitle: title,
            chatAvatarUrl: avatarUrl,
            chatType: 'direct',
            recipientId: recipientId,
          ),
        ),
      );
    };

    NotificationService.saveFCMToken();
    _loadChats();
    _subscribeMessages();
    _searchQueryController.addListener(_onSearchChanged);
    _loadArchived();
    _loadFolders();
    _loadMyRole();
  }

  @override
  void dispose() {
    DeepLinkService.onOpenChat = null;
    _searchQueryController.dispose();
    _refreshDebounce?.cancel();
    _cleanupChannel();
    super.dispose();
  }

  Future<void> _loadMyRole() async {
    try {
      final role = await AdminService().getMyRole(forceRefresh: true);
      if (mounted) setState(() => _myRole = role);
    } catch (e) {
      debugPrint('SYS// DIALOGS: role load error: $e');
    }
  }

  Future<void> _cleanupChannel() async {
    if (_msgChannel != null) {
      await _supabase.removeChannel(_msgChannel!);
      _msgChannel = null;
    }
  }

  Future<void> _loadArchived() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = prefs.getStringList(_archivedKey) ?? const [];

      // SYS//: сервер — источник истины; локальный список остаётся fallback.
      final remote = await FolderService.archivedChatIds();

      if (!mounted) return;
      setState(() {
        if (remote != null) {
          // Сервер — источник истины: снимаем локальные «фантомные» архивы.
          _archived
            ..clear()
            ..addAll(remote);
        } else {
          _archived
            ..clear()
            ..addAll(list);
        }
      });
      if (remote != null) {
        try {
          await prefs.setStringList(_archivedKey, _archived.toList());
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('SYS// DIALOGS: archive load error: $e');
    }
  }

  Future<void> _loadFolders() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = _supabase.auth.currentUser?.id ?? 'anon';
      final saved = prefs.getString('active_folder_$uid');

      final folders = await FolderService.load();
      final hidden = await FolderService.hiddenSystemFolders();
      if (!mounted) return;
      setState(() {
        _folders = folders;
        _hiddenSystemFolders = hidden;
        _foldersEnabled = FeatureFlagsService.isEnabled('folders_enabled');
        if (saved != null && saved.isNotEmpty) {
          final exists = (SystemFolder.defaults.any((f) => f.key == saved) &&
                  !hidden.contains(saved)) ||
              folders.any((f) => f.id == saved);
          if (exists) _activeFolder = saved;
        }
      });
    } catch (e) {
      debugPrint('SYS// DIALOGS: folders load error: $e');
    }
  }

  Future<void> _setActiveFolder(String key) async {
    setState(() => _activeFolder = key);
    try {
      final prefs = await SharedPreferences.getInstance();
      final uid = _supabase.auth.currentUser?.id ?? 'anon';
      await prefs.setString('active_folder_$uid', key);
    } catch (_) {
      // SYS//: не критично.
    }
  }

  /// Архивирование: сервер + локальный кэш + мгновенный UI.
  Future<void> _setArchivedChat(Map<String, dynamic> chat, bool archived) async {
    final chatId = chat['chat_id']?.toString() ?? '';
    if (chatId.isEmpty) return;

    setState(() {
      chat['is_archived'] = archived;
      if (archived) {
        _archived.add(chatId);
      } else {
        _archived.remove(chatId);
      }
    });

    try {
      await FolderService.setArchived(chatId, archived);
    } catch (e) {
      debugPrint('SYS// DIALOGS: archive sync failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось синхронизировать архив: $e')),
        );
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_archivedKey, _archived.toList());
    } catch (_) {}
  }

  Future<void> _toggleArchive(String chatId) async {
    final chat = _chats.firstWhere(
      (c) => c['chat_id']?.toString() == chatId,
      orElse: () => <String, dynamic>{},
    );
    await _setArchivedChat(chat, !_isArchivedChat(chat));
  }

  Future<void> _openArchive() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ArchiveScreen(
          chats: _archivedChats,
          onOpen: (chat) async {
            if (!mounted) return;
            Navigator.of(context).pop();
            _openChat(chat);
          },
          onUnarchive: (chat) => _setArchivedChat(chat, false),
        ),
      ),
    );
    if (!mounted) return;
    await _loadChats(silent: true);
  }

  void _openChat(Map<String, dynamic> chat) {
    final chatId = chat['chat_id']?.toString() ?? '';
    if (chatId.isEmpty) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: chatId,
          chatTitle: _resolveChatTitle(chat),
          chatAvatarUrl: _resolveChatAvatar(chat),
          chatType: chat['type']?.toString() ?? 'direct',
          recipientId: _resolveRecipientId(chat),
        ),
      ),
    );
  }

  Future<void> _editFolder([ChatFolder? folder]) async {
    final result = await FolderEditScreen.show(
      context,
      folder: folder,
      chats: _chats,
      position: _folders.length,
    );
    if (result == true && mounted) {
      await _loadFolders();
      if (folder == null) {
        final fresh = await FolderService.load();
        if (fresh.isNotEmpty && mounted) {
          await _setActiveFolder(fresh.last.id);
        }
      }
    }
  }

  Future<void> _showFolderOptions(ChatFolder folder) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF15181D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined, color: Color(0xFF3EE68A)),
              title: const Text('Редактировать',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, 'edit'),
            ),
            ListTile(
              leading: const Icon(Icons.arrow_back, color: Color(0xFF3EE68A)),
              title: const Text('Переместить влево',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, 'left'),
            ),
            ListTile(
              leading: const Icon(Icons.arrow_forward, color: Color(0xFF3EE68A)),
              title: const Text('Переместить вправо',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, 'right'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline,
                  color: Color(0xFFFF6B7A)),
              title: const Text('Удалить',
                  style: TextStyle(color: Color(0xFFFF6B7A))),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;

    if (action == 'edit') {
      await _editFolder(folder);
      return;
    }

    if (action == 'delete') {
      await FolderService.delete(folder.id, local: _folders);
      if (_activeFolder == folder.id) await _setActiveFolder(SystemFolder.all);
      await _loadFolders();
      return;
    }

    final index = _folders.indexWhere((f) => f.id == folder.id);
    final target = action == 'left' ? index - 1 : index + 1;
    if (index == -1 || target < 0 || target >= _folders.length) return;
    final next = List<ChatFolder>.from(_folders);
    final moved = next.removeAt(index);
    next.insert(target, moved);
    setState(() => _folders = next);
    await FolderService.reorder(next);
  }

  void _onSearchChanged() {
    if (!mounted) return;
    final query = _searchQueryController.text.toLowerCase().trim();
    setState(() {
      if (query.isEmpty) {
        _filteredChats = List.from(_chats);
      } else {
        _filteredChats = _chats.where((c) {
          final name = (c['display_title'] ?? '').toString().toLowerCase();
          final uname = (c['username'] ?? '').toString().toLowerCase();
          return name.contains(query) || uname.contains(query);
        }).toList();
      }
    });
  }

  String _resolveChatTitle(Map<String, dynamic> chat) {
    final type = chat['type']?.toString() ?? 'direct';

    if (type == 'group' || type == 'channel') {
      final name = chat['name']?.toString();
      if (name != null && name.trim().isNotEmpty && name != 'Direct Chat') {
        return name;
      }
      final title = chat['title']?.toString();
      if (title != null && title.trim().isNotEmpty && title != 'Direct Chat') {
        return title;
      }
      return type == 'channel' ? 'Канал' : 'Группа';
    }

    final peerFullName = chat['peer_full_name']?.toString();
    if (peerFullName != null && peerFullName.trim().isNotEmpty) {
      return peerFullName;
    }
    final peerUsername = chat['peer_username']?.toString();
    if (peerUsername != null && peerUsername.trim().isNotEmpty) {
      return '@$peerUsername';
    }
    final peerName = chat['peer_name']?.toString();
    if (peerName != null &&
        peerName.trim().isNotEmpty &&
        peerName != 'Direct Chat') {
      return peerName;
    }

    return 'Пользователь';
  }

  String? _resolveChatAvatar(Map<String, dynamic> chat) {
    final type = chat['type']?.toString() ?? 'direct';
    if (type == 'group' || type == 'channel') {
      final url = chat['avatar_url']?.toString();
      if (url != null && url.trim().isNotEmpty) return url;
      return null;
    }
    final url = chat['peer_avatar_url']?.toString();
    if (url != null && url.trim().isNotEmpty) return url;
    return null;
  }

  String? _resolveRecipientId(Map<String, dynamic> chat) {
    final type = chat['type']?.toString() ?? 'direct';
    if (type != 'direct') return null;
    final peerId = chat['peer_id']?.toString();
    if (peerId != null && peerId.trim().isNotEmpty) return peerId;
    return null;
  }

  Future<void> _loadChats({bool silent = false}) async {
    if (!silent && mounted) {
      setState(() => _isLoadingChats = true);
    }
    if (silent && mounted) {
      setState(() => _isRefreshingInBackground = true);
    }

    // 1. Мгновенно показываем сохранённые диалоги, не ждём сеть.
    if (!silent && _chats.isEmpty) {
      await _restoreCachedChats();
    }

    // 2. Затем синхронизация с сервером.
    for (int attempt = 1; attempt <= 3; attempt++) {
      try {
        await _loadChatsOnce();
        if (mounted) {
          setState(() {
            _isLoadingChats = false;
            _isRefreshingInBackground = false;
          });
        }
        return;
      } catch (e) {
        debugPrint('SYS//: Попытка $attempt загрузки чатов провалилась: $e');
        if (attempt == 3) {
          if (mounted) {
            setState(() {
              _isLoadingChats = false;
              _isRefreshingInBackground = false;
            });
            // Кэш не чистим: лучше показать старые диалоги, чем пустой экран.
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(_chats.isNotEmpty
                    ? 'Нет сети — показаны сохранённые диалоги'
                    : 'Не удалось загрузить диалоги: $e'),
                backgroundColor: Colors.redAccent,
                duration: const Duration(seconds: 3),
              ),
            );
          }
        } else {
          await Future.delayed(Duration(milliseconds: 400 * attempt));
        }
      }
    }
  }

  Future<void> _restoreCachedChats() async {
    try {
      final cached = await DBService().getChats();
      if (cached.isEmpty || !mounted) return;

      _sortChats(cached);
      setState(() {
        _chats = cached;
        _filteredChats = List.from(cached);
        _isLoadingChats = false;
      });
      _onSearchChanged();
    } catch (e) {
      debugPrint('SYS//: Не удалось прочитать кэш диалогов: $e');
    }
  }

  void _sortChats(List<Map<String, dynamic>> chats) {
    chats.sort((a, b) {
      final aPinned = a['is_pinned'] == true ? 1 : 0;
      final bPinned = b['is_pinned'] == true ? 1 : 0;
      if (aPinned != bPinned) return bPinned.compareTo(aPinned);

      final timeA = a['last_time'] != null
          ? DateTime.tryParse(a['last_time'].toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0);
      final timeB = b['last_time'] != null
          ? DateTime.tryParse(b['last_time'].toString()) ??
          DateTime.fromMillisecondsSinceEpoch(0)
          : DateTime.fromMillisecondsSinceEpoch(0);
      return timeB.compareTo(timeA);
    });
  }

  Future<void> _loadChatsOnce() async {
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) {
      if (mounted) {
        setState(() {
          _chats = [];
          _filteredChats = [];
        });
      }
      return;
    }

    final response = await _supabase.from('chat_participants').select('''
          chat_id,
          is_archived,
          mute_until,
          chats(
            id, type, title, name, avatar_url, username,
            is_public, is_verified, member_count, created_by
          )
        ''').eq('user_id', currentUserId).timeout(const Duration(seconds: 8));

    final List<Map<String, dynamic>> loadedChats = [];
    final List<String> chatIds = [];

    for (var item in response) {
      final chatData = item['chats'];
      if (chatData != null) {
        final chatId = chatData['id'] as String;
        chatIds.add(chatId);
        loadedChats.add({
          ...Map<String, dynamic>.from(chatData),
          'chat_id': chatId,
          'is_archived': item['is_archived'] == true,
          'mute_until': item['mute_until'],
        });
      }
    }

    if (chatIds.isEmpty) {
      if (mounted) {
        setState(() {
          _chats = [];
          _filteredChats = [];
        });
      }
      return;
    }

    final directChatIds = loadedChats
        .where((c) => c['type'] == 'direct')
        .map((c) => c['chat_id'] as String)
        .toList();

    if (directChatIds.isNotEmpty) {
      try {
        final membersRes = await _supabase
            .from('chat_participants')
            .select('''
              chat_id,
              user_id,
              profiles(id, username, full_name, avatar_url)
            ''')
            .inFilter('chat_id', directChatIds)
            .neq('user_id', currentUserId)
            .timeout(const Duration(seconds: 8));

        final Map<String, Map<String, dynamic>> peerByChat = {};
        for (var m in membersRes) {
          final cId = m['chat_id'] as String;
          final profile = m['profiles'];
          Map<String, dynamic>? pMap;
          if (profile is Map) {
            pMap = Map<String, dynamic>.from(profile);
          } else if (profile is List && profile.isNotEmpty) {
            final p = profile.first;
            if (p is Map) pMap = Map<String, dynamic>.from(p);
          }
          if (pMap != null) {
            peerByChat[cId] = {
              'peer_id': pMap['id'] ?? m['user_id'],
              'peer_username': pMap['username'],
              'peer_full_name': pMap['full_name'],
              'peer_avatar_url': pMap['avatar_url'],
            };
          }
        }

        for (var chat in loadedChats) {
          final cid = chat['chat_id'] as String;
          if (chat['type'] == 'direct' && peerByChat.containsKey(cid)) {
            chat.addAll(peerByChat[cid]!);
          }
        }
      } catch (e) {
        debugPrint('SYS//: Не удалось загрузить профили собеседников: $e');
      }
    }

    final lastMessages = await _supabase
        .from('messages')
        .select('chat_id, content, type, created_at')
        .inFilter('chat_id', chatIds)
        .order('created_at', ascending: false)
        .limit(chatIds.length * 20)
        .timeout(const Duration(seconds: 8));

    final Map<String, Map<String, dynamic>> lastMsgByChat = {};
    for (var msg in lastMessages) {
      final cId = msg['chat_id'] as String;
      if (!lastMsgByChat.containsKey(cId)) {
        lastMsgByChat[cId] = msg;
      }
    }

    for (var chat in loadedChats) {
      final cId = chat['chat_id'] as String;
      final lastMsg = lastMsgByChat[cId];
      if (lastMsg != null) {
        final raw = lastMsg['content']?.toString() ?? '';
        chat['last_message'] = _decryptPreview(raw, cId);
        chat['last_time'] = lastMsg['created_at'];
      } else {
        chat['last_message'] = '';
        chat['last_time'] = null;
      }
      chat['display_title'] = _resolveChatTitle(chat);
    }

    _sortChats(loadedChats);

    // Обновляем локальный кэш — при следующем запуске список покажется сразу.
    try {
      await DBService().saveChatsBatch(loadedChats, userId: currentUserId);
    } catch (e) {
      debugPrint('SYS//: Не удалось сохранить кэш диалогов: $e');
    }

    if (mounted) {
      setState(() {
        _chats = loadedChats;
        _filteredChats = List.from(loadedChats);
      });
      _onSearchChanged();
    }
  }

  String _decryptPreview(String rawContent, String chatId) {
    if (rawContent.isEmpty) return '';
    final bytes = utf8.encode(chatId);
    final chatKey = base64Url.encode(sha256.convert(bytes).bytes);

    String text = rawContent;
    try {
      text = _cryptoService.decryptText(rawContent, chatKey);
    } catch (_) {
      text = rawContent;
    }

    if (text.startsWith('[Фотография]: ')) {
      return '📷 Фотография';
    } else if (text.startsWith('[Файл]: ')) {
      final fileName = text.replaceFirst('[Файл]: ', '').split('/').last;
      return '📎 Файл: $fileName';
    } else if (text.startsWith('[Голосовое сообщение]: ') ||
        text.startsWith('[🎙 Голосовое сообщение')) {
      return '🎙 Голосовое сообщение';
    }
    return text;
  }

  Future<void> _subscribeMessages() async {
    await _cleanupChannel();
    final me = _supabase.auth.currentUser?.id;
    if (me == null) return;

    _msgChannel = _supabase
        .channel('ather_dialogs_msgs')
        .onPostgresChanges(
          event: PostgresChangeEvent.insert,
          schema: 'public',
          table: 'messages',
          callback: (payload) async {
            _refreshDebounce?.cancel();
            _refreshDebounce = Timer(const Duration(milliseconds: 400), () {
              if (mounted) _loadChats(silent: true);
            });
          },
        )
        .onPostgresChanges(
          // SYS//: архивация с другого устройства — обновляем список сразу.
          event: PostgresChangeEvent.update,
          schema: 'public',
          table: 'chat_participants',
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'user_id',
            value: me,
          ),
          callback: (payload) {
            _refreshDebounce?.cancel();
            _refreshDebounce = Timer(const Duration(milliseconds: 300), () {
              if (mounted) _loadChats(silent: true);
            });
          },
        );
    _msgChannel?.subscribe();
  }

  void _showCreateMenu() {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;

    showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Icon(Icons.person_search, color: primary),
              title: const Text('Найти пользователя',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text(
                  'Создать личный чат по @username или телефону',
                  style: TextStyle(color: Colors.grey, fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _openSearchUsers();
              },
            ),
            ListTile(
              leading: Icon(Icons.add_box_outlined, color: primary),
              title: const Text('Создать чат / канал',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text('Публичная группа, канал или приватный чат',
                  style: TextStyle(color: Colors.grey, fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _openCreatePublicChat();
              },
            ),
            ListTile(
              leading: Icon(Icons.travel_explore, color: primary),
              title: const Text('Найти чаты',
                  style: TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
              subtitle: const Text('Публичные чаты и каналы Ather',
                  style: TextStyle(color: Colors.grey, fontSize: 11.5)),
              onTap: () {
                Navigator.pop(ctx);
                _openDiscover();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _openSearchUsers() async {
    final result = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => SearchUsersScreen(
          isRussian: widget.isRussian ?? true,
          onLanguageToggle: widget.onLanguageToggle ?? () {},
        ),
      ),
    );
    if (result != null && result.isNotEmpty) {
      await _loadChats();
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: result,
            chatTitle: 'Диалог',
            chatType: 'direct',
          ),
        ),
      );
      _loadChats(silent: true);
    }
  }

  Future<void> _openCreatePublicChat() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CreatePublicChatScreen()),
    );
    _loadChats(silent: true);
  }

  Future<void> _openDiscover() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const DiscoverChatsScreen()),
    );
    _loadChats(silent: true);
  }

  void _showChatOptions(BuildContext context, Map<String, dynamic> chat) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final surface = themeProvider.surfaceColor;

    final currentUserId = _supabase.auth.currentUser?.id;
    final chatType = chat['type']?.toString() ?? 'direct';
    final isOwner = chat['created_by'] == currentUserId;
    final isPublic = chat['is_public'] == true;

    showModalBottomSheet(
      context: context,
      backgroundColor: surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.grey.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: Icon(
                _isArchivedChat(chat)
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
                color: themeProvider.primaryColor,
              ),
              title: Text(
                _isArchivedChat(chat) ? 'Разархивировать' : 'Архивировать',
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                _isArchivedChat(chat)
                    ? 'Вернуть в основной список и включить уведомления'
                    : 'Скрыть в архив, без уведомлений',
                style: const TextStyle(color: Colors.white38, fontSize: 11),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _setArchivedChat(chat, !_isArchivedChat(chat));
              },
            ),
            if (chatType == 'group' || chatType == 'channel') ...[
              ListTile(
                leading:
                Icon(Icons.info_outline, color: themeProvider.primaryColor),
                title: const Text('Информация о чате',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) =>
                          CommunityInfoScreen(chatId: chat['chat_id']),
                    ),
                  );
                },
              ),
            ],
            if (chatType == 'direct') ...[
              ListTile(
                leading: const Icon(Icons.block, color: Colors.orangeAccent),
                title: const Text('Заблокировать пользователя',
                    style: TextStyle(color: Colors.white)),
                onTap: () {
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Блокировка — в разработке')),
                  );
                },
              ),
              ListTile(
                leading:
                const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: const Text('Удалить чат',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDeleteOrLeave(chat, isOwner, chatType, false);
                },
              ),
            ] else ...[
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.orangeAccent),
                title: Text(
                    chatType == 'channel'
                        ? 'Покинуть канал'
                        : 'Покинуть группу',
                    style: const TextStyle(color: Colors.orangeAccent)),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmDeleteOrLeave(chat, isOwner, chatType, false);
                },
              ),
              if (isOwner)
                ListTile(
                  leading:
                  const Icon(Icons.delete_forever, color: Colors.redAccent),
                  title: Text(
                      chatType == 'channel'
                          ? 'Удалить канал'
                          : 'Удалить группу',
                      style: const TextStyle(color: Colors.redAccent)),
                  onTap: () {
                    Navigator.pop(ctx);
                    _confirmDeleteOrLeave(chat, isOwner, chatType, true);
                  },
                ),
            ],
            if (isPublic && chatType != 'direct')
              ListTile(
                leading: Icon(Icons.share, color: themeProvider.primaryColor),
                title: const Text('Поделиться',
                    style: TextStyle(color: Colors.white)),
                subtitle: Text(
                  chat['username'] != null
                      ? '@${chat['username']}'
                      : 'Ссылка на чат',
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  _shareChatLink(chat);
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  void _shareChatLink(Map<String, dynamic> chat) {
    final username = chat['username']?.toString();
    final chatId = chat['chat_id']?.toString();
    final link = (username != null && username.isNotEmpty)
        ? 'https://ather.app/@$username'
        : 'https://ather.app/join/$chatId';
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(link, style: const TextStyle(fontFamily: 'monospace')),
        action: SnackBarAction(label: 'OK', onPressed: () {}),
      ),
    );
  }

  Future<void> _confirmDeleteOrLeave(
      Map<String, dynamic> chat,
      bool isOwner,
      String chatType,
      bool deleteForever,
      ) async {
    final chatId = chat['chat_id'] as String;
    final title = chat['display_title'] ?? 'этот чат';
    final currentUserId = _supabase.auth.currentUser?.id;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AtherColors.surface,
        title: Text(
          deleteForever ? 'Удалить навсегда?' : 'Подтверждение',
          style: TextStyle(
              color: AtherColors.primary, fontWeight: FontWeight.bold),
        ),
        content: Text(
          deleteForever
              ? '«$title» будет удалён для всех участников навсегда.'
              : (chatType == 'direct'
              ? 'Удалить диалог «$title»?'
              : 'Покинуть «$title»?'),
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Да',
                style: TextStyle(
                    color: Colors.redAccent, fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      if (deleteForever && isOwner) {
        await _supabase.from('chats').delete().eq('id', chatId);
      } else if (chatType == 'direct') {
        await _supabase
            .from('chat_participants')
            .delete()
            .eq('chat_id', chatId)
            .eq('user_id', _supabase.auth.currentUser!.id);
      } else {
        await _supabase.rpc('leave_chat',
            params: {'p_chat_id': chatId}).timeout(const Duration(seconds: 8));
      }

      if (currentUserId != null) {
        await DBService().deleteChatLocally(chatId, userId: currentUserId);
      }
      await _loadChats();
    } catch (e) {
      debugPrint('SYS//: Ошибка удаления/выхода: $e');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Ошибка: $e')));
      }
    }
  }

  Widget _folderChip({
    required String label,
    required String icon,
    required bool active,
    required Color primary,
    VoidCallback? onTap,
    VoidCallback? onLongPress,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active
                ? primary.withValues(alpha: 0.16)
                : Colors.white.withValues(alpha: 0.04),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: active
                  ? primary.withValues(alpha: 0.7)
                  : Colors.white.withValues(alpha: 0.07),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(icon, style: const TextStyle(fontSize: 13)),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active ? primary : Colors.white60,
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFolderBar(Color primary, Color surface) {
    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: surface,
        border: Border(
          bottom: BorderSide(color: Colors.white.withValues(alpha: 0.05)),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        children: [
          for (final system in SystemFolder.defaults)
            if (!_hiddenSystemFolders.contains(system.key))
              _folderChip(
                label: system.label,
                icon: system.icon,
                active: _activeFolder == system.key,
                primary: primary,
                onTap: () => _setActiveFolder(system.key),
              ),
          for (final folder in _folders)
            _folderChip(
              label: folder.name,
              icon: folder.icon,
              active: _activeFolder == folder.id,
              primary: primary,
              onTap: () => _setActiveFolder(folder.id),
              onLongPress: () => _showFolderOptions(folder),
            ),
          _folderChip(
            label: 'Новая',
            icon: '＋',
            active: false,
            primary: primary,
            onTap: () => _editFolder(),
          ),
        ],
      ),
    );
  }

  /// ПК: вертикальная панель папок под поиском (как в Telegram Desktop).
  Widget _buildFolderRail(Color primary, Color surface) {
    Widget tile({
      required String label,
      required String icon,
      required bool active,
      VoidCallback? onTap,
      VoidCallback? onLongPress,
    }) {
      return Material(
        color: active ? primary.withValues(alpha: 0.14) : Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                Text(icon, style: const TextStyle(fontSize: 14)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: active ? primary : Colors.white60,
                      fontSize: 12.5,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (active)
                  Container(
                    width: 4,
                    height: 4,
                    decoration: BoxDecoration(color: primary, shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      color: surface,
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          for (final system in SystemFolder.defaults)
            if (!_hiddenSystemFolders.contains(system.key))
              tile(
                label: system.label,
                icon: system.icon,
                active: _activeFolder == system.key,
                onTap: () => _setActiveFolder(system.key),
              ),
          const Divider(color: Colors.white10, height: 18),
          for (final folder in _folders)
            tile(
              label: folder.name,
              icon: folder.icon,
              active: _activeFolder == folder.id,
              onTap: () => _setActiveFolder(folder.id),
              onLongPress: () => _showFolderOptions(folder),
            ),
          tile(
            label: 'Новая папка',
            icon: '＋',
            active: false,
            onTap: () => _editFolder(),
          ),
        ],
      ),
    );
  }

  /// Свайп между папками на телефоне.
  void _switchFolderBy(double velocity) {
    final keys = <String>[
      ...SystemFolder.defaults.map((f) => f.key),
      ..._folders.map((f) => f.id),
    ];
    final index = keys.indexOf(_activeFolder);
    if (index == -1) return;

    final next = velocity < 0 ? index + 1 : index - 1;
    if (next < 0 || next >= keys.length) return;
    _setActiveFolder(keys[next]);
  }

  Widget _buildArchiveRow(Color primary, Color surface) {
    return Material(
      color: surface,
      child: InkWell(
        onTap: _openArchive,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
          child: Row(
            children: [
              Icon(Icons.archive_outlined,
                  size: 18, color: primary.withValues(alpha: 0.55)),
              const SizedBox(width: 10),
              const Text(
                'Архив',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const Spacer(),
              Text(
                '${_archivedChats.length}',
                style: const TextStyle(color: Colors.white38, fontSize: 12),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.chevron_right, size: 18, color: Colors.white24),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;
    final bg = themeProvider.backgroundColor;

    final bool wide = MediaQuery.sizeOf(context).width > 700;

    final Widget chatsBody = _currentTabIndex == 0
        ? Column(
            children: [
              if (_foldersEnabled && !wide) _buildFolderBar(primary, surface),
              if (_archivedChats.isNotEmpty)
                _buildArchiveRow(primary, surface),
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  child: KeyedSubtree(
                    key: ValueKey(
                        '$_activeFolder|$_isLoadingChats|${_visibleChats.isEmpty}'),
                    child: _isLoadingChats
                    ? Center(child: CircularProgressIndicator(color: primary))
                    : _visibleChats.isEmpty
                        ? _buildEmptyState(primary)
                        : RefreshIndicator(
                            color: primary,
                            backgroundColor: surface,
                            onRefresh: _loadChats,
                            child: ListView.builder(
                              // SYS//: префетч соседних строк — плавный скролл.
                              cacheExtent: 400,
                              padding: const EdgeInsets.all(16),
                              itemCount: _visibleChats.length,
                              itemBuilder: (context, index) {
                                final chat = _visibleChats[index];
                                final chatId =
                                    chat['chat_id']?.toString() ?? '';
                                final isOwner = chat['created_by'] ==
                                    _supabase.auth.currentUser?.id;
                                final chatType =
                                    chat['type']?.toString() ?? 'direct';
                                return Slidable(
                                  key: ValueKey('slide_$chatId'),
                                  startActionPane: ActionPane(
                                    motion: const DrawerMotion(),
                                    extentRatio: 0.30,
                                    children: [
                                      SlidableAction(
                                        onPressed: (_) =>
                                            _setArchivedChat(chat, true),
                                        backgroundColor: primary,
                                        foregroundColor: Colors.black,
                                        icon: Icons.archive_outlined,
                                        label: 'Архив',
                                        borderRadius:
                                            BorderRadius.circular(14),
                                      ),
                                    ],
                                  ),
                                  endActionPane: ActionPane(
                                    motion: const DrawerMotion(),
                                    extentRatio: 0.28,
                                    children: [
                                      SlidableAction(
                                        onPressed: (_) =>
                                            _confirmDeleteOrLeave(
                                                chat, isOwner, chatType, false),
                                        backgroundColor:
                                            const Color(0xFFFF6B7A),
                                        foregroundColor: Colors.white,
                                        icon: Icons.delete_outline,
                                        label: 'Удалить',
                                        borderRadius:
                                            BorderRadius.circular(14),
                                      ),
                                    ],
                                  ),
                                  child: _buildChatTile(chat, primary, surface),
                                );
                              },
                            ),
                          ),
                    ),
                  ),
              ),
            ],
          )
        : const FeedScreen();

    // SYS//: на ПК папки — вертикальная панель, на телефоне — свайп между ними.
    final Widget body = (_currentTabIndex == 0 && wide && _foldersEnabled)
        ? Row(
            children: [
              SizedBox(width: 178, child: _buildFolderRail(primary, surface)),
              const VerticalDivider(width: 1, color: Colors.white10),
              Expanded(child: chatsBody),
            ],
          )
        : (_currentTabIndex == 0 && !wide && _foldersEnabled)
            ? GestureDetector(
                onHorizontalDragEnd: (details) {
                  final v = details.primaryVelocity ?? 0;
                  if (v.abs() > 220) _switchFolderBy(v);
                },
                child: chatsBody,
              )
            : chatsBody;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        title: _currentTabIndex == 0
            ? (_isSearching
            ? TextField(
          controller: _searchQueryController,
          autofocus: true,
          style: TextStyle(color: primary),
          decoration: InputDecoration(
            hintText: 'Поиск диалогов...',
            hintStyle:
            TextStyle(color: primary.withValues(alpha: 0.5)),
            border: InputBorder.none,
          ),
        )
            : Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'SYS//ДИАЛОГИ',
              style: TextStyle(
                  color: primary,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2),
            ),
            if (_isRefreshingInBackground) ...[
              const SizedBox(width: 10),
              SizedBox(
                width: 12,
                height: 12,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  color: primary.withValues(alpha: 0.6),
                ),
              ),
            ],
          ],
        ))
            : Text('// ATHER FEED',
            style: TextStyle(
                color: primary,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2)),
        actions: [
          if (_currentTabIndex == 0) ...[
            IconButton(
              tooltip: 'Радар P2P',
              icon: Icon(Icons.radar, color: primary),
              onPressed: () {
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const NearbyRadarScreen()));
              },
            ),
            IconButton(
              tooltip: 'Аккаунты',
              icon: Icon(Icons.switch_account, color: primary),
              onPressed: () {
                showModalBottomSheet(
                  context: context,
                  backgroundColor: Colors.transparent,
                  isScrollControlled: true,
                  builder: (_) => const AccountSwitcherSheet(),
                );
              },
            ),
            if (_myRole.isAdmin || _myRole.isRoot)
              IconButton(
                icon: Badge(
                  label: Text(
                    _myRole.isRoot ? 'R' : '${_myRole.level}',
                    style: const TextStyle(
                        fontSize: 9,
                        color: Colors.white,
                        fontWeight: FontWeight.bold),
                  ),
                  backgroundColor: _myRole.color,
                  child: Icon(Icons.admin_panel_settings, color: _myRole.color),
                ),
                tooltip: 'Админ-панель ${_myRole.label}',
                onPressed: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => const AdminPanelScreen()));
                  _loadMyRole();
                },
              ),
            IconButton(
              icon: Icon(_isSearching ? Icons.close : Icons.search,
                  color: primary),
              onPressed: () {
                setState(() {
                  _isSearching = !_isSearching;
                  if (!_isSearching) _searchQueryController.clear();
                });
              },
            ),
          ],
          PopupMenuButton<String>(
            color: surface,
            icon: Icon(Icons.more_vert, color: primary),
            onSelected: (v) async {
              if (v == 'discover') {
                _openDiscover();
              } else if (v == 'create') {
                _openCreatePublicChat();
              } else if (v == 'customization') {
                Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const CustomizationScreen()));
              } else if (v == 'settings') {
                Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const SettingsScreen()));
              } else if (v == 'favorites') {
                Navigator.push(context,
                    MaterialPageRoute(builder: (_) => const FavoritesScreen()));
              } else if (v == 'logout') {
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    backgroundColor: const Color(0xFF15181D),
                    title: Text(
                      'Выйти из аккаунта?',
                      style: TextStyle(
                        color: primary,
                        fontFamily: 'monospace',
                        fontSize: 15,
                      ),
                    ),
                    content: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Сообщения останутся в кэше, но вход потребуется снова.',
                          style: TextStyle(color: Colors.white70, fontSize: 13),
                        ),
                        const SizedBox(height: 12),
                        // SYS//: версия на экране выхода.
                        Text(
                          'v${Env.appVersion} (Beta)',
                          style: const TextStyle(
                            color: Color(0xFF3EE68A),
                            fontFamily: 'monospace',
                            fontSize: 11,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ],
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Отмена',
                            style: TextStyle(color: Colors.grey)),
                      ),
                      TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Выйти',
                            style: TextStyle(color: Colors.redAccent)),
                      ),
                    ],
                  ),
                );
                if (confirmed != true) return;
                await _supabase.auth.signOut();
                if (mounted) {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => const AuthScreen()),
                        (route) => false,
                  );
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'discover',
                child: Row(children: [
                  Icon(Icons.travel_explore, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Text('Найти чаты', style: TextStyle(color: primary))
                ]),
              ),
              PopupMenuItem(
                value: 'create',
                child: Row(children: [
                  Icon(Icons.add_box_outlined, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Text('Создать чат', style: TextStyle(color: primary))
                ]),
              ),
              PopupMenuItem(
                value: 'customization',
                child: Row(children: [
                  Icon(Icons.palette, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Text('Кастомизация', style: TextStyle(color: primary))
                ]),
              ),
              PopupMenuItem(
                value: 'favorites',
                child: Row(children: [
                  Icon(Icons.star_outline, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Text('Избранное', style: TextStyle(color: primary))
                ]),
              ),
              PopupMenuItem(
                value: 'settings',
                child: Row(children: [
                  Icon(Icons.settings, color: primary, size: 18),
                  const SizedBox(width: 10),
                  Text('Настройки', style: TextStyle(color: primary))
                ]),
              ),
              const PopupMenuItem(
                value: 'logout',
                child: Row(children: [
                  Icon(Icons.logout, color: Colors.redAccent, size: 18),
                  SizedBox(width: 10),
                  Text('Выйти', style: TextStyle(color: Colors.redAccent))
                ]),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _isSearching
          ? null
          : BottomNavigationBar(
        backgroundColor: surface,
        selectedItemColor: primary,
        unselectedItemColor: Colors.grey,
        currentIndex: _currentTabIndex,
        onTap: (index) {
          setState(() => _currentTabIndex = index);
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.chat_bubble_outline),
            activeIcon: Icon(Icons.chat_bubble),
            label: 'ЧАТЫ',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.dynamic_feed_outlined),
            activeIcon: Icon(Icons.dynamic_feed),
            label: 'ЛЕНТА',
          ),
        ],
      ),
      floatingActionButton: _currentTabIndex == 0
          ? FloatingActionButton(
        backgroundColor: surface,
        foregroundColor: primary,
        child: const Icon(Icons.add_comment_outlined),
        onPressed: _showCreateMenu,
      )
          : null,
      body: body,
    );
  }

  Widget _buildChatTile(
      Map<String, dynamic> chat, Color primary, Color surface) {
    final chatId = chat['chat_id'] as String;
    final displayTitle = chat['display_title'] ?? _resolveChatTitle(chat);
    final avatarUrl = _resolveChatAvatar(chat);
    final chatType = chat['type']?.toString() ?? 'direct';
    final recipientId = _resolveRecipientId(chat);
    final lastMsg = chat['last_message'] ?? '';
    final lastTime = _formatTime(chat['last_time']);
    final isDirect = chatType == 'direct';
    final username = chat['username']?.toString();
    final isVerified = chat['is_verified'] == true;
    final memberCount = (chat['member_count'] ?? 0) as int;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        elevation: 2,
        shadowColor: primary.withValues(alpha: 0.12),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onLongPress: () => _showChatOptions(context, chat),
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChatScreen(
                  chatId: chatId,
                  chatTitle: displayTitle,
                  chatAvatarUrl: avatarUrl,
                  chatType: chatType,
                  recipientId: recipientId,
                ),
              ),
            );
            _loadChats(silent: true);
          },
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: primary.withValues(alpha: 0.25)),
            ),
            child: Row(
              children: [
                UserAvatarWithStatus(
                  userId: isDirect ? (recipientId ?? '') : '',
                  avatarUrl: avatarUrl,
                  radius: 24,
                  backgroundColor: primary.withValues(alpha: 0.15),
                  child: Icon(
                    isDirect
                        ? Icons.person
                        : (chatType == 'channel'
                        ? Icons.campaign
                        : Icons.group),
                    color: primary,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              displayTitle,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (isVerified)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Icon(Icons.verified,
                                  color: primary, size: 14),
                            ),
                        ],
                      ),
                      if (username != null && username.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 1),
                          child: Text(
                            '@$username${memberCount > 1 ? '  ·  $memberCount' : ''}',
                            style: TextStyle(
                              color: primary.withValues(alpha: 0.7),
                              fontSize: 10.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              lastMsg.isEmpty ? 'Нет сообщений' : lastMsg,
                              style: const TextStyle(
                                  color: Colors.grey, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (lastTime.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Text(lastTime,
                                style: const TextStyle(
                                    color: Colors.grey, fontSize: 10)),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.arrow_forward_ios, color: primary, size: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState(Color primary) {
    if (_searchQueryController.text.trim().isNotEmpty) {
      return EmptyState(
        icon: Icons.search_off,
        title: '// НИЧЕГО НЕ НАЙДЕНО',
        subtitle: 'Попробуйте другое имя или @username.',
        accent: primary,
      );
    }

    // SYS//: пустая пользовательская папка — отдельное состояние с действием.
    if (_activeFolder != SystemFolder.all) {
      ChatFolder? folder;
      for (final f in _folders) {
        if (f.id == _activeFolder) {
          folder = f;
          break;
        }
      }
      if (folder != null) {
        return EmptyState(
          icon: Icons.folder_open,
          title: '// В ЭТОЙ ПАПКЕ ПОКА НЕТ ЧАТОВ',
          subtitle: 'Добавьте чаты, чтобы видеть их здесь.',
          actionLabel: 'Добавить чаты',
          onAction: () => _editFolder(folder),
          accent: primary,
        );
      }

      // SYS//: системный фильтр без результатов (например, «Каналы»).
      final system = SystemFolder.defaults
          .where((f) => f.key == _activeFolder)
          .toList();
      if (system.isNotEmpty) {
        return EmptyState(
          icon: Icons.filter_alt_off,
          title: '// В ЭТОЙ ПАПКЕ ПОКА НЕТ ЧАТОВ',
          subtitle: 'В «${system.first.label}» сейчас ничего нет.',
          actionLabel: 'Все чаты',
          onAction: () => _setActiveFolder(SystemFolder.all),
          accent: primary,
        );
      }
    }

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.chat_bubble_outline, color: primary, size: 64),
            const SizedBox(height: 16),
            const Text(
              '// НЕТ ДИАЛОГОВ',
              style: TextStyle(
                  color: Colors.white70,
                  fontSize: 14,
                  fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Найдите собеседника по @username,\nили откройте публичные чаты',
              style: TextStyle(color: Colors.grey, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.person_search, size: 18),
                  label: const Text('// ПОИСК',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: _openSearchUsers,
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: primary,
                    side: BorderSide(color: primary.withValues(alpha: 0.4)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 20, vertical: 14),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: const Icon(Icons.travel_explore, size: 18),
                  label: const Text('// DISCOVER',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                  onPressed: _openDiscover,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _formatTime(dynamic isoString) {
    if (isoString == null) return '';
    try {
      final dt = DateTime.parse(isoString.toString()).toLocal();
      final now = DateTime.now();
      if (dt.year == now.year && dt.month == now.month && dt.day == now.day) {
        return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
      }
      return '${dt.day.toString().padLeft(2, '0')}.${dt.month.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }
}