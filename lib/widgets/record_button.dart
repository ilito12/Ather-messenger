// SYS//: Кнопка записи в поле ввода — как в Telegram.
//
// • тап — переключить режим (микрофон ↔ камера), запись НЕ начинается;
// • удержание — записать текущий режим; отпускание — отправить;
// • если жест потерялся (виджет перестроился) — тап по «записи» отправит.
import 'package:flutter/material.dart';

enum RecordMode { voice, circle }

class RecordButton extends StatefulWidget {
  final Color primary;
  final RecordMode mode;
  final bool recording;
  final VoidCallback onToggle;
  final VoidCallback onHoldStart;
  final VoidCallback onHoldEnd;
  final VoidCallback onCancelRecording;

  const RecordButton({
    super.key,
    required this.primary,
    required this.mode,
    required this.onToggle,
    required this.onHoldStart,
    required this.onHoldEnd,
    required this.onCancelRecording,
    this.recording = false,
  });

  @override
  State<RecordButton> createState() => _RecordButtonState();
}

class _RecordButtonState extends State<RecordButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  bool _holding = false;

  @override
  void initState() {
    super.initState();
    _syncPulse();
  }

  @override
  void didUpdateWidget(covariant RecordButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.recording != widget.recording) _syncPulse();
  }

  void _syncPulse() {
    if (widget.recording) {
      _pulse.repeat(reverse: true);
    } else {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _onTap() {
    // Пока идёт запись — тап означает «отправить/завершить».
    if (widget.recording) {
      widget.onHoldEnd();
      return;
    }
    widget.onToggle();
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.primary;
    final isVoice = widget.mode == RecordMode.voice;

    return GestureDetector(
      onTap: _onTap,
      onLongPressStart: (_) {
        if (widget.recording) return;
        _holding = true;
        widget.onHoldStart();
      },
      onLongPressEnd: (_) {
        if (!_holding) return;
        _holding = false;
        widget.onHoldEnd();
      },
      onLongPressCancel: () {
        if (!_holding) return;
        _holding = false;
        widget.onCancelRecording();
      },
      child: SizedBox(
        width: 52,
        height: 52,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            // Красное кольцо во время записи.
            if (widget.recording)
              AnimatedBuilder(
                animation: _pulse,
                builder: (context, _) => Container(
                  width: 44 + 6 * _pulse.value,
                  height: 44 + 6 * _pulse.value,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.redAccent.withValues(
                        alpha: 0.35 + 0.45 * _pulse.value,
                      ),
                      width: 2,
                    ),
                  ),
                ),
              ),
            AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, anim) => RotationTransition(
                turns: Tween<double>(begin: -0.12, end: 0).animate(anim),
                child: ScaleTransition(scale: anim, child: child),
              ),
              child: Icon(
                widget.recording
                    ? Icons.send
                    : (isVoice ? Icons.mic : Icons.videocam_outlined),
                key: ValueKey('${widget.mode}-${widget.recording}'),
                color: widget.recording ? Colors.redAccent : accent,
                size: 24,
              ),
            ),
            // Подсказка второго режима.
            if (!widget.recording)
              Positioned(
                top: 3,
                right: 5,
                child: Container(
                  width: 15,
                  height: 15,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accent.withValues(alpha: 0.16),
                    border: Border.all(
                      color: accent.withValues(alpha: 0.4),
                      width: 0.8,
                    ),
                  ),
                  child: Icon(
                    isVoice ? Icons.videocam : Icons.mic,
                    size: 8,
                    color: accent.withValues(alpha: 0.85),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
