import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

class UpdateChecker {
  static final SupabaseClient _supabase = Supabase.instance.client;

  static const Color matrixGreen = Color(0xFF00FF66);
  static const Color matrixSurface = Color(0xFF0B140B);

  static Future<void> checkForUpdate(BuildContext context) async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final int currentBuildNumber = int.parse(packageInfo.buildNumber);

      final response = await _supabase
          .from('app_config')
          .select()
          .single();

      final int latestBuildNumber = response['build_number'];
      final String updateUrl = response['update_url'];
      final bool isForced = response['is_forced'] ?? false;

      if (latestBuildNumber > currentBuildNumber) {
        if (!context.mounted) return;

        showDialog(
          context: context,
          barrierDismissible: !isForced,
          builder: (BuildContext context) {
            return PopScope(
              canPop: !isForced,
              child: AlertDialog(
                backgroundColor: matrixSurface,
                title: const Text(
                  '// ДОСТУПНО ОБНОВЛЕНИЕ',
                  style: TextStyle(color: matrixGreen, fontWeight: FontWeight.bold),
                ),
                content: Text(
                  isForced
                      ? 'Внимание: вышла обязательная версия протокола. Старая версия больше не поддерживается.'
                      : 'Доступна новая версия мессенджера Ather. Рекомендуем обновиться для стабильной работы.',
                  style: const TextStyle(color: Colors.white70),
                ),
                actions: [
                  if (!isForced)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Позже', style: TextStyle(color: Colors.grey)),
                    ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: matrixGreen,
                      foregroundColor: Colors.black,
                    ),
                    onPressed: () async {
                      final uri = Uri.parse(updateUrl);
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri, mode: LaunchMode.externalApplication);
                      }
                    },
                    child: const Text('УСТАНОВИТЬ', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            );
          },
        );
      }
    } catch (e) {
      debugPrint('Ошибка проверки обновления: $e');
    }
  }
}