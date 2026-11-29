import 'package:flutter/material.dart';

/// Золотой бейдж Premium (по умолчанию — компактный, в тексте).
class PremiumBadge extends StatelessWidget {
  final double size;
  final bool showLabel;
  final Color? fallbackColor;

  const PremiumBadge({
    super.key,
    this.size = 14,
    this.showLabel = false,
    this.fallbackColor,
  });

  @override
  Widget build(BuildContext context) {
    final color = fallbackColor ?? const Color(0xFFFFC560);
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: showLabel ? 6 : 0,
        vertical: showLabel ? 2 : 0,
      ),
      decoration: showLabel
          ? BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1),
      )
          : null,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.workspace_premium, color: color, size: size),
          if (showLabel) ...[
            const SizedBox(width: 3),
            Text(
              'PREMIUM',
              style: TextStyle(
                color: color,
                fontSize: size * 0.65,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
                fontFamily: 'monospace',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Галочка верификации (официальный аккаунт).
class VerifiedBadge extends StatelessWidget {
  final double size;
  final Color color;

  const VerifiedBadge({
    super.key,
    this.size = 14,
    this.color = const Color(0xFF3EE68A),
  });

  @override
  Widget build(BuildContext context) {
    return Icon(Icons.verified, color: color, size: size);
  }
}