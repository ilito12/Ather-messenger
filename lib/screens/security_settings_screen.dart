import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/services/lock_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class SecuritySettingsScreen extends StatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  State<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends State<SecuritySettingsScreen> {
  bool _enabled = false;
  bool _bio = false;
  bool _hasPin = false;
  bool _bioAvailable = false;
  final _auth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final e = await LockService.isEnabled();
    final b = await LockService.isBiometricEnabled();
    final h = await LockService.hasPin();
    bool ba = false;
    try {
      ba = await _auth.canCheckBiometrics && await _auth.isDeviceSupported();
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _enabled = e;
      _bio = b;
      _hasPin = h;
      _bioAvailable = ba;
    });
  }

  Future<void> _toggleEnabled(bool v) async {
    if (v && !_hasPin) {
      final pin = await _askPin('Придумайте PIN', 'Минимум 4 цифры');
      if (pin == null) return;
      await LockService.setPin(pin);
      _hasPin = true;
    }
    await LockService.setEnabled(v);
    setState(() => _enabled = v);
  }

  Future<void> _changePin() async {
    final pin = await _askPin('Новый PIN', 'Минимум 4 цифры');
    if (pin == null) return;
    await LockService.setPin(pin);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('PIN обновлён')),
    );
  }

  Future<String?> _askPin(String title, String hint) async {
    final ctrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF121212),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          maxLength: 6,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: const TextStyle(
              color: Colors.white, fontSize: 22, letterSpacing: 8,
              fontFamily: 'monospace'),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(color: Colors.white30, letterSpacing: 0),
            counterText: '',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (v.length < 4) return;
              Navigator.pop(ctx, v);
            },
            child: const Text('ОК'),
          ),
        ],
      ),
    );
    return result;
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
        title: Text('// БЕЗОПАСНОСТЬ',
            style: TextStyle(
                color: primary,
                fontWeight: FontWeight.w900,
                fontFamily: 'monospace',
                letterSpacing: 1.3)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _tile(
            icon: Icons.lock_outline,
            title: 'Блокировка PIN',
            subtitle: 'Запрашивать PIN при открытии',
            accent: primary,
            trailing: Switch(
              value: _enabled,
              activeColor: primary,
              onChanged: _toggleEnabled,
            ),
          ),
          if (_enabled && _hasPin) ...[
            _tile(
              icon: Icons.password,
              title: 'Изменить PIN',
              subtitle: 'Сменить текущий PIN-код',
              accent: primary,
              onTap: _changePin,
            ),
            if (_bioAvailable)
              _tile(
                icon: Icons.fingerprint,
                title: 'Биометрия',
                subtitle: 'Отпечаток пальца / Face ID',
                accent: primary,
                trailing: Switch(
                  value: _bio,
                  activeColor: primary,
                  onChanged: (v) async {
                    await LockService.setBiometricEnabled(v);
                    setState(() => _bio = v);
                  },
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: const Color(0xFF1A1F1E),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.3)),
            ),
            child: ListTile(
              leading: Icon(icon, color: accent),
              title: Text(title,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.bold)),
              subtitle: Text(subtitle,
                  style: const TextStyle(color: Colors.grey, fontSize: 12)),
              trailing: trailing ??
                  Icon(Icons.arrow_forward_ios, color: accent, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}