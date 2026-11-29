// SYS//: Архив чатов — как в Telegram: без пушей и бейджей.
//
// Экран получает уже загруженные архивные чаты (из dialogs_screen), поэтому
// не делает лишних запросов. Разархивация обновляет Supabase и список.
import 'package:flutter/material.dart';

import 'package:ather_messenger/widgets/empty_state.dart';

class ArchiveScreen extends StatefulWidget {
  final List<Map<String, dynamic>> chats;
  final Future<void> Function(Map<String, dynamic> chat) onOpen;
  final Future<void> Function(Map<String, dynamic> chat) onUnarchive;

  const ArchiveScreen({
    super.key,
    required this.chats,
    required this.onOpen,
    required this.onUnarchive,
  });

  @override
  State<ArchiveScreen> createState() => _ArchiveScreenState();
}

class _ArchiveScreenState extends State<ArchiveScreen> {
  static const Color _accent = Color(0xFF3EE68A);
  late List<Map<String, dynamic>> _chats = List.from(widget.chats);

  @override
  void initState() {
    super.initState();
    _chats = List.from(widget.chats);
  }

  String _title(Map<String, dynamic> chat) {
    final direct = chat['peer_full_name'] ?? chat['peer_username'];
    final name = chat['display_title'] ?? chat['name'] ?? chat['title'];
    return (direct ?? name ?? 'Чат').toString();
  }

  String _preview(Map<String, dynamic> chat) {
    final raw = chat['last_message']?.toString() ?? '';
    if (raw.startsWith('[Фотография]')) return '📷 Фотография';
    if (raw.startsWith('[Кружок]')) return '⭕ Кружок';
    if (raw.startsWith('[Голосовое')) return '🎤 Голосовое';
    if (raw.startsWith('[Файл]')) return '📎 Файл';
    if (raw.startsWith('[Стикер]')) return '🎨 Стикер';
    return raw.isEmpty ? 'Нет сообщений' : raw;
  }

  Future<void> _unarchive(Map<String, dynamic> chat) async {
    try {
      await widget.onUnarchive(chat);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Не удалось убрать из архива: $e')),
      );
      return;
    }
    if (!mounted) return;
    setState(() => _chats.removeWhere(
        (c) => c['chat_id']?.toString() == chat['chat_id']?.toString()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0D0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF15181D),
        iconTheme: const IconThemeData(color: _accent),
        title: Row(
          children: [
            const Text('📦', style: TextStyle(fontSize: 16)),
            const SizedBox(width: 8),
            const Text(
              '// АРХИВ',
              style: TextStyle(
                color: _accent,
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
            if (_chats.isNotEmpty) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${_chats.length}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
            ],
          ],
        ),
      ),
      body: _chats.isEmpty
          ? const EmptyState(
              icon: Icons.inventory_2_outlined,
              title: '// АРХИВ ПУСТ',
              subtitle: 'Свайп влево по чату или «Архивировать» в меню — '
                  'и он окажется здесь, без уведомлений.',
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _chats.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                color: Colors.white.withValues(alpha: 0.04),
              ),
              itemBuilder: (context, index) {
                final chat = _chats[index];
                return ListTile(
                  onTap: () => widget.onOpen(chat),
                  onLongPress: () => _showActions(chat),
                  leading: CircleAvatar(
                    backgroundColor: _accent.withValues(alpha: 0.12),
                    child: const Icon(Icons.archive_outlined,
                        color: _accent, size: 20),
                  ),
                  title: Text(
                    _title(chat),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    _preview(chat),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                  trailing: IconButton(
                    tooltip: 'Разархивировать',
                    icon: const Icon(Icons.unarchive_outlined,
                        color: Colors.white54),
                    onPressed: () => _unarchive(chat),
                  ),
                );
              },
            ),
    );
  }

  Future<void> _showActions(Map<String, dynamic> chat) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: const Color(0xFF15181D),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.unarchive_outlined, color: _accent),
              title: const Text('Разархивировать',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, 'unarchive'),
            ),
            ListTile(
              leading: const Icon(Icons.open_in_new, color: _accent),
              title: const Text('Открыть чат',
                  style: TextStyle(color: Colors.white)),
              onTap: () => Navigator.pop(ctx, 'open'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || action == null) return;
    if (action == 'unarchive') {
      await _unarchive(chat);
    } else if (action == 'open') {
      await widget.onOpen(chat);
    }
  }
}