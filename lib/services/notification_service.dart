import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/core/globals.dart';
import 'package:ather_messenger/screens/chat_screen.dart';
import 'package:ather_messenger/services/crypto_service.dart';
import 'package:ather_messenger/services/db_service.dart';

const String kPendingRepliesKey = 'pending_replies';
const String kPendingReactionsKey = 'pending_reactions';
const String kReplySeparator = '|||';

// ─────────────────────────────────────────────────────────────
// BACKGROUND FCM HANDLER
// ─────────────────────────────────────────────────────────────
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && !Platform.isWindows) {
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint('SYS// BG Firebase init error: $e');
      return;
    }
  }

  final data = message.data;
  if (data.isEmpty) return;

  await NotificationService.showRichNotification(
    title: data['title']?.toString() ??
        data['sender_name']?.toString() ??
        'Новое сообщение',
    body: data['body']?.toString() ?? '',
    chatId: data['chat_id']?.toString() ?? '',
    chatTitle: data['chat_title']?.toString() ?? '',
    senderName: data['sender_name']?.toString() ?? '',
    messageId: data['message_id']?.toString(),
  );
}

// ─────────────────────────────────────────────────────────────
// BACKGROUND ACTION HANDLER (Reply + Read ✅)
// ─────────────────────────────────────────────────────────────
@pragma('vm:entry-point')
void notificationActionBackgroundHandler(NotificationResponse response) {
  // ОТВЕТ — сохраняем текст для последующей шифрованной отправки
  if (response.actionId == 'reply') {
    if (response.input == null || response.input!.isEmpty) return;
    if (response.payload == null || response.payload!.isEmpty) return;
    _saveReplyAsync(response.payload!, response.input!);
    return;
  }

  // ✅ ПРОЧИТАНО — ставим реакцию ✅
  if (response.actionId == 'react_read') {
    if (response.payload == null || response.payload!.isEmpty) return;
    _saveReactionAsync(response.payload!, '✅');
    return;
  }
}

Future<void> _saveReplyAsync(String payload, String text) async {
  try {
    // payload = "chatId|messageId"
    final parts = payload.split('|');
    final chatId = parts.isNotEmpty ? parts[0] : '';
    final messageId = parts.length > 1 ? parts[1] : '';
    if (chatId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(kPendingRepliesKey) ?? [];
    list.add(
      '$chatId$kReplySeparator$messageId$kReplySeparator$text$kReplySeparator'
      '${DateTime.now().millisecondsSinceEpoch}',
    );
    await prefs.setStringList(kPendingRepliesKey, list);
    debugPrint('SYS//: Reply saved (chat=$chatId, reply_to=$messageId)');
  } catch (e) {
    debugPrint('SYS//: Save reply error: $e');
  }
}

Future<void> _saveReactionAsync(String payload, String emoji) async {
  try {
    // payload = "chatId|messageId"
    final parts = payload.split('|');
    final chatId = parts.isNotEmpty ? parts[0] : '';
    final messageId = parts.length > 1 ? parts[1] : '';
    if (chatId.isEmpty || messageId.isEmpty) return;

    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(kPendingReactionsKey) ?? [];
    list.add('$chatId$kReplySeparator$messageId$kReplySeparator$emoji');
    await prefs.setStringList(kPendingReactionsKey, list);
    debugPrint('SYS//: Reaction saved ($emoji → msg=$messageId)');
  } catch (e) {
    debugPrint('SYS//: Save reaction error: $e');
  }
}

// ─────────────────────────────────────────────────────────────
// NOTIFICATION SERVICE
// ─────────────────────────────────────────────────────────────
class NotificationService {
  static final FirebaseMessaging _messaging = FirebaseMessaging.instance;
  static final FlutterLocalNotificationsPlugin _localNotifications =
      FlutterLocalNotificationsPlugin();
  static final CryptoService _cryptoService = CryptoService();

  static const String _channelId = 'ather_chat_messages';
  static const String _channelName = 'Сообщения Ather';
  static const String _channelDesc = 'Уведомления о новых сообщениях';

  static bool _initialized = false;

  static Future<void> initialize() async {
    if (_initialized) return;
    if (kIsWeb || Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      debugPrint('SYS//: NotificationService пропущен на этой платформе');
      return;
    }

    try {
      final settings = await _messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      debugPrint('SYS//: FCM auth: ${settings.authorizationStatus}');

      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidInit);

      await _localNotifications.initialize(
        initSettings,
        onDidReceiveNotificationResponse: _onLocalTap,
        onDidReceiveBackgroundNotificationResponse:
            notificationActionBackgroundHandler,
      );

      if (Platform.isAndroid) {
        await _localNotifications
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(const AndroidNotificationChannel(
              _channelId,
              _channelName,
              description: _channelDesc,
              importance: Importance.max,
              playSound: true,
              enableVibration: true,
            ));
      }

      await _messaging.setForegroundNotificationPresentationOptions(
        alert: false,
        badge: true,
        sound: false,
      );

      FirebaseMessaging.onMessage.listen(_handleForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(_handleTap);

      final initial = await _messaging.getInitialMessage();
      if (initial != null) {
        Future.delayed(const Duration(milliseconds: 800), () {
          _handleTap(initial);
        });
      }

      await saveFCMToken();
      _messaging.onTokenRefresh.listen(_uploadTokenToSupabase);

      _initialized = true;
    } catch (e) {
      debugPrint('SYS//: Ошибка инициализации уведомлений: $e');
    }
  }

  // ─────────────────────────────────────────────────────────
  // Foreground
  // ─────────────────────────────────────────────────────────
  static Future<void> _handleForeground(RemoteMessage message) async {
    final data = message.data;
    final chatId = data['chat_id']?.toString() ?? '';
    if (chatId.isEmpty) return;

    if (chatId == ChatScreen.currentOpenChatId) {
      debugPrint('SYS//: сообщение в открытый чат — уведомление подавлено');
      return;
    }

    // SYS//: архив и «без звука» глушат пуш (проверка локально + на сервере).
    if (await _isChatSilenced(chatId)) {
      debugPrint('SYS//: чат $chatId в архиве/замьючен — пуш подавлен');
      return;
    }

    showRichNotification(
      title: data['title']?.toString() ??
          data['sender_name']?.toString() ??
          'Новое сообщение',
      body: data['body']?.toString() ?? '',
      chatId: chatId,
      chatTitle: data['chat_title']?.toString() ?? '',
      senderName: data['sender_name']?.toString() ?? '',
      messageId: data['message_id']?.toString(),
    );
  }

  /// true — чат архивный или замьючен до будущего времени.
  static Future<bool> _isChatSilenced(String chatId) async {
    // 1. Локальный кэш — мгновенно и офлайн.
    try {
      if (await DBService().isChatArchived(chatId)) return true;
      final until = await DBService().getChatMuteUntil(chatId);
      if (until != null) {
        final dt = DateTime.tryParse(until);
        if (dt == null || dt.isAfter(DateTime.now())) return true;
      }
    } catch (_) {}

    // 2. Сервер — чат могли архивировать с другого устройства.
    try {
      final client = Supabase.instance.client;
      final uid = client.auth.currentUser?.id;
      if (uid == null) return false;
      final row = await client
          .from('chat_participants')
          .select('is_archived, is_muted, mute_until')
          .eq('chat_id', chatId)
          .eq('user_id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 3));
      if (row == null) return false;
      if (row['is_archived'] == true) return true;
      if (row['is_muted'] == true) {
        final until = row['mute_until'];
        if (until == null) return true; // «навсегда»
        final dt = DateTime.tryParse(until.toString());
        return dt == null || dt.isAfter(DateTime.now());
      }
    } catch (_) {}
    return false;
  }

  // ─────────────────────────────────────────────────────────
  // Rich-уведомление: Ответить + ✅ Прочитано
  // ─────────────────────────────────────────────────────────
  static Future<void> showRichNotification({
    required String title,
    required String body,
    required String chatId,
    String chatTitle = '',
    String senderName = '',
    String? messageId,
  }) async {
    if (kIsWeb) return;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) return;

    try {
      final payload = messageId != null && messageId.isNotEmpty
          ? '$chatId|$messageId'
          : chatId;

      final details = NotificationDetails(
        android: AndroidNotificationDetails(
          _channelId,
          _channelName,
          channelDescription: _channelDesc,
          importance: Importance.max,
          priority: Priority.high,
          playSound: true,
          enableVibration: true,
          icon: '@mipmap/ic_launcher',
          color: const Color(0xFF00FF66),
          styleInformation: BigTextStyleInformation(body),
          groupKey: chatId,
          tag: chatId,
          actions: <AndroidNotificationAction>[
            const AndroidNotificationAction(
              'reply',
              'Ответить',
              showsUserInterface: true,
              allowGeneratedReplies: true,
              cancelNotification: false,
            ),
            if (messageId != null && messageId.isNotEmpty)
              const AndroidNotificationAction(
                'react_read',
                'Прочитано ✅',
                showsUserInterface: false,
                cancelNotification: false,
              ),
          ],
        ),
      );

      await _localNotifications.show(
        chatId.hashCode,
        title,
        body,
        details,
        payload: payload,
      );
    } catch (e) {
      debugPrint('SYS//: Ошибка показа уведомления: $e');
    }
  }

  // ─────────────────────────────────────────────────────────
  // Тап по уведомлению
  // ─────────────────────────────────────────────────────────
  static void _handleTap(RemoteMessage message) {
    final chatId = message.data['chat_id']?.toString();
    final title = message.data['chat_title']?.toString() ??
        message.data['sender_name']?.toString() ??
        'Чат';

    if (chatId == null || chatId.isEmpty) return;

    navigatorKey.currentState?.push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        chatId: chatId,
        chatTitle: title,
      ),
    ));
  }

  static void _onLocalTap(NotificationResponse response) {
    if (response.actionId == 'reply') return;
    if (response.actionId == 'react_read') return;

    final payload = response.payload ?? '';
    final chatId = payload.split('|').first;
    if (chatId.isEmpty) return;

    navigatorKey.currentState?.push(MaterialPageRoute(
      builder: (_) => ChatScreen(
        chatId: chatId,
        chatTitle: 'Чат',
      ),
    ));
  }

  // ─────────────────────────────────────────────────────────
  // Отправка накопленных ответов (шифрует перед вставкой!)
  // ─────────────────────────────────────────────────────────
  static Future<void> processPendingReplies() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(kPendingRepliesKey) ?? [];
    if (list.isEmpty) return;

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) {
      debugPrint('SYS//: processPendingReplies — нет пользователя');
      return;
    }

    final failed = <String>[];

    for (final item in list) {
      final parts = item.split(kReplySeparator);
      if (parts.length < 4) continue;

      final chatId = parts[0];
      final replyToId = parts[1].isEmpty ? null : parts[1];
      final text = parts[2];

      try {
        // ═══ E2EE: тот же ключ, что в chat_screen._sendMessage ═══
        final chatKey = base64Url.encode(
          sha256.convert(utf8.encode(chatId)).bytes,
        );
        final encryptedText = _cryptoService.encryptText(text, chatKey);

        final previewText =
            text.length > 120 ? '${text.substring(0, 120)}…' : text;

        final insert = <String, dynamic>{
          'chat_id': chatId,
          'sender_id': userId,
          'content': encryptedText,
          'preview': previewText,
          'type': 'text',
        };
        if (replyToId != null && replyToId.isNotEmpty) {
          insert['reply_to'] = replyToId;
        }

        await Supabase.instance.client.from('messages').insert(insert);

        debugPrint('SYS//: Reply sent (reply_to=$replyToId) → $chatId');
      } catch (e) {
        debugPrint('SYS//: Pending reply error: $e');
        failed.add(item);
      }
    }

    await prefs.setStringList(kPendingRepliesKey, failed);
  }

  // ─────────────────────────────────────────────────────────
  // Отправка накопленных реакций ✅
  // ─────────────────────────────────────────────────────────
  static Future<void> processPendingReactions() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(kPendingReactionsKey) ?? [];
    if (list.isEmpty) return;

    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    final failed = <String>[];

    for (final item in list) {
      final parts = item.split(kReplySeparator);
      if (parts.length < 3) continue;
      final messageId = parts[1];
      final emoji = parts[2];

      try {
        await Supabase.instance.client.rpc('toggle_message_reaction', params: {
          'p_message_id': messageId,
          'p_emoji': emoji,
        });
        debugPrint('SYS//: Reaction $emoji sent → $messageId');
      } catch (e) {
        debugPrint('SYS//: Pending reaction error: $e');
        failed.add(item);
      }
    }

    await prefs.setStringList(kPendingReactionsKey, failed);
  }

  // ─────────────────────────────────────────────────────────
  // FCM token
  // ─────────────────────────────────────────────────────────
  static Future<void> saveFCMToken() async {
    if (kIsWeb) return;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) return;

    try {
      final token = await _messaging.getToken();
      if (token != null) await _uploadTokenToSupabase(token);
    } catch (e) {
      debugPrint('SYS//: Ошибка получения FCM токена: $e');
    }
  }

  static Future<void> _uploadTokenToSupabase(String token) async {
    final userId = Supabase.instance.client.auth.currentUser?.id;
    if (userId == null) return;

    final platform = Platform.isAndroid
        ? 'android'
        : Platform.isIOS
            ? 'ios'
            : 'unknown';

    try {
      await Supabase.instance.client.from('fcm_tokens').upsert({
        'user_id': userId,
        'fcm_token': token,
        'platform': platform,
        'updated_at': DateTime.now().toIso8601String(),
      }, onConflict: 'user_id,fcm_token');
      debugPrint('SYS//: FCM токен сохранён');
    } catch (e) {
      debugPrint('SYS//: Ошибка сохранения FCM токена: $e');
    }
  }

  static Future<void> clearTokenOnLogout() async {
    try {
      final userId = Supabase.instance.client.auth.currentUser?.id;

      // Запоминаем ИМЕННО этот токен: удалять все токены пользователя нельзя,
      // иначе выход с одного устройства отключит пуши на остальных.
      final token = await _messaging.getToken();
      await _messaging.deleteToken();

      if (userId != null && token != null) {
        await Supabase.instance.client
            .from('fcm_tokens')
            .delete()
            .eq('user_id', userId)
            .eq('fcm_token', token);
      }
    } catch (e) {
      debugPrint('SYS//: Ошибка удаления токена: $e');
    }
  }
}
