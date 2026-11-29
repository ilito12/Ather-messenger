import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/constants/app_info.dart';
import 'package:ather_messenger/constants/changelog.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/screens/whats_new_screen.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  Future<void> _launch(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось открыть: $url')),
        );
      }
    }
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
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// О ПРИЛОЖЕНИИ',
          style: TextStyle(
            color: primary,
            fontWeight: FontWeight.w900,
            fontFamily: 'monospace',
            letterSpacing: 1.4,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // ═════ Шапка с логотипом ═════
          Center(
            child: Column(
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: primary, width: 2),
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.4),
                        blurRadius: 24,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Center(
                    child: Text(
                      'A',
                      style: TextStyle(
                        color: primary,
                        fontSize: 56,
                        fontWeight: FontWeight.w900,
                        fontFamily: 'monospace',
                        shadows: [
                          Shadow(color: primary, blurRadius: 20),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  AppInfo.appName,
                  style: TextStyle(
                    color: primary,
                    fontSize: 22,
                    fontWeight: FontWeight.w900,
                    fontFamily: 'monospace',
                    letterSpacing: 1.6,
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: primary.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    AppInfo.fullVersion,
                    style: TextStyle(
                      color: primary,
                      fontSize: 11,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Релиз: ${AppInfo.releaseDateHuman}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.4),
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 28),

          // ═════ Секция: Информация ═════
          _sectionLabel('// ИНФОРМАЦИЯ', primary),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.new_releases,
            title: 'Что нового',
            subtitle: 'Список изменений версии ${AppInfo.version}',
            trailing: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: primary,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                Changelog.latest.versionName,
                style: const TextStyle(
                  color: Colors.black,
                  fontSize: 10,
                  fontWeight: FontWeight.w900,
                  fontFamily: 'monospace',
                ),
              ),
            ),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => WhatsNewScreen(entry: Changelog.latest),
              ),
            ),
          ),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.privacy_tip,
            title: 'Политика конфиденциальности',
            subtitle: 'Как мы защищаем твои данные',
            onTap: () {
              // TODO: подключить privacy_policy_screen когда будет готов
              _launch(context, 'https://ather.app/privacy');
            },
          ),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.code,
            title: 'Открытый исходный код',
            subtitle: 'GitHub репозиторий',
            onTap: () => _launch(context, AppInfo.githubUrl),
          ),

          const SizedBox(height: 24),

          // ═════ Секция: Связь ═════
          _sectionLabel('// СВЯЗЬ', primary),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.terminal,
            title: 'ТГК Разработчика',
            subtitle: '@personalllaccount',
            accentColor: const Color(0xFFE67E22),
            onTap: () => _launch(context, AppInfo.developerTelegram),
          ),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.forum,
            title: 'ТГК Проекта',
            subtitle: '@Project12root',
            accentColor: const Color(0xFF2C82C9),
            onTap: () => _launch(context, AppInfo.projectTelegram),
          ),

          const SizedBox(height: 24),

          // ═════ Секция: Поддержка ═════
          _sectionLabel('// ПОДДЕРЖКА', primary),

          _tile(
            context: context,
            primary: primary,
            surface: surface,
            icon: Icons.favorite,
            title: 'Поддержать разработчика',
            subtitle: 'Донат через DonateX',
            accentColor: const Color(0xFFC0392B),
            onTap: () => _launch(context, AppInfo.donatexUrl),
          ),

          const SizedBox(height: 32),

          // ═════ Подпись ═════
          Center(
            child: Column(
              children: [
                Text(
                  'Сделано с ❤️ в России',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.3),
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '© ${DateTime.now().year} Ather Messenger',
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.4),
                    fontSize: 10,
                    fontFamily: 'monospace',
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }

  Widget _sectionLabel(String text, Color primary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 12, 0, 10),
      child: Row(
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: primary,
              shape: BoxShape.rectangle,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: TextStyle(
              color: primary.withValues(alpha: 0.85),
              fontWeight: FontWeight.bold,
              fontSize: 11,
              fontFamily: 'monospace',
              letterSpacing: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tile({
    required BuildContext context,
    required Color primary,
    required Color surface,
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
    Color? accentColor,
    Widget? trailing,
  }) {
    final accent = accentColor ?? primary;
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
              border: Border.all(color: accent.withValues(alpha: 0.3)),
            ),
            child: ListTile(
              leading: Icon(icon, color: accent),
              title: Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.grey,
                  fontSize: 12,
                ),
              ),
              trailing: trailing ??
                  Icon(Icons.arrow_forward_ios, color: accent, size: 14),
            ),
          ),
        ),
      ),
    );
  }
}