import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:ather_messenger/theme/theme_provider.dart';

/// Универсальный QR-экран профиля.
/// Работает и со своего профиля (username + userNumber),
/// и с чужого (username + fullName + userId).
class QrProfileScreen extends StatelessWidget {
  final String username;
  final String? fullName;
  final String? userId;
  final int? userNumber;
  final String? avatarUrl;
  final bool isPremium;
  final bool isVerified;

  const QrProfileScreen({
    super.key,
    required this.username,
    this.fullName,
    this.userId,
    this.userNumber,
    this.avatarUrl,
    this.isPremium = false,
    this.isVerified = false,
  });

  String get _profileLink =>
      'https://ilito12.github.io/ather-landing/u/$username';

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    final displayName = (fullName != null && fullName!.trim().isNotEmpty)
        ? fullName!.trim()
        : '@$username';

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// QR-ПРОФИЛЬ',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ═════════ КАРТОЧКА QR ═════════
                Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: primary.withValues(alpha: 0.35),
                        blurRadius: 32,
                        spreadRadius: 2,
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Аватарка
                      CircleAvatar(
                        radius: 40,
                        backgroundColor: Colors.black.withValues(alpha: 0.05),
                        backgroundImage:
                        (avatarUrl != null && avatarUrl!.isNotEmpty)
                            ? CachedNetworkImageProvider(avatarUrl!)
                            : null,
                        child: (avatarUrl == null || avatarUrl!.isEmpty)
                            ? Text(
                          username.isNotEmpty
                              ? username[0].toUpperCase()
                              : '?',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                          ),
                        )
                            : null,
                      ),
                      const SizedBox(height: 12),

                      // Имя (если есть) — на 1 строку выше username
                      if (fullName != null && fullName!.trim().isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            displayName,
                            style: const TextStyle(
                              color: Colors.black87,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                            textAlign: TextAlign.center,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),

                      // Username + верификация
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '@$username',
                            style: const TextStyle(
                              color: Colors.black,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              fontFamily: 'monospace',
                            ),
                          ),
                          if (isVerified) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.verified,
                                color: Colors.blue, size: 16),
                          ],
                          if (isPremium) ...[
                            const SizedBox(width: 4),
                            const Icon(Icons.workspace_premium,
                                color: Colors.orange, size: 16),
                          ],
                        ],
                      ),

                      // #номер (если есть)
                      if (userNumber != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: Text(
                            '#$userNumber',
                            style: const TextStyle(
                              color: Colors.black54,
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),

                      const SizedBox(height: 16),

                      // QR
                      QrImageView(
                        data: _profileLink,
                        version: QrVersions.auto,
                        size: 220,
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(
                          eyeShape: QrEyeShape.square,
                          color: Colors.black,
                        ),
                        dataModuleStyle: const QrDataModuleStyle(
                          dataModuleShape: QrDataModuleShape.square,
                          color: Colors.black,
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'ATHER MESSENGER',
                        style: TextStyle(
                          color: Colors.black38,
                          fontSize: 9,
                          letterSpacing: 2,
                          fontFamily: 'monospace',
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 24),

                // ═════════ ССЫЛКА ═════════
                Container(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: surface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: primary.withValues(alpha: 0.25)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.link, color: primary, size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _profileLink,
                          style: TextStyle(
                            color: primary.withValues(alpha: 0.85),
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // ═════════ КНОПКИ ═════════
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: primary,
                          side: BorderSide(color: primary.withValues(alpha: 0.5)),
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.copy, size: 18),
                        label: const Text('КОПИРОВАТЬ',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 11)),
                        onPressed: () {
                          Clipboard.setData(
                              ClipboardData(text: _profileLink));
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Ссылка скопирована :)')),
                          );
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: primary,
                          foregroundColor: Colors.black,
                          elevation: 0,
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: const Icon(Icons.open_in_new, size: 18),
                        label: const Text('ОТКРЫТЬ',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 11)),
                        onPressed: () async {
                          final uri = Uri.parse(_profileLink);
                          if (await canLaunchUrl(uri)) {
                            await launchUrl(uri,
                                mode: LaunchMode.externalApplication);
                          }
                        },
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 24),

                Text(
                  '// Покажите QR-код собеседнику,\nчтобы он открыл этот профиль',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.5),
                    fontSize: 11,
                    fontFamily: 'monospace',
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}