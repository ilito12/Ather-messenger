import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/services/secure_storage_service.dart';

class AccountManager {
  static final AccountManager _instance = AccountManager._internal();
  factory AccountManager() => _instance;
  AccountManager._internal();

  static const String _accountsKey = 'ather_saved_accounts_v1';
  static const String _activeIdKey = 'ather_active_account_id';

  List<Map<String, dynamic>> _accounts = [];
  List<Map<String, dynamic>> get accounts => _accounts;

  String? _activeUserId;
  String? get activeUserId => _activeUserId;

  final _secureStorage = SecureStorageService();

  Future<void> init() async {
    try {
      final raw = await _secureStorage.read(_accountsKey);
      if (raw != null && raw.isNotEmpty) {
        final list = jsonDecode(raw) as List;
        _accounts = list.map((e) => Map<String, dynamic>.from(e)).toList();
      }
      _activeUserId = await _secureStorage.read(_activeIdKey);
    } catch (e) {
      debugPrint('SYS// ACCOUNT: init error: $e');
    }
  }

  Future<void> saveCurrentSession() async {
    final user = Supabase.instance.client.auth.currentUser;
    final session = Supabase.instance.client.auth.currentSession;
    if (user == null || session == null) return;

    String? username;
    String? avatarUrl;
    String? phone;
    try {
      final profile = await Supabase.instance.client
          .from('profiles')
          .select('username, avatar_url, user_number, phone_number')
          .eq('id', user.id)
          .maybeSingle();
      username = profile?['username']?.toString();
      avatarUrl = profile?['avatar_url']?.toString();
      phone = (profile?['phone_number'] ?? profile?['user_number'])?.toString();
    } catch (_) {
      // SYS//: профиль может быть недоступен — аккаунт всё равно сохраняем.
    }

    final accountData = {
      'id': user.id,
      'email': user.email,
      'username': username,
      'avatar_url': avatarUrl,
      'phone': _normalizePhone(phone) ?? _normalizePhone(user.phone),
      'refresh_token': session.refreshToken,
      // SYS//: способ входа — нужен, чтобы на экране логина показать
      // «Google» или «Email» и не просить пароль у Google-аккаунта.
      'auth_provider': _providerOf(user),
    };

    final idx = _accounts.indexWhere((a) => a['id'] == user.id);
    if (idx != -1) {
      _accounts[idx] = accountData;
    } else {
      // SYS//: один номер/email = один аккаунт. Если тот же телефон или email
      // уже сохранён под другим id, старую запись убираем (это тот же человек).
      final dupPhone = accountData['phone'];
      final dupEmail = accountData['email']?.toString().toLowerCase();
      _accounts.removeWhere((a) {
        if (a['id'] == user.id) return false;
        final samePhone = dupPhone != null &&
            _normalizePhone(a['phone']?.toString()) == dupPhone;
        final sameEmail = dupEmail != null &&
            dupEmail.isNotEmpty &&
            a['email']?.toString().toLowerCase() == dupEmail;
        return samePhone || sameEmail;
      });
      _accounts.add(accountData);
    }

    _activeUserId = user.id;

    await _secureStorage.write(_accountsKey, jsonEncode(_accounts));
    if (_activeUserId != null) {
      await _secureStorage.write(_activeIdKey, _activeUserId!);
    }

    debugPrint('SYS// ACCOUNT: Saved session for ${user.email}');
  }

  Future<bool> switchAccount(String userId) async {
    final target = _accounts.firstWhere(
          (a) => a['id'] == userId,
      orElse: () => {},
    );

    if (target.isEmpty) {
      debugPrint('SYS// ACCOUNT: Account $userId not found');
      return false;
    }

    final refreshToken = target['refresh_token'] as String?;
    if (refreshToken == null) {
      debugPrint('SYS// ACCOUNT: No refresh token for $userId');
      return false;
    }

    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      await Supabase.instance.client.auth.setSession(refreshToken);

      _activeUserId = userId;
      await _secureStorage.write(_activeIdKey, _activeUserId!);

      await saveCurrentSession();
      return true;
    } catch (e) {
      debugPrint('SYS// ACCOUNT: switch error: $e');
      return false;
    }
  }

  /// SYS//: тихий вход по сохранённому refresh token (Google/Email).
  /// Аналог `signInSilently()` из google_sign_in, но через Supabase-сессию:
  /// не требует пакета и не показывает окно. `false` — нужен обычный вход.
  Future<bool> signInSilently(String userId) async {
    final target = _accounts.firstWhere(
      (a) => a['id'] == userId,
      orElse: () => <String, dynamic>{},
    );
    final refreshToken = target['refresh_token'] as String?;
    if (refreshToken == null || refreshToken.isEmpty) return false;

    try {
      await Supabase.instance.client.auth.signOut(scope: SignOutScope.local);
      final res = await Supabase.instance.client.auth
          .setSession(refreshToken)
          .timeout(const Duration(seconds: 10));
      if (res.session == null) return false;

      _activeUserId = userId;
      await _secureStorage.write(_activeIdKey, userId);
      await saveCurrentSession();
      debugPrint('SYS// ACCOUNT: silent sign-in ok for ${target['email']}');
      return true;
    } catch (e) {
      debugPrint('SYS// ACCOUNT: silent sign-in failed: $e');
      return false;
    }
  }

  Future<void> removeAccount(String userId) async {
    _accounts.removeWhere((a) => a['id'] == userId);
    if (_activeUserId == userId) {
      _activeUserId = null;
    }
    await _secureStorage.write(_accountsKey, jsonEncode(_accounts));
    await _secureStorage.write(_activeIdKey, _activeUserId ?? '');
  }

  // ───────────────────────────────────────────────────────────────────────────
  // SYS//: уникальность номера — нельзя два аккаунта с одним телефоном.
  // ───────────────────────────────────────────────────────────────────────────

  /// SYS//: `google`, `email` или имя первого провайдера.
  static String _providerOf(User user) {
    final provider = user.appMetadata['provider']?.toString();
    if (provider != null && provider.isNotEmpty) return provider;
    for (final identity in user.identities ?? const []) {
      final name = identity.provider;
      if (name.isNotEmpty) return name;
    }
    return 'email';
  }

  /// Оставляет только цифры, чтобы `+7 (999) 123-45-67`
  /// и `79991234567` считались одинаковыми.
  static String? _normalizePhone(String? raw) {
    if (raw == null) return null;
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    // 8XXXXXXXXXX и 7XXXXXXXXXX — один и тот же номер.
    if (digits.length == 11 && digits.startsWith('8')) {
      return '7${digits.substring(1)}';
    }
    return digits;
  }

  /// Есть ли уже такой аккаунт (по email или id).
  bool isKnownAccount({String? email, String? userId}) {
    final clean = email?.trim().toLowerCase();
    return _accounts.any(
      (a) =>
          (userId != null && a['id'] == userId) ||
          (clean != null &&
              clean.isNotEmpty &&
              a['email']?.toString().toLowerCase() == clean),
    );
  }

  /// `true`, если номер уже занят другим аккаунтом.
  bool isPhoneTaken(String? phone, {String? exceptUserId}) {
    final target = _normalizePhone(phone);
    if (target == null) return false;
    return _accounts.any(
      (a) =>
          a['id'] != exceptUserId &&
          _normalizePhone(a['phone']?.toString()) == target,
    );
  }

  /// Проверка перед добавлением нового аккаунта.
  ///
  /// Возвращает `null`, если можно добавлять, иначе — текст ошибки для UI.
  String? validateNewAccount({String? phone, String? email, String? userId}) {
    final cleanEmail = email?.trim().toLowerCase();
    if (cleanEmail != null && cleanEmail.isNotEmpty) {
      final duplicate = _accounts.any(
        (a) =>
            a['id'] != userId &&
            (a['email']?.toString().toLowerCase() == cleanEmail),
      );
      if (duplicate) return 'Этот аккаунт уже добавлен';
    }

    if (isPhoneTaken(phone, exceptUserId: userId)) {
      return 'Номер уже привязан к другому аккаунту';
    }

    return null;
  }
}