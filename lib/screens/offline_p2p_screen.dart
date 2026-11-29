// SYS//: Экран «нет интернета → P2P» с лимитом 500 метров.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/services/geo_limit.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';
import 'package:ather_messenger/services/network_service.dart';
import 'package:ather_messenger/services/p2p_controller.dart';
import 'package:ather_messenger/screens/nearby_chat_screen.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class OfflineP2pScreen extends StatefulWidget {
  const OfflineP2pScreen({super.key});

  @override
  State<OfflineP2pScreen> createState() => _OfflineP2pScreenState();
}

class _OfflineP2pScreenState extends State<OfflineP2pScreen>
    with SingleTickerProviderStateMixin {
  final NearbyMeshService _mesh = NearbyMeshService();
  late final AnimationController _pulse;

  final Map<String, String> _peers = {};

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat();

    _mesh.onDeviceFound = (id, name) {
      if (!mounted) return;
      setState(() => _peers[id] = name);
    };
    _mesh.onDeviceLost = (id) {
      if (!mounted) return;
      setState(() => _peers.remove(id));
    };
    _mesh.onDisconnected = (id) {
      if (!mounted) return;
      setState(() => _peers.remove(id));
    };

    // Если автозапуск уже был — просто показываем найденное.
    _peers.addAll(_mesh.discoveredEndpoints);
    if (!P2pController.instance.isActive) {
      unawaited(P2pController.instance.enable());
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// P2P · 500 М',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            fontSize: 14,
          ),
        ),
      ),
      body: ValueListenableBuilder<bool>(
        valueListenable: NetworkService.instance.vpnActive,
        builder: (context, vpn, _) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _banner(primary, surface),
              if (vpn) _vpnWarning(primary),
              const SizedBox(height: 16),
              _radar(primary, surface),
              const SizedBox(height: 18),
              Text(
                '// НАЙДЕНО: ${_peers.length}',
                style: TextStyle(
                  color: primary.withValues(alpha: 0.7),
                  fontFamily: 'monospace',
                  fontSize: 11,
                  letterSpacing: 1.0,
                ),
              ),
              const SizedBox(height: 10),
              if (_peers.isEmpty)
                _searching(primary)
              else
                ..._peers.entries.map(
                  (e) => _peerTile(e.key, e.value, primary, surface),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _banner(Color primary, Color surface) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: primary.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.portable_wifi_off, color: primary, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Вы не в сети',
                  style: TextStyle(
                    color: primary,
                    fontWeight: FontWeight.w700,
                    fontFamily: 'monospace',
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Но вы можете писать nearby-контактам, '
                  'если они в пределах 500 метров.',
                  style: TextStyle(color: Colors.white70, fontSize: 12.5, height: 1.45),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _vpnWarning(Color primary) {
    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.orange.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          const Icon(Icons.shield_moon, color: Colors.orangeAccent, size: 20),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'VPN может блокировать P2P-соединения. '
              'Попробуйте отключить VPN для офлайн-чата.',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 11.5, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _radar(Color primary, Color surface) {
    return Center(
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (context, _) {
          return SizedBox(
            width: 220,
            height: 220,
            child: Stack(
              alignment: Alignment.center,
              children: [
                for (var i = 0; i < 3; i++)
                  _ring(
                    primary,
                    progress: (_pulse.value + i / 3) % 1.0,
                  ),
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: surface,
                    border: Border.all(color: primary.withValues(alpha: 0.6), width: 2),
                  ),
                  child: Icon(Icons.radar, color: primary, size: 32),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _ring(Color primary, {required double progress}) {
    final size = 60 + 160 * progress;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: primary.withValues(alpha: (1 - progress) * 0.45),
          width: 1.5,
        ),
      ),
    );
  }

  Widget _searching(Color primary) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 28),
      child: Center(
        child: Text(
          '// ИЩЕМ УСТРОЙСТВА РЯДОМ…\nвключите Bluetooth и геолокацию',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: primary.withValues(alpha: 0.5),
            fontFamily: 'monospace',
            fontSize: 11,
            height: 1.6,
          ),
        ),
      ),
    );
  }

  Widget _peerTile(String id, String name, Color primary, Color surface) {
    final distance = _mesh.peerDistance[id];
    final risky = distance?.isRisky == true;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: risky
              ? Colors.orangeAccent.withValues(alpha: 0.5)
              : primary.withValues(alpha: 0.25),
        ),
      ),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: primary.withValues(alpha: 0.15),
          child: Icon(Icons.devices_other, color: primary, size: 20),
        ),
        title: Text(
          name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Text(
          risky
              ? '⚠️ Может быть дальше ${kP2pRadiusMeters.round()} м · ${distance?.label ?? ''}'
              : '📡 ${distance?.label ?? 'рядом'}',
          style: TextStyle(
            color: risky ? Colors.orangeAccent : Colors.white54,
            fontSize: 11,
          ),
        ),
        trailing: Icon(Icons.chevron_right, color: primary, size: 18),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => NearbyChatScreen(
              endpointId: id,
              peerName: name,
              mesh: _mesh,
            ),
          ),
        ),
      ),
    );
  }
}
