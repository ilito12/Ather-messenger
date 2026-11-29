import 'package:flutter/material.dart';

import 'package:ather_messenger/constants/env.dart';
import 'package:ather_messenger/core/network/backend_health.dart';

/// Плашка режима работы: показывается, когда ОСНОВНОЙ (облачный) Supabase
/// недоступен, и приложение перешло на локальную очередь / домашний relay.
///
/// Это чисто индикатор: он ничего не переключает. Источник истины о состоянии
/// — [BackendHealth.instance.mode] (пинг `.../auth/v1/health` каждые 5 с).
///
/// Плашка висит над всем приложением (вставляется в `MaterialApp.builder`),
/// поэтому видна и в списке диалогов, и в шапке чата.
class RelayStatusBanner extends StatelessWidget {
  final Widget child;

  /// Цвет текста (обычно `themeProvider.primaryColor`), как у [OfflineBanner].
  final Color? primary;

  const RelayStatusBanner({
    super.key,
    required this.child,
    this.primary,
  });

  /// Янтарный: «работаем, но не через облако».
  static const Color _accent = Color(0xFFFFB020);

  @override
  Widget build(BuildContext context) {
    final relayEnabled = Env.homeRelayUrl.isNotEmpty;

    return ValueListenableBuilder<BackendMode>(
      valueListenable: BackendHealth.instance.mode,
      builder: (context, mode, _) {
        final degraded = mode == BackendMode.degraded;

        return Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
              height: degraded ? 28 : 0,
              width: double.infinity,
              color: _accent.withValues(alpha: 0.14),
              child: degraded
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          relayEnabled ? Icons.dns_outlined : Icons.cloud_off,
                          color: _accent,
                          size: 13,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            relayEnabled
                                ? '// РАБОТАЕМ ЧЕРЕЗ ДОМАШНИЙ СЕРВЕР (БЕЗ ОБЛАКА)'
                                : '// ОБЛАКО НЕДОСТУПНО — СООБЩЕНИЯ В ОЧЕРЕДИ',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: primary ?? _accent,
                              fontSize: 10,
                              fontFamily: 'monospace',
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                      ],
                    )
                  : null,
            ),
            Expanded(child: child),
          ],
        );
      },
    );
  }
}
