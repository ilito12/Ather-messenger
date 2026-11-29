import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/security_service.dart';

class TrustedDevicesScreen extends StatefulWidget {
  const TrustedDevicesScreen({super.key});

  @override
  State<TrustedDevicesScreen> createState() => _TrustedDevicesScreenState();
}

class _TrustedDevicesScreenState extends State<TrustedDevicesScreen> {
  List<Map<String, dynamic>> _devices = [];
  bool _loading = true;
  String _myFingerprint = '';
  bool _isCurrentTrusted = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    _myFingerprint = await SecurityService.getDeviceFingerprint();
    final list = await SecurityService.listTrustedDevices();
    if (!mounted) return;
    setState(() {
      _devices = list;
      _isCurrentTrusted =
          list.any((d) => d['fingerprint'] == _myFingerprint);
      _loading = false;
    });
  }

  Future<void> _trustCurrent() async {
    await SecurityService.trustCurrentDevice();
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Устройство добавлено в доверенные')),
    );
  }

  Future<void> _untrust(Map<String, dynamic> device) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('Убрать доверие?',
            style: TextStyle(color: Colors.white)),
        content: Text(
          device['device_name']?.toString() ?? 'Unknown',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Убрать',
                style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await SecurityService.untrustDevice(device['id'] as String);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;

    return Scaffold(
      backgroundColor: themeProvider.backgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text('// ДОВЕРЕННЫЕ УСТРОЙСТВА',
            style: TextStyle(
              color: primary,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
              letterSpacing: 1.0,
              fontSize: 13,
            )),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_isCurrentTrusted)
            _trustBanner(primary),
          if (_devices.isEmpty)
            _empty(primary)
          else
            ..._devices.map((d) => _deviceTile(d, primary, surface)),
          const SizedBox(height: 24),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Доверенные устройства не получают push-алерты '
                  'при входе в аккаунт.',
              style: TextStyle(color: Colors.grey, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _trustBanner(Color primary) {
    return Container(
      margin: const EdgeInsets.only(bottom: 20),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.5)),
      ),
      child: Column(
        children: [
          Icon(Icons.shield_outlined, color: primary, size: 32),
          const SizedBox(height: 8),
          const Text(
            'Это устройство не в списке доверенных',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Доверяйте только личным устройствам',
            style: TextStyle(color: Colors.white54, fontSize: 11),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primary,
              foregroundColor: Colors.black,
              padding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            ),
            icon: const Icon(Icons.verified_user, size: 18),
            label: const Text('Доверять этому устройству',
                style: TextStyle(fontWeight: FontWeight.bold)),
            onPressed: _trustCurrent,
          ),
        ],
      ),
    );
  }

  Widget _deviceTile(
      Map<String, dynamic> d, Color primary, Color surface) {
    final isCurrent = d['fingerprint'] == _myFingerprint;
    final addedAt = d['added_at'] != null
        ? DateTime.tryParse(d['added_at'].toString())?.toLocal()
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user,
              color: isCurrent ? primary : Colors.greenAccent, size: 28),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        d['device_name']?.toString() ?? 'Unknown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('ЭТО',
                            style: TextStyle(
                                color: primary,
                                fontSize: 9,
                                fontWeight: FontWeight.bold)),
                      ),
                  ],
                ),
                if (addedAt != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Добавлено: ${addedAt.day}.${addedAt.month}.${addedAt.year}',
                      style:
                      const TextStyle(color: Colors.grey, fontSize: 11),
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            tooltip: 'Убрать доверие',
            onPressed: () => _untrust(d),
          ),
        ],
      ),
    );
  }

  Widget _empty(Color primary) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        children: [
          Icon(Icons.shield_outlined, color: primary, size: 64),
          const SizedBox(height: 16),
          const Text('// НЕТ ДОВЕРЕННЫХ УСТРОЙСТВ',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
        ],
      ),
    );
  }
}