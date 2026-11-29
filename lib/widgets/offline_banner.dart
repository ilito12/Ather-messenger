import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';

/// Автоматически показывается, когда пропадает интернет.
class OfflineBanner extends StatefulWidget {
  final Widget child;
  final Color? primary;

  const OfflineBanner({
    super.key,
    required this.child,
    this.primary,
  });

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  StreamSubscription? _sub;
  bool _isOffline = false;

  @override
  void initState() {
    super.initState();
    _check();
    _sub = Connectivity().onConnectivityChanged.listen((results) {
      final offline = results.isEmpty ||
          results.every((r) => r == ConnectivityResult.none);
      if (mounted && offline != _isOffline) {
        setState(() => _isOffline = offline);
      }
    });
  }

  Future<void> _check() async {
    try {
      final r = await Connectivity().checkConnectivity();
      final offline = r.isEmpty ||
          r.every((c) => c == ConnectivityResult.none);
      if (mounted) setState(() => _isOffline = offline);
    } catch (_) {}
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 250),
          height: _isOffline ? 26 : 0,
          color: const Color(0xFFFF6B7A).withValues(alpha: 0.15),
          child: _isOffline
              ? Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.wifi_off,
                  color: Color(0xFFFF6B7A), size: 13),
              const SizedBox(width: 6),
              Text(
                '// НЕТ СЕТИ — сообщения копятся локально',
                style: TextStyle(
                  color: widget.primary ?? const Color(0xFF3EE68A),
                  fontSize: 10,
                  fontFamily: 'monospace',
                  letterSpacing: 0.5,
                ),
              ),
            ],
          )
              : null,
        ),
        Expanded(child: widget.child),
      ],
    );
  }
}