// SYS//: Автопереключение в P2P при отсутствии реального интернета.
//
// Слушает BackendHealth (реальные запросы к Supabase) и NetworkService
// (VPN + фактическая доступность), и держит nearby-обнаружение включённым,
// пока облако недоступно.
import 'dart:async';

import 'package:flutter/foundation.dart';

import 'package:ather_messenger/core/network/backend_health.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';
import 'package:ather_messenger/services/feature_flags_service.dart';
import 'package:ather_messenger/services/network_service.dart';

enum P2pRole { advertiser, browser }

class P2pController {
  P2pController._();
  static final P2pController instance = P2pController._();

  final ValueNotifier<bool> active = ValueNotifier(false);
  final ValueNotifier<P2pRole> role = ValueNotifier(P2pRole.browser);

  StreamSubscription<BackendMode>? _sub;
  bool _starting = false;
  String _userName = 'Ather';

  bool get isActive => active.value;

  /// Вызывается один раз при старте приложения.
  void start({required String userName}) {
    _userName = userName;
    _sub?.cancel();
    _sub = BackendHealth.instance.changes.listen((mode) {
      if (mode == BackendMode.degraded) {
        unawaited(enable());
      } else {
        unawaited(disable());
      }
    });

    // Если приложение стартует уже без сети — включаемся сразу.
    if (BackendHealth.instance.mode.value == BackendMode.degraded) {
      unawaited(enable());
    }
  }

  void stop() {
    _sub?.cancel();
    _sub = null;
    unawaited(disable());
  }

  /// Включает nearby-обнаружение. Идемпотентно.
  Future<void> enable({P2pRole? forcedRole}) async {
    // SYS//: админ может выключить P2P тумблером p2p_enabled.
    if (!FeatureFlagsService.isEnabled('p2p_enabled')) {
      debugPrint('SYS// P2P: выключен фича-флагом');
      return;
    }
    if (_starting || active.value) return;
    _starting = true;

    try {
      // Только что были онлайн → раздаём себя; давно офлайн → ищем.
      final desiredRole = forcedRole ??
          (NetworkService.instance.shouldAdvertise
              ? P2pRole.advertiser
              : P2pRole.browser);

      final mesh = NearbyMeshService();

      // Роль-совместимость: в P2P_CLUSTER можно и раздавать, и искать,
      // но стартуем с одной, чтобы не жечь батарею впустую.
      final ok = desiredRole == P2pRole.advertiser
          ? await mesh.startAdvertising(_userName)
          : await mesh.startDiscovery(_userName);

      if (!ok) {
        debugPrint('SYS// P2P: старт не удался (VPN блокирует?)');
        return;
      }

      role.value = desiredRole;
      active.value = true;
      debugPrint('SYS// P2P: активен как ${desiredRole.name}');

      // Догоняем вторую роль: так оба устройства находят друг друга быстрее.
      unawaited(_ensureBothRoles(mesh));
    } finally {
      _starting = false;
    }
  }

  Future<void> _ensureBothRoles(NearbyMeshService mesh) async {
    try {
      if (!mesh.isAdvertising && !mesh.isDiscovering) return;
      if (role.value == P2pRole.advertiser && !mesh.isDiscovering) {
        await mesh.startDiscovery(_userName);
        debugPrint('SYS// P2P: + discovery');
      } else if (role.value == P2pRole.browser && !mesh.isAdvertising) {
        await mesh.startAdvertising(_userName);
        debugPrint('SYS// P2P: + advertising');
      }
    } catch (e) {
      debugPrint('SYS// P2P: second role failed: $e');
    }
  }

  /// Выключает nearby-обнаружение, чтобы не тратить батарею.
  Future<void> disable() async {
    if (!active.value) return;
    try {
      await NearbyMeshService().stopAll();
    } catch (e) {
      debugPrint('SYS// P2P: stop error: $e');
    }
    active.value = false;
    debugPrint('SYS// P2P: остановлен (интернет вернулся)');
  }
}
