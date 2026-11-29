import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class NotificationsSettingsScreen extends StatefulWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  State<NotificationsSettingsScreen> createState() =>
      _NotificationsSettingsScreenState();
}

class _NotificationsSettingsScreenState
    extends State<NotificationsSettingsScreen> {
  bool _pushEnabled = true;
  bool _soundEnabled = true;
  bool _vibration = true;
  bool _groupNotifications = true;
  bool _showPreview = true;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _pushEnabled = prefs.getBool('notif_push') ?? true;
      _soundEnabled = prefs.getBool('notif_sound') ?? true;
      _vibration = prefs.getBool('notif_vibration') ?? true;
      _groupNotifications = prefs.getBool('notif_groups') ?? true;
      _showPreview = prefs.getBool('notif_preview') ?? true;
      _loading = false;
    });
  }

  Future<void> _saveBool(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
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
          '// УВЕДОМЛЕНИЯ',
          style: TextStyle(color: primary, fontWeight: FontWeight.bold),
        ),
      ),
      body: _loading
          ? Center(child: CircularProgressIndicator(color: primary))
          : ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _sectionHeader('// ОСНОВНЫЕ', primary),
          _switch(
            primary: primary,
            icon: Icons.notifications_active,
            title: 'Push-уведомления',
            subtitle: 'Получать сообщения в фоновом режиме',
            value: _pushEnabled,
            onChanged: (v) {
              setState(() => _pushEnabled = v);
              _saveBool('notif_push', v);
            },
          ),
          _switch(
            primary: primary,
            icon: Icons.volume_up,
            title: 'Звук',
            subtitle: 'Проигрывать звук при новом сообщении',
            value: _soundEnabled,
            onChanged: (v) {
              setState(() => _soundEnabled = v);
              _saveBool('notif_sound', v);
            },
          ),
          _switch(
            primary: primary,
            icon: Icons.vibration,
            title: 'Вибрация',
            subtitle: 'Вибрировать при уведомлениях',
            value: _vibration,
            onChanged: (v) {
              setState(() => _vibration = v);
              _saveBool('notif_vibration', v);
            },
          ),
          const SizedBox(height: 8),
          _sectionHeader('// ЧАТЫ', primary),
          _switch(
            primary: primary,
            icon: Icons.group,
            title: 'Группы и каналы',
            subtitle: 'Уведомления из групп и каналов',
            value: _groupNotifications,
            onChanged: (v) {
              setState(() => _groupNotifications = v);
              _saveBool('notif_groups', v);
            },
          ),
          _switch(
            primary: primary,
            icon: Icons.message,
            title: 'Показывать текст',
            subtitle: 'Отображать текст сообщения в уведомлении',
            value: _showPreview,
            onChanged: (v) {
              setState(() => _showPreview = v);
              _saveBool('notif_preview', v);
            },
          ),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _switch({
    required Color primary,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.15)),
      ),
      child: SwitchListTile(
        secondary: Icon(icon, color: primary),
        title: Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        activeColor: primary,
        value: value,
        onChanged: onChanged,
      ),
    );
  }
}