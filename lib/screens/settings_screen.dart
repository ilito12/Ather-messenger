import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/widgets/pixel_button.dart';
import 'package:ather_messenger/screens/profile_screen.dart';
import 'package:ather_messenger/screens/customization_screen.dart';
import 'package:ather_messenger/screens/notifications_settings_screen.dart';
import 'package:ather_messenger/screens/privacy_settings_screen.dart';
import 'package:ather_messenger/screens/data_storage_screen.dart';
import 'package:ather_messenger/screens/language_screen.dart';
import 'package:ather_messenger/screens/about_screen.dart';
import 'package:ather_messenger/screens/security_sessions_screen.dart';
import 'package:ather_messenger/screens/account_switcher_screen.dart';
import 'package:ather_messenger/services/update_service.dart';
import 'package:ather_messenger/widgets/update_banner.dart';
import 'package:ather_messenger/services/sound_service.dart';
import 'package:ather_messenger/services/ghost_mode.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/screens/folders_settings_screen.dart';
import 'package:ather_messenger/constants/env.dart';
import 'premium_screen.dart';

// ✅ ТВОИ НОВЫЕ ССЫЛКИ
const String kTgDevUrl = 'https://t.me/personalllaccount';
const String kTgProjectUrl = 'https://t.me/Project12root';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _launch(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    try {
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Не удалось открыть: $url')),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка: $e')),
        );
      }
    }
  }

  Future<void> _checkUpdate(BuildContext context) async {
    final current = await UpdateService.currentVersion();
    final info = await UpdateService.check(ignoreSeen: true);

    if (!context.mounted) return;
    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ather v$current — последняя версия')),
      );
      return;
    }
    await UpdateBanner.show(context, info, blocking: info.isMandatory);
  }

  Future<void> _linkTelegram(BuildContext context) async {
    final primary = Provider.of<ThemeProvider>(context, listen: false).primaryColor;
    try {
      final res = await Supabase.instance.client
          .rpc('create_link_token')
          .timeout(const Duration(seconds: 10));

      final data = res is Map ? Map<String, dynamic>.from(res) : <String, dynamic>{};
      if (data['ok'] == false) {
        throw Exception(data['error'] ?? 'Не удалось создать код');
      }
      final code = data['code']?.toString();
      if (code == null || code.isEmpty) {
        throw Exception('Сервер не вернул код');
      }

      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF15181D),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: primary.withValues(alpha: 0.4)),
          ),
          title: Row(
            children: [
              const Icon(Icons.telegram, color: Color(0xFF2AABEE), size: 22),
              const SizedBox(width: 8),
              const Text(
                'Привязка Telegram',
                style: TextStyle(color: Colors.white, fontSize: 16),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '1. Откройте @athermess_bot\n'
                '2. Отправьте команду:',
                style: TextStyle(color: Colors.grey, fontSize: 12, height: 1.4),
              ),
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: primary.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '/link $code',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: primary,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.w900,
                    fontSize: 18,
                    letterSpacing: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Код действует 15 минут.',
                style: TextStyle(color: Colors.grey, fontSize: 10),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: '/link $code'));
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Команда скопирована')),
                );
              },
              child: const Text('КОПИРОВАТЬ'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                _launch(context, 'https://t.me/athermess_bot');
              },
              child: const Text('ОТКРЫТЬ БОТА'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: Text('ЗАКРЫТЬ', style: TextStyle(color: primary)),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Ошибка привязки Telegram: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  // ... (метод _showChangelog и _changelogItem оставляем без изменений) ...

  void _showChangelog(BuildContext context, Color primary, Color surface) {
    // Твой старый код _showChangelog
  }

  Widget _changelogItem(String text, Color primary) {
    // Твой старый код _changelogItem
    return const SizedBox();
  }

  @override
  Widget build(BuildContext context) {
    final themeProvider = Provider.of<ThemeProvider>(context);
    final primary = themeProvider.primaryColor;
    final surface = themeProvider.surfaceColor;
    final bg = themeProvider.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '// НАСТРОЙКИ',
              style: TextStyle(
                color: primary,
                fontWeight: FontWeight.w700,
                fontFamily: 'monospace',
                letterSpacing: 1.2,
              ),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // ... (Премиум баннер) ...
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PremiumScreen())),
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: primary.withValues(alpha: 0.35), width: 1.2),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.workspace_premium, color: primary, size: 30),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('ATHER PREMIUM', style: TextStyle(color: primary, fontWeight: FontWeight.w800, letterSpacing: 1.4, fontSize: 14, fontFamily: 'monospace')),
                            const SizedBox(height: 2),
                            const Text('Больше файлов · темы · без лимитов', style: TextStyle(color: Colors.grey, fontSize: 11)),
                          ],
                        ),
                      ),
                      Icon(Icons.chevron_right, color: primary.withValues(alpha: 0.7)),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // ═══ // АККАУНТ ═══
          _sectionLabel(primary, '// АККАУНТ'),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.person, title: 'Профиль', subtitle: 'Управление вашим профилем',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ProfileScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.telegram, title: 'Привязать Telegram',
            subtitle: 'Уведомления через @athermess_bot',
            onTap: () => _linkTelegram(context),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.switch_account, title: 'Аккаунты', subtitle: 'Переключение между профилями',
            onTap: () {
              showModalBottomSheet(
                context: context, backgroundColor: Colors.transparent, isScrollControlled: true,
                builder: (_) => const AccountSwitcherSheet(),
              );
            },
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.shield_moon, title: 'Безопасность и сессии', subtitle: 'PIN · сессии · доверенные · история входов',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const SecuritySessionsScreen())),
          ),

          // ═══ // ВНЕШНИЙ ВИД ═══
          _sectionLabel(primary, '// ВНЕШНИЙ ВИД'),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.palette, title: 'Кастомизация', subtitle: 'Тема · обои · жесты · чаты',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CustomizationScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.folder_copy,
            title: 'Папки',
            subtitle: 'Системные и свои папки чатов',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const FoldersSettingsScreen()),
            ),
          ),

          // ═══ // ОБЩИЕ ═══
          _sectionLabel(primary, '// ОБЩИЕ'),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.notifications, title: 'Уведомления', subtitle: 'Звуки и пуши',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NotificationsSettingsScreen())),
          ),
          ValueListenableBuilder<NotificationSound>(
            valueListenable: GhostMode.sound,
            builder: (context, soundValue, _) => _buildTile(
              context: context, surface: surface, primary: primary,
              icon: Icons.graphic_eq,
              title: 'Звук уведомлений',
              subtitle: GhostMode.soundLabel(soundValue),
              onTap: () => _pickNotificationSound(context, primary),
            ),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.visibility_off, title: 'Конфиденциальность', subtitle: 'Приватность и безопасность', // ✅ Изменили название
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacySettingsScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.storage, title: 'Данные и память', subtitle: 'Очистка кэша и автозагрузка',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DataStorageScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.language, title: 'Язык', subtitle: 'Выбор языка интерфейса',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const LanguageScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.info_outline, title: 'О приложении', subtitle: 'Версия, контакты, что нового',
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AboutScreen())),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.smart_display,
            title: 'Кружки',
            subtitle: 'Форма, рамка и фон — в кастомизации',
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const CustomizationScreen()),
            ),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.gesture,
            title: 'Нарисовать свою форму',
            subtitle: 'Свой контур для кружков',
            trailing: CustomShapePreview(size: 28, color: primary),
            onTap: () => _drawCustomShape(context),
          ),
          _buildTile(
            context: context, surface: surface, primary: primary,
            icon: Icons.system_update,
            title: 'Проверить обновление',
            subtitle: 'Текущая версия и загрузка APK',
            onTap: () => _checkUpdate(context),
          ),

          const SizedBox(height: 28),

          // ═══ // ПОДДЕРЖКА ═══
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 10),
            child: Row(
              children: [
                Container(width: 5, height: 5, decoration: BoxDecoration(color: primary, shape: BoxShape.rectangle)),
                const SizedBox(width: 8),
                Text('// ПОДДЕРЖКА', style: TextStyle(color: primary.withValues(alpha: 0.75), fontWeight: FontWeight.w700, fontSize: 11, fontFamily: 'monospace', letterSpacing: 1.4)),
              ],
            ),
          ),

          // ✅ ОБНОВЛЕННЫЕ КНОПКИ С НОВЫМИ ССЫЛКАМИ
          PixelButton(
            icon: Icons.terminal,
            label: 'ТГК РАЗРАБОТЧИКА',
            subtitle: 'личный канал · новости разработки',
            color: const Color(0xFFE67E22),
            shadowColor: const Color(0xFF8B4513),
            onTap: () => _launch(context, kTgDevUrl),
          ),

          PixelButton(
            icon: Icons.forum,
            label: 'ТГК ПРОЕКТА',
            subtitle: 'все новости и релизы проектов',
            color: const Color(0xFF2C82C9),
            shadowColor: const Color(0xFF164A73),
            onTap: () => _launch(context, kTgProjectUrl),
          ),

          // SYS//: версия в стиле Ather — моноширинный, #3EE68A.
          const SizedBox(height: 18),
          Center(
            child: Text(
              'v${Env.appVersion} (Beta)',
              style: TextStyle(
                color: primary,
                fontFamily: 'monospace',
                fontSize: 11,
                letterSpacing: 1.4,
              ),
            ),
          ),

          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionLabel(Color primary, String text) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, top: 18, bottom: 8),
      child: Row(
        children: [
          Container(width: 5, height: 5, decoration: BoxDecoration(color: primary.withValues(alpha: 0.8), shape: BoxShape.rectangle)),
          const SizedBox(width: 8),
          Text(text, style: TextStyle(color: primary.withValues(alpha: 0.75), fontWeight: FontWeight.w700, fontSize: 11, fontFamily: 'monospace', letterSpacing: 1.4)),
        ],
      ),
    );
  }

  Widget _buildTile({
    required BuildContext context, required Color surface, required Color primary,
    required IconData icon, required String title, required String subtitle, required VoidCallback onTap,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Material(
        color: surface, borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap, borderRadius: BorderRadius.circular(12),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: primary.withValues(alpha: 0.16)),
            ),
            child: ListTile(
              leading: Icon(icon, color: primary, size: 22),
              title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
              subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 11.5)),
              trailing: trailing ??
                  Icon(Icons.arrow_forward_ios,
                      color: primary.withValues(alpha: 0.6), size: 13),
            ),
          ),
        ),
      ),
    );
  }

  /// SYS//: выбор звука уведомлений (локальные, без сетевой загрузки).
  Future<void> _pickNotificationSound(BuildContext context, Color primary) async {
    final selected = await showDialog<NotificationSound>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF15181D),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: primary.withValues(alpha: 0.35)),
        ),
        title: Text(
          '// ЗВУК УВЕДОМЛЕНИЙ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            fontSize: 12,
          ),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final s in NotificationSound.values)
              RadioListTile<NotificationSound>(
                value: s,
                groupValue: GhostMode.sound.value,
                activeColor: primary,
                title: Text(
                  GhostMode.soundLabel(s),
                  style: const TextStyle(color: Colors.white, fontSize: 13),
                ),
                onChanged: (v) => Navigator.pop(ctx, v),
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена', style: TextStyle(color: Colors.grey)),
          ),
        ],
      ),
    );

    if (selected != null) {
      await GhostMode.setSound(selected);
      // SYS//: сразу проигрываем превью, чтобы выбор был слышен.
      await SoundService.playSelected();
    }
  }

  /// SYS//: рисование собственной формы кружка.
  Future<void> _drawCustomShape(BuildContext context) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const CustomShapeDrawer()),
    );
    if (saved == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Форма кружка сохранена')),
      );
    }
  }
}