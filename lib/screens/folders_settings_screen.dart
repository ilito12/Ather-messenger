// SYS//: Настройка папок чатов — системные (вкл/выкл) и пользовательские
// (создание, переименование, удаление, порядок стрелками).
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/models/chat_folder.dart';
import 'package:ather_messenger/screens/folder_edit_screen.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/services/folder_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class FoldersSettingsScreen extends StatefulWidget {
  const FoldersSettingsScreen({super.key});

  @override
  State<FoldersSettingsScreen> createState() => _FoldersSettingsScreenState();
}

class _FoldersSettingsScreenState extends State<FoldersSettingsScreen> {
  bool _loading = true;
  Set<String> _hidden = {};
  List<ChatFolder> _folders = const [];
  List<Map<String, dynamic>> _chats = const [];

  String? get _uid => Supabase.instance.client.auth.currentUser?.id;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final hidden = await FolderService.hiddenSystemFolders();
      final folders = await FolderService.load();
      List<Map<String, dynamic>> chats = const [];
      try {
        chats = await DBService().getChats();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _hidden = hidden;
        _folders = folders;
        _chats = chats;
        _loading = false;
      });
    } catch (e) {
      debugPrint('SYS// FOLDERS SETTINGS: load error: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleSystem(SystemFolder folder, bool visible) async {
    setState(() {
      if (visible) {
        _hidden.remove(folder.key);
      } else {
        _hidden.add(folder.key);
      }
    });
    await FolderService.setHiddenSystemFolders(_hidden);
  }

  Future<void> _createFolder() async {
    final ok = await FolderEditScreen.show(
      context,
      chats: _chats,
      position: _folders.length,
    );
    if (ok == true) _load();
  }

  Future<void> _editFolder(ChatFolder folder) async {
    final ok = await FolderEditScreen.show(
      context,
      folder: folder,
      chats: _chats,
      position: folder.position,
    );
    if (ok == true) _load();
  }

  Future<void> _deleteFolder(ChatFolder folder) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF15181D),
        title: const Text('Удалить папку?',
            style: TextStyle(color: Colors.white, fontSize: 15)),
        content: Text('«${folder.name}» будет удалена.',
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена', style: TextStyle(color: Colors.grey)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: Color(0xFFFF6B7A))),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await FolderService.delete(folder.id, local: _folders);
    await _load();
  }

  Future<void> _move(int index, int delta) async {
    final next = List<ChatFolder>.from(_folders);
    final target = index + delta;
    if (target < 0 || target >= next.length) return;
    final item = next.removeAt(index);
    next.insert(target, item);
    setState(() => _folders = next);
    await FolderService.reorder(next);
    await _load();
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
        title: Text(
          'SYS://ПАПКИ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontSize: 14,
            letterSpacing: 1.2,
          ),
        ),
        iconTheme: IconThemeData(color: primary),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _label('// СИСТЕМНЫЕ ПАПКИ', primary),
                const SizedBox(height: 6),
                Text(
                  'Скрытые папки не показываются в списке чатов.',
                  style: TextStyle(color: Colors.grey, fontSize: 11.5),
                ),
                const SizedBox(height: 8),
                for (final folder in SystemFolder.defaults)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: primary.withValues(alpha: 0.14)),
                    ),
                    child: SwitchListTile(
                      value: !_hidden.contains(folder.key),
                      activeThumbColor: primary,
                      onChanged: (v) => _toggleSystem(folder, v),
                      secondary: Text(folder.icon, style: const TextStyle(fontSize: 16)),
                      title: Text(
                        folder.label,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                  ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: _label('// МОИ ПАПКИ', primary)),
                    TextButton.icon(
                      onPressed: _createFolder,
                      icon: Icon(Icons.add, color: primary, size: 18),
                      label: Text(
                        'Создать',
                        style: TextStyle(
                          color: primary,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_folders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Пока нет своих папок. Создайте «Работа», «Семья» и т.д.',
                      style: TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                  ),
                for (var i = 0; i < _folders.length; i++)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: primary.withValues(alpha: 0.14)),
                    ),
                    child: ListTile(
                      leading: Text(_folders[i].icon,
                          style: const TextStyle(fontSize: 18)),
                      title: Text(
                        _folders[i].name,
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                      subtitle: Text(
                        '${_folders[i].chatIds.length} чатов',
                        style: const TextStyle(color: Colors.grey, fontSize: 11),
                      ),
                      onTap: () => _editFolder(_folders[i]),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Выше',
                            onPressed: i == 0 ? null : () => _move(i, -1),
                            icon: Icon(Icons.keyboard_arrow_up,
                                color: primary.withValues(alpha: i == 0 ? 0.25 : 0.8)),
                          ),
                          IconButton(
                            tooltip: 'Ниже',
                            onPressed: i == _folders.length - 1
                                ? null
                                : () => _move(i, 1),
                            icon: Icon(Icons.keyboard_arrow_down,
                                color: primary.withValues(
                                    alpha: i == _folders.length - 1 ? 0.25 : 0.8)),
                          ),
                          IconButton(
                            tooltip: 'Удалить',
                            onPressed: () => _deleteFolder(_folders[i]),
                            icon: const Icon(Icons.delete_outline,
                                color: Color(0xFFFF6B7A)),
                          ),
                        ],
                      ),
                    ),
                  ),
                const SizedBox(height: 24),
                Center(
                  child: Text(
                    'SYS://FOLDERS · uid=${_uid ?? 'anon'}',
                    style: TextStyle(
                      color: primary.withValues(alpha: 0.35),
                      fontFamily: 'monospace',
                      fontSize: 10,
                      letterSpacing: 1.1,
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _label(String text, Color primary) {
    return Row(
      children: [
        Container(width: 5, height: 5, color: primary.withValues(alpha: 0.8)),
        const SizedBox(width: 8),
        Text(
          text,
          style: TextStyle(
            color: primary.withValues(alpha: 0.75),
            fontWeight: FontWeight.w700,
            fontSize: 11,
            fontFamily: 'monospace',
            letterSpacing: 1.4,
          ),
        ),
      ],
    );
  }
}
