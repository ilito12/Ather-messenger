import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class SplashScreen extends StatefulWidget {
  final VoidCallback onDone;
  const SplashScreen({super.key, required this.onDone});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  static const _lines = [
    '[BOOT] ATHER MESSENGER :: v3.0.1',
    '[INIT] AES-256/GCM :: ARMED',
    '[NET ] SUPABASE :: CONNECTING',
    '[SEC ] SESSION GUARD :: ONLINE',
    '[UI  ] MODULES LOADED',
    '',
    '>> WELCOME.',
  ];

  final List<String> _shown = [];
  int _li = 0;
  int _ci = 0;
  Timer? _t;

  late final AnimationController _shieldCtrl;
  late final AnimationController _fadeCtrl;

  @override
  void initState() {
    super.initState();
    _shieldCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..repeat(reverse: true);
    _fadeCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    )..forward();

    _t = Timer.periodic(const Duration(milliseconds: 30), _tick);
  }

  void _tick(Timer t) {
    if (_li >= _lines.length) {
      t.cancel();
      Future.delayed(const Duration(milliseconds: 450), () {
        if (mounted) widget.onDone();
      });
      return;
    }
    final line = _lines[_li];
    if (_ci < line.length) {
      setState(() => _ci++);
    } else {
      setState(() {
        _shown.add(line);
        _li++;
        _ci = 0;
      });
    }
  }

  @override
  void dispose() {
    _t?.cancel();
    _shieldCtrl.dispose();
    _fadeCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      body: FadeTransition(
        opacity: CurvedAnimation(parent: _fadeCtrl, curve: Curves.easeOut),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                AnimatedBuilder(
                  animation: _shieldCtrl,
                  builder: (_, __) {
                    final t = _shieldCtrl.value;
                    return Container(
                      width: 96,
                      height: 96,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: primary.withValues(alpha: 0.4 + 0.4 * t),
                          width: 2,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: primary.withValues(alpha: 0.15 + 0.20 * t),
                            blurRadius: 30 * (0.6 + 0.4 * t),
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      // ✅ ИКОНКА МЕССЕНДЖЕРА
                      child: Icon(Icons.chat_bubble, color: primary, size: 44),
                    );
                  },
                ),
                const SizedBox(height: 18),
                Text(
                  'ATHER',
                  style: TextStyle(
                    color: primary,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 6,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'MESSENGER',
                  style: TextStyle(
                    color: primary.withValues(alpha: 0.6),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 4,
                    fontFamily: 'monospace',
                  ),
                ),
                const Spacer(),
                SizedBox(
                  height: 130,
                  child: ListView(
                    reverse: true,
                    children: [
                      for (final l in _shown.reversed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            l,
                            style: TextStyle(
                              color: primary.withValues(alpha: 0.65),
                              fontSize: 11,
                              fontFamily: 'monospace',
                              letterSpacing: 0.4,
                            ),
                          ),
                        ),
                      if (_li < _lines.length)
                        Text(
                          _lines[_li].substring(0, _ci) + '▌',
                          style: TextStyle(
                            color: primary.withValues(alpha: 0.65),
                            fontSize: 11,
                            fontFamily: 'monospace',
                            letterSpacing: 0.4,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 2,
                  color: primary.withValues(alpha: 0.1),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: (_li / _lines.length).clamp(0.0, 1.0),
                    child: Container(color: primary.withValues(alpha: 0.6)),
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