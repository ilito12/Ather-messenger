// SYS//: Ограничение «500 метров» для офлайн-чата.
//
// Точного расстояния nearby_connections не даёт: endpoint found/not found.
// Поэтому используем три уровня точности:
//   1. RSSI (если платформа отдаёт) — грубая оценка дальности по силе сигнала.
//   2. GPS-handshake: оба устройства кладут координаты в `hello` payload,
//      расстояние считается по формуле Haversine.
//   3. Если ни того, ни другого нет — предупреждение, но связь не режем.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'package:ather_messenger/services/location_service.dart';

/// Порог RSSI (dBm): примерно соответствует 500 м на открытом пространстве.
const int kRssiNearThreshold = -80;

/// Радиус офлайн-чата.
const double kP2pRadiusMeters = 500;

enum DistanceConfidence {
  /// Есть GPS у обоих → точное расстояние.
  gps,

  /// Есть только RSSI → приблизительно.
  rssi,

  /// Нет данных → предупреждаем, но не блокируем.
  unknown,
}

@immutable
class PeerDistance {
  final double? meters;
  final DistanceConfidence confidence;
  final int? rssi;

  const PeerDistance({
    this.meters,
    this.confidence = DistanceConfidence.unknown,
    this.rssi,
  });

  bool get withinLimit => meters != null && meters! <= kP2pRadiusMeters;

  /// Дальше лимита — показываем предупреждение, соединение не рвём.
  bool get isRisky => meters != null && meters! > kP2pRadiusMeters;

  String get label {
    switch (confidence) {
      case DistanceConfidence.gps:
        final m = meters?.round() ?? 0;
        return m < 1000 ? '~$m м' : '~${(m / 1000).toStringAsFixed(1)} км';
      case DistanceConfidence.rssi:
        return rssi == null ? 'сигнал неизвестен' : 'слабый сигнал ($rssi dBm)';
      case DistanceConfidence.unknown:
        return 'расстояние неизвестно';
    }
  }
}

class GeoLimit {
  GeoLimit._();

  /// Haversine, метры.
  static double distanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earth = 6371000.0;
    final dLat = _rad(lat2 - lat1);
    final dLon = _rad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_rad(lat1)) *
            math.cos(_rad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earth * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _rad(double deg) => deg * math.pi / 180.0;

  /// Оценивает расстояние до пира.
  ///
  /// [peerLat]/[peerLon] приходят в P2P-handshake; [rssi] — если платформа
  /// его отдаёт (Android Wi-Fi Direct / BT discovery).
  static Future<PeerDistance> evaluate({
    double? peerLat,
    double? peerLon,
    int? rssi,
  }) async {
    if (peerLat != null && peerLon != null) {
      final mine = await LocationService.instance.currentPosition();
      if (mine != null) {
        final meters = distanceMeters(
          mine.latitude,
          mine.longitude,
          peerLat,
          peerLon,
        );
        debugPrint('SYS// GEO: расстояние до пира ~${meters.round()} м');
        return PeerDistance(
          meters: meters,
          confidence: DistanceConfidence.gps,
          rssi: rssi,
        );
      }
    }

    if (rssi != null) {
      // Грубая аппроксимация логарифмической модели затухания.
      // rssi -80 dBm ≈ 500 м на открытой местности.
      final meters = math.pow(10, (27 - rssi.abs()) / 20.0) * 10.0;
      return PeerDistance(
        meters: meters.toDouble(),
        confidence: DistanceConfidence.rssi,
        rssi: rssi,
      );
    }

    return const PeerDistance();
  }

  /// Быстрая проверка без GPS: по одному RSSI.
  static PeerDistance fromRssi(int? rssi) {
    if (rssi == null) return const PeerDistance();
    if (rssi < kRssiNearThreshold) {
      return PeerDistance(
        meters: 600,
        confidence: DistanceConfidence.rssi,
        rssi: rssi,
      );
    }
    return PeerDistance(
      meters: 50,
      confidence: DistanceConfidence.rssi,
      rssi: rssi,
    );
  }
}
