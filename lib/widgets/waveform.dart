import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Рисует waveform из массива амплитуд 0.0…1.0
class WaveformWidget extends StatelessWidget {
  final List<double> bars;
  final Color color;
  final double progress; // 0.0 … 1.0 — сколько уже проиграно

  const WaveformWidget({
    super.key,
    required this.bars,
    required this.color,
    this.progress = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _WaveformPainter(
        bars: bars,
        color: color,
        progress: progress,
      ),
      size: Size.infinite,
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> bars;
  final Color color;
  final double progress;

  _WaveformPainter({
    required this.bars,
    required this.color,
    required this.progress,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;

    final barWidth = size.width / bars.length;
    final gap = barWidth * 0.35;
    final painted = (bars.length * progress).round();

    for (int i = 0; i < bars.length; i++) {
      final amp = bars[i].clamp(0.05, 1.0);
      final h = size.height * amp;
      final x = i * barWidth + gap / 2;
      final w = math.max(1.0, barWidth - gap);
      final yTop = (size.height - h) / 2;

      final paint = Paint()
        ..color = i <= painted
            ? color
            : color.withValues(alpha: 0.35)
        ..style = PaintingStyle.fill;

      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, yTop, w, h),
          Radius.circular(w / 2),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter old) =>
      old.bars != bars ||
          old.color != color ||
          old.progress != progress;
}