import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class WallpaperRenderer extends StatefulWidget {
  const WallpaperRenderer({super.key});

  @override
  State<WallpaperRenderer> createState() => _WallpaperRendererState();
}

class _WallpaperRendererState extends State<WallpaperRenderer>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final List<_Particle> _particles = [];
  final Random _rnd = Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    );
    _controller.addListener(_updateParticlesPhysics);
    _initParticles();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Provider.of<ThemeProvider>(context);
    if (theme.matrixAnimations) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      if (_controller.isAnimating) _controller.stop();
    }
  }

  void _initParticles() {
    _particles.clear();
    for (int i = 0; i < 40; i++) {
      _particles.add(_Particle(
        x: _rnd.nextDouble(),
        y: _rnd.nextDouble(),
        speed: 0.002 + _rnd.nextDouble() * 0.004,
        size: 2.0 + _rnd.nextDouble() * 3.0,
        opacity: 0.2 + _rnd.nextDouble() * 0.5,
        charOffset: _rnd.nextInt(96),
      ));
    }
  }

  void _updateParticlesPhysics() {
    if (!mounted) return;
    for (var p in _particles) {
      p.y += p.speed;
      if (p.y > 1.0) {
        p.y = 0.0;
        p.x = _rnd.nextDouble();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_updateParticlesPhysics);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final type = theme.wallpaperType;
    final blur = theme.wallpaperBlur;
    final dim = theme.wallpaperDim;
    final opacity = theme.wallpaperOpacity;

    Widget wallpaper;

    if (type == 'image' && theme.wallpaperImagePath != null) {
      final file = File(theme.wallpaperImagePath!);
      if (file.existsSync()) {
        wallpaper = Image.file(
          file,
          fit: BoxFit.cover,
          errorBuilder: (_, __, ___) => Container(color: theme.backgroundColor),
        );
      } else {
        wallpaper = Container(color: theme.backgroundColor);
      }
    } else if (type == 'none') {
      wallpaper = Container(color: theme.backgroundColor);
    } else if (type == 'gradient') {
      wallpaper = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final angle = _controller.value * 2 * pi;
          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(cos(angle), sin(angle)),
                end: Alignment(-cos(angle), -sin(angle)),
                colors: [
                  primary.withValues(alpha: 0.25),
                  Colors.black,
                  primary.withValues(alpha: 0.08),
                ],
              ),
            ),
          );
        },
      );
    } else {
      wallpaper = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Container(
            color: Colors.black,
            child: CustomPaint(
              painter: _WallpaperPainter(
                particles: _particles,
                color: primary,
                isMatrix: type == 'matrix',
              ),
            ),
          );
        },
      );
    }

    if (blur > 0) {
      wallpaper = ImageFiltered(
        imageFilter: ImageFilter.blur(
            sigmaX: blur.toDouble(), sigmaY: blur.toDouble()),
        child: wallpaper,
      );
    }

    if (dim > 0) {
      wallpaper = Stack(
        children: [
          wallpaper,
          Positioned.fill(
            child: Container(color: Colors.black.withValues(alpha: dim / 100)),
          ),
        ],
      );
    }

    if (opacity < 1.0) {
      wallpaper = Opacity(opacity: opacity, child: wallpaper);
    }

    return Positioned.fill(
      child: IgnorePointer(child: wallpaper),
    );
  }
}

class _Particle {
  double x, y, speed, size, opacity;
  int charOffset;
  _Particle({
    required this.x,
    required this.y,
    required this.speed,
    required this.size,
    required this.opacity,
    required this.charOffset,
  });
}

class _WallpaperPainter extends CustomPainter {
  final List<_Particle> particles;
  final Color color;
  final bool isMatrix;
  _WallpaperPainter({
    required this.particles,
    required this.color,
    required this.isMatrix,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var p in particles) {
      final dx = p.x * size.width;
      final dy = p.y * size.height;
      paint.color = color.withValues(alpha: p.opacity);

      if (isMatrix) {
        final textPainter = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(0x30A0 + p.charOffset),
            style: TextStyle(
              color: paint.color,
              fontSize: p.size * 4.5,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        );
        textPainter.layout();
        textPainter.paint(canvas, Offset(dx, dy));
      } else {
        canvas.drawCircle(Offset(dx, dy), p.size, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}