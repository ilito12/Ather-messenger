import 'package:flutter/material.dart';
import '../theme/app_theme.dart';

class MatrixNotificationManager {
  static void show({
    required BuildContext context,
    required String sender,
    required String message,
  }) {
    final overlay = Overlay.of(context);
    late OverlayEntry overlayEntry;

    overlayEntry = OverlayEntry(
      builder: (context) => Positioned(
        top: MediaQuery.of(context).padding.top + 10,
        left: 16,
        right: 16,
        child: _MatrixNotificationCard(
          sender: sender,
          message: message,
          onDismiss: () => overlayEntry.remove(),
        ),
      ),
    );

    overlay.insert(overlayEntry);
  }
}

class _MatrixNotificationCard extends StatefulWidget {
  final String sender;
  final String message;
  final VoidCallback onDismiss;

  const _MatrixNotificationCard({
    required this.sender,
    required this.message,
    required this.onDismiss,
  });

  @override
  State<_MatrixNotificationCard> createState() => _MatrixNotificationCardState();
}

class _MatrixNotificationCardState extends State<_MatrixNotificationCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _anim;

  static const Color matrixGreen = Color(0xFF00FF66);
  static const Color matrixSurface = Color(0xFF0B140B);

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _anim = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _controller.forward();

    Future.delayed(const Duration(seconds: 4), () {
      if (mounted) {
        _controller.reverse().then((_) => widget.onDismiss());
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: SlideTransition(
        position: Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero).animate(_anim),
        child: Material(
          color: Colors.transparent,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: matrixSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: matrixGreen, width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: matrixGreen.withValues(alpha: 0.3),
                  blurRadius: 20,
                  spreadRadius: 2,
                ),
              ],
            ),
            child: Row(
              children: [
                const Icon(Icons.terminal, color: matrixGreen, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        "SYS// MSG FROM: @",
                        style: TextStyle(
                          color: matrixGreen,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.1,
                        ),
                      ),
                      Text(
                        widget.sender,
                        style: const TextStyle(
                          color: matrixGreen,
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      // ✅ Убран const перед TextStyle (AtherColors.textMain — getter)
                      Text(
                        widget.message,
                        style: TextStyle(
                          color: AtherColors.textMain,
                          fontSize: 14,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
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