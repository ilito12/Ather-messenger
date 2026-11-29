// SYS//: Создание и редактирование папки чатов.
//
// Android/узкий экран — полноэкранный маршрут; ПК (>700px) — модальный диалог
// с прокручиваемым списком чатов. Название уникально: дубль (23505)
// показывается понятным сообщением.
import 'package:flutter/material.dart';

import 'package:ather_messenger/models/chat_folder.dart';
import 'package:ather_messenger/services/folder_service.dart';

class FolderEditScreen extends StatefulWidget {
  final ChatFolder? folder;
  final List<Map<String, dynamic>> chats;
  final int position;

  const FolderEditScreen({
    super.key,
    this.folder,
    required this.chats,
    this.position = 0,
  });

  /// Адаптивный вход: диалог на ПК, экран на телефоне.
  static Future<bool?> show(
    BuildContext context, {
    ChatFolder? folder,
    required List<Map<String, dynamic>> chats,
    int position = 0,
  }) {
    final wide = MediaQuery.of(context).size.width > 700;
    final screen = FolderEditScreen(
      folder: folder,
      chats: chats,
      position: position,
    );

    if (!wide) {
      return Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => screen),
      );
    }

    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => Dialog(
        backgroundColor: const Color(0xFF15181D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0x553EE68A)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
          child: screen,
        ),
      ),
    );
  }

  @override
  State<FolderEditScreen> createState() => _FolderEditScreenState();
}

class _FolderEditScreenState extends State<FolderEditScreen> {
  static const Color _accent = Color(0xFF3EE68A);
  static const List<String> _icons = ['📁', '💼', '🎮', '👨‍👩‍👧', '📢', '⭐', '🔥', '💚'];

  late final TextEditingController _name = TextEditingController(
    text: widget.folder?.name ?? '',
  );
  late String _icon = widget.folder?.icon ?? '📁';
  late final Set<String> _selected = {...?widget.folder?.chatIds};
  bool _saving = false;
  bool _deleting = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  String _title(Map<String, dynamic> chat) {
    final direct = chat['peer_full_name'] ?? chat['peer_username'];
    final name = chat['display_title'] ?? chat['name'] ?? chat['title'];
    return (direct ?? name ?? 'Чат').toString();
  }

  String _chatId(Map<String, dynamic> chat) =>
      (chat['chat_id'] ?? chat['id'])?.toString() ?? '';

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Введите название папки');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await FolderService.save(
        id: widget.folder?.id,
        name: name,
        icon: _icon,
        chatIds: _selected.toList(),
        position: widget.folder?.position ?? widget.position,
      );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on FolderNameTakenException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } catch (e) {
      if (mounted) setState(() => _error = 'Не удалось сохранить: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final folder = widget.folder;
    if (folder == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF15181D),
        title: const Text('Удалить папку?',
            style: TextStyle(color: Colors.white, fontSize: 15)),
        content: Text(
          '«${folder.name}» будет удалена. Чаты останутся на месте.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить',
                style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _deleting = true);
    await FolderService.delete(folder.id);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final isDialog = MediaQuery.of(context).size.width > 700;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
          child: Row(
            children: [
              Text(_icon, style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  widget.folder == null ? '// НОВАЯ ПАПКА' : '// ПАПКА',
                  style: const TextStyle(
                    color: _accent,
                    fontFamily: 'monospace',
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                  ),
                ),
              ),
              if (isDialog)
                IconButton(
                  icon: const Icon(Icons.close, color: Colors.white38),
                  onPressed: () => Navigator.pop(context),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: TextField(
            controller: _name,
            maxLength: 40,
            style: const TextStyle(color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Название папки',
              hintStyle: const TextStyle(color: Colors.white38),
              counterStyle: const TextStyle(color: Colors.white24, fontSize: 10),
              filled: true,
              fillColor: Colors.white.withValues(alpha: 0.04),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: _accent),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 8),
          child: Wrap(
            spacing: 8,
            children: [
              for (final icon in _icons)
                GestureDetector(
                  onTap: () => setState(() => _icon = icon),
                  child: Container(
                    width: 38,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: icon == _icon
                          ? _accent.withValues(alpha: 0.18)
                          : Colors.white.withValues(alpha: 0.04),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: icon == _icon
                            ? _accent
                            : Colors.white.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Text(icon, style: const TextStyle(fontSize: 18)),
                  ),
                ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(18, 6, 18, 4),
          child: Text(
            'ЧАТЫ В ПАПКЕ',
            style: TextStyle(
              color: Colors.white38,
              fontFamily: 'monospace',
              fontSize: 10,
              letterSpacing: 1.1,
            ),
          ),
        ),
        Flexible(
          child: widget.chats.isEmpty
              ? const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Чатов пока нет',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white38, fontSize: 12),
                  ),
                )
              : ListView.builder(
                  shrinkWrap: true,
                  itemCount: widget.chats.length,
                  itemBuilder: (context, index) {
                    final chat = widget.chats[index];
                    final id = _chatId(chat);
                    final checked = _selected.contains(id);
                    return CheckboxListTile(
                      value: checked,
                      dense: true,
                      activeColor: _accent,
                      checkColor: Colors.black,
                      onChanged: id.isEmpty
                          ? null
                          : (v) => setState(() {
                                if (v == true) {
                                  _selected.add(id);
                                } else {
                                  _selected.remove(id);
                                }
                              }),
                      title: Text(
                        _title(chat),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      subtitle: Text(
                        chat['type']?.toString() ?? 'direct',
                        style:
                            const TextStyle(color: Colors.white24, fontSize: 10),
                      ),
                    );
                  },
                ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
            child: Text(
              _error!,
              style: const TextStyle(color: Color(0xFFFF6B7A), fontSize: 12),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
          child: Row(
            children: [
              if (widget.folder != null)
                TextButton.icon(
                  onPressed: _deleting || _saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline,
                      color: Color(0xFFFF6B7A), size: 18),
                  label: const Text('Удалить',
                      style: TextStyle(color: Color(0xFFFF6B7A), fontSize: 12)),
                ),
              const Spacer(),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Отмена',
                    style: TextStyle(color: Colors.white54, fontSize: 12)),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _saving || _deleting ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.black),
                      )
                    : const Text(
                        'Сохранить',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );

    if (isDialog) return Material(color: Colors.transparent, child: content);

    return Scaffold(
      backgroundColor: const Color(0xFF0B0D0F),
      appBar: AppBar(
        backgroundColor: const Color(0xFF15181D),
        iconTheme: const IconThemeData(color: _accent),
        title: Text(
          widget.folder == null ? '// НОВАЯ ПАПКА' : '// ПАПКА',
          style: const TextStyle(
            color: _accent,
            fontFamily: 'monospace',
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
          ),
        ),
      ),
      body: SafeArea(child: content),
    );
  }
}