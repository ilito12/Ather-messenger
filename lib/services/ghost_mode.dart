// SYS//: «Призрачный режим» (Ghost Mode) — скрывает активность пользователя.
//
// Включённый режим:
//   • не отправляет событие «печатает…»;
//   • не обновляет last_seen при уходе в фон;
//   • галочки прочтения не отправляются;
//   • статус online не публикуется в presence-канал.
//
// Хранится локально (SharedPreferences) — сервер не должен знать, что режим
// включён, иначе это уже не «призрак».
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum NotificationSound { standard, atherPing, matrix, silent }

class GhostMode {
  GhostMode._();

  static const String _prefsKey = 'ghost_mode_enabled';
  static const String _soundKey = 'notification_sound';

  static final ValueNotifier<bool> enabled = ValueNotifier(false);
  static final ValueNotifier<NotificationSound> sound =
      ValueNotifier(NotificationSound.standard);

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      enabled.value = prefs.getBool(_prefsKey) ?? false;
      final rawSound = prefs.getString(_soundKey);
      sound.value = NotificationSound.values.firstWhere(
        (s) => s.name == rawSound,
        orElse: () => NotificationSound.standard,
      );
    } catch (e) {
      debugPrint('SYS// GHOST: load error: $e');
    }
  }

  static Future<void> setEnabled(bool value) async {
    enabled.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_prefsKey, value);
    } catch (_) {
      // SYS//: не критично.
    }
  }

  static Future<void> setSound(NotificationSound value) async {
    sound.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_soundKey, value.name);
    } catch (_) {
      // SYS//: не критично.
    }
  }

  /// Короткая подпись для настроек.
  static String soundLabel(NotificationSound value) => switch (value) {
        NotificationSound.standard => 'Стандартный',
        NotificationSound.atherPing => 'Ather Ping',
        NotificationSound.matrix => 'Matrix',
        NotificationSound.silent => 'Тихий',
      };
}