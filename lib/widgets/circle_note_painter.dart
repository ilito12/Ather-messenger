// SYS//: Кружок (video note) — форма, рамка, фон и кольцо прогресса.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';

/// Обрезка кружка: круг / скруглённый квадрат / «капля» / своя форма.
///
/// [shapeKey] приходит вместе с сообщением (`custom:<base64>` или имя
/// пресета), поэтому получатель видит именно форму отправителя. Если ключа
/// нет (старые сообщения) — используется локальная настройка.
class CircleClip extends CustomClipper<Path> {
  final CircleShape shape;
  final String? shapeKey;

  const CircleClip(this.shape, {this.shapeKey});

  @override
  Path getClip(Size size) {
    if (shapeKey != null) {
      final points = CustomShapeStore.decodeKey(shapeKey);
      if (points != null) {
        return CustomShapeStore.buildPath(points, size);
      }
      final preset = CircleShape.values.firstWhere(
        (s) => s.name == shapeKey,
        orElse: () => shape,
      );
      return _preset(preset, size);
    }

    // SYS//: старый формат сообщений — форма из локальных настроек.
    final custom = CustomShapeStore.pathFor(size);
    if (custom != null) return custom;
    return _preset(shape, size);
  }

  Path _preset(CircleShape preset, Size size) {
    final rect = Offset.zero & size;
    switch (preset) {
      case CircleShape.circle:
        return Path()..addOval(rect);
      case CircleShape.squircle:
        return Path()
          ..addRRect(
            RRect.fromRectAndRadius(rect, Radius.circular(size.shortestSide * 0.28)),
          );
      case CircleShape.droplet:
        // «Пузырик»: круг, у которого нижний левый угол вытянут в хвостик.
        final centre = Offset(size.width / 2, size.height / 2);
        final radius = size.shortestSide / 2;
        final path = Path()
          ..addOval(Rect.fromCircle(center: centre, radius: radius * 0.97));
        final tail = Path()
          ..moveTo(size.width * 0.10, size.height * 0.72)
          ..quadraticBezierTo(
            -size.width * 0.06,
            size.height * 0.98,
            size.width * 0.30,
            size.height * 0.99,
          )
          ..quadraticBezierTo(
            size.width * 0.18,
            size.height * 0.90,
            size.width * 0.10,
            size.height * 0.72,
          );
        return Path.combine(ui.PathOperation.union, path, tail);
    }
  }

  @override
  bool shouldReclip(covariant CircleClip oldClipper) =>
      oldClipper.shape != shape || oldClipper.shapeKey != shapeKey;
}

/// Цвет рамки по настройке.
Color ringColor(CircleRing ring, Color accent) {
  switch (ring) {
    case CircleRing.neon:
      return accent;
    case CircleRing.gold:
      return const Color(0xFFFFC94D);
    case CircleRing.pulse:
      return accent;
    case CircleRing.none:
      return Colors.transparent;
  }
}

/// Кольцо прогресса воспроизведения + рамка стиля.
///
/// [progress] 0..1 — проигранная часть; [pulse] 0..1 — фаза пульсации.
class CircleRingPainter extends CustomPainter {
  final CircleStyle style;
  final double progress;
  final double pulse;
  final Color accent;

  CircleRingPainter({
    required this.style,
    required this.progress,
    required this.pulse,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (style.ring == CircleRing.none && progress <= 0) return;

    final centre = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide / 2 - 2.5;
    final rect = Rect.fromCircle(center: centre, radius: radius);

    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;

    // Фоновая дорожка.
    if (style.ring != CircleRing.none) {
      base.color = ringColor(style.ring, accent).withValues(
        alpha: style.ring == CircleRing.pulse ? 0.25 + 0.35 * pulse : 0.35,
      );
      canvas.drawArc(rect, 0, math.pi * 2, false, base);
    }

    if (progress <= 0) return;

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 7
      ..strokeCap = StrokeCap.round
      ..color = ringColor(style.ring, accent).withValues(alpha: 0.25)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final arc = math.pi * 2 * progress.clamp(0.0, 1.0);
    final solid = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = ringColor(style.ring, accent);

    canvas.drawArc(rect, -math.pi / 2, arc, false, glow);
    canvas.drawArc(rect, -math.pi / 2, arc, false, solid);
  }

  @override
  bool shouldRepaint(covariant CircleRingPainter old) =>
      old.progress != progress || old.pulse != pulse || old.style != style;
}

/// Фон кружка: прозрачный / стекло / тематический градиент.
class CircleBackgroundBox {
  static BoxDecoration decoration(
    CircleBackground mode,
    Color accent,
    Color surface,
  ) {
    switch (mode) {
      case CircleBackground.transparent:
        return const BoxDecoration(color: Colors.transparent);
      case CircleBackground.glass:
        return BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Colors.white.withValues(alpha: 0.14),
              Colors.white.withValues(alpha: 0.04),
            ],
          ),
        );
      case CircleBackground.themed:
        return BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              accent.withValues(alpha: 0.35),
              surface.withValues(alpha: 0.85),
            ],
          ),
        );
    }
  }
}
