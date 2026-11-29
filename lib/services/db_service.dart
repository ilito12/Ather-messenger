import 'dart:convert'; // <--- ИСПРАВЛЕНИЕ (для JsonEncoder/JsonDecoder)
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart'; // <--- ДОБАВЛЕНО (для авто-определения user_id)

import 'package:ather_messenger/models/chat_folder.dart';

class DBService {
  static final DBService _instance = DBService._internal();
  factory DBService() => _instance;
  DBService._internal();

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _initDB();
    return _db!;
  }

  Future<Database> _initDB() async {
    if (!kIsWeb &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final documentsDirectory = await getApplicationDocumentsDirectory();
    final dbPath = join(documentsDirectory.path, 'ather_messenger_v3.db');

    return await openDatabase(
      dbPath,
      version: 7,
      onCreate: _createTables,
      onUpgrade: _upgradeTables,
    );
  }

  Future<void> _createTables(Database db, int version) async {
    await db.execute('''
      CREATE TABLE messages (
        id TEXT NOT NULL,
        user_id TEXT NOT NULL, 
        chat_id TEXT NOT NULL,
        sender_id TEXT NOT NULL,
        content TEXT NOT NULL,
        type TEXT NOT NULL,
        created_at TEXT NOT NULL,
        reply_to TEXT,
        is_pending INTEGER NOT NULL DEFAULT 0,
        is_error INTEGER NOT NULL DEFAULT 0,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        is_edited INTEGER NOT NULL DEFAULT 0,
        edited_at TEXT,
        reactions TEXT,
        views_count INTEGER DEFAULT 0,
        expires_at TEXT,
        is_forwarded INTEGER NOT NULL DEFAULT 0,
        forwarded_from_username TEXT,
        sent_via_p2p INTEGER NOT NULL DEFAULT 0,
        burn_after_read_seconds INTEGER,
        PRIMARY KEY (id, user_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE chats (
        id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        title TEXT,
        type TEXT NOT NULL,
        avatar_url TEXT,
        last_message TEXT,
        last_time TEXT,
        member_count INTEGER DEFAULT 0,
        is_verified INTEGER DEFAULT 0,
        peer_id TEXT,
        username TEXT,
        is_public INTEGER DEFAULT 0,
        data TEXT,
        is_archived INTEGER NOT NULL DEFAULT 0,
        mute_until TEXT,
        PRIMARY KEY (id, user_id)
      )
    ''');

    // SYS//: папки чатов — локальное зеркало серверных chat_folders.
    await db.execute('''
      CREATE TABLE folders (
        id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        icon TEXT DEFAULT '📁',
        position INTEGER NOT NULL DEFAULT 0,
        PRIMARY KEY (id, user_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE folder_items (
        folder_id TEXT NOT NULL,
        chat_id TEXT NOT NULL,
        user_id TEXT NOT NULL,
        PRIMARY KEY (folder_id, chat_id, user_id)
      )
    ''');

    await db.execute(
        'CREATE INDEX idx_messages_chat_user ON messages(chat_id, user_id);');
    await db.execute('CREATE INDEX idx_chats_user ON chats(user_id);');
  }

  Future<void> _upgradeTables(
      Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 3) {
      await db.execute('DROP TABLE IF EXISTS messages');
      await db.execute('DROP TABLE IF EXISTS chats');
      await _createTables(db, newVersion);
      return;
    }
    if (oldVersion < 4) {
      // Кэш полного JSON чата: список диалогов можно показать офлайн.
      await db.execute('ALTER TABLE chats ADD COLUMN data TEXT');
    }
    if (oldVersion < 5) {
      // Помечаем сообщения, доставленные через nearby-P2P.
      await db.execute(
          'ALTER TABLE messages ADD COLUMN sent_via_p2p INTEGER NOT NULL DEFAULT 0');
    }
    if (oldVersion < 6) {
      // «Чёрная дыра»: сколько секунд живёт сообщение после прочтения.
      await db.execute(
          'ALTER TABLE messages ADD COLUMN burn_after_read_seconds INTEGER');
    }
    if (oldVersion < 7) {
      // SYS//: архив и папки чатов (как в Telegram).
      await db.execute(
          'ALTER TABLE chats ADD COLUMN is_archived INTEGER NOT NULL DEFAULT 0');
      await db.execute('ALTER TABLE chats ADD COLUMN mute_until TEXT');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS folders (
          id TEXT NOT NULL,
          user_id TEXT NOT NULL,
          name TEXT NOT NULL,
          icon TEXT DEFAULT '📁',
          position INTEGER NOT NULL DEFAULT 0,
          PRIMARY KEY (id, user_id)
        )
      ''');
      await db.execute('''
        CREATE TABLE IF NOT EXISTS folder_items (
          folder_id TEXT NOT NULL,
          chat_id TEXT NOT NULL,
          user_id TEXT NOT NULL,
          PRIMARY KEY (folder_id, chat_id, user_id)
        )
      ''');
    }
  }

  // Хитрый метод: если userId не передан, берем его из Supabase
  String _resolveUserId(String? providedUid) {
    return providedUid ??
        Supabase.instance.client.auth.currentUser?.id ??
        'anonymous';
  }

  // --- СООБЩЕНИЯ ---

  // Теперь userId необязательный (в фигурных скобках)
  Future<void> saveMessage(Map<String, dynamic> msg, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    await db.insert(
      'messages',
      _mapMessage(msg, uid),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> saveMessagesBatch(List<Map<String, dynamic>> messages,
      {String? userId}) async {
    if (messages.isEmpty) return;
    final db = await database;
    final uid = _resolveUserId(userId);
    final batch = db.batch();
    for (var msg in messages) {
      batch.insert(
        'messages',
        _mapMessage(msg, uid),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Map<String, dynamic> _mapMessage(Map<String, dynamic> msg, String uid) {
    return {
      'id': msg['id'],
      'user_id': uid,
      'chat_id': msg['chat_id'],
      'sender_id': msg['sender_id'],
      'content': msg['content'],
      'type': msg['type'] ?? 'text',
      'created_at':
          msg['created_at'] ?? DateTime.now().toUtc().toIso8601String(),
      'reply_to': msg['reply_to'],
      'is_pending': (msg['isPending'] == true) ? 1 : 0,
      'is_error': (msg['isError'] == true) ? 1 : 0,
      'is_pinned': (msg['is_pinned'] == true) ? 1 : 0,
      'is_edited': (msg['is_edited'] == true) ? 1 : 0,
      'edited_at': msg['edited_at'],
      'reactions': msg['reactions'] is List
          ? jsonEncode(msg['reactions'])
          : msg['reactions'],
      'views_count': msg['views_count'] ?? 0,
      'expires_at': msg['expires_at'],
      'burn_after_read_seconds': msg['burn_after_read_seconds'],
      'is_forwarded': (msg['is_forwarded'] == true) ? 1 : 0,
      'forwarded_from_username': msg['forwarded_from_username'],
      'sent_via_p2p': (msg['sent_via_p2p'] == true || msg['sentViaP2p'] == true) ? 1 : 0,
    };
  }

  Future<List<Map<String, dynamic>>> getMessages(String chatId,
      {String? userId, int limit = 100}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final res = await db.query(
      'messages',
      where: 'chat_id = ? AND user_id = ?',
      whereArgs: [chatId, uid],
      orderBy: 'created_at ASC',
      limit: limit,
    );

    return res
        .map((item) => {
              'id': item['id'],
              'chat_id': item['chat_id'],
              'sender_id': item['sender_id'],
              'content': item['content'],
              'type': item['type'],
              'created_at': item['created_at'],
              'reply_to': item['reply_to'],
              'isPending': item['is_pending'] == 1,
        'sentViaP2p': item['sent_via_p2p'] == 1,
              'isError': item['is_error'] == 1,
              'is_pinned': item['is_pinned'] == 1,
              'is_edited': item['is_edited'] == 1,
              'edited_at': item['edited_at'],
              'reactions': item['reactions'] != null
                  ? jsonDecode(item['reactions'] as String)
                  : null,
              'views_count': item['views_count'],
              'expires_at': item['expires_at'],
              'burn_after_read_seconds': item['burn_after_read_seconds'],
              'is_forwarded': item['is_forwarded'] == 1,
              'forwarded_from_username': item['forwarded_from_username'],
            })
        .toList();
  }

  Future<void> deleteMessage(String id, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    await db.delete('messages',
        where: 'id = ? AND user_id = ?', whereArgs: [id, uid]);
  }

  Future<void> clearChatMessages(String chatId, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    await db.delete('messages',
        where: 'chat_id = ? AND user_id = ?', whereArgs: [chatId, uid]);
  }

  // --- ЧАТЫ (кэш списка диалогов) ---

  Future<void> saveChatsBatch(List<Map<String, dynamic>> chats,
      {String? userId}) async {
    if (chats.isEmpty) return;
    final db = await database;
    final uid = _resolveUserId(userId);
    final batch = db.batch();
    for (final chat in chats) {
      final row = _mapChat(chat, uid);
      if (row['id'] == null || (row['id'] as String).isEmpty) continue;
      batch.insert(
        'chats',
        row,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }
    await batch.commit(noResult: true);
  }

  Map<String, dynamic> _mapChat(Map<String, dynamic> chat, String uid) {
    final chatId = (chat['id'] ?? chat['chat_id'])?.toString() ?? '';
    return {
      'id': chatId,
      'user_id': uid,
      'title': chat['display_title'] ?? chat['title'] ?? chat['name'],
      'type': chat['type'] ?? 'direct',
      'avatar_url': chat['avatar_url'],
      'last_message': chat['last_message'],
      'last_time': chat['last_time'],
      'member_count': chat['member_count'] ?? 0,
      'is_verified': chat['is_verified'] == true ? 1 : 0,
      'peer_id': chat['peer_id'],
      'username': chat['username'] ?? chat['peer_username'],
      'is_public': chat['is_public'] == true ? 1 : 0,
      'is_archived': chat['is_archived'] == true ? 1 : 0,
      'mute_until': chat['mute_until']?.toString(),
      'data': jsonEncode(_jsonSafe(chat)),
    };
  }

  /// Приводит значения к тому, что переживёт jsonEncode.
  dynamic _jsonSafe(dynamic value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is DateTime) return value.toIso8601String();
    if (value is Map) {
      return value.map((k, v) => MapEntry(k.toString(), _jsonSafe(v)));
    }
    if (value is Iterable) return value.map(_jsonSafe).toList();
    return value.toString();
  }

  Future<List<Map<String, dynamic>>> getChats({String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final res = await db.query(
      'chats',
      where: 'user_id = ?',
      whereArgs: [uid],
    );

    final chats = <Map<String, dynamic>>[];
    for (final row in res) {
      final raw = row['data'];
      if (raw is String && raw.isNotEmpty) {
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final chat = Map<String, dynamic>.from(decoded);
            chat['id'] ??= row['id'];
            chat['chat_id'] ??= row['id'];
            chat['display_title'] ??= row['title'];
            // SYS//: архив/мьют всегда берём из колонок — они меняются отдельно.
            chat['is_archived'] = row['is_archived'] == 1;
            chat['mute_until'] = row['mute_until'];
            chats.add(chat);
            continue;
          }
        } catch (e) {
          debugPrint('SYS// DB: chats.data decode error: $e');
        }
      }

      // Старые записи без data — собираем из колонок.
      chats.add({
        'id': row['id'],
        'chat_id': row['id'],
        'type': row['type'],
        'title': row['title'],
        'display_title': row['title'],
        'avatar_url': row['avatar_url'],
        'last_message': row['last_message'],
        'last_time': row['last_time'],
        'member_count': row['member_count'],
        'is_verified': row['is_verified'] == 1,
        'peer_id': row['peer_id'],
        'username': row['username'],
        'is_public': row['is_public'] == 1,
        'is_archived': row['is_archived'] == 1,
        'mute_until': row['mute_until'],
      });
    }
    return chats;
  }

  // --- ПАПКИ И АРХИВ (SYS//: зеркало chat_folders / chat_folder_items) ---

  Future<void> saveFolders(List<ChatFolder> folders, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);

    await db.delete('folders', where: 'user_id = ?', whereArgs: [uid]);
    await db.delete('folder_items', where: 'user_id = ?', whereArgs: [uid]);

    if (folders.isEmpty) return;

    final batch = db.batch();
    for (final folder in folders) {
      batch.insert('folders', {
        'id': folder.id,
        'user_id': uid,
        'name': folder.name,
        'icon': folder.icon,
        'position': folder.position,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      for (final chatId in folder.chatIds.toSet()) {
        batch.insert('folder_items', {
          'folder_id': folder.id,
          'chat_id': chatId,
          'user_id': uid,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
    }
    await batch.commit(noResult: true);
  }

  Future<List<ChatFolder>> getFolders({String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final rows = await db.query(
      'folders',
      where: 'user_id = ?',
      whereArgs: [uid],
      orderBy: 'position ASC',
    );
    if (rows.isEmpty) return const [];

    final items = await db.query(
      'folder_items',
      where: 'user_id = ?',
      whereArgs: [uid],
    );
    final byFolder = <String, List<String>>{};
    for (final item in items) {
      final folderId = item['folder_id']?.toString();
      final chatId = item['chat_id']?.toString();
      if (folderId == null || chatId == null) continue;
      byFolder.putIfAbsent(folderId, () => []).add(chatId);
    }

    return [
      for (final row in rows)
        ChatFolder.fromRow(row, byFolder[row['id']?.toString()] ?? const []),
    ];
  }

  Future<void> setChatArchived(String chatId, bool archived,
      {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    await db.update(
      'chats',
      {'is_archived': archived ? 1 : 0},
      where: 'id = ? AND user_id = ?',
      whereArgs: [chatId, uid],
    );
  }

  Future<Set<String>> getArchivedChatIds({String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final rows = await db.query(
      'chats',
      columns: ['id'],
      where: 'user_id = ? AND is_archived = 1',
      whereArgs: [uid],
    );
    return {
      for (final row in rows) row['id']?.toString() ?? '',
    }..remove('');
  }

  Future<bool> isChatArchived(String chatId, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final rows = await db.query(
      'chats',
      columns: ['is_archived'],
      where: 'id = ? AND user_id = ?',
      whereArgs: [chatId, uid],
      limit: 1,
    );
    return rows.isNotEmpty && rows.first['is_archived'] == 1;
  }

  Future<String?> getChatMuteUntil(String chatId, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    final rows = await db.query(
      'chats',
      columns: ['mute_until'],
      where: 'id = ? AND user_id = ?',
      whereArgs: [chatId, uid],
      limit: 1,
    );
    return rows.isEmpty ? null : rows.first['mute_until']?.toString();
  }

  Future<void> deleteChatLocally(String chatId, {String? userId}) async {
    final db = await database;
    final uid = _resolveUserId(userId);
    await db.delete('messages',
        where: 'chat_id = ? AND user_id = ?', whereArgs: [chatId, uid]);
    await db.delete('chats',
        where: 'id = ? AND user_id = ?', whereArgs: [chatId, uid]);
  }
}
