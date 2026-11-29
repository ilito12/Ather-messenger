import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/chat_service.dart';
import 'package:ather_messenger/screens/chat_screen.dart';

class DiscoverChatsScreen extends StatefulWidget {
  const DiscoverChatsScreen({super.key});

  @override
  State<DiscoverChatsScreen> createState() => _DiscoverChatsScreenState();
}

class _DiscoverChatsScreenState extends State<DiscoverChatsScreen> {
  final _searchCtrl = TextEditingController();
  final _service = ChatService();

  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  bool _isLoading = true;
  Set<String> _myChatIds = {};

  @override
  void initState() {
    super.initState();
    _loadMyChatIds();
    _search(''); // начальная загрузка — топ по member_count
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadMyChatIds() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid == null) return;
      final res = await Supabase.instance.client
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid);
      final ids = (res as List)
          .map((e) => e['chat_id']?.toString())
          .whereType<String>()
          .toSet();
      if (mounted) setState(() => _myChatIds = ids);
    } catch (e) {
      debugPrint('SYS//: loadMyChatIds error: $e');
    }
  }

  void _onSearchChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _search(v.trim());
    });
  }

  Future<void> _search(String q) async {
    if (mounted) setState(() => _isLoading = true);
    try {
      final list = await _service.searchPublicChats(query: q, limit: 30);
      if (!mounted) return;
      setState(() {
        _results = list;
        _isLoading = false;
      });
    } catch (e) {
      debugPrint('SYS//: searchPublicChats error: $e');
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка поиска: $e')),
        );
      }
    }
  }

  Future<void> _joinAndOpen(Map<String, dynamic> chat) async {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final id = chat['id']?.toString();
    final title = (chat['title'] ?? 'Чат').toString();
    final type = (chat['type'] ?? 'group').toString();
    final avatarUrl = chat['avatar_url']?.toString();

    if (id == null) return;

    final alreadyMember = _myChatIds.contains(id);

    try {
      if (!alreadyMember) {
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (_) => Center(
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: theme.surfaceColor,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.3)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(color: primary),
                  const SizedBox(height: 12),
                  Text('Присоединяемся...',
                      style: TextStyle(
                          color: primary,
                          fontFamily: 'monospace',
                          fontSize: 12)),
                ],
              ),
            ),
          ),
        );
        await _service.joinPublicChat(id);
        if (mounted) {
          Navigator.of(context, rootNavigator: true).pop();
          setState(() => _myChatIds = {..._myChatIds, id});
        }
      }

      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => ChatScreen(
            chatId: id,
            chatTitle: title,
            chatAvatarUrl: avatarUrl,
            chatType: type,
          ),
        ),
      );
      _loadMyChatIds();
    } on ChatException catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message,
                style: const TextStyle(fontFamily: 'monospace')),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).maybePop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ПОИСК ЧАТОВ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
      ),
      body: Column(
        children: [
          // ═══ Поиск ═══
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              style: const TextStyle(
                color: Colors.white,
                fontFamily: 'monospace',
                fontSize: 13.5,
              ),
              decoration: InputDecoration(
                hintText: 'Название, @username, описание...',
                hintStyle: TextStyle(
                    color: Colors.white.withValues(alpha: 0.28),
                    fontFamily: 'monospace',
                    fontSize: 12.5),
                prefixIcon: Icon(Icons.search,
                    color: primary.withValues(alpha: 0.7), size: 20),
                suffixIcon: _searchCtrl.text.isEmpty
                    ? null
                    : IconButton(
                  icon: Icon(Icons.close,
                      color: primary.withValues(alpha: 0.6), size: 18),
                  onPressed: () {
                    _searchCtrl.clear();
                    _search('');
                  },
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: primary.withValues(alpha: 0.22)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: primary, width: 1.3),
                ),
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
          ),

          // ═══ Результаты ═══
          Expanded(
            child: _isLoading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _results.isEmpty
                ? _empty(primary)
                : RefreshIndicator(
              color: primary,
              onRefresh: () => _search(_searchCtrl.text.trim()),
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: _results.length,
                itemBuilder: (_, i) =>
                    _chatTile(_results[i], primary, surface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(Color primary) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.travel_explore,
                color: primary.withValues(alpha: 0.6), size: 56),
            const SizedBox(height: 14),
            Text(
              '// НИЧЕГО НЕ НАЙДЕНО',
              style: TextStyle(
                color: primary.withValues(alpha: 0.65),
                fontFamily: 'monospace',
                fontSize: 12,
                letterSpacing: 1.2,
              ),
            ),
            const SizedBox(height: 6),
            const Text(
              'Попробуйте другое название или @username',
              style: TextStyle(color: Colors.white54, fontSize: 11.5),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _chatTile(
      Map<String, dynamic> c, Color primary, Color surface) {
    final id = c['id']?.toString() ?? '';
    final title = (c['title'] ?? 'Чат').toString();
    final username = c['username']?.toString();
    final desc = c['description']?.toString();
    final avatar = c['avatar_url']?.toString();
    final members = (c['member_count'] ?? 0) as int;
    final type = c['type']?.toString() ?? 'group';
    final verified = c['is_verified'] == true;
    final already = _myChatIds.contains(id);

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _joinAndOpen(c),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: primary.withValues(alpha: 0.16)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: primary.withValues(alpha: 0.15),
                  backgroundImage: (avatar != null && avatar.isNotEmpty)
                      ? CachedNetworkImageProvider(avatar)
                      : null,
                  child: (avatar == null || avatar.isEmpty)
                      ? Icon(
                    type == 'channel'
                        ? Icons.campaign
                        : Icons.groups,
                    color: primary,
                  )
                      : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (verified)
                            Padding(
                              padding: const EdgeInsets.only(left: 4),
                              child: Icon(Icons.verified,
                                  color: primary, size: 14),
                            ),
                        ],
                      ),
                      if (username != null && username.isNotEmpty)
                        Text(
                          '@$username',
                          style: TextStyle(
                            color: primary.withValues(alpha: 0.75),
                            fontSize: 11.5,
                            fontFamily: 'monospace',
                          ),
                        ),
                      if (desc != null && desc.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            desc,
                            style: const TextStyle(
                                color: Colors.grey, fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      const SizedBox(height: 2),
                      Text(
                        '$members участн.  ·  ${type == 'channel' ? 'канал' : 'группа'}',
                        style: TextStyle(
                            color: primary.withValues(alpha: 0.4), fontSize: 10),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: already
                        ? primary.withValues(alpha: 0.1)
                        : primary.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: already
                          ? primary.withValues(alpha: 0.3)
                          : primary.withValues(alpha: 0.6),
                    ),
                  ),
                  child: Text(
                    already ? 'ОТКРЫТЬ' : 'ВОЙТИ',
                    style: TextStyle(
                      color: primary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      fontFamily: 'monospace',
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}