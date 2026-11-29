import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http; // ✅ ДОБАВЛЕНО для запроса IP
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/utils/safe_parse.dart';

/// Сервис безопасности: fingerprint устройства, сессии, доверенные устройства,
/// алерты о входе с нового устройства, а также геолокация по IP.
class SecurityService {
  static final _supabase = Supabase.instance.client;
  static final _deviceInfo = DeviceInfoPlugin();

  static const _prefsFingerprint = 'sec_device_fingerprint';

  static Future<String> getDeviceFingerprint() async {
    final prefs = await SharedPreferences.getInstance();
    final cached = prefs.getString(_prefsFingerprint);
    if (cached != null && cached.isNotEmpty) return cached;

    String raw = '';
    try {
      if (kIsWeb) {
        raw = 'web-${DateTime.now().millisecondsSinceEpoch}';
      } else if (Platform.isAndroid) {
        final a = await _deviceInfo.androidInfo;
        raw = 'android|${a.brand}|${a.model}|${a.device}|${a.id}';
      } else if (Platform.isIOS) {
        final i = await _deviceInfo.iosInfo;
        raw = 'ios|${i.name}|${i.model}|${i.identifierForVendor}';
      } else if (Platform.isWindows) {
        final w = await _deviceInfo.windowsInfo;
        raw = 'win|${w.computerName}|${w.deviceId}|${w.productName}';
      } else if (Platform.isMacOS) {
        final m = await _deviceInfo.macOsInfo;
        raw = 'mac|${m.computerName}|${m.model}';
      } else if (Platform.isLinux) {
        final l = await _deviceInfo.linuxInfo;
        raw = 'linux|${l.name}|${l.machineId}';
      } else {
        raw = 'unknown|${DateTime.now().millisecondsSinceEpoch}';
      }
    } catch (e) {
      debugPrint('SYS// SEC: fingerprint error: $e');
      raw = 'fallback|${DateTime.now().millisecondsSinceEpoch}';
    }

    final fp = sha256.convert(utf8.encode(raw)).toString();
    await prefs.setString(_prefsFingerprint, fp);
    return fp;
  }

  static Future<String> getDeviceName() async {
    try {
      if (kIsWeb) return 'Web Browser';
      if (Platform.isAndroid) {
        final a = await _deviceInfo.androidInfo;
        return '${a.brand} ${a.model} (Android ${a.version.release})';
      }
      if (Platform.isIOS) {
        final i = await _deviceInfo.iosInfo;
        return '${i.name} (${i.systemName} ${i.systemVersion})';
      }
      if (Platform.isWindows) {
        final w = await _deviceInfo.windowsInfo;
        return '${w.computerName} (Windows ${w.releaseId})';
      }
      if (Platform.isMacOS) {
        final m = await _deviceInfo.macOsInfo;
        return '${m.computerName} (macOS ${m.osRelease})';
      }
      if (Platform.isLinux) {
        final l = await _deviceInfo.linuxInfo;
        return '${l.prettyName}';
      }
      return 'Unknown device';
    } catch (e) {
      return 'Unknown device';
    }
  }

  static String getDeviceType() {
    if (kIsWeb) return 'web';
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return 'unknown';
  }

  static Future<void> registerSession({bool alert = true}) async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) {
        debugPrint('SYS// SEC: registerSession — нет юзера');
        return;
      }

      final fp = await getDeviceFingerprint();
      final name = await getDeviceName();
      final type = getDeviceType();

      debugPrint('SYS// SEC: регистрация сессии fp=${fp.substring(0, 12)}…');

      // 1. Получаем IP-адрес через публичный API
      String ipAddress = '0.0.0.0';
      String city = 'Unknown';
      String country = 'Unknown';

      try {
        final ipRes = await http.get(Uri.parse('https://api.ipify.org?format=json')).timeout(const Duration(seconds: 5));
        if (ipRes.statusCode == 200) {
          ipAddress = jsonDecode(ipRes.body)['ip'];

          // 2. Спрашиваем у Edge Function, где это
          final locRes = await _supabase.functions.invoke('get-user-location', body: {'ip': ipAddress});
          final locData = asMap(locRes.data);
          if (locRes.status == 200 && locData != null) {
            city = locData['city']?.toString() ?? 'Unknown';
            country = locData['country']?.toString() ?? 'Unknown';
          }
        }
      } catch (e) {
        debugPrint('SYS// SEC: GeoIP error: $e');
      }

      // 3. Сохраняем всё в базу (в user_devices)
      await _supabase.from('user_devices').upsert({
        'user_id': uid,
        'fingerprint': fp,
        'device_name': name,
        'device_type': type,
        'ip_address': ipAddress,
        'city': city,
        'country': country,
        'last_active': DateTime.now().toUtc().toIso8601String(),
      }, onConflict: 'user_id,fingerprint');

      // 4. Отправляем уведомление о входе (если функция есть)
      try {
        final res = await _supabase.functions.invoke(
          'notify-login',
          body: {
            'fingerprint': fp,
            'device_name': name,
            'device_type': type,
            'alert': alert,
          },
        );
        debugPrint('SYS// SEC: notify-login → ${res.data}');
      } catch (e) {
        debugPrint('SYS// SEC: notify-login skipped: $e');
      }

    } catch (e) {
      debugPrint('SYS// SEC: registerSession error: $e');
    }
  }

  static Future<void> heartbeat() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;
      final fp = await getDeviceFingerprint();

      // Обновляем активность в user_devices
      await _supabase
          .from('user_devices')
          .update({'last_active': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', uid)
          .eq('fingerprint', fp);

      // И в user_sessions (если используешь её)
      await _supabase
          .from('user_sessions')
          .update({'last_active': DateTime.now().toUtc().toIso8601String()})
          .eq('user_id', uid)
          .eq('fingerprint', fp);
    } catch (_) {}
  }

  static Future<List<Map<String, dynamic>>> listSessions() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return [];

      final res = await _supabase
          .from('user_sessions')
          .select()
          .eq('user_id', uid)
          .order('last_active', ascending: false);

      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// SEC: listSessions error: $e');
      return [];
    }
  }

  static Future<void> revokeSession(String sessionId) async {
    try {
      await _supabase.from('user_sessions').delete().eq('id', sessionId);
    } catch (e) {
      debugPrint('SYS// SEC: revokeSession error: $e');
    }
  }

  static Future<int> revokeAllOtherSessions() async {
    try {
      final fp = await getDeviceFingerprint();
      final res = await _supabase.rpc(
        'logout_all_other_sessions',
        params: {'p_keep_fingerprint': fp},
      );
      return (res as int?) ?? 0;
    } catch (e) {
      debugPrint('SYS// SEC: revokeAllOtherSessions error: $e');
      return 0;
    }
  }

  static Future<List<Map<String, dynamic>>> listTrustedDevices() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return [];

      final res = await _supabase
          .from('trusted_devices')
          .select()
          .eq('user_id', uid)
          .order('added_at', ascending: false);

      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// SEC: listTrustedDevices error: $e');
      return [];
    }
  }

  static Future<void> trustCurrentDevice() async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;

      final fp = await getDeviceFingerprint();
      final name = await getDeviceName();

      await _supabase.from('trusted_devices').upsert({
        'user_id': uid,
        'fingerprint': fp,
        'device_name': name,
      }, onConflict: 'user_id,fingerprint');
    } catch (e) {
      debugPrint('SYS// SEC: trustCurrentDevice error: $e');
    }
  }

  static Future<void> untrustDevice(String deviceId) async {
    try {
      await _supabase.from('trusted_devices').delete().eq('id', deviceId);
    } catch (e) {
      debugPrint('SYS// SEC: untrustDevice error: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> listLoginHistory({int limit = 50}) async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return [];

      final res = await _supabase
          .from('login_history')
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(limit);

      return List<Map<String, dynamic>>.from(res);
    } catch (e) {
      debugPrint('SYS// SEC: listLoginHistory error: $e');
      return [];
    }
  }
}