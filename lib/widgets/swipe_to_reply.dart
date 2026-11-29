// SYS//: свайп вправо по сообщению → ответ (как в Telegram).
//
// Не Dismissible: сообщение не удаляется, а «оттягивается» с иконкой ответа
// и возвращается на место после жеста.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class SwipeToReply extends StatefulWidget {
  final Widget child;
  final VoidCallback onReply;
  final Color accent;

  /// Порог срабатывания в логических пикселях.
  final double threshold;

  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    required this.accent,
    this.threshold = 56,
  });

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  );

  double _offset = 0;
  bool _triggered = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onUpdate(DragUpdateDetails details) {
    // Только вправо, максимум 96 px.
    final next = (_offset + details.delta.dx).clamp(0.0, 96.0);
    if (next == _offset) return;
    setState(() {
      _offset = next;
      if (!_triggered && _offset >= widget.threshold) {
        _triggered = true;
        // SYS//: тактильный отклик при пересечении порога.
        Feedback.forTap(context);
      } else if (_triggered && _offset < widget.threshold) {
        _triggered = false;
      }
    });
  }

  void _onEnd(DragEndDetails details) {
    final fire = _offset >= widget.threshold;
    _animateBack();
    if (fire) {
      // SYS//: короткая вибрация в момент срабатывания ответа.
      HapticFeedback.lightImpact();
      widget.onReply();
    }
  }

  void _animateBack() {
    final start = _offset;
    _controller.reset();
    _controller.addListener(() {
      if (!mounted) return;
      setState(() => _offset = start * (1 - _controller.value));
    });
    _controller.forward().whenComplete(() {
      if (mounted) setState(() => _offset = 0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final progress = (_offset / widget.threshold).clamp(0.0, 1.0);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: _onUpdate,
      onHorizontalDragEnd: _onEnd,
      onHorizontalDragCancel: _animateBack,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // Иконка ответа под сообщением.
          if (_offset > 0)
            Positioned(
              left: 8,
              top: 0,
              bottom: 0,
              child: Center(
                child: Opacity(
                  opacity: progress,
                  child: Transform.scale(
                    scale: 0.6 + 0.4 * progress,
                    child: Container(
                      width: 30,
                      height: 30,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: widget.accent.withValues(alpha: 0.15),
                        border: Border.all(
                          color: widget.accent.withValues(alpha: 0.5),
                        ),
                      ),
                      child: Icon(
                        Icons.reply,
                        size: 16,
                        color: widget.accent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Transform.translate(
            offset: Offset(_offset, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}
