import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Сервис работы с чатами/каналами: создание публичных, поиск, присоединение,
/// выход, поиск профилей.
class ChatService {
  final SupabaseClient _supabase;

  ChatService({SupabaseClient? client})
      : _supabase = client ?? Supabase.instance.client;

  // ═══════════════════════════════════════════════════════════════════
  // СОЗДАНИЕ ПУБЛИЧНОГО ЧАТА/КАНАЛА
  // ═══════════════════════════════════════════════════════════════════
  Future<String> createPublicChat({
    required String type, // 'group' | 'channel'
    required String title,
    required String username,
    String? description,
    bool isPublic = true,
  }) async {
    final cleanedTitle = title.trim();
    if (cleanedTitle.length < 3 || cleanedTitle.length > 60) {
      throw const _ChatException('invalid_title',
          'Название должно быть от 3 до 60 символов');
    }

    final cleanedUsername = username.trim().toLowerCase().replaceAll('@', '');
    if (!RegExp(r'^[a-zA-Z0-9_\.]{4,32}$').hasMatch(cleanedUsername)) {
      throw const _ChatException('invalid_username',
          'Username: 4–32 символа, только a-z, 0-9, _ и .');
    }

    try {
      final res = await _supabase.rpc('create_public_chat', params: {
        'p_type': type,
        'p_title': cleanedTitle,
        'p_username': cleanedUsername,
        'p_description': description?.trim(),
        'p_is_public': isPublic,
      }).timeout(const Duration(seconds: 8));

      final chatId = res?.toString();
      if (chatId == null || chatId.isEmpty) {
        throw const _ChatException('unknown', 'Сервер вернул пустой id');
      }
      return chatId;
    } on PostgrestException catch (e) {
      debugPrint('SYS//: createPublicChat PG error: ${e.message} / ${e.details}');
      // ✅ FIX: e.details — Object?, нельзя конкатенировать с String
      final msg = '${e.message} ${e.details ?? ''}'.toLowerCase();
      if (msg.contains('username_taken')) {
        throw const _ChatException('username_taken', 'Username уже занят');
      }
      if (msg.contains('username_reserved')) {
        throw const _ChatException(
            'username_reserved', 'Этот username зарезервирован');
      }
      if (msg.contains('invalid_title')) {
        throw const _ChatException('invalid_title', 'Некорректное название');
      }
      if (msg.contains('invalid_type')) {
        throw const _ChatException('invalid_type', 'Некорректный тип');
      }
      rethrow;
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // ПОИСК ПУБЛИЧНЫХ ЧАТОВ
  // ═══════════════════════════════════════════════════════════════════
  Future<List<Map<String, dynamic>>> searchPublicChats({
    String query = '',
    int limit = 30,
  }) async {
    final res = await _supabase.rpc('search_public_chats', params: {
      'p_query': query,
      'p_limit': limit,
    }).timeout(const Duration(seconds: 8));

    return List<Map<String, dynamic>>.from(res as List);
  }

  Future<bool> isChatUsernameAvailable(String username) async {
    final u = username.trim().toLowerCase().replaceAll('@', '');
    if (u.length < 4) return false;
    try {
      final res = await _supabase.rpc('search_public_chats', params: {
        'p_query': u,
        'p_limit': 5,
      });
      final list = List<Map<String, dynamic>>.from(res as List);
      return !list.any(
              (c) => (c['username'] ?? '').toString().toLowerCase() == u);
    } catch (e) {
      debugPrint('SYS//: isChatUsernameAvailable error: $e');
      return true;
    }
  }

  // ═══════════════════════════════════════════════════════════════════
  // ПРИСОЕДИНИТЬСЯ / ВЫЙТИ
  // ═══════════════════════════════════════════════════════════════════
  Future<bool> joinPublicChat(String chatId) async {
    try {
      final res = await _supabase.rpc('join_public_chat', params: {
        'p_chat_id': chatId,
      }).timeout(const Duration(seconds: 8));

      if (res is Map) {
        return (res['already'] == true) ? false : true;
      }
      return true;
    } on PostgrestException catch (e) {
      final msg = '${e.message} ${e.details ?? ''}'.toLowerCase();
      if (msg.contains('banned')) {
        throw const _ChatException('banned', 'Вы забанены в этом чате');
      }
      if (msg.contains('not_public')) {
        throw const _ChatException('not_public', 'Чат не публичный');
      }
      rethrow;
    }
  }

  Future<void> leaveChat(String chatId) async {
    await _supabase.rpc('leave_chat', params: {
      'p_chat_id': chatId,
    }).timeout(const Duration(seconds: 8));
  }

  // ═══════════════════════════════════════════════════════════════════
  // ПОИСК ПРОФИЛЯ
  // ═══════════════════════════════════════════════════════════════════
  Future<Map<String, dynamic>?> findProfile(String query) async {
    final q = query.trim();
    if (q.isEmpty) return null;

    final res = await _supabase.rpc('find_profile', params: {
      'p_query': q,
    }).timeout(const Duration(seconds: 6));

    if (res is List && res.isNotEmpty) {
      return Map<String, dynamic>.from(res.first);
    }
    return null;
  }

  // ═══════════════════════════════════════════════════════════════════
  // РОЛЬ В ЧАТЕ
  // ═══════════════════════════════════════════════════════════════════
  Future<String?> getMyRole(String chatId) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return null;
    try {
      final row = await _supabase
          .from('chat_participants')
          .select('role')
          .eq('chat_id', chatId)
          .eq('user_id', uid)
          .maybeSingle();
      return row?['role']?.toString();
    } catch (_) {
      return null;
    }
  }

  Future<void> setSlowMode(String chatId, int seconds) async {
    await _supabase
        .from('chats')
        .update({'slow_mode_sec': seconds})
        .eq('id', chatId)
        .timeout(const Duration(seconds: 6));
  }

  Future<void> updateChatMeta({
    required String chatId,
    String? title,
    String? description,
    String? avatarUrl,
  }) async {
    final patch = <String, dynamic>{};
    if (title != null) {
      patch['title'] = title;
      patch['name'] = title;
    }
    if (description != null) patch['description'] = description;
    if (avatarUrl != null) patch['avatar_url'] = avatarUrl;

    if (patch.isEmpty) return;

    await _supabase
        .from('chats')
        .update(patch)
        .eq('id', chatId)
        .timeout(const Duration(seconds: 6));
  }
}

class _ChatException implements Exception {
  final String code;
  final String message;
  const _ChatException(this.code, this.message);
  @override
  String toString() => message;
}

class ChatException implements Exception {
  final String code;
  final String message;
  ChatException(this.code, this.message);
  @override
  String toString() => message;
}