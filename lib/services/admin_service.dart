import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/utils/safe_parse.dart';

class AdminService {
  static final AdminService _instance = AdminService._internal();
  factory AdminService() => _instance;
  AdminService._internal();

  final SupabaseClient _supabase = Supabase.instance.client;

  AdminRole? _cachedRole;
  AdminPermissions? _cachedPermissions;
  static const _prefsRoleKey = 'admin_cached_role';

  AdminRole get role => _cachedRole ?? AdminRole.unknown;
  AdminPermissions get permissions => _cachedPermissions ?? AdminPermissions.none;
  bool get isAdmin => role.isAdmin;
  bool get isRoot => role.isRoot;

  // ═══════════════ EDGE FUNCTION HELPER ═══════════════

  /// Returns a fresh JWT (refreshing when it is about to expire).
  ///
  /// Edge Functions reject requests without an explicit
  /// `Authorization: Bearer <jwt>` header, even when the SDK has a session.
  Future<String?> _accessToken() async {
    var session = _supabase.auth.currentSession;
    if (session == null) return null;

    if (session.isExpired) {
      try {
        final refreshed = await _supabase.auth.refreshSession();
        session = refreshed.session ?? _supabase.auth.currentSession;
      } catch (e) {
        debugPrint('SYS// ADMIN: refreshSession error: $e');
      }
    }

    return session?.accessToken;
  }

  Future<Map<String, dynamic>> _invoke(String action, Map<String, dynamic> params) async {
    try {
      final token = await _accessToken();
      if (token == null) {
        throw AdminException('Сессия истекла. Войдите заново.');
      }

      final res = await _supabase.functions
          .invoke(
            'admin-action',
            headers: {'Authorization': 'Bearer $token'},
            body: {'action': action, ...params},
          )
          .timeout(const Duration(seconds: 25));

      final data = asMap(res.data);
      if (data != null && data['error'] != null) {
        throw AdminException(errorOf(data));
      }
      return data ?? {'ok': true};
    } on TimeoutException {
      throw AdminException('Сервер не ответил вовремя. Повторите попытку.');
    } on FunctionException catch (e) {
      // details может быть Map, String, байтами или null — индексировать
      // напрямую нельзя (NoSuchMethodError: Class 'StateError' ...).
      final details = asMap(e.details);
      var msg = errorOf(e.details, fallback: 'Ошибка сервера: ${e.status}');
      if (details != null) {
        final extra = details['details'] ?? details['hint'] ?? details['code'];
        if (extra != null && extra.toString().trim().isNotEmpty) {
          msg = '$msg\n${extra.toString()}';
        }
      }
      throw AdminException(msg);
    } catch (e) {
      if (e is AdminException) rethrow;
      throw AdminException('Сеть: $e');
    }
  }

  // ═══════════════ СИСТЕМА / МЕТРИКИ / ФЛАГИ ═══════════════

  Future<Map<String, dynamic>> getMetrics() async {
    try {
      return await _invoke('get_metrics', {});
    } catch (e) {
      // A failed metrics call must never leave the dashboard spinning.
      debugPrint('SYS// ADMIN: getMetrics error: $e');
      return <String, dynamic>{};
    }
  }

  /// Seven-day message/user activity for the dashboard chart.
  Future<List<Map<String, dynamic>>> getActivity({int days = 7}) async {
    try {
      final res = await _invoke('get_activity', {'days': days});
      final raw = res['points'];
      if (raw is List) {
        return raw
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (e) {
      debugPrint('SYS// ADMIN: getActivity error: $e');
    }
    return const [];
  }

  /// Home-server liveness from the bot heartbeat (90 s freshness window).
  Future<Map<String, dynamic>> getServerStatus() async {
    try {
      return await _invoke('get_server_status', {});
    } catch (e) {
      debugPrint('SYS// ADMIN: getServerStatus error: $e');
      return {'ok': false, 'online': false, 'heartbeat': null};
    }
  }

  /// Queues a backup on the home server. The bot picks it up within ~15 s.
  Future<Map<String, dynamic>?> requestBackup() async {
    final res = await _invoke('request_backup', {});
    final job = res['job'];
    return job is Map ? Map<String, dynamic>.from(job) : null;
  }

  Future<Map<String, dynamic>?> getJob(String jobId) async {
    try {
      final res = await _invoke('get_job', {'job_id': jobId});
      final job = res['job'];
      return job is Map ? Map<String, dynamic>.from(job) : null;
    } catch (e) {
      debugPrint('SYS// ADMIN: getJob error: $e');
      return null;
    }
  }

  Future<Map<String, dynamic>?> getLastBackup() async {
    try {
      final res = await _invoke('get_last_backup', {});
      final job = res['job'];
      return job is Map ? Map<String, dynamic>.from(job) : null;
    } catch (e) {
      debugPrint('SYS// ADMIN: getLastBackup error: $e');
      return null;
    }
  }

  Future<List<Map<String, dynamic>>> getFeatureFlags() async {
    final res = await _invoke('get_feature_flags', {});
    final raw = res['feature_flags'] ?? res['flags'];
    if (raw is List) {
      return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    }
    return const [];
  }

  Future<void> toggleFeatureFlag({required String key, required bool value}) async {
    await _invoke('set_feature_flag', {'key': key, 'value': value});
  }

  Future<dynamic> invokeAction({required String action, Map<String, dynamic>? payload}) async {
    return await _invoke(action, payload ?? {});
  }

  // ═══════════════ РОЛЬ / ПРАВА ═══════════════

  Future<AdminRole> getMyRole({bool forceRefresh = false}) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return AdminRole.unknown;

    if (!forceRefresh && _cachedRole != null) return _cachedRole!;

    if (!forceRefresh && _cachedRole == null) {
      final p = await SharedPreferences.getInstance();
      final code = p.getString(_prefsRoleKey);
      if (code != null) _cachedRole = AdminRoleX.fromCode(code);
    }

    try {
      final res = await _supabase.from('user_roles').select('role').eq('user_id', uid).maybeSingle().timeout(const Duration(seconds: 6));
      final newRole = AdminRoleX.fromCode(res?['role']?.toString());
      _cachedRole = newRole;
      final p = await SharedPreferences.getInstance();
      await p.setString(_prefsRoleKey, newRole.code);
      return newRole;
    } catch (e) {
      debugPrint('SYS// ADMIN: getMyRole error: $e');
      return _cachedRole ?? AdminRole.unknown;
    }
  }

  Future<AdminPermissions> getMyPermissions({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedPermissions != null) return _cachedPermissions!;
    await getMyRole(forceRefresh: forceRefresh);

    if (role.isRoot) {
      _cachedPermissions = AdminPermissions.root;
      return _cachedPermissions!;
    }

    try {
      final res = await _supabase.from('admin_permissions').select().eq('role', role.code).maybeSingle().timeout(const Duration(seconds: 6));
      if (res == null) return AdminPermissions.none;
      _cachedPermissions = AdminPermissions.fromMap(Map<String, dynamic>.from(res));
      return _cachedPermissions!;
    } catch (e) {
      debugPrint('SYS// ADMIN: getMyPermissions error: $e');
      return AdminPermissions.none;
    }
  }

  Future<void> refreshCache() async {
    _cachedRole = null;
    _cachedPermissions = null;
    await getMyRole(forceRefresh: true);
    await getMyPermissions(forceRefresh: true);
  }

  // ═══════════════ ПОИСК ЮЗЕРОВ ═══════════════

  Future<List<Map<String, dynamic>>> searchUsers(String query, {int limit = 30}) async {
    if (!isAdmin) return [];
    final q = query.trim();
    try {
      PostgrestFilterBuilder<List<Map<String, dynamic>>> req = _supabase.from('profiles').select('id, username, full_name, avatar_url, phone, phone_number, bio');
      if (q.isNotEmpty) {
        final clean = q.replaceAll('@', '').trim();
        if (clean.isNotEmpty) req = req.or('username.ilike.%$clean%,full_name.ilike.%$clean%,phone.ilike.%$clean%,phone_number.ilike.%$clean%');
      }
      final res = await req.limit(limit);
      final list = List<Map<String, dynamic>>.from(res);
      if (list.isEmpty) return list;
      final ids = list.map((e) => e['id'].toString()).toList();
      final rolesRes = await _supabase.from('user_roles').select('user_id, role, is_premium, is_banned, ban_until, ban_reason').inFilter('user_id', ids);
      final Map<String, Map<String, dynamic>> rolesMap = {};
      for (var r in rolesRes) { rolesMap[r['user_id'].toString()] = Map<String, dynamic>.from(r); }
      for (var u in list) { u.addAll(rolesMap[u['id'].toString()] ?? {}); }
      return list;
    } catch (e) {
      debugPrint('SYS// ADMIN: searchUsers error: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> getUserProfile(String userId) async {
    try {
      final res = await _supabase.from('profiles').select().eq('id', userId).maybeSingle();
      return res == null ? null : Map<String, dynamic>.from(res);
    } catch (e) {
      debugPrint('SYS// ADMIN: getUserProfile error: $e');
      return null;
    }
  }

  // ═══════════════ БАН ═══════════════

  Future<void> banUser({required String userId, Duration? duration, required String reason, String banType = 'global', String? chatId}) async {
    if (!isAdmin) throw AdminException('Нет прав');
    if (reason.trim().isEmpty) throw AdminException('Укажите причину');
    final until = duration != null ? DateTime.now().add(duration).toUtc().toIso8601String() : null;
    await _invoke('ban_user', {'user_id': userId, 'reason': reason, 'until': until, 'days': duration?.inDays, 'ban_type': banType, 'chat_id': chatId});
  }

  Future<void> unbanUser(String userId, {String? chatId}) async {
    if (!isAdmin) throw AdminException('Нет прав');
    await _invoke('unban_user', {'user_id': userId, 'chat_id': chatId});
  }

  // ═══════════════ РОЛИ ═══════════════

  Future<void> assignRole(String userId, AdminRole newRole) async {
    if (!isRoot) throw AdminException('Только root назначает роли');
    await _invoke('assign_role', {'user_id': userId, 'new_role': newRole.code, 'role': newRole.code});
  }

  Future<Map<String, dynamic>> setUserRole({required String targetUserId, required String newRole}) async {
    return await _invoke('set_user_role', {'target_id': targetUserId, 'new_role': newRole});
  }

  Future<List<Map<String, dynamic>>> getAllRoles() async {
    if (!isAdmin) return [];
    try {
      final res = await _invoke('get_roles', {});
      final raw = res['data'];
      if (raw is List) {
        return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
      }
      return const [];
    } catch (e) {
      debugPrint('SYS// ADMIN: getAllRoles error: $e');
      return [];
    }
  }

  Future<void> givePremium(String userId, {int? days, String? planId}) async {
    await _invoke('give_premium', {'user_id': userId, 'days': days, 'plan_id': planId});
  }

  // ═══════════════ ВХОД В ЧАТ / ЧАТЫ ═══════════════

  Future<void> joinChatAsAdmin(String chatId) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) throw AdminException('Не авторизован');
    await _invoke('join_chat', {'chat_id': chatId, 'user_id': uid, 'role': 'admin'});
  }

  Future<List<Map<String, dynamic>>> listAllChats({int limit = 100, int offset = 0, String query = ''}) async {
    if (!isAdmin) return [];
    try {
      var req = _supabase.from('chats').select('id, type, title, name, avatar_url, created_by, created_at');
      if (query.trim().isNotEmpty) {
        final q = query.trim();
        req = req.or('name.ilike.%$q%,title.ilike.%$q%');
      }
      final res = await req.order('created_at', ascending: false).range(offset, offset + limit - 1);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// ADMIN: listAllChats error: $e');
      return [];
    }
  }

  Future<void> deleteChatByAdmin(String chatId, {bool hard = true}) async {
    await _invoke('delete_chat', {'chat_id': chatId, 'hard': hard});
  }

  // ═══════════════ ПРОМОКОДЫ ═══════════════

  Future<List<Map<String, dynamic>>> listPromocodes() async {
    if (!isAdmin) return [];
    try {
      final res = await _supabase
          .from('promocodes')
          .select()
          .order('created_at', ascending: false)
          .limit(200)
          .timeout(const Duration(seconds: 12));
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// ADMIN: listPromocodes error: $e');
      rethrow;
    }
  }

  Future<void> createPromocode({required String code, required String type, required double value, int? maxUses, DateTime? validUntil}) async {
    String kind;
    int? bonusDays;
    int? discountPercent;
    switch (type) {
      case 'premium_days': kind = 'free_days'; bonusDays = value.toInt(); break;
      case 'discount_percent': kind = 'discount'; discountPercent = value.toInt(); break;
      case 'promo_rub': kind = 'discount'; discountPercent = 100; break;
      default: throw AdminException('Неизвестный тип промокода: $type');
    }
    await _invoke('create_promo', {'code': code, 'kind': kind, 'bonus_days': bonusDays, 'discount_percent': discountPercent, 'max_uses': maxUses, 'valid_until': validUntil?.toUtc().toIso8601String()});
  }

  Future<void> revokePromocode(String id) async {
    if (!isAdmin) throw AdminException('Нет прав');
    await _invoke('revoke_promo', {'promo_id': id});
  }

  // ═══════════════ МОДЕРАЦИЯ / ЖАЛОБЫ ═══════════════

  Future<List<Map<String, dynamic>>> listReports({String status = 'pending', int limit = 100}) async {
    if (!isAdmin) return [];
    try {
      final res = await _invoke('list_reports', {'status': status, 'limit': limit, 'offset': 0});
      final raw = res['data'];
      if (raw is List) return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (e) {
      debugPrint('SYS// ADMIN: listReports RPC failed, fallback: $e');
    }
    try {
      final res = await _supabase
          .from('content_reports')
          .select()
          .eq('status', status)
          .order('created_at', ascending: false)
          .limit(limit)
          .timeout(const Duration(seconds: 12));
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// ADMIN: listReports error: $e');
      return [];
    }
  }

  Future<void> resolveReport({required String reportId, String action = 'ignore', String? reason}) async {
    if (!isAdmin) throw AdminException('Нет прав');
    await _invoke('resolve_report', {
      'report_id': reportId,
      // Не 'action': это имя занято роутером Edge Function.
      'resolution': action,
      'reason': reason,
    });
  }

  Future<Map<String, dynamic>> getUserCard(String userId) async {
    final res = await _invoke('get_user_card', {'user_id': userId});
    final data = res['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return <String, dynamic>{};
  }

  Future<Map<String, dynamic>> impersonate(String userId) async {
    final res = await _invoke('impersonate_user', {'user_id': userId});
    final data = res['data'];
    if (data is Map) return Map<String, dynamic>.from(data);
    return res;
  }

  // ═══════════════ ЛОГИ ═══════════════

  Future<List<Map<String, dynamic>>> listLogs({int limit = 200, String? action}) async {
    final perms = await getMyPermissions();
    if (!perms.canViewLogs && !isRoot) return [];
    try {
      var req = _supabase.from('moderation_log').select('id, action, target_user, moderator_id, chat_id, message_id, details, created_at');
      if (action != null && action.isNotEmpty) req = req.eq('action', action);
      final res = await req.order('created_at', ascending: false).limit(limit);
      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// ADMIN: listLogs error: $e');
      return [];
    }
  }

  Future<void> logAction(String action, {String? targetUser, String? chatId, String? messageId, Map<String, dynamic>? details}) async {
    debugPrint('SYS// ADMIN: logAction($action) — now server-side');
  }

  // ═══════════════ РАССЫЛКА / БАН-ИСТОРИЯ ═══════════════

  Future<void> sendBroadcast(String message, {String title = 'Системное сообщение', String? body}) async {
    if (!isRoot) throw AdminException('Только root может рассылать');
    await _invoke('broadcast', {'title': title, 'message': message, 'body': body ?? message});
  }

  Future<List<BanRecord>> getUserBanHistory(String userId) async {
    if (!isAdmin) return [];
    try {
      final res = await _supabase.from('bans').select().eq('user_id', userId).order('starts_at', ascending: false).limit(50);
      return (res as List).map((e) => BanRecord.fromMap(Map<String, dynamic>.from(e))).toList();
    } catch (e) {
      debugPrint('SYS// ADMIN: getUserBanHistory error: $e');
      return [];
    }
  }

  Future<Map<String, dynamic>?> getUserRoleData(String userId) async {
    try {
      final res = await _supabase.from('user_roles').select().eq('user_id', userId).maybeSingle();
      return res == null ? null : Map<String, dynamic>.from(res);
    } catch (_) {
      return null;
    }
  }
}