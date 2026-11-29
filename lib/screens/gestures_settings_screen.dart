import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

class GesturesSettingsScreen extends StatelessWidget {
  const GesturesSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return Scaffold(
      backgroundColor: theme.backgroundColor,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ЖЕСТЫ И АНИМАЦИИ',
          style: TextStyle(color: primary, fontWeight: FontWeight.bold),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          _sectionHeader('// ЖЕСТЫ', primary),
          _switch(
            primary: primary,
            icon: Icons.touch_app,
            title: 'Жесты включены',
            subtitle: 'Свайпы, долгие нажатия, перетаскивания',
            value: theme.gesturesEnabled,
            onChanged: theme.setGesturesEnabled,
          ),
          _switch(
            primary: primary,
            icon: Icons.reply,
            title: 'Свайп-ответ',
            subtitle: 'Потяни сообщение в сторону — ответишь на него',
            value: theme.swipeToReplyEnabled,
            onChanged: theme.setSwipeToReplyEnabled,
          ),
          _switch(
            primary: primary,
            icon: Icons.vibration,
            title: 'Вибрация при жестах',
            subtitle: 'Короткая вибрация при свайпе',
            value: theme.hapticEnabled,
            onChanged: theme.setHapticEnabled,
          ),

          const SizedBox(height: 8),
          _sectionHeader('// АНИМАЦИИ СООБЩЕНИЙ', primary),
          _switch(
            primary: primary,
            icon: Icons.animation,
            title: 'Анимации сообщений',
            subtitle: 'Плавное появление новых сообщений',
            value: theme.messageAnimationsEnabled,
            onChanged: theme.setMessageAnimationsEnabled,
          ),

          // ---- Стиль анимации: 3 чипа ----
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.auto_awesome, color: primary, size: 20),
                    const SizedBox(width: 12),
                    const Text(
                      'Стиль появления',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _styleChip('Neon Glitch', 'neon_glitch', primary, theme),
                    _styleChip('Slide', 'slide', primary, theme),
                    _styleChip('Без анимации', 'none', primary, theme),
                  ],
                ),
              ],
            ),
          ),

          // ---- Скорость ----
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(Icons.speed, color: primary, size: 20),
                    const SizedBox(width: 12),
                    const Text(
                      'Скорость анимации',
                      style: TextStyle(
                          color: Colors.white, fontWeight: FontWeight.bold),
                    ),
                    const Spacer(),
                    Text(
                      '${theme.animationSpeed.toStringAsFixed(1)}x',
                      style:
                      TextStyle(color: primary, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                Slider(
                  value: theme.animationSpeed,
                  min: 0.5,
                  max: 2.0,
                  divisions: 15,
                  activeColor: primary,
                  inactiveColor: Colors.white12,
                  label: '${theme.animationSpeed.toStringAsFixed(1)}x',
                  onChanged: theme.setAnimationSpeed,
                ),
                const Text(
                  '0.5x — медленнее, 2.0x — быстрее',
                  style: TextStyle(color: Colors.grey, fontSize: 11),
                ),
              ],
            ),
          ),

          const SizedBox(height: 20),
          _sectionHeader('// ПРЕДПРОСМОТР', primary),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Container(
              height: 120,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: primary.withValues(alpha: 0.2)),
              ),
              child: _AnimationPreview(
                key: ValueKey(
                    'preview_${theme.messageAnimationStyle}_${theme.animationSpeed}'),
                style: theme.messageAnimationStyle,
                speed: theme.animationSpeed,
                enabled: theme.messageAnimationsEnabled,
                primary: primary,
                ownBubbleColor: theme.ownBubbleColor,
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _sectionHeader(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontSize: 11,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  Widget _switch({
    required Color primary,
    required IconData icon,
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.03),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.15)),
      ),
      child: SwitchListTile(
        secondary: Icon(icon, color: primary),
        title: Text(
          title,
          style: const TextStyle(
              color: Colors.white, fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.grey, fontSize: 12),
        ),
        activeColor: primary,
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  Widget _styleChip(
      String label, String key, Color primary, ThemeProvider theme) {
    final selected = theme.messageAnimationStyle == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: primary.withValues(alpha: 0.3),
      backgroundColor: Colors.white10,
      side: BorderSide(
          color: selected ? primary : Colors.white24,
          width: selected ? 1.5 : 1.0),
      labelStyle: TextStyle(
        color: selected ? primary : Colors.white70,
        fontWeight: FontWeight.bold,
      ),
      onSelected: (_) => theme.setMessageAnimationStyle(key),
    );
  }
}

// ============================================================
// ПРЕДПРОСМОТР АНИМАЦИИ (автозапуск каждые 2 сек)
// ============================================================
class _AnimationPreview extends StatefulWidget {
  final String style;
  final double speed;
  final bool enabled;
  final Color primary;
  final Color ownBubbleColor;

  const _AnimationPreview({
    super.key,
    required this.style,
    required this.speed,
    required this.enabled,
    required this.primary,
    required this.ownBubbleColor,
  });

  @override
  State<_AnimationPreview> createState() => _AnimationPreviewState();
}

class _AnimationPreviewState extends State<_AnimationPreview> {
  Timer? _timer;
  int _runKey = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 2), (_) {
      if (mounted) setState(() => _runKey++);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: _PreviewBubble(
        key: ValueKey('preview_run_$_runKey'),
        style: widget.style,
        speed: widget.speed,
        enabled: widget.enabled,
        primary: widget.primary,
        ownBubbleColor: widget.ownBubbleColor,
      ),
    );
  }
}

class _PreviewBubble extends StatefulWidget {
  final String style;
  final double speed;
  final bool enabled;
  final Color primary;
  final Color ownBubbleColor;

  const _PreviewBubble({
    super.key,
    required this.style,
    required this.speed,
    required this.enabled,
    required this.primary,
    required this.ownBubbleColor,
  });

  @override
  State<_PreviewBubble> createState() => _PreviewBubbleState();
}

class _PreviewBubbleState extends State<_PreviewBubble>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    final speed = widget.speed <= 0 ? 1.0 : widget.speed;
    final durationMs = (700 / speed).round();
    _ctrl = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: durationMs),
    );
    if (widget.enabled && widget.style != 'none') {
      _ctrl.forward();
    } else {
      _ctrl.value = 1.0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  double _glitchShift() {
    if (widget.style != 'neon_glitch') return 0.0;
    final t = _ctrl.value;
    if (t > 0.30) return 0.0;
    final phase = (t / 0.05).floor();
    const shifts = [3.0, -3.0, 2.0, -1.0, 0.0, 1.0];
    return shifts[phase % shifts.length];
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || widget.style == 'none') {
      return _bubble(glow: 0, gx: 0, opacity: 1, scale: 1, slideY: 0);
    }
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = _ctrl.value;
        final fade = (t / 0.5).clamp(0.0, 1.0);
        final slideY = (1 - Curves.easeOutCubic.transform(t.clamp(0.0, 0.6))) * 20;
        final scale = 0.92 + 0.08 * Curves.easeOutBack.transform(t.clamp(0.0, 0.7));
        double glow = 0;
        if (t < 0.3) {
          glow = t / 0.3;
        } else if (t < 0.5) {
          glow = 1.0;
        } else {
          glow = 1.0 - (t - 0.5) / 0.5;
        }
        return _bubble(
          glow: glow,
          gx: _glitchShift(),
          opacity: fade,
          scale: scale,
          slideY: slideY,
        );
      },
    );
  }

  Widget _bubble({
    required double glow,
    required double gx,
    required double opacity,
    required double scale,
    required double slideY,
  }) {
    return Opacity(
      opacity: opacity,
      child: Transform.translate(
        offset: Offset(gx, slideY),
        child: Transform.scale(
          scale: scale,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: widget.ownBubbleColor.withValues(alpha: 0.2),
              border: Border.all(color: widget.ownBubbleColor.withValues(alpha: 0.6)),
              borderRadius: BorderRadius.circular(12),
              boxShadow: widget.style == 'neon_glitch' && glow > 0
                  ? [
                BoxShadow(
                  color: widget.ownBubbleColor.withValues(alpha: 0.65 * glow),
                  blurRadius: 22 * glow,
                  spreadRadius: 2 * glow,
                ),
                BoxShadow(
                  color: widget.ownBubbleColor.withValues(alpha: 0.35 * glow),
                  blurRadius: 44 * glow,
                  spreadRadius: 4 * glow,
                ),
              ]
                  : null,
            ),
            child: const Text(
              'Привет, как дела?',
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
          ),
        ),
      ),
    );
  }
}