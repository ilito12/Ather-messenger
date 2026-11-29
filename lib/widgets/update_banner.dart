import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/services/update_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

/// Баннер/диалог обновления приложения.
class UpdateBanner {
  static const String botUpdateUrl = 'https://t.me/athermess_bot?start=update';

  /// Показывает баннер (или блокирующий диалог для обязательного обновления).
  static Future<void> show(
    BuildContext context,
    UpdateInfo info, {
    bool blocking = false,
  }) async {
    if (!context.mounted) return;

    // SYS//: страховка — окно не показывается, если сервер не новее клиента.
    // Раньше обязательный баннер мог всплыть поверх только что установленного APK.
    final current = await UpdateService.currentVersion();
    if (!info.isNewerThan(current)) {
      await UpdateService.markSeen(info.version);
      return;
    }
    if (!context.mounted) return;

    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;

    if (blocking || info.isMandatory) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => PopScope(
          canPop: false,
          child: AlertDialog(
            backgroundColor: theme.surfaceColor,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
              side: BorderSide(color: primary.withValues(alpha: 0.5)),
            ),
            title: Row(
              children: [
                Icon(Icons.system_update, color: primary, size: 22),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '// ОБЯЗАТЕЛЬНОЕ ОБНОВЛЕНИЕ',
                    style: TextStyle(
                      color: primary,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Версия ${info.version} уже здесь.',
                  style: const TextStyle(color: Colors.white, fontSize: 14),
                ),
                if (info.notes.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    info.notes.trim(),
                    style: const TextStyle(
                      color: Colors.grey,
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              ElevatedButton.icon(
                onPressed: () => _openUpdate(context, info),
                icon: const Icon(Icons.download, size: 18),
                label: const Text('ОБНОВИТЬ'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: primary,
                  foregroundColor: Colors.black,
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => _UpdateSheet(info: info),
    );

    await UpdateService.markSeen(info.version);
  }

  static Future<void> _openUpdate(BuildContext context, UpdateInfo info) async {
    final url = info.urlFor('universal');
    final uri = Uri.tryParse(url != null && url.isNotEmpty ? url : botUpdateUrl);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet({required this.info});

  final UpdateInfo info;

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;

    return Container(
      decoration: BoxDecoration(
        color: theme.surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: primary.withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: primary.withValues(alpha: 0.45)),
                  ),
                  child: Icon(Icons.system_update, color: primary, size: 26),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '// ДОСТУПНО ОБНОВЛЕНИЕ',
                        style: TextStyle(
                          color: primary,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w900,
                          fontSize: 12,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Ather v${info.version}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Text(
              info.notes.trim().isEmpty
                  ? 'Новые фишки и исправленные баги.'
                  : info.notes.trim(),
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 12.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          UpdateBanner._openUpdate(context, info),
                      icon: const Icon(Icons.download, size: 18),
                      label: const Text(
                        'ОБНОВИТЬ',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.grey,
                        side: BorderSide(
                          color: Colors.white.withValues(alpha: 0.15),
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      child: const Text(
                        'ПОЗЖЕ',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            Center(
              child: TextButton(
                onPressed: () async {
                  final uri = Uri.parse(UpdateBanner.botUpdateUrl);
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                },
                child: Text(
                  'Открыть @athermess_bot · /get_apk',
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.8),
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
