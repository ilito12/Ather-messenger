// SYS//: проверка бана пользователя.
//
// Источник истины — `user_roles.is_banned/ban_reason/ban_until`, плюс
// отдельная таблица `user_bans` (история банов, is_forever/expires_at).
// RLS на обеих таблицах разрешает пользователю читать свою запись
// (user_roles_select_own_or_admin / ub_select_self_or_admin), поэтому
// причина бана доступна самому забаненному без service-ключа.
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class BanInfo {
  final String reason;
  final DateTime? until; // null → бессрочно
  final String source; // 'user_roles' | 'user_bans'

  const BanInfo({required this.reason, this.until, required this.source});

  bool get forever => until == null;

  /// Осталось ли ещё действие бана на текущий момент.
  bool get isActive {
    final deadline = until;
    return deadline == null || deadline.isAfter(DateTime.now());
  }
}

class BanService {
  BanService._();

  static SupabaseClient get _db => Supabase.instance.client;

  /// Активный бан текущего (или указанного) пользователя.
  ///
  /// Никогда не бросает: при сетевой ошибке возвращает `null`, чтобы вход
  /// не превращался в чёрный экран. Проверка повторится в фоне.
  static Future<BanInfo?> currentBan({String? userId}) async {
    final uid = userId ?? _db.auth.currentUser?.id;
    if (uid == null) return null;

    // 1. Быстрый путь: флаг в user_roles.
    try {
      final role = await _db
          .from('user_roles')
          .select('is_banned, ban_reason, ban_until')
          .eq('user_id', uid)
          .maybeSingle()
          .timeout(const Duration(seconds: 6));

      final info = fromRoleRow(
        role == null ? null : Map<String, dynamic>.from(role),
      );
      if (info != null) {
        if (info.isActive) return info;
        // SYS//: просроченный флаг не блокирует; чистит его сервер/админ.
        debugPrint('SYS// BAN: expired user_roles flag ignored');
      }
    } catch (e) {
      debugPrint('SYS// BAN: user_roles check failed: $e');
    }

    // 2. История банов (включая is_forever).
    try {
      final rows = await _db
          .from('user_bans')
          .select('reason, expires_at, is_forever, revoked_at, created_at')
          .eq('user_id', uid)
          .isFilter('revoked_at', null)
          .order('created_at', ascending: false)
          .limit(1)
          .timeout(const Duration(seconds: 6));

      final row = (rows as List).isNotEmpty
          ? Map<String, dynamic>.from(rows.first as Map)
          : null;
      final info = fromBanRow(row);
      if (info != null && info.isActive) return info;
    } catch (e) {
      debugPrint('SYS// BAN: user_bans check failed: $e');
    }

    return null;
  }

  /// Разбор строки `user_roles`. Возвращает `null`, если флага бана нет.
  static BanInfo? fromRoleRow(Map<String, dynamic>? row) {
    if (row == null || row['is_banned'] != true) return null;
    final reason = row['ban_reason']?.toString().trim() ?? '';
    return BanInfo(
      reason: reason.isNotEmpty ? reason : _defaultReason,
      until: DateTime.tryParse(row['ban_until']?.toString() ?? ''),
      source: 'user_roles',
    );
  }

  /// Разбор строки `user_bans`.
  static BanInfo? fromBanRow(Map<String, dynamic>? row) {
    if (row == null) return null;
    final forever = row['is_forever'] == true;
    final reason = row['reason']?.toString().trim() ?? '';
    return BanInfo(
      reason: reason.isNotEmpty ? reason : _defaultReason,
      until: forever
          ? null
          : DateTime.tryParse(row['expires_at']?.toString() ?? ''),
      source: 'user_bans',
    );
  }

  static const String _defaultReason = 'Нарушение правил сообщества Ather';
}