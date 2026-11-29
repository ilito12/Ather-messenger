import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/constants/app_info.dart';
import 'package:ather_messenger/constants/changelog.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class WhatsNewScreen extends StatefulWidget {
  final ChangelogEntry entry;
  final VoidCallback? onClose;

  const WhatsNewScreen({super.key, required this.entry, this.onClose});

  static Future<bool> shouldShow() async {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getInt('last_changelog_seen') ?? 0;
    return seen < AppInfo.changelogVersion;
  }

  static Future<void> markSeen() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('last_changelog_seen', AppInfo.changelogVersion);
  }

  @override
  State<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends State<WhatsNewScreen>
    with TickerProviderStateMixin {
  late AnimationController _headerCtrl;
  late AnimationController _pulseCtrl;
  late AnimationController _glitchCtrl;

  late Animation<double> _fadeHeader;
  late Animation<Offset> _slideHeader;

  late Animation<double> _pulse;

  // Typewriter
  String _typedTitle = '';
  Timer? _typeTimer;
  int _typeIndex = 0;

  @override
  void initState() {
    super.initState();

    _headerCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
    _fadeHeader = CurvedAnimation(
      parent: _headerCtrl,
      curve: Curves.easeOut,
    );
    _slideHeader = Tween<Offset>(
      begin: const Offset(0, -0.3),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _headerCtrl,
      curve: Curves.easeOutCubic,
    ));

    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);
    _pulse = Tween<double>(begin: 0.85, end: 1.15).animate(
      CurvedAnimation(parent: _pulseCtrl, curve: Curves.easeInOut),
    );

    _glitchCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    )..repeat();

    _startTypewriter();

    _headerCtrl.forward();
  }

  void _startTypewriter() {
    final target = widget.entry.title;
    _typeTimer = Timer.periodic(const Duration(milliseconds: 40), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      if (_typeIndex >= target.length) {
        t.cancel();
        return;
      }
      setState(() {
        _typedTitle = target.substring(0, _typeIndex + 1);
        _typeIndex++;
      });
    });
  }

  @override
  void dispose() {
    _typeTimer?.cancel();
    _headerCtrl.dispose();
    _pulseCtrl.dispose();
    _glitchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context, listen: false);
    final primary = theme.primaryColor;
    final bg = theme.backgroundColor;
    final surface = theme.surfaceColor;

    // Считаем общее количество фич для staggered animation
    final allFeatures = [
      ...widget.entry.added,
      ...widget.entry.improved,
      ...widget.entry.fixed,
    ];

    return Scaffold(
      backgroundColor: bg,
      body: Stack(
        children: [
          // Фоновые полосы (glitch-стиль)
          Positioned.fill(
            child: CustomPaint(
              painter: _ScanlinesPainter(primary.withValues(alpha: 0.04)),
            ),
          ),

          SafeArea(
            child: Column(
              children: [
                // ══ Верхняя панель с прогрессом ══
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                  child: Row(
                    children: [
                      AnimatedBuilder(
                        animation: _pulse,
                        builder: (context, child) {
                          return Transform.scale(
                            scale: _pulse.value,
                            child: Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: primary,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: primary.withValues(alpha: 0.6),
                                    blurRadius: 12,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                      const SizedBox(width: 10),
                      Text(
                        '// CHANGELOG',
                        style: TextStyle(
                          color: primary.withValues(alpha: 0.7),
                          fontSize: 11,
                          fontWeight: FontWeight.w900,
                          fontFamily: 'monospace',
                          letterSpacing: 1.8,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: primary.withValues(alpha: 0.12),
                          border: Border.all(color: primary, width: 1.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '${widget.entry.versionName} • build ${AppInfo.buildNumber}',
                          style: TextStyle(
                            color: primary,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // ══ Typewriter заголовок ══
                SlideTransition(
                  position: _slideHeader,
                  child: FadeTransition(
                    opacity: _fadeHeader,
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              AnimatedBuilder(
                                animation: _glitchCtrl,
                                builder: (context, _) {
                                  final t = _glitchCtrl.value;
                                  final shift = t < 0.5 ? 2.0 : -2.0;
                                  return Transform.translate(
                                    offset: Offset(shift * (1 - t * 2), 0),
                                    child: Text(
                                      _typedTitle,
                                      style: TextStyle(
                                        color: primary,
                                        fontSize: 22,
                                        fontWeight: FontWeight.w900,
                                        fontFamily: 'monospace',
                                        letterSpacing: 1.4,
                                        shadows: [
                                          Shadow(
                                            color: primary.withValues(alpha: 0.7),
                                            blurRadius: 18,
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),
                              // Курсор
                              if (_typeIndex < widget.entry.title.length)
                                _BlinkingCursor(color: primary),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            widget.entry.date,
                            style: TextStyle(
                              color: Colors.white.withValues(alpha: 0.4),
                              fontSize: 11,
                              fontFamily: 'monospace',
                            ),
                          ),
                          const SizedBox(height: 16),
                          Divider(
                            color: primary.withValues(alpha: 0.25),
                            thickness: 1,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // ══ Список фич ══
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    children: [
                      if (widget.entry.added.isNotEmpty)
                        _buildSection(
                          context: context,
                          primary: primary,
                          surface: surface,
                          sectionTitle: 'ДОБАВЛЕНО',
                          sectionIcon: '✨',
                          sectionColor: const Color(0xFF00FF66),
                          features: widget.entry.added,
                          startIndex: 0,
                        ),
                      if (widget.entry.improved.isNotEmpty)
                        _buildSection(
                          context: context,
                          primary: primary,
                          surface: surface,
                          sectionTitle: 'УЛУЧШЕНО',
                          sectionIcon: '⚡',
                          sectionColor: const Color(0xFF4DA6FF),
                          features: widget.entry.improved,
                          startIndex: widget.entry.added.length,
                        ),
                      if (widget.entry.fixed.isNotEmpty)
                        _buildSection(
                          context: context,
                          primary: primary,
                          surface: surface,
                          sectionTitle: 'ИСПРАВЛЕНО',
                          sectionIcon: '🔧',
                          sectionColor: const Color(0xFFFFAA33),
                          features: widget.entry.fixed,
                          startIndex:
                          widget.entry.added.length + widget.entry.improved.length,
                        ),
                      const SizedBox(height: 24),
                      Text(
                        '// ВСЕГО ФИЧ: ${allFeatures.length}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: primary.withValues(alpha: 0.4),
                          fontSize: 10,
                          fontFamily: 'monospace',
                          letterSpacing: 1.4,
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),

                // ══ Кнопка «ПОНЯТНО» ══
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        elevation: 0,
                      ),
                      onPressed: () async {
                        await WhatsNewScreen.markSeen();
                        if (widget.onClose != null) widget.onClose!();
                        if (context.mounted) Navigator.pop(context);
                      },
                      child: const Text(
                        'ПОНЯТНО, ПОЕХАЛИ 🚀',
                        style: TextStyle(
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.4,
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection({
    required BuildContext context,
    required Color primary,
    required Color surface,
    required String sectionTitle,
    required String sectionIcon,
    required Color sectionColor,
    required List<ChangelogFeature> features,
    required int startIndex,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 18, 0, 10),
          child: Row(
            children: [
              Text(sectionIcon, style: const TextStyle(fontSize: 16)),
              const SizedBox(width: 8),
              Text(
                '// $sectionTitle',
                style: TextStyle(
                  color: sectionColor,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.6,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: sectionColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(
                      color: sectionColor.withValues(alpha: 0.5), width: 0.8),
                ),
                child: Text(
                  '${features.length}',
                  style: TextStyle(
                    color: sectionColor,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
        ),
        ...features.asMap().entries.map((e) {
          final delay = (startIndex + e.key) * 80;
          return _AnimatedFeatureCard(
            key: ValueKey('feature_${startIndex}_${e.key}'),
            delayMs: delay,
            feature: e.value,
            accentColor: sectionColor,
            primary: primary,
            surface: surface,
          );
        }).toList(),
      ],
    );
  }
}

// ═══════════════════════════════════════════════════════
// Карточка фичи с staggered-анимацией
// ═══════════════════════════════════════════════════════
class _AnimatedFeatureCard extends StatefulWidget {
  final int delayMs;
  final ChangelogFeature feature;
  final Color accentColor;
  final Color primary;
  final Color surface;

  const _AnimatedFeatureCard({
    super.key,
    required this.delayMs,
    required this.feature,
    required this.accentColor,
    required this.primary,
    required this.surface,
  });

  @override
  State<_AnimatedFeatureCard> createState() => _AnimatedFeatureCardState();
}

class _AnimatedFeatureCardState extends State<_AnimatedFeatureCard>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _fade;
  late Animation<Offset> _slide;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 450),
    );
    _fade = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0.15, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _ctrl,
      curve: Curves.easeOutCubic,
    ));

    Future.delayed(Duration(milliseconds: widget.delayMs), () {
      if (mounted) _ctrl.forward();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SlideTransition(
      position: _slide,
      child: FadeTransition(
        opacity: _fade,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: widget.surface.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.accentColor.withValues(alpha: 0.3),
              width: 1,
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Emoji-иконка с пульсацией
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: widget.accentColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: widget.accentColor.withValues(alpha: 0.4),
                    width: 1,
                  ),
                ),
                child: Text(
                  widget.feature.icon,
                  style: const TextStyle(fontSize: 18),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.feature.title,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      widget.feature.description,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 11.5,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════
// Мигающий курсор после typewriter
// ═══════════════════════════════════════════════════════
class _BlinkingCursor extends StatefulWidget {
  final Color color;
  const _BlinkingCursor({required this.color});

  @override
  State<_BlinkingCursor> createState() => _BlinkingCursorState();
}

class _BlinkingCursorState extends State<_BlinkingCursor>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        return Opacity(
          opacity: _ctrl.value,
          child: Container(
            width: 2,
            height: 22,
            margin: const EdgeInsets.only(left: 4),
            color: widget.color,
          ),
        );
      },
    );
  }
}

// ═══════════════════════════════════════════════════════
// Фон: горизонтальные scanlines
// ═══════════════════════════════════════════════════════
class _ScanlinesPainter extends CustomPainter {
  final Color color;
  _ScanlinesPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (double y = 0; y < size.height; y += 4) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}