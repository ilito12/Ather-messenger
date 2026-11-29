import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/services/lock_service.dart';
import 'package:ather_messenger/services/security_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

/// Единый экран БЕЗОПАСНОСТЬ И СЕССИИ
/// Вкладки: ЗАЩИТА · СЕССИИ · ДОВЕРЕННЫЕ · ИСТОРИЯ
class SecuritySessionsScreen extends StatefulWidget {
  const SecuritySessionsScreen({super.key});

  @override
  State<SecuritySessionsScreen> createState() => _SecuritySessionsScreenState();
}

class _SecuritySessionsScreenState extends State<SecuritySessionsScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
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
          '// БЕЗОПАСНОСТЬ И СЕССИИ',
          style: TextStyle(
            color: primary,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            letterSpacing: 1.0,
            fontSize: 13,
          ),
        ),
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          labelColor: primary,
          unselectedLabelColor: primary.withValues(alpha: 0.45),
          indicatorColor: primary,
          indicatorWeight: 2,
          labelStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.0,
          ),
          tabs: const [
            Tab(text: 'ЗАЩИТА'),
            Tab(text: 'СЕССИИ'),
            Tab(text: 'ДОВЕРЕННЫЕ'),
            Tab(text: 'ИСТОРИЯ'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: const [
          _ProtectionTab(),
          _SessionsTab(),
          _TrustedDevicesTab(),
          _LoginHistoryTab(),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 1. TAB — ЗАЩИТА (PIN + биометрия)
// ═══════════════════════════════════════════════════════════════════════════
class _ProtectionTab extends StatefulWidget {
  const _ProtectionTab();

  @override
  State<_ProtectionTab> createState() => _ProtectionTabState();
}

class _ProtectionTabState extends State<_ProtectionTab> {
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
    if (mounted) setState(() => _enabled = v);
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
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
        ),
        title: Text(title,
            style: TextStyle(
                color: theme.primaryColor,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700)),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          maxLength: 6,
          keyboardType: TextInputType.number,
          autofocus: true,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 22,
            letterSpacing: 8,
            fontFamily: 'monospace',
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: const TextStyle(
                color: Colors.white30, letterSpacing: 0, fontSize: 13),
            counterText: '',
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(
                  color: theme.primaryColor.withValues(alpha: 0.25)),
              borderRadius: BorderRadius.circular(8),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: theme.primaryColor),
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Отмена',
                style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (v.length < 4) return;
              Navigator.pop(ctx, v);
            },
            child: Text('ОК',
                style: TextStyle(
                    color: theme.primaryColor,
                    fontWeight: FontWeight.bold)),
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

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _tile(
          icon: Icons.lock_outline,
          title: 'Блокировка PIN',
          subtitle: 'Запрашивать PIN при открытии приложения',
          accent: primary,
          surface: surface,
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
            surface: surface,
            onTap: _changePin,
          ),
          if (_bioAvailable)
            _tile(
              icon: Icons.fingerprint,
              title: 'Биометрия',
              subtitle: 'Отпечаток пальца / Face ID',
              accent: primary,
              surface: surface,
              trailing: Switch(
                value: _bio,
                activeColor: primary,
                onChanged: (v) async {
                  await LockService.setBiometricEnabled(v);
                  if (mounted) setState(() => _bio = v);
                },
              ),
            ),
        ],
        const SizedBox(height: 20),
        _hintBlock(
          primary: primary,
          text:
          'PIN и биометрия защищают вход в приложение, если телефон '
              'попадёт в чужие руки.',
        ),
      ],
    );
  }

  Widget _tile({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color accent,
    required Color surface,
    VoidCallback? onTap,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: accent.withValues(alpha: 0.22)),
            ),
            child: ListTile(
              leading: Icon(icon, color: accent),
              title: Text(title,
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w600)),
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

  Widget _hintBlock({required Color primary, required String text}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        style: TextStyle(
          color: primary.withValues(alpha: 0.45),
          fontSize: 11,
          fontFamily: 'monospace',
          height: 1.4,
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 2. TAB — СЕССИИ
// ═══════════════════════════════════════════════════════════════════════════
class _SessionsTab extends StatefulWidget {
  const _SessionsTab();

  @override
  State<_SessionsTab> createState() => _SessionsTabState();
}

class _SessionsTabState extends State<_SessionsTab> {
  List<Map<String, dynamic>> _sessions = [];
  bool _loading = true;
  String _myFingerprint = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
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
    final ok = await _confirm(
      title: 'Завершить сессию?',
      body: 'Устройство: ${session['device_name'] ?? 'Unknown'}\n'
          'IP: ${session['ip_address'] ?? '—'}',
      action: 'Завершить',
    );
    if (ok != true) return;
    await SecurityService.revokeSession(session['id'] as String);
    await _load();
  }

  Future<void> _revokeAllOthers() async {
    final ok = await _confirm(
      title: 'Разлогинить все?',
      body: 'Все сессии, кроме текущей, будут завершены.',
      action: 'Разлогинить',
    );
    if (ok != true) return;
    final count = await SecurityService.revokeAllOtherSessions();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Разлогинено сессий: $count')),
    );
    await _load();
  }

  Future<bool?> _confirm({
    required String title,
    required String body,
    required String action,
  }) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
        ),
        title: Text(title,
            style: TextStyle(
                color: theme.primaryColor,
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w700)),
        content: Text(body,
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Отмена',
                style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action,
                style: const TextStyle(
                    color: Color(0xFFFF6B7A),
                    fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Stack(
      children: [
        if (_loading)
          Center(child: CircularProgressIndicator(color: primary))
        else if (_sessions.isEmpty)
          _empty(primary, Icons.devices_other, '// НЕТ АКТИВНЫХ СЕССИЙ')
        else
          RefreshIndicator(
            color: primary,
            onRefresh: _load,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _sessions.length,
              itemBuilder: (_, i) {
                final s = _sessions[i];
                final isCurrent = s['fingerprint'] == _myFingerprint;
                return _sessionTile(s, isCurrent, primary, surface);
              },
            ),
          ),
        if (!_loading && _sessions.length > 1)
          Positioned(
            right: 16,
            bottom: 16,
            child: FloatingActionButton.extended(
              backgroundColor: surface,
              foregroundColor: const Color(0xFFFF6B7A),
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: BorderSide(color: const Color(0xFFFF6B7A).withValues(alpha: 0.4)),
              ),
              onPressed: _revokeAllOthers,
              icon: const Icon(Icons.logout, size: 18),
              label: const Text('РАЗЛОГИНИТЬ ВСЁ',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  )),
            ),
          ),
      ],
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
              ? primary.withValues(alpha: 0.55)
              : primary.withValues(alpha: 0.16),
          width: isCurrent ? 1.4 : 1,
        ),
      ),
      child: Row(
        children: [
          Icon(
            _iconFor(s['device_type']?.toString()),
            color: isCurrent ? primary : Colors.white54,
            size: 30,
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
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('ЭТО УСТРОЙСТВО',
                            style: TextStyle(
                              color: primary,
                              fontSize: 9,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                            )),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text('IP: ${s['ip_address'] ?? '—'}',
                    style: const TextStyle(
                        color: Colors.grey, fontSize: 11)),
                const SizedBox(height: 2),
                Text(_formatTime(lastActive),
                    style: const TextStyle(
                        color: Colors.grey, fontSize: 11)),
              ],
            ),
          ),
          if (!isCurrent)
            IconButton(
              icon: const Icon(Icons.close, color: Color(0xFFFF6B7A)),
              tooltip: 'Завершить',
              onPressed: () => _revokeOne(s),
            ),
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

// ═══════════════════════════════════════════════════════════════════════════
// 3. TAB — ДОВЕРЕННЫЕ УСТРОЙСТВА
// ═══════════════════════════════════════════════════════════════════════════
class _TrustedDevicesTab extends StatefulWidget {
  const _TrustedDevicesTab();

  @override
  State<_TrustedDevicesTab> createState() => _TrustedDevicesTabState();
}

class _TrustedDevicesTabState extends State<_TrustedDevicesTab> {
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
    if (mounted) setState(() => _loading = true);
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
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3)),
        ),
        title: Text('Убрать доверие?',
            style: TextStyle(
                color: theme.primaryColor,
                fontFamily: 'monospace',
                fontSize: 15,
                fontWeight: FontWeight.w700)),
        content: Text(device['device_name']?.toString() ?? 'Unknown',
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Отмена',
                style:
                TextStyle(color: theme.primaryColor.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Убрать',
                style: TextStyle(
                    color: Color(0xFFFF6B7A), fontWeight: FontWeight.bold)),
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
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    if (_loading) {
      return Center(child: CircularProgressIndicator(color: primary));
    }

    return RefreshIndicator(
      color: primary,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!_isCurrentTrusted) _trustBanner(primary),
          if (_devices.isEmpty)
            _empty(primary, Icons.shield_outlined,
                '// НЕТ ДОВЕРЕННЫХ УСТРОЙСТВ')
          else
            ..._devices.map((d) => _deviceTile(d, primary, surface)),
          const SizedBox(height: 24),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Доверенные устройства не получают push-алерты при входе в аккаунт.',
              style: TextStyle(
                color: primary.withValues(alpha: 0.45),
                fontSize: 11,
                fontFamily: 'monospace',
                height: 1.4,
              ),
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
        color: primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.3)),
      ),
      child: Column(
        children: [
          Icon(Icons.shield_outlined, color: primary, size: 30),
          const SizedBox(height: 8),
          const Text(
            'Это устройство не в списке доверенных',
            style: TextStyle(
                color: Colors.white, fontWeight: FontWeight.w600),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 6),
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
              elevation: 0,
              padding:
              const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
            ),
            icon: const Icon(Icons.verified_user, size: 18),
            label: const Text('Доверять этому устройству',
                style: TextStyle(
                    fontWeight: FontWeight.w700, fontSize: 12)),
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
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: Row(
        children: [
          Icon(Icons.verified_user,
              color: isCurrent ? primary : primary.withValues(alpha: 0.7),
              size: 26),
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
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                    if (isCurrent)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text('ЭТО',
                            style: TextStyle(
                                color: primary,
                                fontSize: 9,
                                fontWeight: FontWeight.w700)),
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
            icon: const Icon(Icons.delete_outline,
                color: Color(0xFFFF6B7A)),
            tooltip: 'Убрать доверие',
            onPressed: () => _untrust(d),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 4. TAB — ИСТОРИЯ ВХОДОВ
// ═══════════════════════════════════════════════════════════════════════════
class _LoginHistoryTab extends StatefulWidget {
  const _LoginHistoryTab();

  @override
  State<_LoginHistoryTab> createState() => _LoginHistoryTabState();
}

class _LoginHistoryTabState extends State<_LoginHistoryTab> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final list = await SecurityService.listLoginHistory();
    if (!mounted) return;
    setState(() {
      _items = list;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    if (_loading) {
      return Center(child: CircularProgressIndicator(color: primary));
    }

    if (_items.isEmpty) {
      return _empty(primary, Icons.history, '// НЕТ ЗАПИСЕЙ');
    }

    return RefreshIndicator(
      color: primary,
      onRefresh: _load,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _items.length,
        itemBuilder: (_, i) {
          final e = _items[i];
          final dt = e['created_at'] != null
              ? DateTime.tryParse(e['created_at'].toString())?.toLocal()
              : null;
          final isNew = e['is_new_device'] == true;
          final isSusp = e['is_suspicious'] == true;

          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSusp
                    ? const Color(0xFFFFBB44).withValues(alpha: 0.5)
                    : primary.withValues(alpha: 0.16),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  isSusp ? Icons.warning_amber : Icons.login,
                  color: isSusp ? const Color(0xFFFFBB44) : primary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e['device_name']?.toString() ?? 'Unknown',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'IP: ${e['ip_address'] ?? '—'}',
                        style: const TextStyle(
                            color: Colors.grey, fontSize: 11),
                      ),
                      if (dt != null)
                        Text(
                          '${dt.day}.${dt.month}.${dt.year}  '
                              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}',
                          style: const TextStyle(
                              color: Colors.grey, fontSize: 11),
                        ),
                    ],
                  ),
                ),
                if (isNew)
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Text('НОВОЕ',
                        style: TextStyle(
                            color: primary,
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.6)),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// Общий empty-виджет
// ═══════════════════════════════════════════════════════════════════════════
Widget _empty(Color primary, IconData icon, String text) {
  return Center(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: primary.withValues(alpha: 0.55), size: 60),
          const SizedBox(height: 16),
          Text(text,
              style: TextStyle(
                color: primary.withValues(alpha: 0.6),
                fontSize: 13,
                fontFamily: 'monospace',
                letterSpacing: 1.1,
              )),
        ],
      ),
    ),
  );
}