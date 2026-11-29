import 'dart:math';
import 'package:flutter/material.dart';

class LiveWallpaperWidget extends StatefulWidget {
  final String wallpaperType; // 'matrix', 'particles', 'gradient'
  final Color primaryColor;
  final Widget child;

  const LiveWallpaperWidget({
    super.key,
    required this.wallpaperType,
    required this.primaryColor,
    required this.child,
  });

  @override
  State<LiveWallpaperWidget> createState() => _LiveWallpaperWidgetState();
}

class _LiveWallpaperWidgetState extends State<LiveWallpaperWidget> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final List<_Particle> _particles = [];
  final Random _rnd = Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();

    _initParticles();
    _controller.addListener(_updateParticlesPhysics);
  }

  void _initParticles() {
    _particles.clear();
    for (int i = 0; i < 50; i++) {
      _particles.add(_Particle(
        x: _rnd.nextDouble(),
        y: _rnd.nextDouble(),
        speed: 0.002 + _rnd.nextDouble() * 0.005,
        size: 2.0 + _rnd.nextDouble() * 3.5,
        opacity: 0.2 + _rnd.nextDouble() * 0.7,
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
        p.charOffset = _rnd.nextInt(96);
      }

      if (widget.wallpaperType == 'matrix' && _rnd.nextDouble() < 0.03) {
        p.charOffset = _rnd.nextInt(96);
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
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final animValue = _controller.value;
        final angle = animValue * 2 * pi;

        return Stack(
          children: [
            Positioned.fill(
              child: Container(color: Colors.black),
            ),
            if (widget.wallpaperType == 'gradient')
              Positioned.fill(
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(cos(angle), sin(angle)),
                      end: Alignment(-cos(angle), -sin(angle)),
                      colors: [
                        widget.primaryColor.withValues(alpha: 0.25),
                        Colors.black,
                        widget.primaryColor.withValues(alpha: 0.08),
                      ],
                    ),
                  ),
                ),
              )
            else if (widget.wallpaperType == 'particles' || widget.wallpaperType == 'matrix')
              Positioned.fill(
                child: CustomPainterWidget(
                  particles: _particles,
                  color: widget.primaryColor,
                  isMatrix: widget.wallpaperType == 'matrix',
                ),
              ),
            Positioned.fill(child: widget.child),
          ],
        );
      },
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

class CustomPainterWidget extends StatelessWidget {
  final List<_Particle> particles;
  final Color color;
  final bool isMatrix;

  const CustomPainterWidget({
    super.key,
    required this.particles,
    required this.color,
    required this.isMatrix,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _ParticlesPainter(
        particles: particles,
        color: color,
        isMatrix: isMatrix,
      ),
    );
  }
}

class _ParticlesPainter extends CustomPainter {
  final List<_Particle> particles;
  final Color color;
  final bool isMatrix;

  _ParticlesPainter({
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
  bool shouldRepaint(covariant _ParticlesPainter oldDelegate) => true;
}