import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/security_service.dart';

class SessionsScreen extends StatefulWidget {
  const SessionsScreen({super.key});

  @override
  State<SessionsScreen> createState() => _SessionsScreenState();
}

class _SessionsScreenState extends State<SessionsScreen> {
  List<Map<String, dynamic>> _sessions = [];
  bool _loading = true;
  String _myFingerprint = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    _myFingerprint = await SecurityService.getDeviceFingerprint();
    final list = await SecurityService.listSessions();
    if (!mounted) return;
    setState(() {
      _sessions = list;
      _loading = false;
    });
  }

  Future<void> _revokeOne(Map<String, dynamic> session) async {
    final isCurrent = session['fingerprint'] == _myFingerprint;
    if (isCurrent) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Нельзя завершить текущую сессию')),
      );
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('Завершить сессию?',
            style: TextStyle(color: Colors.white)),
        content: Text(
          'Устройство: ${session['device_name'] ?? 'Unknown'}\n'
              'IP: ${session['ip_address'] ?? '—'}',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Завершить',
                style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );

    if (ok != true) return;
    await SecurityService.revokeSession(session['id'] as String);
    await _load();
  }

  Future<void> _revokeAllOthers() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.black,
        title: const Text('Разлогинить все?',
            style: TextStyle(color: Colors.white)),
        content: const Text(
          'Все сессии, кроме текущей, будут завершены.',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Разлогинить',
                style: TextStyle(color: Colors.redAccent)),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final count = await SecurityService.revokeAllOtherSessions();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Разлогинено сессий: $count')),
    );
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
        title: Text('// АКТИВНЫЕ СЕССИИ',
            style: TextStyle(
              color: primary,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
              letterSpacing: 1.2,
            )),
        actions: [
          IconButton(
            icon: Icon(Icons.logout, color: Colors.redAccent),
            tooltip: 'Разлогинить все, кроме текущей',
            onPressed: _revokeAllOthers,
          ),
        ],
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : _sessions.isEmpty
          ? _empty(primary)
          : RefreshIndicator(
        color: primary,
        onRefresh: _load,
        child: ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: _sessions.length,
          itemBuilder: (_, i) {
            final s = _sessions[i];
            final isCurrent =
                s['fingerprint'] == _myFingerprint;
            return _sessionTile(s, isCurrent, primary, surface);
          },
        ),
      ),
    );
  }

  Widget _sessionTile(
      Map<String, dynamic> s,
      bool isCurrent,
      Color primary,
      Color surface,
      ) {
    final lastActive = s['last_active'] != null
        ? DateTime.tryParse(s['last_active'].toString())?.toLocal()
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isCurrent
              ? primary.withValues(alpha: 0.8)
              : primary.withValues(alpha: 0.25),
          width: isCurrent ? 1.8 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            _iconFor(s['device_type']?.toString()),
            color: isCurrent ? primary : Colors.white54,
            size: 32,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        s['device_name']?.toString() ?? 'Unknown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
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
                        child: Text('ЭТО УСТРОЙСТВО',
                            style: TextStyle(
                              color: primary,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            )),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'IP: ${s['ip_address'] ?? '—'}',
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  _formatTime(lastActive),
                  style: const TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
          ),
          if (!isCurrent)
            IconButton(
              icon: const Icon(Icons.close, color: Colors.redAccent),
              tooltip: 'Завершить',
              onPressed: () => _revokeOne(s),
            ),
        ],
      ),
    );
  }

  Widget _empty(Color primary) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.devices_other, color: primary, size: 64),
          const SizedBox(height: 16),
          const Text('// НЕТ АКТИВНЫХ СЕССИЙ',
              style: TextStyle(color: Colors.white70, fontSize: 14)),
        ],
      ),
    );
  }

  IconData _iconFor(String? type) {
    switch (type) {
      case 'android':
        return Icons.android;
      case 'ios':
        return Icons.phone_iphone;
      case 'windows':
        return Icons.desktop_windows;
      case 'macos':
        return Icons.laptop_mac;
      case 'linux':
        return Icons.computer;
      case 'web':
        return Icons.public;
      default:
        return Icons.devices;
    }
  }

  String _formatTime(DateTime? dt) {
    if (dt == null) return 'Активность: неизвестно';
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Сейчас активно';
    if (diff.inMinutes < 60) return '${diff.inMinutes} мин назад';
    if (diff.inHours < 24) return '${diff.inHours} ч назад';
    return '${diff.inDays} дн назад';
  }
}