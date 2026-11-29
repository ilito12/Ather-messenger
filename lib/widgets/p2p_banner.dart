// SYS//: Плашка «нет интернета → P2P» над списком чатов.
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/screens/offline_p2p_screen.dart';
import 'package:ather_messenger/services/network_service.dart';
import 'package:ather_messenger/services/p2p_controller.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class P2pBanner extends StatelessWidget {
  const P2pBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return ValueListenableBuilder<NetworkStatus>(
      valueListenable: NetworkService.instance.status,
      builder: (context, status, _) {
        if (status != NetworkStatus.offline) return const SizedBox.shrink();

        return ValueListenableBuilder<bool>(
          valueListenable: P2pController.instance.active,
          builder: (context, active, __) {
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.45)),
              ),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const OfflineP2pScreen()),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    child: Row(
                      children: [
                        const Icon(Icons.portable_wifi_off,
                            color: Colors.orangeAccent, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            active
                                ? 'Нет интернета · P2P активен (до 500 м)'
                                : 'Нет интернета · ищем устройства рядом',
                            style: const TextStyle(
                              color: Colors.orangeAccent,
                              fontSize: 11.5,
                              fontFamily: 'monospace',
                            ),
                          ),
                        ),
                        Icon(Icons.chevron_right, color: primary, size: 18),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
