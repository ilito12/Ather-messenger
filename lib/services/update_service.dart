import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/constants/env.dart';

/// Информация о доступном обновлении из `public.app_versions`.
class UpdateInfo {
  final String version;
  final String notes;
  final bool isMandatory;
  final Map<String, String> apkUrls;

  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.isMandatory,
    required this.apkUrls,
  });

  String? urlFor(String arch) => apkUrls[arch] ?? apkUrls['universal'];

  bool isNewerThan(String current) => _compare(version, current) > 0;

  static int _compare(String a, String b) {
    final left = _parts(a);
    final right = _parts(b);
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final x = i < left.length ? left[i] : 0;
      final y = i < right.length ? right[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  static List<int> _parts(String version) => version
      .split('+')
      .first
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
}

class UpdateService {
  static final SupabaseClient _supabase = Supabase.instance.client;

  /// SYS//: единая точка сравнения версий (`3.0.10 > 3.0.9`).
  static int compareVersions(String a, String b) {
    final left = UpdateInfo._parts(a);
    final right = UpdateInfo._parts(b);
    final length = left.length > right.length ? left.length : right.length;
    for (var i = 0; i < length; i++) {
      final x = i < left.length ? left[i] : 0;
      final y = i < right.length ? right[i] : 0;
      if (x != y) return x.compareTo(y);
    }
    return 0;
  }

  /// Локальная версия: `Env.appVersion` + фактическая из манифеста.
  ///
  /// Берём **большую** из двух: если `APP_VERSION` забыли обновить при
  /// сборке, установленный APK всё равно не получит ложное «доступно
  /// обновление».
  static Future<String> currentVersion() async {
    final env = Env.appVersion.trim();
    String installed = '';
    try {
      final info = await PackageInfo.fromPlatform();
      installed = info.version.trim();
    } catch (_) {
      // SYS//: PackageInfo недоступен (desktop-сборка/тесты) — хватает Env.
    }

    if (env.isEmpty) return installed.isEmpty ? '0.0.0' : installed;
    if (installed.isEmpty) return env;
    return compareVersions(env, installed) >= 0 ? env : installed;
  }

  /// Возвращает обновление, если сервер новее установленной версии.
  ///
  /// `null` — обновлений нет, либо пользователь уже видел эту версию
  /// (кроме обязательных обновлений).
  static Future<UpdateInfo?> check({bool ignoreSeen = false}) async {
    try {
      final current = await currentVersion();
      final raw = await _supabase
          .rpc('get_latest_app_version')
          .timeout(const Duration(seconds: 10));

      final row = raw is Map
          ? Map<String, dynamic>.from(raw)
          : raw is List && raw.isNotEmpty && raw.first is Map
              ? Map<String, dynamic>.from(raw.first as Map)
              : null;

      if (row == null) return null;

      final version = row['version']?.toString() ?? '';
      if (version.isEmpty) return null;

      final info = UpdateInfo(
        version: version,
        notes: (row['release_notes'] ?? row['changelog'] ?? '').toString(),
        isMandatory: row['is_mandatory'] == true,
        apkUrls: {
          if (row['apk_universal_url'] != null)
            'universal': row['apk_universal_url'].toString(),
          if (row['apk_arm64_url'] != null)
            'arm64': row['apk_arm64_url'].toString(),
          if (row['apk_armeabi_url'] != null)
            'armeabi': row['apk_armeabi_url'].toString(),
          if (row['apk_x86_64_url'] != null)
            'x86_64': row['apk_x86_64_url'].toString(),
          if (row['url'] != null) 'universal': row['url'].toString(),
        },
      );

      if (!info.isNewerThan(current)) return null;

      if (!info.isMandatory && !ignoreSeen) {
        final uid = _supabase.auth.currentUser?.id;
        if (uid != null) {
          final profile = await _supabase
              .from('profiles')
              .select('last_seen_app_version')
              .eq('id', uid)
              .maybeSingle();
          if (profile?['last_seen_app_version']?.toString() == version) {
            return null;
          }
        }
      }

      return info;
    } catch (e) {
      return null;
    }
  }

  static Future<void> markSeen(String version) async {
    try {
      final uid = _supabase.auth.currentUser?.id;
      if (uid == null) return;
      await _supabase
          .from('profiles')
          .update({'last_seen_app_version': version})
          .eq('id', uid);
    } catch (_) {
      // Non-critical.
    }
  }

  static Future<String> deviceArch() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final build = info.buildSignature.isEmpty ? '' : '';
      return build.isEmpty ? 'universal' : 'universal';
    } catch (_) {
      return 'universal';
    }
  }
}
