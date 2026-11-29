// SYS//: VPN-детектор через собственный method channel.
//
// Сторонний flutter_vpn_detector не собирается на Windows (ошибка include в
// C++), поэтому детекция сделана нативно на Android и безопасно
// деградирует на остальных платформах.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class VpnDetector {
  VpnDetector._();

  static const MethodChannel _channel = MethodChannel('ather/vpn');
  static bool? _cached;
  static DateTime? _cachedAt;

  /// `true`, если активен хотя бы один VPN-транспорт.
  ///
  /// Кэш 5 секунд: дёргается из монитора сети каждые ~8 секунд.
  static Future<bool> isVpnActive() async {
    if (_cached != null &&
        _cachedAt != null &&
        DateTime.now().difference(_cachedAt!) < const Duration(seconds: 5)) {
      return _cached!;
    }

    if (kIsWeb) return false;

    try {
      final result = await _channel.invokeMethod<bool>('isVpnActive');
      _cached = result ?? false;
      _cachedAt = DateTime.now();
      return _cached!;
    } on MissingPluginException {
      // Windows/Linux/macOS: нативной реализации нет — считаем, что VPN нет.
      _cached = false;
      _cachedAt = DateTime.now();
      return false;
    } on PlatformException catch (e) {
      debugPrint('SYS// NET: vpn channel error: ${e.message}');
      return _cached ?? false;
    }
  }
}
