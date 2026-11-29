import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/screens/chat_screen.dart';
import 'package:ather_messenger/screens/search_users_screen.dart';
import 'package:ather_messenger/services/notification_service.dart';
import 'package:ather_messenger/services/crypto_service.dart';
import 'package:ather_messenger/widgets/p2p_banner.dart';
import 'package:ather_messenger/services/db_service.dart';

class ChatListScreen extends StatefulWidget {
  final bool isRussian;
  final VoidCallback? onLanguageToggle;

  const ChatListScreen({
    super.key,
    this.isRussian = true,
    this.onLanguageToggle,
  });

  @override
  State<ChatListScreen> createState() => _ChatListScreenState();
}

class _ChatListScreenState extends State<ChatListScreen>
    with WidgetsBindingObserver {
  final SupabaseClient _supabase = Supabase.instance.client;
  final CryptoService _cryptoService = CryptoService();
  List<Map<String, dynamic>> _chats = [];
  bool _isLoading = true;
  StreamSubscription? _messagesSubscription;
  Timer? _refreshDebounce;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    NotificationService.saveFCMToken();
    _loadUserChats();
    _listenForIncomingMessages();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadUserChats();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _messagesSubscription?.cancel();
    _refreshDebounce?.cancel();
    super.dispose();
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
      return '[📷 Фото]';
    } else if (text.startsWith('[Файл]: ')) {
      final fileName = text.replaceFirst('[Файл]: ', '').split('/').last;
      return '[📁 Файл: $fileName]';
    } else if (text.startsWith('[🎙 Голосовое сообщение')) {
      return '[🎙 Голосовое сообщение]';
    }

    return text;
  }

  Future<void> _loadUserChats() async {
    try {
      final currentUserId = _supabase.auth.currentUser?.id;
      if (currentUserId == null) return;

      final response = await _supabase
          .from('chat_members')
          .select('''
            chat_id,
            chats (
              id,
              type,
              title,
              created_by,
              chat_members (
                user_id,
                profiles (
                  id,
                  username,
                  full_name,
                  avatar_url
                )
              )
            )
          ''')
          .eq('user_id', currentUserId)
          .timeout(const Duration(seconds: 6));

      final List<Map<String, dynamic>> loadedChats = [];
      final List<String> chatIds = [];

      for (var item in response) {
        final chatData = item['chats'];
        if (chatData != null) {
          final chatId = chatData['id'] as String;
          chatIds.add(chatId);
          loadedChats.add(Map<String, dynamic>.from(chatData));
        }
      }

      if (chatIds.isNotEmpty) {
        final lastMessages = await _supabase
            .from('messages')
            .select('chat_id, content, type, created_at')
            .filter('chat_id', 'in', chatIds)
            .order('created_at', ascending: false)
            .limit(chatIds.length * 20);

        final Map<String, Map<String, dynamic>> chatLastMsgMap = {};
        for (var msg in lastMessages) {
          final cId = msg['chat_id'] as String;
          if (!chatLastMsgMap.containsKey(cId)) {
            chatLastMsgMap[cId] = msg;
          }
        }

        for (var chat in loadedChats) {
          final chatId = chat['id'] as String;
          final lastMsgRes = chatLastMsgMap[chatId];

          if (lastMsgRes != null) {
            final rawContent = lastMsgRes['content'] ?? '';
            chat['last_message'] = _decryptPreview(rawContent, chatId);
            chat['last_time'] = lastMsgRes['created_at'];
          } else {
            chat['last_message'] = 'Диалог создан';
            chat['last_time'] = null;
          }
        }

        loadedChats.sort((a, b) {
          final timeA = a['last_time'] != null
              ? DateTime.parse(a['last_time'])
              : DateTime.fromMillisecondsSinceEpoch(0);
          final timeB = b['last_time'] != null
              ? DateTime.parse(b['last_time'])
              : DateTime.fromMillisecondsSinceEpoch(0);
          return timeB.compareTo(timeA);
        });
      }

      if (mounted) {
        setState(() {
          _chats = loadedChats;
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('SYS//: Ошибка загрузки чатов: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _listenForIncomingMessages() {
    final currentUserId = _supabase.auth.currentUser?.id;
    if (currentUserId == null) return;

    _messagesSubscription = _supabase
        .from('messages')
        .stream(primaryKey: ['id'])
        .listen((messages) {
      if (messages.isNotEmpty) {
        _refreshDebounce?.cancel();
        _refreshDebounce = Timer(const Duration(milliseconds: 500), () {
          if (mounted) _loadUserChats();
        });
      }
    });
  }

  String _getChatTitle(Map<String, dynamic> chat) {
    final type = chat['type'] ?? 'direct';
    if (type != 'direct') {
      return chat['title'] ?? 'Группа / Канал';
    }

    final currentUserId = _supabase.auth.currentUser?.id;
    final members = chat['chat_members'] as List<dynamic>? ?? [];

    for (var member in members) {
      final memberUserId = member['user_id']?.toString();
      if (memberUserId != null && memberUserId != currentUserId) {
        dynamic profileData = member['profiles'];
        if (profileData is List && profileData.isNotEmpty) {
          profileData = profileData.first;
        }

        if (profileData is Map) {
          final fullName = profileData['full_name']?.toString();
          final username = profileData['username']?.toString();

          if (fullName != null && fullName.trim().isNotEmpty) return fullName;
          if (username != null && username.trim().isNotEmpty) {
            return '@$username';
          }
        }
      }
    }

    final rawTitle = chat['title']?.toString();
    if (rawTitle != null && rawTitle != 'Direct Chat' && rawTitle.isNotEmpty) {
      return rawTitle;
    }

    return 'Пользователь';
  }

  String? _getChatAvatarUrl(Map<String, dynamic> chat) {
    final type = chat['type'] ?? 'direct';
    if (type != 'direct') return null;

    final currentUserId = _supabase.auth.currentUser?.id;
    final members = chat['chat_members'] as List<dynamic>? ?? [];

    for (var member in members) {
      final memberUserId = member['user_id']?.toString();
      if (memberUserId != null && memberUserId != currentUserId) {
        dynamic profileData = member['profiles'];
        if (profileData is List && profileData.isNotEmpty) {
          profileData = profileData.first;
        }

        if (profileData is Map) {
          return profileData['avatar_url']?.toString();
        }
      }
    }
    return null;
  }

  String? _getRecipientId(Map<String, dynamic> chat) {
    final type = chat['type'] ?? 'direct';
    if (type != 'direct') return null;

    final currentUserId = _supabase.auth.currentUser?.id;
    final members = chat['chat_members'] as List<dynamic>? ?? [];

    for (var member in members) {
      final memberUserId = member['user_id']?.toString();
      if (memberUserId != null && memberUserId != currentUserId) {
        return memberUserId;
      }
    }
    return null;
  }

  String _formatTime(String? isoString) {
    if (isoString == null) return '';
    try {
      final dt = DateTime.parse(isoString).toLocal();
      return '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    } catch (_) {
      return '';
    }
  }

  void _showChatOptions(
      BuildContext context, String chatId, String title, Map<String, dynamic> chatData) {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final surface = themeProvider.surfaceColor;

    final currentUserId = _supabase.auth.currentUser?.id;
    final isOwner = chatData['created_by'] == currentUserId;
    final type = chatData['type'] ?? 'direct';

    showModalBottomSheet(
        context: context,
        backgroundColor: surface,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
        builder: (context) {
          return SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  margin: const EdgeInsets.symmetric(vertical: 12),
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.grey.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(2)),
                ),
                ListTile(
                  leading:
                  const Icon(Icons.delete_outline, color: Colors.redAccent),
                  title: Text(
                      (isOwner || type == 'direct')
                          ? '// УДАЛИТЬ ДИАЛОГ'
                          : '// ПОКИНУТЬ ГРУППУ',
                      style: const TextStyle(
                          color: Colors.redAccent,
                          fontWeight: FontWeight.bold)),
                  onTap: () {
                    Navigator.pop(context);
                    _confirmDeleteOrLeave(
                        context, chatId, title, isOwner, type);
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          );
        });
  }

  Future<void> _confirmDeleteOrLeave(BuildContext context, String chatId,
      String title, bool isOwner, String type) async {
    final themeProvider = Provider.of<ThemeProvider>(context, listen: false);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;

    final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: surface,
          title: Text('Подтверждение',
              style: TextStyle(color: primary)),
          content: Text(
              'Вы уверены, что хотите ${(isOwner || type == 'direct') ? 'удалить' : 'покинуть'} "$title"?',
              style: const TextStyle(color: Colors.grey)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Отмена',
                    style: TextStyle(color: Colors.grey))),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Да',
                    style: TextStyle(color: Colors.redAccent))),
          ],
        ));

    if (confirm == true) {
      try {
        if (isOwner || type == 'direct') {
          await _supabase.from('chats').delete().eq('id', chatId);
        } else {
          await _supabase
              .from('chat_members')
              .delete()
              .eq('chat_id', chatId)
              .eq('user_id', _supabase.auth.currentUser!.id);
        }

        await DBService().deleteChatLocally(chatId);
        _loadUserChats();
      } catch (e) {
        debugPrint('SYS//: Ошибка удаления: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;
    final bg = themeProvider.backgroundColor;

    final currentUserId = _supabase.auth.currentUser?.id;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        title: Text(
          'SYS//ДИАЛОГИ',
          style: TextStyle(
            color: primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
      ),
      body: _isLoading
          ? _buildSkeletonLoader(surface, primary)
          : Column(
              children: [
                const P2pBanner(),
                Expanded(
                  child: _chats.isEmpty
                      ? _buildEmptyState(currentUserId, surface, primary)
                      : RefreshIndicator(
        color: primary,
        backgroundColor: surface,
        onRefresh: _loadUserChats,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _chats.length,
          itemBuilder: (context, index) {
            final chat = _chats[index];
            final chatId = chat['id'] as String;
            final displayTitle = _getChatTitle(chat);
            final avatarUrl = _getChatAvatarUrl(chat);
            final chatType = chat['type']?.toString() ?? 'direct';
            final recipientId = _getRecipientId(chat);
            final isDirect = chatType == 'direct';
            final lastMsg = chat['last_message'] ?? '';
            final lastTime = _formatTime(chat['last_time']);

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: surface,
                borderRadius: BorderRadius.circular(14),
                elevation: 2,
                shadowColor: primary.withValues(alpha: 0.12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onLongPress: () => _showChatOptions(
                      context, chatId, displayTitle, chat),
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => ChatScreen(
                          chatId: chatId,
                          chatTitle: displayTitle,
                          chatAvatarUrl: avatarUrl,
                          chatType: chatType,
                          recipientId: recipientId,
                        ),
                      ),
                    ).then((_) => _loadUserChats());
                  },
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: primary.withValues(alpha: 0.25)),
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 24,
                          backgroundColor:
                          primary.withValues(alpha: 0.15),
                          backgroundImage: (avatarUrl != null &&
                              avatarUrl.isNotEmpty)
                              ? CachedNetworkImageProvider(avatarUrl)
                              : null,
                          child: (avatarUrl == null ||
                              avatarUrl.isEmpty)
                              ? Icon(
                            isDirect
                                ? Icons.person
                                : (chatType == 'channel'
                                ? Icons.campaign
                                : Icons.group),
                            color: primary,
                          )
                              : null,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment:
                            CrossAxisAlignment.start,
                            children: [
                              Text(
                                displayTitle,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      lastMsg,
                                      style: const TextStyle(
                                          color: Colors.grey,
                                          fontSize: 12),
                                      maxLines: 1,
                                      overflow:
                                      TextOverflow.ellipsis,
                                    ),
                                  ),
                                  if (lastTime.isNotEmpty) ...[
                                    const SizedBox(width: 8),
                                    Text(
                                      lastTime,
                                      style: const TextStyle(
                                          color: Colors.grey,
                                          fontSize: 10),
                                    ),
                                  ],
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Icons.arrow_forward_ios,
                            color: primary, size: 14),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
                    ),
                ),
              ],
            ),
    );
  }

  Widget _buildEmptyState(
      String? currentUserId, Color surface, Color primary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GestureDetector(
              onTap: () {
                if (currentUserId != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (context) => ChatScreen(
                        chatId: currentUserId,
                        chatTitle: 'Избранное',
                        chatType: 'direct',
                      ),
                    ),
                  );
                }
              },
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: surface,
                  border: Border.all(color: primary.withValues(alpha: 0.5)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.bookmark, color: primary),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '// ИЗБРАННОЕ',
                            style: TextStyle(
                                color: primary,
                                fontWeight: FontWeight.bold),
                          ),
                          const Text(
                            'Ваши личные заметки и файлы',
                            style:
                            TextStyle(color: Colors.grey, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    Icon(Icons.arrow_forward_ios, color: primary, size: 16),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            const Text(
              '// НЕТ АКТИВНЫХ ДИАЛОГОВ',
              style: TextStyle(color: Colors.grey, letterSpacing: 1.1),
            ),
            const SizedBox(height: 8),
            const Text(
              'Ищите агентов по номеру телефона или юзернейму.',
              style: TextStyle(color: Colors.grey, fontSize: 12),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: primary,
                foregroundColor: Colors.black,
                padding:
                const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8)),
              ),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => SearchUsersScreen(
                      isRussian: widget.isRussian,
                      onLanguageToggle: widget.onLanguageToggle ?? () {},
                    ),
                  ),
                ).then((_) => _loadUserChats());
              },
              child: const Text('// ПОИСК АГЕНТОВ',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSkeletonLoader(Color surface, Color primary) {
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: 6,
      itemBuilder: (_, __) => Container(
        margin: const EdgeInsets.only(bottom: 12),
        height: 70,
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: primary.withValues(alpha: 0.1)),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.1),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 120,
                    height: 12,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: 80,
                    height: 10,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}