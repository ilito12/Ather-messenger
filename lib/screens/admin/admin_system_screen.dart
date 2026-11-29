import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/models/admin_models.dart';
import 'package:ather_messenger/services/admin_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class AdminSystemScreen extends StatefulWidget {
  const AdminSystemScreen({super.key});

  @override
  State<AdminSystemScreen> createState() => _AdminSystemScreenState();
}

class _AdminSystemScreenState extends State<AdminSystemScreen> {
  final _admin = AdminService();
  final _supabase = Supabase.instance.client;
  final _broadcastCtl = TextEditingController();
  final _forceLogoutCtl = TextEditingController();

  bool _sending = false;
  bool _loadingMetrics = true;
  bool _loadingFlags = true;
  bool _isMaintenanceMode = false;
  bool _clearingCache = false;

  Map<String, dynamic> _metrics = {};
  List<Map<String, dynamic>> _flags = [];

  @override
  void initState() {
    super.initState();
    _loadMetrics();
    _loadFlags();
  }

  @override
  void dispose() {
    _broadcastCtl.dispose();
    _forceLogoutCtl.dispose();
    super.dispose();
  }

  String _roleLabel(AdminRole role) {
    switch (role) {
      case AdminRole.root: return '[ROOT]';
      case AdminRole.admin1: return '[ADMIN-1]';
      case AdminRole.admin2: return '[ADMIN-2]';
      case AdminRole.admin3: return '[ADMIN-3]';
      case AdminRole.admin4: return '[ADMIN-4]';
      case AdminRole.admin5: return '[ADMIN-5]';
      case AdminRole.moderator: return '[MOD]';
      case AdminRole.user: return '';
      case AdminRole.unknown: return '[?]';
    }
  }

  int _roleLevel(AdminRole role) {
    switch (role) {
      case AdminRole.root: return 6;
      case AdminRole.admin1: return 5;
      case AdminRole.admin2: return 4;
      case AdminRole.admin3: return 3;
      case AdminRole.admin4: return 2;
      case AdminRole.admin5: return 1;
      case AdminRole.moderator: return 0;
      case AdminRole.user: return -1;
      case AdminRole.unknown: return -2;
    }
  }

  Future<void> _loadMetrics() async {
    setState(() => _loadingMetrics = true);
    try {
      final res = await _admin.getMetrics();
      if (!mounted) return;
      setState(() {
        _metrics = Map<String, dynamic>.from(res);
        _loadingMetrics = false;
      });
    } catch (e) {
      debugPrint('SYS// SYSTEM: metrics error: $e');
      if (mounted) setState(() => _loadingMetrics = false);
    }
  }

  Future<void> _loadFlags() async {
    setState(() => _loadingFlags = true);
    List<Map<String, dynamic>> flags = const [];

    try {
      flags = await _admin.getFeatureFlags();
    } catch (e) {
      debugPrint('SYS// SYSTEM: flags via admin-action error: $e');
    }

    if (flags.isEmpty) {
      try {
        final res = await _supabase.from('feature_flags').select().order('key', ascending: true);
        flags = List<Map<String, dynamic>>.from(res);
      } catch (e) {
        debugPrint('SYS// SYSTEM: flags fallback error: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _flags = flags;
      _loadingFlags = false;
      final maintenance = flags.firstWhere((f) => f['key'] == 'maintenance_mode', orElse: () => const <String, dynamic>{});
      _isMaintenanceMode = maintenance['enabled'] == true;
    });
  }

  Future<void> _toggleFlag(String key, bool enabled) async {
    try {
      await _admin.toggleFeatureFlag(key: key, value: enabled);
      _snack('$key = $enabled', Colors.green);
      _loadFlags();
      if (key == 'maintenance_mode') setState(() => _isMaintenanceMode = enabled);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    }
  }

  Future<void> _sendBroadcast() async {
    final msg = _broadcastCtl.text.trim();
    if (msg.isEmpty) return;

    setState(() => _sending = true);
    try {
      await _admin.sendBroadcast(msg, title: 'Системное сообщение', body: msg);
      _broadcastCtl.clear();
      _snack('Рассылка отправлена', Colors.green);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _forceLogout() async {
    final input = _forceLogoutCtl.text.trim();
    if (input.isEmpty) {
      _snack('Введите @username или UUID', Colors.orangeAccent);
      return;
    }

    String? userId;
    try {
      if (input.length == 36 && input.contains('-')) {
        userId = input;
      } else {
        final clean = input.replaceAll('@', '').trim();
        final res = await _supabase.from('profiles').select('id').ilike('username', clean).maybeSingle();
        userId = res?['id']?.toString();
      }
    } catch (e) {
      _snack('Ошибка поиска: $e', Colors.redAccent);
      return;
    }

    if (userId == null) {
      _snack('Пользователь не найден', Colors.redAccent);
      return;
    }

    final ok = await _confirm(title: 'Разлогинить все сессии?', body: 'Пользователь $input будет разлогинен на всех устройствах.');
    if (ok != true) return;

    try {
      final res = await _supabase.rpc('admin_force_logout', params: {'p_user_id': userId});
      _forceLogoutCtl.clear();
      _snack('Разлогинено сессий: $res', Colors.green);
    } catch (e) {
      _snack('Ошибка: $e', Colors.redAccent);
    }
  }

  Future<void> _runSentinel() async {
    try {
      _snack('Запуск Sentinel...', Colors.blueAccent);
      await _admin.invokeAction(action: 'run_sentinel');
      _snack('Sentinel успешно выполнен', Colors.green);
    } catch (e) {
      _snack('Ошибка Sentinel: $e', Colors.redAccent);
    }
  }

  Future<void> _clearLocalCache() async {
    setState(() => _clearingCache = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();
      _snack('Локальный кэш очищен', Colors.green);
    } catch (e) {
      _snack('Ошибка очистки: $e', Colors.redAccent);
    } finally {
      if (mounted) setState(() => _clearingCache = false);
    }
  }

  void _snack(String t, Color c) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t, style: const TextStyle(fontFamily: 'monospace')), backgroundColor: c));
  }

  Future<bool?> _confirm({required String title, required String body}) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: theme.surfaceColor,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: theme.primaryColor.withValues(alpha: 0.3))),
        title: Text(title, style: TextStyle(color: theme.primaryColor, fontFamily: 'monospace', fontSize: 14, fontWeight: FontWeight.w700)),
        content: Text(body, style: const TextStyle(color: Colors.white70, fontSize: 13)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text('Отмена', style: TextStyle(color: theme.primaryColor.withValues(alpha: 0.7)))),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text('OK', style: TextStyle(color: theme.primaryColor, fontWeight: FontWeight.w700))),
        ],
      ),
    );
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
        title: Text('// СИСТЕМА', style: TextStyle(color: primary, fontFamily: theme.fontFamily, fontWeight: FontWeight.w700, letterSpacing: 1.2, fontSize: 14)),
        actions: [IconButton(icon: Icon(Icons.refresh, color: primary), onPressed: () { _loadMetrics(); _loadFlags(); })],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionLabel('ГЛОБАЛЬНЫЙ СТАТУС', primary),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: _isMaintenanceMode ? Colors.red.withValues(alpha: 0.1) : surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _isMaintenanceMode ? Colors.redAccent : primary.withValues(alpha: 0.16)),
            ),
            child: Row(
              children: [
                Icon(_isMaintenanceMode ? Icons.warning_amber_rounded : Icons.check_circle_outline, color: _isMaintenanceMode ? Colors.redAccent : primary, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(_isMaintenanceMode ? 'РЕЖИМ ОБСЛУЖИВАНИЯ' : 'СИСТЕМА РАБОТАЕТ', style: TextStyle(color: _isMaintenanceMode ? Colors.redAccent : primary, fontWeight: FontWeight.bold, fontSize: 13)),
                      Text(_isMaintenanceMode ? 'Доступ для юзеров ограничен' : 'Все сервисы в норме', style: const TextStyle(color: Colors.grey, fontSize: 11)),
                    ],
                  ),
                ),
                Switch(value: _isMaintenanceMode, activeColor: Colors.redAccent, onChanged: (v) => _toggleFlag('maintenance_mode', v)),
              ],
            ),
          ),
          const SizedBox(height: 16),
          _sectionLabel('ИНФО', primary),
          _card(primary, surface, [
            _info('Роль', _roleLabel(_admin.role)),
            _info('Уровень', '${_roleLevel(_admin.role)}'),
            _info('Макс. бан', '${_admin.permissions.banMaxDays} дн.'),
            _info('Версия', 'BETA 3.0'),
          ]),
          const SizedBox(height: 16),
          _sectionLabel('МЕТРИКИ', primary),
          if (_loadingMetrics)
            Center(child: Padding(padding: const EdgeInsets.all(24), child: CircularProgressIndicator(color: primary)))
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 10,
              mainAxisSpacing: 10,
              childAspectRatio: 1.6,
              children: [
                _metricCard('Юзеров', _metrics['users_total'], primary, surface),
                _metricCard('+24ч', _metrics['users_today'], primary, surface),
                _metricCard('Чатов', _metrics['chats_total'], primary, surface),
                _metricCard('Сообщений', _metrics['messages_total'], primary, surface),
                _metricCard('Premium', _metrics['premium_total'], const Color(0xFFFFC560), surface),
                _metricCard('Банов', _metrics['users_banned'], const Color(0xFFFF6B7A), surface),
                _metricCard('Сессий активн.', _metrics['sessions_active'], primary, surface),
                _metricCard('Жалоб', _metrics['reports_pending'], const Color(0xFFFFBB44), surface),
              ],
            ),
          const SizedBox(height: 20),
          _sectionLabel('FEATURE FLAGS', primary),
          if (_loadingFlags)
            Center(child: Padding(padding: const EdgeInsets.all(24), child: CircularProgressIndicator(color: primary)))
          else
            _card(primary, surface, [
              for (int i = 0; i < _flags.length; i++) ...[
                _flagRow(_flags[i], primary),
                if (i < _flags.length - 1) Divider(color: Colors.white.withValues(alpha: 0.06), height: 1),
              ],
            ]),
          const SizedBox(height: 20),
          _sectionLabel('ИНСТРУМЕНТЫ', primary),
          _card(primary, surface, [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.auto_delete, color: primary),
              title: const Text('Очистить локальный кэш', style: TextStyle(color: Colors.white, fontSize: 13)),
              subtitle: const Text('SharedPreferences + SQLite (при следующем запуске)', style: TextStyle(color: Colors.grey, fontSize: 11)),
              trailing: _clearingCache ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: _clearLocalCache,
            ),
            const Divider(color: Colors.white10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.cleaning_services, color: primary),
              title: const Text('Запустить Sentinel', style: TextStyle(color: Colors.white, fontSize: 13)),
              subtitle: const Text('Очистка старых логов и мьютов', style: TextStyle(color: Colors.grey, fontSize: 11)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: _runSentinel,
            ),
            const Divider(color: Colors.white10),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.file_download, color: primary),
              title: const Text('Экспорт логов', style: TextStyle(color: Colors.white, fontSize: 13)),
              subtitle: const Text('Скачать последние 100 действий', style: TextStyle(color: Colors.grey, fontSize: 11)),
              trailing: const Icon(Icons.chevron_right, color: Colors.grey),
              onTap: () => _snack('Функция экспорта в разработке', Colors.orangeAccent),
            ),
          ]),
          const SizedBox(height: 20),
          _sectionLabel('ПРИНУДИТЕЛЬНЫЙ РАЗЛОГИН', primary),
          _card(primary, surface, [
            Padding(
              padding: const EdgeInsets.all(4),
              child: TextField(
                controller: _forceLogoutCtl,
                style: TextStyle(color: Colors.white, fontFamily: theme.fontFamily, fontSize: 13),
                decoration: InputDecoration(
                  hintText: '@username или UUID',
                  hintStyle: TextStyle(color: Colors.white.withValues(alpha: 0.28), fontSize: 12),
                  prefixIcon: Icon(Icons.person_off, color: primary.withValues(alpha: 0.7), size: 20),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary.withValues(alpha: 0.22))),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary, width: 1.3)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFFF6B7A), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), elevation: 0),
                icon: const Icon(Icons.logout, size: 18),
                label: Text('РАЗЛОГИНИТЬ ВСЕ СЕССИИ', style: TextStyle(fontFamily: theme.fontFamily, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 0.8)),
                onPressed: _forceLogout,
              ),
            ),
          ]),
          const SizedBox(height: 20),
          if (_admin.isRoot) ...[
            _sectionLabel('РАССЫЛКА ВСЕМ', primary),
            _card(primary, surface, [
              Padding(
                padding: const EdgeInsets.all(4),
                child: TextField(
                  controller: _broadcastCtl,
                  maxLines: 3,
                  style: TextStyle(color: primary, fontFamily: theme.fontFamily),
                  decoration: InputDecoration(
                    hintText: 'Текст рассылки...',
                    hintStyle: TextStyle(color: primary.withValues(alpha: 0.4)),
                    enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary.withValues(alpha: 0.22))),
                    focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: primary, width: 1.3)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: primary, foregroundColor: Colors.black, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)), elevation: 0),
                  icon: _sending ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black)) : const Icon(Icons.send, size: 18),
                  label: Text('ОТПРАВИТЬ РАССЫЛКУ', style: TextStyle(fontFamily: theme.fontFamily, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 0.8)),
                  onPressed: _sending ? null : _sendBroadcast,
                ),
              ),
            ]),
          ],
          const SizedBox(height: 24),
          Center(
            child: Text('ATHER MESSENGER · ADMIN', style: TextStyle(color: primary.withValues(alpha: 0.3), fontSize: 10, letterSpacing: 1.4, fontFamily: theme.fontFamily)),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 4),
      child: Text('// $text', style: TextStyle(color: primary.withValues(alpha: 0.75), fontWeight: FontWeight.w700, fontSize: 11, letterSpacing: 1.3, fontFamily: 'monospace')),
    );
  }

  // ✅ ИСПРАВЛЕНИЕ ОШИБКИ LISTTILE: Оборачиваем Column в Material
  Widget _card(Color primary, Color surface, List<Widget> children) {
    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: children),
          ),
        ),
      ),
    );
  }

  Widget _info(String k, String v) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Text(k, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          const Spacer(),
          Text(v, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 12, fontFamily: 'monospace')),
        ],
      ),
    );
  }

  Widget _metricCard(String label, dynamic value, Color color, Color surface) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('${value ?? '—'}', style: TextStyle(color: color, fontSize: 22, fontWeight: FontWeight.w900, fontFamily: 'monospace', letterSpacing: 1)),
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _flagRow(Map<String, dynamic> f, Color primary) {
    final key = f['key']?.toString() ?? '';
    final enabled = f['enabled'] == true;
    final desc = f['description']?.toString() ?? '';

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(key, style: TextStyle(color: enabled ? primary : Colors.grey, fontSize: 13, fontWeight: FontWeight.w700, fontFamily: 'monospace')),
                if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(desc, style: const TextStyle(color: Colors.grey, fontSize: 10))),
              ],
            ),
          ),
          Switch(value: enabled, activeColor: primary, onChanged: (v) => _toggleFlag(key, v)),
        ],
      ),
    );
  }
}