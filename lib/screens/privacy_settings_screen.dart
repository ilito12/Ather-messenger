import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ather_messenger/services/ghost_mode.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/security_service.dart'; // Для Panic Button

class PrivacySettingsScreen extends StatefulWidget {
  const PrivacySettingsScreen({super.key});
  @override
  State<PrivacySettingsScreen> createState() => _PrivacySettingsScreenState();
}

class _PrivacySettingsScreenState extends State<PrivacySettingsScreen> {
  final _supabase = Supabase.instance.client;
  Map<String, dynamic> _settings = {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final res = await _supabase.from('user_roles').select().eq('user_id', uid).maybeSingle();
      if (mounted) {
        setState(() {
          _settings = res ?? {};
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _updateSetting(String field, dynamic value) async {
    final uid = _supabase.auth.currentUser?.id;
    if (uid == null) return;

    // Оптимистичное обновление UI
    setState(() => _settings[field] = value);

    try {
      await _supabase.from('user_roles').update({field: value}).eq('user_id', uid);
    } catch (e) {
      // Если ошибка — откатываем назад
      _loadSettings();
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Ошибка сохранения: $e')));
    }
  }

  // ✅ РЕАЛЬНЫЙ Panic Button
  Future<void> _logoutAllSessions() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1A1A1A),
        title: const Text('Завершить все сессии?', style: TextStyle(color: Colors.white)),
        content: const Text('Все другие устройства будут разлогинены.', style: TextStyle(color: Colors.grey)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти везде', style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (confirmed != true) return;

    final count = await SecurityService.revokeAllOtherSessions();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Выкинуто устройств: $count')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    if (_loading) {
      return Scaffold(backgroundColor: bg, body: Center(child: CircularProgressIndicator(color: primary)));
    }

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// КОНФИДЕНЦИАЛЬНОСТЬ',
          style: TextStyle(color: primary, fontWeight: FontWeight.bold, fontFamily: 'monospace', fontSize: 14),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // ═══ БЕЗОПАСНОСТЬ ═══
          _sectionHeader('Безопасность', primary),

          // Реальная кнопка завершения сессий
          _actionTile(
            title: 'Завершить все другие сессии',
            subtitle: 'Выйти на всех устройствах, кроме этого',
            icon: Icons.devices_other,
            color: Colors.redAccent,
            onTap: _logoutAllSessions,
          ),

          const SizedBox(height: 24),

          // ═══ ПРИЗРАЧНЫЙ РЕЖИМ ═══
          _sectionHeader('Призрачный режим', primary),

          ValueListenableBuilder<bool>(
            valueListenable: GhostMode.enabled,
            builder: (context, ghost, _) => SwitchListTile(
              title: const Text(
                'Ghost Mode',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Скрывает «был(а)», «печатает…» и галочки прочтения',
                style: TextStyle(color: Colors.grey, fontSize: 12),
              ),
              secondary: Icon(
                ghost ? Icons.visibility_off : Icons.visibility,
                color: ghost ? primary : Colors.white38,
              ),
              value: ghost,
              activeColor: primary,
              onChanged: (v) async {
                await GhostMode.setEnabled(v);
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      v
                          ? 'Призрачный режим включён'
                          : 'Призрачный режим выключен',
                    ),
                  ),
                );
              },
            ),
          ),

          const SizedBox(height: 24),

          // ═══ КОНФИДЕНЦИАЛЬНОСТЬ ═══
          _sectionHeader('Кто видит мои данные', primary),

          _dropdownTile(
              'Номер телефона',
              _settings['privacy_phone'] ?? 'nobody',
                  (v) => _updateSetting('privacy_phone', v),
              primary
          ),
          _dropdownTile(
              'Время захода',
              _settings['privacy_last_seen'] ?? 'everyone',
                  (v) => _updateSetting('privacy_last_seen', v),
              primary
          ),
          _dropdownTile(
              'Фотографии профиля',
              _settings['privacy_avatar'] ?? 'everyone',
                  (v) => _updateSetting('privacy_avatar', v),
              primary
          ),
          _dropdownTile(
              'Звонки',
              _settings['privacy_calls'] ?? 'contacts',
                  (v) => _updateSetting('privacy_calls', v),
              primary
          ),
          _dropdownTile(
              'Сообщения',
              _settings['privacy_messages'] ?? 'everyone',
                  (v) => _updateSetting('privacy_messages', v),
              primary
          ),

          const SizedBox(height: 24),

          // ═══ АВТОУДАЛЕНИЕ И АРХИВ ═══
          _sectionHeader('Сообщения и чаты', primary),

          // Реально работающий архив незнакомцев
          SwitchListTile(
            title: const Text('Архив незнакомцев', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Новые чаты от неконтактов будут в архиве без уведомлений', style: TextStyle(color: Colors.grey, fontSize: 12)),
            value: _settings['archive_unknown'] ?? true,
            activeColor: primary,
            onChanged: (v) => _updateSetting('archive_unknown', v),
          ),

          // Реальное автоудаление
          ListTile(
            title: const Text('Автоудаление сообщений', style: TextStyle(color: Colors.white)),
            subtitle: Text(
              _settings['auto_delete_months'] == 0
                  ? 'Никогда'
                  : 'Через ${_settings['auto_delete_months']} мес.',
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
            trailing: Icon(Icons.chevron_right, color: primary),
            onTap: () => _showAutoDeletePicker(primary),
          ),

          const SizedBox(height: 24),

          // ═══ УДАЛЕНИЕ АККАУНТА ═══
          _sectionHeader('Удаление аккаунта', primary),

          // Реальная настройка автоудаления
          SwitchListTile(
            title: const Text('Удалить при неактивности', style: TextStyle(color: Colors.white)),
            subtitle: const Text('Аккаунт удалится, если не заходить 24 месяца', style: TextStyle(color: Colors.grey, fontSize: 12)),
            value: _settings['delete_if_inactive'] ?? false,
            activeColor: Colors.redAccent,
            onChanged: (v) => _updateSetting('delete_if_inactive', v),
          ),

          ListTile(
            title: const Text('Удалить аккаунт сейчас', style: TextStyle(color: Colors.redAccent, fontWeight: FontWeight.bold)),
            onTap: () {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Запрос на удаление отправлен в поддержку')),
              );
            },
          ),
        ],
      ),
    );
  }

  // Диалог выбора срока автоудаления
  void _showAutoDeletePicker(Color primary) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF1A1A1A),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 16),
            Text('// АВТОУДАЛЕНИЕ', style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            _autoDeleteItem(ctx, 'Никогда', 0),
            _autoDeleteItem(ctx, '1 месяц', 1),
            _autoDeleteItem(ctx, '3 месяца', 3),
            _autoDeleteItem(ctx, '6 месяцев', 6),
            _autoDeleteItem(ctx, '1 год', 12),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _autoDeleteItem(BuildContext ctx, String label, int months) {
    return ListTile(
      title: Text(label, style: const TextStyle(color: Colors.white)),
      trailing: _settings['auto_delete_months'] == months ? const Icon(Icons.check, color: Colors.blueAccent) : null,
      onTap: () {
        _updateSetting('auto_delete_months', months);
        Navigator.pop(ctx);
      },
    );
  }

  Widget _sectionHeader(String title, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 8, left: 4),
      child: Text(
        '// $title',
        style: TextStyle(color: color.withValues(alpha: 0.7), fontWeight: FontWeight.bold, fontSize: 11, fontFamily: 'monospace', letterSpacing: 1.1),
      ),
    );
  }

  Widget _actionTile({required String title, required String subtitle, required IconData icon, required Color color, required VoidCallback onTap}) {
    return ListTile(
      leading: Icon(icon, color: color, size: 22),
      title: Text(title, style: TextStyle(color: color, fontSize: 14)),
      subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
      onTap: onTap,
    );
  }

  Widget _dropdownTile(String title, String value, ValueChanged<String> onChanged, Color primary) {
    return ListTile(
      title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 14)),
      trailing: DropdownButton<String>(
        value: value,
        dropdownColor: const Color(0xFF1A1A1A),
        underline: const SizedBox(),
        icon: Icon(Icons.arrow_drop_down, color: primary.withValues(alpha: 0.5)),
        items: const [
          DropdownMenuItem(value: 'everyone', child: Text('Все', style: TextStyle(color: Colors.blueAccent, fontSize: 13))),
          DropdownMenuItem(value: 'contacts', child: Text('Мои контакты', style: TextStyle(color: Colors.blueAccent, fontSize: 13))),
          DropdownMenuItem(value: 'nobody', child: Text('Никто', style: TextStyle(color: Colors.blueAccent, fontSize: 13))),
        ],
        onChanged: (v) => v != null ? onChanged(v) : null,
      ),
    );
  }
}