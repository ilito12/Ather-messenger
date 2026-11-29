import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:cached_network_image/cached_network_image.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/screens/chat_screen.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminChatsScreen extends StatefulWidget {
  const AdminChatsScreen({super.key});

  @override
  State<AdminChatsScreen> createState() => _AdminChatsScreenState();
}

class _AdminChatsScreenState extends State<AdminChatsScreen> {
  final _admin = AdminService();
  final _searchCtrl = TextEditingController();

  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _chats = [];
  int _offset = 0;
  static const _limit = 50;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = true}) async {
    if (reset) {
      setState(() { _loading = true; _error = null; _offset = 0; });
    }
    try {
      final res = await _admin.listAllChats(
        limit: _limit,
        offset: _offset,
        query: _searchCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _chats = reset ? res : [..._chats, ...res];
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e is AdminException ? e.message : '$e';
        _loading = false;
      });
    }
  }

  Future<void> _openChat(Map<String, dynamic> c) async {
    final chatId = c['id']?.toString();
    if (chatId == null || chatId.isEmpty) {
      _snack('Ошибка: ID чата не найден', Colors.redAccent);
      return;
    }

    final title = _titleOf(c);
    final type = c['type']?.toString() ?? 'group';
    final avatar = c['avatar_url']?.toString();

    try {
      await _admin.joinChatAsAdmin(chatId);
    } on AdminException catch (e) {
      _snack(e.message, Colors.redAccent);
      return;
    } catch (e) {
      _snack('Не удалось войти: $e', Colors.redAccent);
      return;
    }

    if (!mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(chatId: chatId, chatTitle: title, chatAvatarUrl: avatar, chatType: type),
      ),
    );
    _load();
  }

  Future<void> _deleteChat(Map<String, dynamic> c) async {
    final chatId = c['id']?.toString();
    if (chatId == null || chatId.isEmpty) {
      _snack('Ошибка: ID чата не найден', Colors.redAccent);
      return;
    }

    final title = _titleOf(c);
    final ok = await _confirm(title: 'Удалить чат?', body: '«$title» будет удалён для всех участников навсегда.');
    if (ok != true) return;

    try {
      await _admin.deleteChatByAdmin(chatId);
      _snack('Чат удалён', Colors.green);
      _load();
    } on AdminException catch (e) {
      _snack(e.message, Colors.redAccent);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    }
  }

  void _snack(String t, Color c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(t, style: const TextStyle(fontFamily: 'monospace')), backgroundColor: c),
    );
  }

  Future<bool?> _confirm({required String title, required String body}) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3))),
        title: Text(title, style: TextStyle(color: theme.primaryColor, fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700)),
        content: Text(body, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Отмена', style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7)))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('OK', style: TextStyle(color: theme.primaryColor, fontWeight: FontWeight.w700))),
        ],
      ),
    );
  }

  String _titleOf(Map<String, dynamic> c) {
    final t = c['title']?.toString();
    if (t != null && t.trim().isNotEmpty) return t;
    final n = c['name']?.toString();
    if (n != null && n.trim().isNotEmpty) return n;
    return 'Без названия';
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
        iconTheme: IconThemeData(color: primary),
        title: Text('// ЧАТЫ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 14)),
        actions: [IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: () => _load())],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: TextField(
              controller: _searchCtrl,
              onSubmitted: (_) => _load(),
              style: const TextStyle(color: Colors.white, fontFamily: 'monospace', fontSize: 13),
              decoration: InputDecoration(
                hintText: 'Название чата...',
                hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.28), fontSize: 12),
                prefixIcon: Icon(Icons.search, color: primary.withValues(alpha: 0.7), size: 20),
                suffixIcon: IconButton(icon: Icon(Icons.arrow_forward, color: primary.withValues(alpha: 0.7), size: 18), onPressed: () => _load()),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary.withValues(alpha: 0.22))),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary, width: 1.3)),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? Center(child: CircularProgressIndicator(color: primary))
                : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, style: const TextStyle(color: Colors.redAccent, fontSize: 12), textAlign: TextAlign.center)))
                : RefreshIndicator(
              color: primary,
              onRefresh: () => _load(),
              child: _chats.isEmpty
                  ? ListView(children: [SizedBox(height: MediaQuery.of(context).size.height * 0.5, child: Center(child: Text('// НЕТ ЧАТОВ', style: TextStyle(color: primary.withValues(alpha: 0.5), fontFamily: 'monospace', fontSize: 12))))])
                  : ListView.builder(
                padding: const EdgeInsets.all(14),
                itemCount: _chats.length,
                itemBuilder: (_, i) => _chatTile(_chats[i], primary, surface),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chatTile(Map<String, dynamic> c, Color primary, Color surface) {
    final avatar = c['avatar_url']?.toString();
    final type = c['type']?.toString() ?? 'group';
    final title = _titleOf(c);
    final chatId = c['id']?.toString() ?? '';
    final shortId = chatId.length > 8 ? chatId.substring(0, 8) : chatId;
    final createdAt = c['created_at']?.toString() ?? '';
    final createdStr = _fmtDate(createdAt);

    final icon = type == 'channel' ? Icons.campaign : type == 'group' ? Icons.group : Icons.person;

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _showActions(c),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.16)),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 22,
                  backgroundColor: primary.withValues(alpha: 0.15),
                  backgroundImage: (avatar != null && avatar.isNotEmpty) ? CachedNetworkImageProvider(avatar) : null,
                  child: (avatar == null || avatar.isEmpty) ? Icon(icon, color: primary, size: 22) : null,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14), overflow: TextOverflow.ellipsis),
                      const SizedBox(height: 2),
                      Text('#$shortId · $type', style: TextStyle(color: primary.withValues(alpha: 0.65), fontSize: 11, fontFamily: 'monospace')),
                      if (createdStr.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('создан $createdStr', style: const TextStyle(color: Colors.grey, fontSize: 10))),
                    ],
                  ),
                ),
                IconButton(icon: Icon(Icons.more_vert, color: primary.withValues(alpha: 0.7)), onPressed: () => _showActions(c)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showActions(Map<String, dynamic> c) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    showModalBottomSheet(
      context: context,
      backgroundColor: theme.surfaceColor,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: Icon(Icons.login, color: theme.primaryColor),
              title: const Text('Войти в чат', style: TextStyle(color: Colors.white)),
              subtitle: const Text('Вы станете участником (роль: admin)', style: TextStyle(color: Colors.grey, fontSize: 11)),
              onTap: () { Navigator.pop(ctx); _openChat(c); },
            ),
            ListTile(
              leading: const Icon(Icons.delete_forever, color: Color(0xFFFF6B7A)),
              title: const Text('Удалить чат', style: TextStyle(color: Color(0xFFFF6B7A))),
              subtitle: const Text('Необратимо для всех участников', style: TextStyle(color: Colors.grey, fontSize: 11)),
              onTap: () { Navigator.pop(ctx); _deleteChat(c); },
            ),
          ],
        ),
      ),
    );
  }

  String _fmtDate(String iso) {
    if (iso.isEmpty) return '';
    try {
      final d = DateTime.parse(iso).toLocal();
      return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
    } catch (_) {
      return '';
    }
  }
}