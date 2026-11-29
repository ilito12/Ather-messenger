import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/share_intent_service.dart';
import 'package:ather_messenger/screens/chat_screen.dart';

class ShareTargetScreen extends StatefulWidget {
  final SharedContent content;
  const ShareTargetScreen({super.key, required this.content});

  @override
  State<ShareTargetScreen> createState() => _ShareTargetScreenState();
}

class _ShareTargetScreenState extends State<ShareTargetScreen> {
  final _supabase = Supabase.instance.client;
  List<Map<String, dynamic>> _chats = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;
      final parts = await _supabase
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid)
          .limit(200);
      final ids = (parts as List)
          .map((e) => e['chat_id']?.toString())
          .whereType<String>()
          .toList();
      if (ids.isEmpty) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      final chats = await _supabase
          .from('chats')
          .select('id,type,title,name')
          .inFilter('id', ids)
          .order('created_at', ascending: false)
          .limit(100);
      if (!mounted) return;
      setState(() {
        _chats = List<Map<String, dynamic>>.from(chats as List);
        _loading = false;
      });
    } catch (e) {
      debugPrint('SYS// SHARE: load chats error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openChat(Map<String, dynamic> chat) {
    final id = chat['id']?.toString();
    if (id == null) return;
    final title = (chat['title'] ?? chat['name'] ?? 'Чат').toString();
    final type = (chat['type'] ?? 'direct').toString();
    final kind = widget.content.mimeType.startsWith('image/') ? 'image' : 'file';

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: id,
          chatTitle: title,
          chatType: type,
          initialText: widget.content.text,
          initialFilePath: widget.content.filePath,
          initialFileKind: kind,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ПОДЕЛИТЬСЯ В ЧАТ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _chats.isEmpty
              ? Center(
                  child: Text(
                    'Нет доступных чатов',
                    style: TextStyle(color: primary.withValues(alpha: 0.5)),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _chats.length,
                  itemBuilder: (_, i) {
                    final chat = _chats[i];
                    final title =
                        (chat['title'] ?? chat['name'] ?? 'Чат').toString();
                    return ListTile(
                      leading: Icon(
                        chat['type'] == 'channel'
                            ? Icons.campaign
                            : chat['type'] == 'group'
                                ? Icons.group
                                : Icons.person,
                        color: primary,
                      ),
                      title: Text(
                        title,
                        style: const TextStyle(color: Colors.white),
                      ),
                      subtitle: Text(
                        (chat['type'] ?? 'direct').toString(),
                        style: const TextStyle(color: Colors.grey, fontSize: 11),
                      ),
                      onTap: () => _openChat(chat),
                    );
                  },
                ),
    );
  }
}
