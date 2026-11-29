// SYS//: Геолокация для ограничения «500 метров».
//
// Разрешение запрашивается только когда P2P действительно нужен — то есть
// когда интернета нет. Если пользователь отказал, работаем без GPS:
// показываем предупреждение вместо жёсткой блокировки.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

class GeoPoint {
  final double latitude;
  final double longitude;

  const GeoPoint(this.latitude, this.longitude);

  Map<String, double> toJson() => {'lat': latitude, 'lon': longitude};

  static GeoPoint? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final lat = raw['lat'];
    final lon = raw['lon'];
    if (lat is! num || lon is! num) return null;
    return GeoPoint(lat.toDouble(), lon.toDouble());
  }
}

class LocationService {
  LocationService._();
  static final LocationService instance = LocationService._();

  GeoPoint? _last;
  DateTime? _lastAt;
  bool _denied = false;

  bool get permissionDenied => _denied;

  /// Последняя известная позиция (кэш 2 минуты) или `null`.
  Future<GeoPoint?> currentPosition({bool requestPermission = true}) async {
    if (_last != null &&
        _lastAt != null &&
        DateTime.now().difference(_lastAt!) < const Duration(minutes: 2)) {
      return _last;
    }

    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        debugPrint('SYS// GEO: служба геолокации выключена');
        return _last;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _denied = true;
        debugPrint('SYS// GEO: разрешение на локацию не выдано');
        return _last;
      }

      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 6),
        ),
      );
      _last = GeoPoint(pos.latitude, pos.longitude);
      _lastAt = DateTime.now();
      _denied = false;
      return _last;
    } catch (e) {
      debugPrint('SYS// GEO: position failed: $e');
      return _last;
    }
  }

  Future<void> openSettings() async {
    try {
      await Geolocator.openAppSettings();
    } catch (_) {
      // SYS//: платформа не поддерживает — молча игнорируем.
    }
  }
}
