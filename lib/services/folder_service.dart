// SYS//: CRUD папок и архива в Supabase (+ зеркало в локальный кэш).
//
// Все запросы ограничены текущим user_id: RLS «own folders» и
// «own folder items» не дают читать/писать чужие папки. Нарушение UNIQUE
// (user_id, name) превращается в FolderNameTakenException с понятным текстом.
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/models/chat_folder.dart';
import 'package:ather_messenger/services/db_service.dart';

class FolderNameTakenException implements Exception {
  final String name;
  const FolderNameTakenException(this.name);

  @override
  String toString() => 'Папка «$name» уже существует';
}

class FolderService {
  FolderService._();

  static SupabaseClient get _db => Supabase.instance.client;

  static String? get _uid => _db.auth.currentUser?.id;

  /// Папки пользователя, отсортированные по position.
  static Future<List<ChatFolder>> load({String? userId}) async {
    final uid = userId ?? _uid;
    if (uid == null) return const [];

    try {
      final rows = await _db
          .from('chat_folders')
          .select('id, name, icon, position')
          .eq('user_id', uid)
          .order('position', ascending: true)
          .timeout(const Duration(seconds: 10));

      final folders = (rows as List)
          .map(asMap)
          .whereType<Map<String, dynamic>>()
          .toList();
      if (folders.isEmpty) {
        await DBService().saveFolders(const [], userId: uid);
        return const [];
      }

      final ids = folders.map((f) => f['id']?.toString()).whereType<String>().toList();
      final items = await _db
          .from('chat_folder_items')
          .select('folder_id, chat_id')
          .eq('user_id', uid)
          .inFilter('folder_id', ids)
          .timeout(const Duration(seconds: 10));

      final byFolder = <String, List<String>>{};
      for (final raw in (items as List)) {
        final item = asMap(raw);
        if (item == null) continue;
        final folderId = item['folder_id']?.toString();
        final chatId = item['chat_id']?.toString();
        if (folderId == null || chatId == null) continue;
        byFolder.putIfAbsent(folderId, () => []).add(chatId);
      }

      final result = [
        for (final row in folders)
          ChatFolder.fromRow(row, byFolder[row['id']?.toString()] ?? const []),
      ];

      // SYS//: зеркалим в SQLite — папки видны офлайн и после перезапуска.
      await DBService().saveFolders(result, userId: uid);
      return result;
    } catch (e) {
      debugPrint('SYS// FOLDERS: load failed: $e — using local cache');
      try {
        return await DBService().getFolders(userId: uid);
      } catch (_) {
        return const [];
      }
    }
  }

  /// Создание/обновление папки. Возвращает актуальную запись.
  static Future<ChatFolder> save({
    String? id,
    required String name,
    required String icon,
    required List<String> chatIds,
    int position = 0,
  }) async {
    final uid = _uid;
    if (uid == null) throw StateError('Нужно войти в аккаунт');
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('Название не может быть пустым');

    try {
      String folderId;
      if (id == null) {
        final row = await _db
            .from('chat_folders')
            .insert({
              'user_id': uid,
              'name': cleanName,
              'icon': icon,
              'position': position,
            })
            .select('id')
            .single()
            .timeout(const Duration(seconds: 10));
        folderId = row['id'].toString();
      } else {
        await _db
            .from('chat_folders')
            .update({'name': cleanName, 'icon': icon, 'position': position})
            .eq('id', id)
            .eq('user_id', uid)
            .timeout(const Duration(seconds: 10));
        folderId = id;
      }

      // Полная перезапись состава — повторное сохранение не плодит дубли.
      await _db
          .from('chat_folder_items')
          .delete()
          .eq('folder_id', folderId)
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 10));

      if (chatIds.isNotEmpty) {
        await _db.from('chat_folder_items').insert([
          for (final chatId in chatIds.toSet())
            {'folder_id': folderId, 'chat_id': chatId, 'user_id': uid},
        ]).timeout(const Duration(seconds: 10));
      }

      final folder = ChatFolder(
        id: folderId,
        name: cleanName,
        icon: icon,
        position: position,
        chatIds: chatIds.toSet().toList(),
      );
      await _upsertLocal(folder, uid);
      return folder;
    } on PostgrestException catch (e) {
      if (e.code == '23505' || e.message.contains('duplicate key')) {
        throw FolderNameTakenException(cleanName);
      }
      rethrow;
    }
  }

  static Future<void> delete(String id, {List<ChatFolder>? local}) async {
    final uid = _uid;
    if (uid == null) return;
    try {
      await _db
          .from('chat_folders')
          .delete()
          .eq('id', id)
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('SYS// FOLDERS: delete failed: $e');
    }
    final remaining = (local ?? await DBService().getFolders(userId: uid))
        .where((f) => f.id != id)
        .toList();
    await DBService().saveFolders(remaining, userId: uid);
  }

  /// Сдвинуть папку в списке (drag/drop заменён стрелками — надёжнее на ПК).
  static Future<void> reorder(List<ChatFolder> folders) async {
    final uid = _uid;
    if (uid == null) return;
    final updated = <ChatFolder>[
      for (var i = 0; i < folders.length; i++) folders[i].copyWith(position: i),
    ];
    await DBService().saveFolders(updated, userId: uid);
    for (final folder in updated) {
      try {
        await _db
            .from('chat_folders')
            .update({'position': folder.position})
            .eq('id', folder.id)
            .eq('user_id', uid);
      } catch (e) {
        debugPrint('SYS// FOLDERS: reorder ${folder.id} failed: $e');
      }
    }
  }

  /// Архивировать/разархивировать чат у текущего пользователя.
  static Future<void> setArchived(String chatId, bool archived) async {
    final uid = _uid;
    if (uid == null) return;

    try {
      await _db
          .from('chat_participants')
          .update({
            'is_archived': archived,
            'archived_at':
                archived ? DateTime.now().toUtc().toIso8601String() : null,
          })
          .eq('chat_id', chatId)
          .eq('user_id', uid)
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('SYS// FOLDERS: archive $chatId failed: $e');
      rethrow;
    }

    await DBService().setChatArchived(chatId, archived, userId: uid);
  }

  // SYS//: скрытые системные папки — локальная настройка пользователя.
  static const String _hiddenKey = 'hidden_system_folders_v1';

  static String _hiddenPrefsKey(String? userId) =>
      '${_hiddenKey}_${userId ?? _uid ?? 'anon'}';

  static Future<Set<String>> hiddenSystemFolders({String? userId}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getStringList(_hiddenPrefsKey(userId)) ?? const [])
          .toSet();
    } catch (_) {
      return {};
    }
  }

  static Future<void> setHiddenSystemFolders(
    Set<String> keys, {
    String? userId,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_hiddenPrefsKey(userId), keys.toList());
    } catch (e) {
      debugPrint('SYS// FOLDERS: hide system folders failed: $e');
    }
  }

  static Future<Set<String>?> archivedChatIds({String? userId}) async {    final uid = userId ?? _uid;
    if (uid == null) return {};
    try {
      final rows = await _db
          .from('chat_participants')
          .select('chat_id')
          .eq('user_id', uid)
          .eq('is_archived', true)
          .timeout(const Duration(seconds: 8));
      return {
        for (final raw in (rows as List))
          if (asMap(raw)?['chat_id'] != null) asMap(raw)!['chat_id'].toString(),
      };
    } catch (_) {
      // SYS//: null = сервер недоступен, остаёмся на локальном кэше.
      return null;
    }
  }

  static Future<void> _upsertLocal(ChatFolder folder, String userId) async {
    final existing = await DBService().getFolders(userId: userId);
    final next = [
      for (final f in existing)
        if (f.id != folder.id) f,
      folder,
    ]..sort((a, b) => a.position.compareTo(b.position));
    await DBService().saveFolders(next, userId: userId);
  }

  /// `asMap` живёт в safe_parse — локальная копия, чтобы не тянуть зависимость.
  static Map<String, dynamic>? asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    return null;
  }
}