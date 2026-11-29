import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/core/globals.dart';

/// Обработчик кастомных deep links:
///   ather://profile/<username>  → открыть чат с юзером
///   ather://chat/<chat_id>      → открыть чат
///
/// Реальное открытие чата делает навигационный callback,
/// который регистрируется в DialogsScreen при старте.
class DeepLinkService {
  /// Callback на открытие чата. DialogsScreen регистрирует сюда
  /// свою реализацию сразу после initState.
  static void Function(String chatId, String title, String? avatarUrl, String? recipientId)?
  onOpenChat;

  static Future<void> handle(Uri uri) async {
    if (uri.scheme != 'ather') return;

    switch (uri.host) {
      case 'profile':
        if (uri.pathSegments.isNotEmpty) {
          await _openProfile(uri.pathSegments.first);
        }
        break;
      case 'chat':
        if (uri.pathSegments.isNotEmpty) {
          _openChatById(uri.pathSegments.first);
        }
        break;
    }
  }

  static Future<void> _openProfile(String username) async {
    final supabase = Supabase.instance.client;

    try {
      // Читаем из view profiles_public (безопасные поля)
      final res = await supabase
          .from('profiles_public')
          .select('id, username, full_name, avatar_url')
          .eq('username', username)
          .maybeSingle()
          .timeout(const Duration(seconds: 6));

      if (res == null) {
        debugPrint('DeepLink: профиль @$username не найден');
        _showSnack('Профиль @$username не найден');
        return;
      }

      final userId = res['id'] as String;
      final myId = supabase.auth.currentUser?.id;

      if (myId == userId) {
        debugPrint('DeepLink: это мой профиль');
        _showSnack('Это ваш профиль');
        return;
      }

      // Пытаемся создать/получить direct-чат через RPC
      String? chatId;
      try {
        final rpcRes = await supabase.rpc(
          'find_or_create_direct_chat',
          params: {'p_user_id': userId},
        );
        chatId = rpcRes?.toString();
      } catch (e) {
        debugPrint('DeepLink: RPC find_or_create_direct_chat не сработал: $e');
      }

      if (chatId == null || chatId.isEmpty) {
        // RPC нет — просто покажем карточку профиля
        _showSnack('Найден профиль: @$username (открытие чата в разработке)');
        return;
      }

      final title = (res['full_name'] as String?) ?? '@$username';
      final avatar = res['avatar_url'] as String?;

      if (onOpenChat != null) {
        onOpenChat!(chatId, title, avatar, userId);
      } else {
        debugPrint('DeepLink: onOpenChat не зарегистрирован');
        _showSnack('Открытие чата: $title');
      }
    } catch (e) {
      debugPrint('DeepLink: ошибка открытия профиля @$username: $e');
      _showSnack('Не удалось открыть профиль @$username');
    }
  }

  static void _openChatById(String chatId) {
    if (onOpenChat != null) {
      onOpenChat!(chatId, 'Чат', null, null);
    } else {
      debugPrint('DeepLink: onOpenChat не зарегистрирован, chat=$chatId');
    }
  }

  static void _showSnack(String msg) {
    final ctx = navigatorKey.currentContext;
    if (ctx == null) return;
    ScaffoldMessenger.maybeOf(ctx)?.showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }
}