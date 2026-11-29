import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Управление impersonation — вход под другим юзером.
///
/// Как работает:
///   1. Админ (root) жмёт «Войти как» → вызов Edge Function `admin-action`.
///   2. Сервер генерит magic-link OTP для таргета (service_role).
///   3. Клиент сохраняет текущий refresh-токен админа в Prefs
///      и делает `verifyOTP` → сессия становится таргетной.
///   4. Появляется красный баннер.
///   5. При выходе — `signOut` + `setSession(saved refresh)` → снова админ.
///
/// Если приложение было закрыто во время impersonation —
/// при следующем старте `checkRestore()` возвращает исходную сессию админа.
class ImpersonationService {
  static final _supabase = Supabase.instance.client;

  static final ValueNotifier<ImpersonationState?> state =
  ValueNotifier<ImpersonationState?>(null);

  static bool get isActive => state.value != null;

  static const _kSavedRefresh = 'imp_saved_refresh';
  static const _kSavedAccess = 'imp_saved_access';
  static const _kTargetId = 'imp_target_id';
  static const _kTargetEmail = 'imp_target_email';

  /// Возвращает `null` при успехе или строку с ошибкой.
  static Future<String?> start(String targetUserId) async {
    if (isActive) return 'Impersonation уже активна';

    try {
      final cur = _supabase.auth.currentSession;
      if (cur == null) return 'Нет активной сессии';
      final savedRefresh = cur.refreshToken;
      if (savedRefresh == null || savedRefresh.isEmpty) {
        return 'Нет refresh-токена';
      }

      // 1. Запрос к Edge Function
      final res = await _supabase.functions.invoke(
        'admin-action',
        body: {
          'action': 'impersonate_user',
          'payload': {'user_id': targetUserId},
        },
      );

      final data = res.data;
      if (data is! Map) return 'Некорректный ответ сервера';
      if (data['error'] != null) return data['error'].toString();

      final email = data['email']?.toString();
      final emailOtp = data['email_otp']?.toString();
      if (email == null || emailOtp == null) {
        return 'Сервер не вернул OTP';
      }

      // 2. Сохраняем сессию админа (переживёт рестарт)
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kSavedRefresh, savedRefresh);
      await prefs.setString(_kSavedAccess, cur.accessToken);
      await prefs.setString(_kTargetId, targetUserId);
      await prefs.setString(_kTargetEmail, email);

      // 3. Свапаем на target
      await _supabase.auth.verifyOTP(
        type: OtpType.magiclink,
        email: email,
        token: emailOtp,
      );

      // 4. Включаем баннер
      state.value = ImpersonationState(
        targetUserId: targetUserId,
        targetEmail: email,
        savedRefreshToken: savedRefresh,
      );

      return null;
    } catch (e) {
      debugPrint('SYS// IMP: start error: $e');
      await _clearPrefs();
      return e.toString();
    }
  }

  /// Возвращает `null` при успехе или строку с ошибкой.
  static Future<String?> stop() async {
    final s = state.value;
    if (s == null) return null;

    try {
      await _supabase.auth.signOut();
      await _supabase.auth.setSession(s.savedRefreshToken);
      state.value = null;
      await _clearPrefs();
      return null;
    } catch (e) {
      debugPrint('SYS// IMP: stop error: $e');
      try {
        await _supabase.auth.signOut();
      } catch (_) {}
      state.value = null;
      await _clearPrefs();
      return e.toString();
    }
  }

  /// Вызывается в `main()` до `runApp`.
  /// Если приложение было закрыто во время impersonation —
  /// возвращаем исходную сессию админа.
  static Future<void> checkRestore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_kSavedRefresh);
      if (saved == null || saved.isEmpty) return;

      debugPrint('SYS// IMP: restoring admin session after crash');
      try {
        await _supabase.auth.setSession(saved);
      } catch (e) {
        debugPrint('SYS// IMP: restore failed: $e');
        try {
          await _supabase.auth.signOut();
        } catch (_) {}
      }
      await _clearPrefs();
      state.value = null;
    } catch (e) {
      debugPrint('SYS// IMP: checkRestore error: $e');
    }
  }

  static Future<void> _clearPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_kSavedRefresh);
      await prefs.remove(_kSavedAccess);
      await prefs.remove(_kTargetId);
      await prefs.remove(_kTargetEmail);
    } catch (_) {}
  }
}

class ImpersonationState {
  final String targetUserId;
  final String targetEmail;
  final String savedRefreshToken;

  ImpersonationState({
    required this.targetUserId,
    required this.targetEmail,
    required this.savedRefreshToken,
  });
}