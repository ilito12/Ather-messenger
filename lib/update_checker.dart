import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/services/update_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

/// Checks `public.app_versions` on startup and offers a native-looking
/// bottom sheet when a newer release is published.
class UpdateChecker {
  static final SupabaseClient _supabase = Supabase.instance.client;

  static const String telegramUpdateUrl =
      'https://t.me/athermess_bot?start=update';

  /// Set to true to also offer pre-release (beta) builds.
  static Future<void> checkForUpdate(
    BuildContext context, {
    bool includeBeta = false,
  }) async {
    try {
      final current = await UpdateService.currentVersion();

      var query = _supabase
          .from('app_versions')
          .select('version, url, changelog, is_beta, size_bytes, created_at');

      if (!includeBeta) {
        query = query.eq('is_beta', false);
      }

      final row = await query
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle()
          .timeout(const Duration(seconds: 8));

      if (row == null) return;

      final latest = row['version']?.toString() ?? '';
      final url = row['url']?.toString() ?? '';
      if (latest.isEmpty || url.isEmpty) return;

      if (!_isNewer(latest, current)) return;
      if (!context.mounted) return;

      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => _UpdateSheet(
          version: latest,
          url: url,
          changelog: row['changelog']?.toString() ?? '',
          sizeBytes: (row['size_bytes'] as num?)?.toInt(),
          isBeta: row['is_beta'] == true,
        ),
      );
    } catch (e) {
      debugPrint('SYS// UPDATE: check failed: $e');
    }
  }

  /// true, если [latest] новее [current] (1.2.10 > 1.2.9).
  static bool _isNewer(String latest, String current) {
    final a = _parts(latest);
    final b = _parts(current);
    final length = a.length > b.length ? a.length : b.length;

    for (var i = 0; i < length; i++) {
      final x = i < a.length ? a[i] : 0;
      final y = i < b.length ? b[i] : 0;
      if (x > y) return true;
      if (x < y) return false;
    }
    return false;
  }

  static List<int> _parts(String version) {
    return version
        .split('+')
        .first
        .split('.')
        .map((part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }
}

class _UpdateSheet extends StatelessWidget {
  const _UpdateSheet({
    required this.version,
    required this.url,
    required this.changelog,
    required this.sizeBytes,
    required this.isBeta,
  });

  final String version;
  final String url;
  final String changelog;
  final int? sizeBytes;
  final bool isBeta;

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Container(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border.all(color: primary.withValues(alpha: 0.45)),
      ),
      padding: const EdgeInsets.fromLTRB(22, 12, 22, 22),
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
            const SizedBox(height: 18),
            Row(
              children: [
                Container(
                  width: 58,
                  height: 58,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: primary.withValues(alpha: 0.5)),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: Image.asset(
                      'assets/icon/app_icon.png',
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) =>
                          Icon(Icons.system_update, color: primary, size: 30),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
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
                          fontSize: 13,
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Ather v$version${isBeta ? ' · Beta' : ''}',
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
            const SizedBox(height: 16),
            Text(
              'Версия $version уже здесь.\nНовые фишки, исправленные баги.',
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                height: 1.45,
              ),
            ),
            if (changelog.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: primary.withValues(alpha: 0.18)),
                ),
                child: Text(
                  changelog.trim(),
                  style: const TextStyle(
                    color: Colors.grey,
                    fontSize: 11,
                    height: 1.5,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Text(
              [
                if (sizeBytes != null && sizeBytes! > 0)
                  _size((sizeBytes! / (1024 * 1024)).toStringAsFixed(1)),
                if (isBeta) 'бета-канал',
              ].join(' · '),
              style: const TextStyle(color: Colors.grey, fontSize: 10),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton.icon(
                      onPressed: () => _open(context, url),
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
                onPressed: () => _open(context, UpdateChecker.telegramUpdateUrl),
                child: Text(
                  'Открыть в Telegram',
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

  static String _size(String mb) => 'APK · $mb MB';

  Future<void> _open(BuildContext context, String raw) async {
    final uri = Uri.tryParse(raw);
    if (uri == null) return;

    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Не удалось открыть ссылку')),
      );
    }
  }
}
