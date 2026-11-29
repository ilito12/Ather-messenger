import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';
import 'package:ather_messenger/screens/nearby_chat_screen.dart';

class NearbyRadarScreen extends StatefulWidget {
  const NearbyRadarScreen({super.key});

  @override
  State<NearbyRadarScreen> createState() => _NearbyRadarScreenState();
}

class _NearbyRadarScreenState extends State<NearbyRadarScreen> {
  final NearbyMeshService _meshService = NearbyMeshService();

  bool _permissionsGranted = false;
  bool _requesting = false;
  String _statusText = '// ОЖИДАНИЕ РАЗРЕШЕНИЙ...';

  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  bool get _isIOS => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _setupCallbacks();
    _refreshPermissionStatus();
  }

  // ── Разрешения ────────────────────────────────────────────────────────────

  /// Android 12+ (API 31+): BLUETOOTH_SCAN / ADVERTISE / CONNECT.
  /// Android 11-: legacy BLUETOOTH + геолокация.
  /// iOS: Bluetooth + геолокация.
  Future<List<Permission>> _requiredPermissions() async {
    if (kIsWeb) return const [];

    if (_isAndroid) {
      int sdk = 31;
      try {
        sdk = (await DeviceInfoPlugin().androidInfo).version.sdkInt;
      } catch (_) {
        // Если device_info недоступен — считаем, что Android 12+.
      }
      if (sdk >= 31) {
        return [
          Permission.bluetoothScan,
          Permission.bluetoothAdvertise,
          Permission.bluetoothConnect,
          // Android 13+ (API 33): Wi-Fi-часть Nearby Connections.
          if (sdk >= 33) Permission.nearbyWifiDevices,
        ];
      }
      return [Permission.bluetooth, Permission.locationWhenInUse];
    }

    if (_isIOS) {
      return [Permission.bluetooth, Permission.locationWhenInUse];
    }

    return const [];
  }

  Future<void> _refreshPermissionStatus() async {
    if (kIsWeb) {
      if (mounted) {
        setState(() {
          _permissionsGranted = true;
          _statusText = '// WEB: BLUETOOTH НЕ ПОДДЕРЖИВАЕТСЯ';
        });
      }
      return;
    }

    final required = await _requiredPermissions();
    final statuses = <Permission, PermissionStatus>{};
    for (final p in required) {
      statuses[p] = await p.status;
    }

    final granted = required.every((p) => statuses[p]?.isGranted ?? false);
    if (!mounted) return;

    setState(() {
      _permissionsGranted = granted;
      _statusText = granted
          ? '// РАДАР ГОТОВ К ПОИСКУ'
          : '// НАЖМИТЕ «НАЧАТЬ ПОИСК»\nПотребуются разрешения Bluetooth и Геолокации';
    });
  }

  Future<bool> _requestPermissions() async {
    if (_requesting) return false;

    if (kIsWeb) {
      if (mounted) {
        setState(() {
          _permissionsGranted = true;
          _statusText = '// WEB: BLUETOOTH НЕ ПОДДЕРЖИВАЕТСЯ';
        });
      }
      return true;
    }

    setState(() {
      _requesting = true;
      _statusText = '// ЗАПРОС РАЗРЕШЕНИЙ...';
    });

    final required = await _requiredPermissions();
    final statuses = <Permission, PermissionStatus>{};

    for (final permission in required) {
      var status = await permission.status;
      if (!status.isGranted && !status.isPermanentlyDenied) {
        status = await permission.request();
      }
      statuses[permission] = status;
    }

    // На Android 12+ геолокация не обязательна (neverForLocation в манифесте),
    // но запрашиваем её для старых прошивок и некоторых OEM.
    if (_isAndroid) {
      const location = Permission.locationWhenInUse;
      if (!statuses.containsKey(location)) {
        var status = await location.status;
        if (!status.isGranted && !status.isPermanentlyDenied) {
          status = await location.request();
        }
        statuses[location] = status;
      }
    }

    final denied =
        required.where((p) => !(statuses[p]?.isGranted ?? false)).toList();
    final permanentlyDenied =
        required.any((p) => statuses[p]?.isPermanentlyDenied ?? false);

    final granted = denied.isEmpty;

    if (!mounted) return granted;

    setState(() {
      _requesting = false;
      _permissionsGranted = granted;
      _statusText = granted
          ? '// РАДАР ГОТОВ К ПОИСКУ'
          : '// РАЗРЕШЕНИЯ НЕ ВЫДАНЫ\nВключите Bluetooth и Геолокацию';
    });

    if (!granted) {
      await _showPermissionDialog(openSettings: permanentlyDenied);
    }

    return granted;
  }

  Future<void> _showPermissionDialog({required bool openSettings}) async {
    if (!mounted) return;

    final goToSettings = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('РАДАР НЕ МОЖЕТ СТАРТОВАТЬ'),
        content: Text(
          openSettings
              ? 'Разрешения Bluetooth/Геолокация заблокированы навсегда.\n\n'
                  'Откройте настройки приложения и выдайте разрешения вручную.'
              : 'Без разрешений Bluetooth и Геолокации поиск устройств невозможен.\n\n'
                  'Разрешите доступ и повторите попытку.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('ОТМЕНА'),
          ),
          if (openSettings)
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ОТКРЫТЬ НАСТРОЙКИ'),
            )
          else
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('ПОВТОРИТЬ'),
            ),
        ],
      ),
    );

    if (goToSettings == true) {
      if (openSettings) {
        await openAppSettings();
      } else {
        await _requestPermissions();
      }
    }
  }

  // ── Mesh ──────────────────────────────────────────────────────────────────

  void _setupCallbacks() {
    _meshService.onDeviceFound = (id, name) {
      if (mounted) setState(() {});
    };
    _meshService.onDeviceLost = (id) {
      if (mounted) setState(() {});
    };
    _meshService.onConnected = (id, name) {
      if (!mounted) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => NearbyChatScreen(
            endpointId: id,
            peerName: name,
            mesh: _meshService,
          ),
        ),
      );
    };
  }

  @override
  void dispose() {
    _meshService.onDeviceFound = null;
    _meshService.onDeviceLost = null;
    _meshService.onConnected = null;
    _meshService.stopAll();
    super.dispose();
  }

  Future<void> _toggleSearch() async {
    // Разрешения запрашиваются непосредственно перед стартом поиска.
    final granted = await _requestPermissions();
    if (!granted || !mounted) return;

    if (_meshService.isDiscovering) {
      await _meshService.stopAll();
    } else {
      final user = Supabase.instance.client.auth.currentUser;
      final nick = user?.email?.split('@').first ?? 'Ather User';
      await _meshService.startAdvertising(nick);
      await _meshService.startDiscovery(nick);
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        title: Text(
          '// P2P РАДАР',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
          ),
        ),
        iconTheme: IconThemeData(color: primary),
      ),
      body: Column(
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            color: surface,
            child: Column(
              children: [
                Text(
                  _statusText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _permissionsGranted ? primary : Colors.redAccent,
                    fontFamily: 'monospace',
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _meshService.isDiscovering
                          ? Colors.green.shade800
                          : primary,
                      foregroundColor: Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _requesting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Icon(
                            _meshService.isDiscovering
                                ? Icons.stop
                                : Icons.radar,
                          ),
                    label: Text(
                      _requesting
                          ? 'ЗАПРОС РАЗРЕШЕНИЙ...'
                          : _meshService.isDiscovering
                              ? 'ОСТАНОВИТЬ ПОИСК'
                              : 'НАЧАТЬ ПОИСК',
                    ),
                    onPressed: _requesting ? null : _toggleSearch,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _meshService.discoveredEndpoints.isEmpty
                ? Center(
                    child: Text(
                      '// УСТРОЙСТВА НЕ НАЙДЕНЫ\nВключите поиск у обоих устройств',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: primary.withValues(alpha: 0.5),
                        fontFamily: 'monospace',
                        fontSize: 12,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: _meshService.discoveredEndpoints.length,
                    itemBuilder: (context, i) {
                      final entry =
                          _meshService.discoveredEndpoints.entries.elementAt(i);
                      return Card(
                        color: surface,
                        child: ListTile(
                          leading: Icon(Icons.bluetooth, color: primary),
                          title: Text(
                            entry.value,
                            style: const TextStyle(color: Colors.white),
                          ),
                          trailing: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: primary,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('ЧАТ'),
                            onPressed: () => _meshService.connectToDevice(
                              'Ather User',
                              entry.key,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
