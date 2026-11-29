import 'package:flutter/material.dart';

class PixelButton extends StatefulWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final VoidCallback onTap;
  final Color color;
  final Color shadowColor;

  const PixelButton({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    required this.onTap,
    required this.color,
    required this.shadowColor,
  });

  @override
  State<PixelButton> createState() => _PixelButtonState();
}

class _PixelButtonState extends State<PixelButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    const double depth = 4.0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: Transform.translate(
          offset: Offset(_pressed ? depth : 0, _pressed ? depth : 0),
          child: Stack(
            children: [
              // Тень (только когда не нажата)
              if (!_pressed)
                Transform.translate(
                  offset: const Offset(depth, depth),
                  child: Container(
                    decoration: BoxDecoration(
                      color: widget.shadowColor,
                      border: Border.all(
                          color: Colors.black, width: 2.5),
                    ),
                    height: 64,
                    width: double.infinity,
                  ),
                ),
              // Сама кнопка
              Container(
                height: 64,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: widget.color,
                  border: Border.all(color: Colors.black, width: 2.5),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.25),
                          border: Border.all(color: Colors.black, width: 2),
                        ),
                        child: Icon(widget.icon,
                            color: Colors.white, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.w900,
                                fontFamily: 'monospace',
                                letterSpacing: 1.2,
                                shadows: [
                                  Shadow(
                                    color: Colors.black,
                                    blurRadius: 0,
                                    offset: Offset(1.5, 1.5),
                                  ),
                                ],
                              ),
                            ),
                            if (widget.subtitle != null) ...[
                              const SizedBox(height: 2),
                              Text(
                                widget.subtitle!,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.85),
                                  fontSize: 10,
                                  fontFamily: 'monospace',
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const Icon(Icons.arrow_forward,
                          color: Colors.white, size: 20),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}