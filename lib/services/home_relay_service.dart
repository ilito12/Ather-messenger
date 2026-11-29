import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'package:ather_messenger/constants/env.dart';

/// Зеркалирование исходящих сообщений на домашний Supabase (LAN),
/// пока облако недоступно.
///
/// Это НЕ замена основного бэкенда: локальная SQLite-очередь остаётся
/// источником истины, а домашний сервер — временным хранилищем копии.
/// Когда облако оживает, `OfflineQueueService` выгружает очередь в облако
/// (upsert по тому же `id`, поэтому дублей не будет).
///
/// Контент уже зашифрован E2EE-ключом, производным от `chat_id`,
/// поэтому его можно безопасно переслать и позже поднять в облако как есть.
class HomeRelayService {
  HomeRelayService._();

  static final HomeRelayService instance = HomeRelayService._();

  final http.Client _client = http.Client();

  static const Duration _timeout = Duration(seconds: 8);

  bool get isConfigured =>
      Env.homeRelayUrl.isNotEmpty &&
      Env.homeRelayAnonKey.isNotEmpty &&
      Env.homeRelayToken.isNotEmpty;

  Uri _rpc(String name) {
    final base = Env.homeRelayUrl.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base/rest/v1/rpc/$name');
  }

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'apikey': Env.homeRelayAnonKey,
      };

  Future<bool> push({
    required String id,
    required String chatId,
    required String senderId,
    required String content,
    String type = 'text',
    String? replyTo,
    String? createdAt,
  }) async {
    if (!isConfigured) return false;

    try {
      final res = await _client
          .post(
            _rpc('relay_push'),
            headers: _headers,
            body: jsonEncode({
              'p_token': Env.homeRelayToken,
              'p_client_msg_id': id,
              'p_chat_id': chatId,
              'p_sender_id': senderId,
              'p_content': content,
              'p_type': type,
              'p_created_at':
                  createdAt ?? DateTime.now().toUtc().toIso8601String(),
              'p_reply_to': replyTo,
            }),
          )
          .timeout(_timeout);

      final ok = res.statusCode >= 200 && res.statusCode < 300;
      if (!ok) {
        debugPrint('SYS// RELAY: push HTTP ${res.statusCode} ${res.body}');
      }
      return ok;
    } catch (e) {
      debugPrint('SYS// RELAY: push error: $e');
      return false;
    }
  }

  /// Забирает копии сообщений, накопленные на домашнем сервере.
  /// Используется при восстановлении облака или на втором устройстве.
  Future<List<Map<String, dynamic>>> pullMessages({
    required String chatId,
    String? since,
    int limit = 100,
  }) async {
    if (!isConfigured) return const [];

    try {
      final res = await _client
          .post(
            _rpc('relay_pull'),
            headers: _headers,
            body: jsonEncode({
              'p_token': Env.homeRelayToken,
              'p_chat_id': chatId,
              'p_since': since,
              'p_limit': limit.clamp(1, 500),
            }),
          )
          .timeout(_timeout);

      if (res.statusCode < 200 || res.statusCode >= 300) {
        debugPrint('SYS// RELAY: pull HTTP ${res.statusCode} ${res.body}');
        return const [];
      }

      final decoded = jsonDecode(res.body);
      if (decoded is List) {
        return decoded.whereType<Map>().map((e) {
          return Map<String, dynamic>.from(e);
        }).toList();
      }
      return const [];
    } catch (e) {
      debugPrint('SYS// RELAY: pull error: $e');
      return const [];
    }
  }

  /// Профиль пользователя из домашнего зеркала.
  Future<Map<String, dynamic>?> getProfile(String userId) async {
    if (!isConfigured || userId.isEmpty) return null;

    try {
      final res = await _client
          .post(
            _rpc('relay_profile'),
            headers: _headers,
            body: jsonEncode({
              'p_token': Env.homeRelayToken,
              'p_user_id': userId,
            }),
          )
          .timeout(_timeout);

      if (res.statusCode < 200 || res.statusCode >= 300) {
        debugPrint('SYS// RELAY: profile HTTP ${res.statusCode}');
        return null;
      }

      final decoded = jsonDecode(res.body);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
      if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
        return Map<String, dynamic>.from(decoded.first as Map);
      }
      return null;
    } catch (e) {
      debugPrint('SYS// RELAY: profile error: $e');
      return null;
    }
  }

  /// Отметить чат прочитанным на домашнем сервере.
  Future<bool> markChatRead({
    required String chatId,
    required String userId,
  }) async {
    if (!isConfigured) return false;

    try {
      final res = await _client
          .post(
            _rpc('relay_mark_read'),
            headers: _headers,
            body: jsonEncode({
              'p_token': Env.homeRelayToken,
              'p_chat_id': chatId,
              'p_user_id': userId,
            }),
          )
          .timeout(_timeout);
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (e) {
      debugPrint('SYS// RELAY: markRead error: $e');
      return false;
    }
  }
}
