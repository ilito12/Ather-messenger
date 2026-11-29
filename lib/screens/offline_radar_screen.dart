import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/nearby_mesh_service.dart';
import 'package:ather_messenger/screens/nearby_chat_screen.dart'; // Создадим ниже

class OfflineRadarScreen extends StatefulWidget {
  const OfflineRadarScreen({super.key});

  @override
  State<OfflineRadarScreen> createState() => _OfflineRadarScreenState();
}

class _OfflineRadarScreenState extends State<OfflineRadarScreen> {
  final _mesh = NearbyMeshService();
  bool _isScanning = false;
  final Map<String, String> _foundDevices = {}; // id -> name
  String _myName = 'Ather User';

  @override
  void initState() {
    super.initState();
    _initUser();
    _mesh.onDeviceFound = (id, name) {
      if (mounted) setState(() => _foundDevices[id] = name);
    };
    _mesh.onDeviceLost = (id) {
      if (mounted) setState(() => _foundDevices.remove(id));
    };
    _mesh.onConnected = (id, name) {
      if (mounted) {
        setState(() => _isScanning = false);
        // Переходим в чат
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => NearbyChatScreen(
              endpointId: id,
              peerName: name,
              mesh: _mesh,
            ),
          ),
        ).then((_) {
          // При возврате возобновляем поиск
          if (mounted) _startScan();
        });
      }
    };
  }

  Future<void> _initUser() async {
    try {
      final uid = Supabase.instance.client.auth.currentUser?.id;
      if (uid != null) {
        final p = await Supabase.instance.client
            .from('profiles')
            .select('username')
            .eq('id', uid)
            .maybeSingle();
        if (mounted && p != null && p['username'] != null) {
          setState(() => _myName = p['username']);
        }
      }
    } catch (_) {}
  }

  Future<void> _startScan() async {
    setState(() {
      _isScanning = true;
      _foundDevices.clear();
    });
    final ok1 = await _mesh.startAdvertising(_myName);
    final ok2 = await _mesh.startDiscovery(_myName);
    if (!ok1 || !ok2) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ошибка: проверьте Bluetooth и Wi-Fi'),
            backgroundColor: Colors.redAccent,
          ),
        );
        setState(() => _isScanning = false);
      }
    }
  }

  Future<void> _stopScan() async {
    await _mesh.stopAll();
    if (mounted) {
      setState(() {
        _isScanning = false;
        _foundDevices.clear();
      });
    }
  }

  @override
  void dispose() {
    _mesh.stopAll(); // Отключаем радио при выходе
    _mesh.onDeviceFound = null;
    _mesh.onDeviceLost = null;
    _mesh.onConnected = null;
    super.dispose();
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
        iconTheme: IconThemeData(color: primary),
        title: Text('// ОФЛАЙН РАДАР',
            style: TextStyle(
                color: primary,
                fontFamily: 'monospace',
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2)),
        actions: [
          IconButton(
            icon: Icon(_isScanning ? Icons.stop : Icons.play_arrow,
                color: primary),
            onPressed: _isScanning ? _stopScan : _startScan,
            tooltip: _isScanning ? 'Остановить' : 'Начать поиск',
          ),
        ],
      ),
      body: Center(
        child: _isScanning
            ? _buildRadar(primary)
            : _buildStartScreen(primary, surface),
      ),
    );
  }

  Widget _buildStartScreen(Color primary, Color surface) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(Icons.wifi_tethering,
            size: 80, color: primary.withValues(alpha: 0.5)),
        const SizedBox(height: 20),
        Text('ОФЛАЙН-РЕЖИМ',
            style: TextStyle(
                color: primary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace')),
        const SizedBox(height: 10),
        const Text(
          'Общайтесь без интернета\nчерез Bluetooth и Wi-Fi Direct',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.grey, fontSize: 13, height: 1.5),
        ),
        const SizedBox(height: 30),
        ElevatedButton.icon(
          onPressed: _startScan,
          icon: const Icon(Icons.radar),
          label: const Text('НАЧАТЬ ПОИСК'),
          style: ElevatedButton.styleFrom(
            backgroundColor: primary,
            foregroundColor: Colors.black,
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12)),
          ),
        ),
      ],
    );
  }

  Widget _buildRadar(Color primary) {
    // Простая имитация радара (пульсация)
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.5, end: 1.0),
          duration: const Duration(seconds: 2),
          curve: Curves.easeOut,
          builder: (context, value, child) {
            return Container(
              width: 200 * value,
              height: 200 * value,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                    color: primary.withValues(alpha: 2.0 - value * 2), // Затухание
                    width: 2),
              ),
              child: Center(
                child: Icon(Icons.radar, size: 40 * value, color: primary),
              ),
            );
          },
          onEnd: () {
            if (mounted && _isScanning) setState(() {});
          },
        ),
        const SizedBox(height: 40),
        Text('Сканирование...',
            style: TextStyle(
                color: primary,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace')),
        const SizedBox(height: 20),
        Expanded(
          child: _foundDevices.isEmpty
              ? const Center(
              child: Text('Устройства не найдены',
                  style: TextStyle(color: Colors.grey)))
              : ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: _foundDevices.length,
            itemBuilder: (context, i) {
              final id = _foundDevices.keys.elementAt(i);
              final name = _foundDevices.values.elementAt(i);
              return Card(
                color: Theme.of(context).cardColor,
                child: ListTile(
                  leading: Icon(Icons.smartphone, color: primary),
                  title: Text(name,
                      style: const TextStyle(color: Colors.white)),
                  trailing: Icon(Icons.link, color: primary),
                  onTap: () => _mesh.connectToDevice(_myName, id),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}