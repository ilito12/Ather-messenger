import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/services/lock_service.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class LockScreen extends StatefulWidget {
  final VoidCallback onUnlocked;
  const LockScreen({super.key, required this.onUnlocked});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen>
    with TickerProviderStateMixin {
  String _pin = '';
  String? _error;
  final _auth = LocalAuthentication();

  late AnimationController _scanCtrl;
  late AnimationController _pulseCtrl;
  late AnimationController _glitchCtrl;
  late AnimationController _shakeCtrl;
  late Animation<double> _pulse;
  late Animation<double> _shake;

  @override
  void initState() {
    super.initState();

    _scanCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2200),
    )..repeat();

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
    _pulse = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    _glitchCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    )..repeat();

    _shakeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
    );
    _shake = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0, end: -12), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -12, end: 12), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 12, end: -8), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -8, end: 8), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 8, end: 0), weight: 1),
    ]).animate(_shakeCtrl);

    WidgetsBinding.instance.addPostFrameCallback((_) => _tryBiometric());
  }

  @override
  void dispose() {
    _scanCtrl.dispose();
    _pulseCtrl.dispose();
    _glitchCtrl.dispose();
    _shakeCtrl.dispose();
    super.dispose();
  }

  Future<void> _tryBiometric() async {
    if (!await LockService.isBiometricEnabled()) return;
    try {
      final ok = await _auth.authenticate(
        localizedReason: 'Разблокируйте Ather Messenger',
        options: const AuthenticationOptions(
            biometricOnly: true, stickyAuth: true),
      );
      if (ok && mounted) widget.onUnlocked();
    } catch (_) {}
  }

  void _onDigit(String d) {
    if (_pin.length >= 6) return;
    HapticFeedback.lightImpact();
    setState(() { _pin += d; _error = null; });
    if (_pin.length >= 4) _tryUnlock();
  }

  void _onDel() {
    if (_pin.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  Future<void> _tryUnlock() async {
    final ok = await LockService.verifyPin(_pin);
    if (!mounted) return;
    if (ok) {
      HapticFeedback.mediumImpact();
      widget.onUnlocked();
    } else {
      HapticFeedback.heavyImpact();
      setState(() { _error = 'ДОСТУП ЗАПРЕЩЁН'; _pin = ''; });
      _shakeCtrl.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          Positioned.fill(
            child: AnimatedBuilder(
              animation: _scanCtrl,
              builder: (_, __) => CustomPaint(
                painter: _ScanlinesPainter(
                  color: primary.withValues(alpha: 0.05),
                  offset: _scanCtrl.value,
                ),
              ),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                const SizedBox(height: 40),

                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, __) {
                    return Transform.scale(
                      scale: _pulse.value,
                      child: Container(
                        width: 72, height: 72,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: primary, width: 2),
                          boxShadow: [
                            BoxShadow(
                              color: primary.withValues(alpha: 0.5),
                              blurRadius: 26 * _pulse.value,
                              spreadRadius: 2,
                            ),
                          ],
                        ),
                        child: Icon(Icons.lock_outline, color: primary, size: 36),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 20),
                AnimatedBuilder(
                  animation: _glitchCtrl,
                  builder: (_, __) {
                    final t = _glitchCtrl.value;
                    final shift = t < 0.5 ? 1.5 : -1.5;
                    return Transform.translate(
                      offset: Offset(shift, 0),
                      child: Text(
                        '// ЗАБЛОКИРОВАНО',
                        style: TextStyle(
                          color: primary,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 2.4,
                          fontSize: 15,
                          fontFamily: 'monospace',
                          shadows: [
                            Shadow(color: primary.withValues(alpha: 0.8), blurRadius: 16),
                          ],
                        ),
                      ),
                    );
                  },
                ),

                const SizedBox(height: 10),
                Text(
                  _error ?? 'Введите PIN для доступа',
                  style: TextStyle(
                    color: _error != null ? Colors.redAccent : Colors.white54,
                    fontSize: 11,
                    letterSpacing: 1.5,
                    fontFamily: 'monospace',
                  ),
                ),

                const SizedBox(height: 34),

                AnimatedBuilder(
                  animation: _shake,
                  builder: (_, __) => Transform.translate(
                    offset: Offset(_shake.value, 0),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(6, (i) {
                        final filled = i < _pin.length;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          margin: const EdgeInsets.symmetric(horizontal: 7),
                          width: filled ? 16 : 12,
                          height: filled ? 16 : 12,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: filled ? primary : Colors.transparent,
                            border: Border.all(
                              color: filled ? primary : primary.withValues(alpha: 0.4),
                              width: 2,
                            ),
                            boxShadow: filled
                                ? [BoxShadow(
                              color: primary.withValues(alpha: 0.7),
                              blurRadius: 12,
                              spreadRadius: 1,
                            )]
                                : null,
                          ),
                        );
                      }),
                    ),
                  ),
                ),

                const Spacer(),

                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 32),
                  child: Column(
                    children: [
                      for (final row in [
                        ['1', '2', '3'],
                        ['4', '5', '6'],
                        ['7', '8', '9'],
                        ['bio', '0', 'del'],
                      ])
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 7),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                            children: row.map((k) {
                              if (k == 'bio') {
                                return _key(
                                  icon: Icons.fingerprint,
                                  primary: primary,
                                  onTap: _tryBiometric,
                                );
                              } else if (k == 'del') {
                                return _key(
                                  icon: Icons.backspace_outlined,
                                  primary: primary,
                                  onTap: _onDel,
                                );
                              }
                              return _key(
                                text: k,
                                primary: primary,
                                onTap: () => _onDigit(k),
                              );
                            }).toList(),
                          ),
                        ),
                    ],
                  ),
                ),

                const SizedBox(height: 40),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _key({
    String? text,
    IconData? icon,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        splashColor: primary.withValues(alpha: 0.25),
        child: Container(
          width: 64,
          height: 64,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: primary.withValues(alpha: 0.35), width: 1.5),
            boxShadow: [
              BoxShadow(
                color: primary.withValues(alpha: 0.12),
                blurRadius: 10,
                spreadRadius: 1,
              ),
            ],
          ),
          child: icon != null
              ? Icon(icon, color: primary, size: 24)
              : Text(
            text!,
            style: TextStyle(
              color: primary,
              fontSize: 24,
              fontWeight: FontWeight.bold,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanlinesPainter extends CustomPainter {
  final Color color;
  final double offset;
  _ScanlinesPainter({required this.color, required this.offset});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }

    final beamY = offset * size.height;
    final beamPaint = Paint()
      ..color = color.withValues(alpha: 0.15)
      ..strokeWidth = 24;
    canvas.drawLine(Offset(0, beamY), Offset(size.width, beamY), beamPaint);
  }

  @override
  bool shouldRepaint(covariant _ScanlinesPainter old) =>
      old.offset != offset || old.color != color;
}