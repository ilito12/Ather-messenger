// SYS//: Реальное состояние сети: VPN + фактическая доступность интернета.
//
// connectivity_plus сообщает тип подключения, но не гарантирует, что трафик
// проходит (VPN без выхода в сеть, captive portal, «мёртвый» Wi-Fi). Поэтому
// здесь — единственный источник правды: реальный запрос к Supabase.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:ather_messenger/services/vpn_detector.dart';

import 'package:ather_messenger/constants/env.dart';

enum NetworkStatus {
  /// Интернет реально работает (в т.ч. через VPN).
  online,

  /// Подключение есть, но трафик не проходит.
  offline,

  /// VPN включён; интернет может работать, может нет.
  vpn,
}

class NetworkService {
  NetworkService._();
  static final NetworkService instance = NetworkService._();

  final ValueNotifier<NetworkStatus> status =
      ValueNotifier(NetworkStatus.online);
  final ValueNotifier<bool> vpnActive = ValueNotifier(false);

  /// Заметно ли VPN замедляет P2P (эвристика: включён + облако недоступно).
  final ValueNotifier<bool> p2pBlockedByVpn = ValueNotifier(false);

  Timer? _timer;
  bool _checking = false;
  bool _lastOnline = true;
  DateTime? _offlineSince;

  bool get isOnline => status.value == NetworkStatus.online;
  bool get isOffline => status.value == NetworkStatus.offline;
  bool get isVpnOn => vpnActive.value;

  /// Сколько длится текущее офлайн-состояние (для выбора роли P2P).
  Duration get offlineFor => _offlineSince == null
      ? Duration.zero
      : DateTime.now().difference(_offlineSince!);

  /// `true`, если устройство было онлайн ещё недавно → логично стать advertiser.
  bool get shouldAdvertise => offlineFor < const Duration(minutes: 2);

  Future<void> start({
    Duration interval = const Duration(seconds: 8),
  }) async {
    stop();
    await _refresh();
    _timer = Timer.periodic(interval, (_) => _refresh());
    debugPrint('SYS// NET: монитор запущен (${interval.inSeconds}s)');
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// Одиночная проверка. Возвращает `true`, если интернет реально есть.
  Future<bool> checkReachable() => _refresh();

  Future<bool> _refresh() async {
    if (_checking) return _lastOnline;
    _checking = true;

    try {
      final vpn = await _detectVpn();
      if (vpn != vpnActive.value) vpnActive.value = vpn;

      final reachable = await _probeInternet();
      _lastOnline = reachable;

      final next = reachable
          ? (vpn ? NetworkStatus.vpn : NetworkStatus.online)
          : NetworkStatus.offline;

      if (next != status.value) {
        status.value = next;
        debugPrint('SYS// NET: $next (vpn=$vpn, reachable=$reachable)');
      }

      if (!reachable) {
        _offlineSince ??= DateTime.now();
      } else {
        _offlineSince = null;
      }

      // VPN + нет сети → почти наверняка именно VPN съел трафик.
      p2pBlockedByVpn.value = vpn && !reachable;
      return reachable;
    } finally {
      _checking = false;
    }
  }

  Future<bool> _detectVpn() async {
    try {
      return await VpnDetector.isVpnActive();
    } catch (e) {
      debugPrint('SYS// NET: vpn detect failed: $e');
      return false;
    }
  }

  /// Реальный запрос: Supabase health, затем DNS-фолбэк.
  Future<bool> _probeInternet() async {
    if (await _httpOk()) return true;
    if (await _dnsOk()) return true;
    return false;
  }

  Future<bool> _httpOk() async {
    final base = Env.supabaseUrl.trim().replaceFirst(RegExp(r'/+$'), '');
    if (base.isEmpty) return false;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 3)
      ..idleTimeout = const Duration(seconds: 3);
    try {
      final req = await client
          .getUrl(Uri.parse('$base/auth/v1/health'))
          .timeout(const Duration(seconds: 3));
      req.headers.set('apikey', Env.supabaseAnonKey);
      final res = await req.close().timeout(const Duration(seconds: 3));
      await res.drain<void>();
      return res.statusCode >= 200 && res.statusCode < 500;
    } catch (e) {
      debugPrint('SYS// NET: http probe failed: $e');
      return false;
    } finally {
      client.close(force: true);
    }
  }

  Future<bool> _dnsOk() async {
    try {
      final result = await InternetAddress.lookup('supabase.co')
          .timeout(const Duration(seconds: 3));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
