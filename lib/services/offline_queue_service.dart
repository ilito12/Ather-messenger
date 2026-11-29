import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/services/db_service.dart';
import 'package:ather_messenger/core/network/backend_health.dart';
import 'package:ather_messenger/services/home_relay_service.dart';

class OfflineQueueService {
  static final DBService _dbService = DBService();
  static bool _isSyncing = false;
  static bool _syncAgain = false;
  static bool _listenerStarted = false;
  static StreamSubscription? _netSub;

  /// Поток ID, которые только что успешно доставлены в облако.
  /// UI слушает его, чтобы снять флаг «часики» без перезагрузки чата.
  static final StreamController<String> _deliveredController =
      StreamController<String>.broadcast();

  static Stream<String> get delivered => _deliveredController.stream;

  /// Поток изменения статуса конкретного сообщения: pending / sent / error.
  /// UI обновляет «часики», галочки и ошибку без перезагрузки чата.
  static final StreamController<MessageDeliveryStatus> _statusController =
      StreamController<MessageDeliveryStatus>.broadcast();

  static Stream<MessageDeliveryStatus> get statusChanges =>
      _statusController.stream;

  static void _emitStatus(String id, String status) {
    if (!_statusController.isClosed) {
      _statusController.add(MessageDeliveryStatus(id: id, status: status));
    }
  }

  /// После первой неудачи relay не дёргаем 60 секунд,
  /// иначе очередь зависает на 8с на каждом сообщении.
  static DateTime _relayBlockedUntil = DateTime.fromMillisecondsSinceEpoch(0);

  /// Префикс для ключа preview в SharedPreferences
  static const String _previewKeyPrefix = 'queued_preview_';

  static final RegExp _uuidRe = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// Идемпотентно подписывается на изменения сети.
  static void initNetworkListener() {
    if (_listenerStarted) return;
    _listenerStarted = true;

    _netSub = Connectivity().onConnectivityChanged.listen((results) {
      final online = results.any((r) =>
          r == ConnectivityResult.mobile ||
          r == ConnectivityResult.wifi ||
          r == ConnectivityResult.ethernet);
      if (online) {
        unawaited(syncPendingMessages());
      }
    });

    // Периодический добор на случай, если событие сети было пропущено
    // (переключение Wi-Fi ↔ домашний relay, пробуждение устройства).
    Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(syncPendingMessages());
    });
  }

  /// Отписка (для тестов / dispose).
  static void disposeNetworkListener() {
    _netSub?.cancel();
    _netSub = null;
    _listenerStarted = false;
  }

  /// Отправляет сообщение (SQLite + попытка в Supabase).
  /// Возвращает Set ID успешно доставленных.
  static Future<Set<String>> handleOutgoingMessage({
    required String id,
    required String chatId,
    required String senderId,
    required String content,
    String type = 'text',
    String? replyTo,
    String? preview,
    Duration? ttl,
    int? burnAfterReadSeconds,
  }) async {
    // SYS//: TTL/«чёрная дыра» тоже переживают перезапуск и офлайн-очередь.
    if (ttl != null || burnAfterReadSeconds != null) {
      try {
        final prefs = await SharedPreferences.getInstance();
        if (ttl != null) {
          final exp = DateTime.now().toUtc().add(ttl).toIso8601String();
          await prefs.setString('$_previewKeyPrefix${id}_expires', exp);
        }
        if (burnAfterReadSeconds != null) {
          await prefs.setInt(
              '$_previewKeyPrefix${id}_burn', burnAfterReadSeconds);
        }
      } catch (e) {
        debugPrint('SYS// QUEUE: ttl save error: $e');
      }
    }
    // Сохраняем preview в SharedPreferences — переживёт перезапуск приложения
    if (preview != null && preview.isNotEmpty) {
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('$_previewKeyPrefix$id', preview);
      } catch (e) {
        debugPrint('SYS// QUEUE: preview save error: $e');
      }
    }

    // Сохраняем в локальную БД (user_id проставится автоматически из Supabase)
    await _dbService.saveMessage({
      'id': id,
      'chat_id': chatId,
      'sender_id': senderId,
      'content': content,
      'type': type,
      'reply_to': replyTo,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'expires_at': ttl != null
          ? DateTime.now().toUtc().add(ttl).toIso8601String()
          : null,
      'burn_after_read_seconds': burnAfterReadSeconds,
      'isPending': true,
      'isError': false,
    });

    return await syncPendingMessages();
  }

  /// Вставка сообщения с однократным обновлением истёкшего JWT.
  ///
  /// «Unauthorized» после возврата из фона — это почти всегда просроченный
  /// токен. Обновляем сессию и повторяем вставку, вместо того чтобы показывать
  /// пользователю ошибку.
  static Future<void> _insertWithAuthRetry(
    SupabaseClient supabase,
    Map<String, dynamic> data,
  ) async {
    try {
      await supabase.from('messages').upsert(data);
    } on PostgrestException catch (e) {
      final unauthorized = e.code == '401' ||
          e.message.toLowerCase().contains('jwt') ||
          e.message.toLowerCase().contains('unauthorized');
      if (!unauthorized) rethrow;

      await supabase.auth.refreshSession();
      await supabase.from('messages').upsert(data);
    }
  }

  /// Возвращает Set ID успешно отправленных.
  static Future<Set<String>> syncPendingMessages() async {
    final Set<String> sentIds = {};
    if (_isSyncing) {
      // Кто-то уже синхронизирует — попросим его пройтись ещё раз,
      // чтобы новое сообщение не ждало следующего события сети.
      _syncAgain = true;
      return sentIds;
    }
    _isSyncing = true;

    try {
      // ✅ КРИТИЧНО: фильтруем pending по текущему user_id,
      // чтобы не отправить сообщения из другого аккаунта
      final currentUserId = Supabase.instance.client.auth.currentUser?.id;
      if (currentUserId == null) {
        return sentIds;
      }

      final db = await _dbService.database;
      final pendingRows = await db.query(
        'messages',
        where: 'is_pending = ? AND user_id = ?',
        whereArgs: [1, currentUserId],
        orderBy: 'created_at ASC',
      );

      if (pendingRows.isEmpty) {
        return sentIds;
      }

      debugPrint(
          'SYS// QUEUE: найдено ${pendingRows.length} pending для $currentUserId');

      final supabase = Supabase.instance.client;
      final prefs = await SharedPreferences.getInstance();

      for (var row in pendingRows) {
        final rowId = row['id'] as String? ?? '';

        if (!_uuidRe.hasMatch(rowId)) {
          debugPrint('SYS// QUEUE: удаляю невалидный pending $rowId');
          await db.delete('messages',
              where: 'id = ? AND user_id = ?',
              whereArgs: [rowId, currentUserId]);
          await prefs.remove('$_previewKeyPrefix$rowId');
          continue;
        }

        try {
          final dataToInsert = <String, dynamic>{
            'id': rowId,
            // client_id нужен Edge/webhook-логике для дедупликации.
            'client_id': rowId,
            'chat_id': row['chat_id'],
            'sender_id': row['sender_id'],
            'content': row['content'],
            'type': row['type'] ?? 'text',
            'created_at': row['created_at'],
          };
          if (row['reply_to'] != null &&
              (row['reply_to'] as String).isNotEmpty) {
            dataToInsert['reply_to'] = row['reply_to'];
          }

          // Preview для push — берём из SharedPreferences
          final preview = prefs.getString('$_previewKeyPrefix$rowId');
          if (preview != null && preview.isNotEmpty) {
            dataToInsert['preview'] = preview;
          }

          // SYS//: TTL и «прочитать → сжечь» из локальных настроек сообщения.
          final exp = prefs.getString('$_previewKeyPrefix${rowId}_expires');
          if (exp != null && exp.isNotEmpty) {
            dataToInsert['expires_at'] = exp;
          }
          final burn = prefs.getInt('$_previewKeyPrefix${rowId}_burn');
          if (burn != null) {
            dataToInsert['burn_after_read_seconds'] = burn;
          }

          debugPrint('SYS// QUEUE: отправка $rowId → чат ${row['chat_id']} '
              '(preview=${preview != null ? "есть" : "нет"})');

          // Облако недоступно: не долбим его HTTP-клиентом (там 3 ретрая
          // по 25 секунд), а складываем копию в домашний relay и оставляем
          // строку в SQLite как pending — выгрузим, когда облако оживёт.
          if (!BackendHealth.instance.isPrimaryAvailable) {
            // Relay не настроен — сразу пропускаем, не тратим время.
            // Если настроен, но лежит — после первой ошибки
            // молчим 60 секунд (circuit breaker).
            if (!HomeRelayService.instance.isConfigured ||
                DateTime.now().isBefore(_relayBlockedUntil)) {
              continue;
            }

            final relayed = await HomeRelayService.instance.push(
              id: rowId,
              chatId: row['chat_id'].toString(),
              senderId: row['sender_id'].toString(),
              content: row['content']?.toString() ?? '',
              type: row['type']?.toString() ?? 'text',
              replyTo: row['reply_to']?.toString(),
              createdAt: row['created_at']?.toString(),
            );
            if (!relayed) {
              _relayBlockedUntil =
                  DateTime.now().add(const Duration(seconds: 60));
            }
            debugPrint(
              'SYS// QUEUE: primary down → relay ${relayed ? "ok" : "fail"} ($rowId)',
            );
            continue;
          }

          await _insertWithAuthRetry(supabase, dataToInsert);

          debugPrint('SYS// QUEUE: ✅ $rowId доставлено');
          sentIds.add(rowId);

          await db.update(
            'messages',
            {'is_pending': 0, 'is_error': 0},
            where: 'id = ? AND user_id = ?',
            whereArgs: [rowId, currentUserId],
          );

          if (!_deliveredController.isClosed) {
            _deliveredController.add(rowId);
          }
          _emitStatus(rowId, 'sent');

          // Чистим preview
          await prefs.remove('$_previewKeyPrefix$rowId');
          await prefs.remove('$_previewKeyPrefix${rowId}_expires');
          await prefs.remove('$_previewKeyPrefix${rowId}_burn');
        } catch (e) {
          debugPrint('SYS// QUEUE: ❌ $rowId ошибка: $e');
          await db.update(
            'messages',
            {'is_error': 1},
            where: 'id = ? AND user_id = ?',
            whereArgs: [rowId, currentUserId],
          );
          _emitStatus(rowId, 'error');
        }
      }
      return sentIds;
    } catch (e) {
      debugPrint('SYS// QUEUE: глобальная ошибка: $e');
      return sentIds;
    } finally {
      _isSyncing = false;
      if (_syncAgain) {
        _syncAgain = false;
        // Не блокируем вызывающего: новый проход пойдёт фоном.
        unawaited(Future<void>.delayed(
          Duration.zero,
          () => syncPendingMessages(),
        ));
      }
    }
  }

  /// Забирает копии сообщений, накопленные на домашнем relay, в локальную БД.
  ///
  /// Вызывается после восстановления облака. Сообщения, отправленные
  /// другим устройством в LAN, пока облако лежало, появятся в чате;
  /// повторный pull безопасен — `saveMessagesBatch` делает upsert по id.
  static Future<int> pullRelayMessages({int maxChats = 25}) async {
    if (!HomeRelayService.instance.isConfigured) return 0;

    final uid = Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return 0;

    try {
      final chats = await _dbService.getChats(userId: uid);
      var imported = 0;

      for (final chat in chats.take(maxChats)) {
        final chatId = (chat['chat_id'] ?? chat['id'])?.toString();
        if (chatId == null || chatId.isEmpty) continue;

        final rows = await HomeRelayService.instance.pullMessages(
          chatId: chatId,
          limit: 100,
        );
        if (rows.isEmpty) continue;

        final messages = <Map<String, dynamic>>[];
        for (final row in rows) {
          final id = (row['id'] ?? row['client_msg_id'])?.toString() ?? '';
          if (id.isEmpty) continue;
          messages.add({
            'id': id,
            'chat_id': row['chat_id'] ?? chatId,
            'sender_id': row['sender_id'],
            'content': row['content'] ?? '',
            'type': row['type'] ?? 'text',
            'reply_to': row['reply_to'],
            'created_at': row['created_at'],
          });
        }

        if (messages.isEmpty) continue;
        await _dbService.saveMessagesBatch(messages, userId: uid);
        imported += messages.length;
      }

      if (imported > 0) {
        debugPrint('SYS// RELAY: pulled $imported messages into local DB');
      }
      return imported;
    } catch (e) {
      debugPrint('SYS// RELAY: pull into local DB error: $e');
      return 0;
    }
  }

  /// Ручной повтор: снимаем ошибку, ставим сообщение обратно в очередь.
  static Future<void> retryMessage(String id, {String? userId}) async {
    final uid = userId ?? Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return;

    final db = await _dbService.database;
    await db.update(
      'messages',
      {'is_pending': 1, 'is_error': 0},
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, uid],
    );

    // Ручной повтор должен попробовать relay сразу, а не ждать 60 секунд.
    _relayBlockedUntil = DateTime.fromMillisecondsSinceEpoch(0);
    _emitStatus(id, 'pending');

    await syncPendingMessages();

    // Если сообщение так и не ушло — вернём фактическое состояние.
    final state = await localState(id, userId: uid);
    _emitStatus(id, state);
  }

  /// Фактическое состояние строки в SQLite: pending | error | sent.
  static Future<String> localState(String id, {String? userId}) async {
    final uid = userId ?? Supabase.instance.client.auth.currentUser?.id;
    if (uid == null) return 'pending';

    final db = await _dbService.database;
    final rows = await db.query(
      'messages',
      columns: ['is_pending', 'is_error'],
      where: 'id = ? AND user_id = ?',
      whereArgs: [id, uid],
      limit: 1,
    );

    if (rows.isEmpty) return 'sent';
    if (rows.first['sent_via_p2p'] == 1) return 'sent';
    if (rows.first['is_error'] == 1) return 'error';
    if (rows.first['is_pending'] == 1) return 'pending';
    return 'sent';
  }
}

class MessageDeliveryStatus {
  const MessageDeliveryStatus({required this.id, required this.status});

  final String id;

  /// pending | sent | error
  final String status;
}
