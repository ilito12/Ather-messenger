import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Feature flags с локальным кэшем и фоллбэком.
/// Значения грузятся один раз при старте и кэшируются на 1 час.
class FeatureFlagsService {
  static final _supabase = Supabase.instance.client;
  static const _prefsKey = 'feature_flags_cache_v1';
  static const _prefsTimeKey = 'feature_flags_time_v1';
  static const _ttl = Duration(hours: 1);

  static Map<String, bool> _flags = {};
  static final _controller = StreamController<void>.broadcast();

  static Stream<void> get changes => _controller.stream;

  /// Дефолтные значения — если флаг не загружен.
  /// true = фича включена по умолчанию.
  static const Map<String, bool> _defaults = {
    'live_wallpapers': true,
    'media_album': true,
    'voice_waveform': true,
    'forward_message': true,
    'ttl_messages': true,
    'mentions': true,
    'premium_badges': true,
    'qr_profile': true,
    'voice_messages': true,
    'p2p_enabled': true,
    'video_notes': true,
    'folders_enabled': true,
  };

  static bool isEnabled(String key) {
    if (_flags.containsKey(key)) return _flags[key]!;
    return _defaults[key] ?? false;
  }

  static Map<String, bool> get all => Map.unmodifiable(_flags);

  /// Инициализация при старте. Сначала берём локальный кэш,
  /// затем пытаемся обновить с сервера.
  static Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    // Локальный кэш
    try {
      final raw = prefs.getString(_prefsKey);
      final t = prefs.getInt(_prefsTimeKey) ?? 0;
      if (raw != null) {
        final decoded = _decode(raw);
        if (decoded.isNotEmpty) _flags = decoded;
        final age = DateTime.now().millisecondsSinceEpoch - t;
        if (age < _ttl.inMilliseconds && _flags.isNotEmpty) {
          _controller.add(null);
          return;
        }
      }
    } catch (e) {
      debugPrint('SYS// FF: cache read error: $e');
    }

    await refresh();
  }

  static Future<void> refresh() async {
    try {
      final res = await _supabase
          .from('feature_flags')
          .select('key, enabled, rollout')
          .timeout(const Duration(seconds: 6));

      final list = List<Map<String, dynamic>>.from(res as List);
      final loaded = <String, bool>{};
      for (final row in list) {
        final key = row['key']?.toString() ?? '';
        if (key.isEmpty) continue;
        final enabled = row['enabled'] == true;
        final rollout = (row['rollout'] is int)
            ? row['rollout'] as int
            : int.tryParse(row['rollout']?.toString() ?? '100') ?? 100;
        loaded[key] = enabled && rollout > 0;
      }
      _flags = loaded;

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefsKey, _encode(loaded));
      await prefs.setInt(
        _prefsTimeKey,
        DateTime.now().millisecondsSinceEpoch,
      );
      _controller.add(null);
    } catch (e) {
      debugPrint('SYS// FF: refresh error: $e');
      // На ошибке — оставляем локальный кэш или дефолт.
    }
  }

  static String _encode(Map<String, bool> m) =>
      m.entries.map((e) => '${e.key}=${e.value ? 1 : 0}').join(';');

  static Map<String, bool> _decode(String s) {
    final out = <String, bool>{};
    for (final pair in s.split(';')) {
      final parts = pair.split('=');
      if (parts.length == 2) {
        out[parts[0]] = parts[1] == '1';
      }
    }
    return out;
  }
}