// SYS//: Голосовое сообщение в стиле Telegram/Ather.
//
// • анимированная волна: столбики «дышат» во время проигрывания;
// • прогресс заполняется плавно в цвете #3EE68A;
// • кнопка скорости 1x / 1.5x / 2x прямо в бабле;
// • пульсация иконки play во время воспроизведения;
// • одновременно играет только одно сообщение (общий notifier).
import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

/// URL сообщения, которое сейчас звучит (одно на всё приложение).
final ValueNotifier<String?> activeVoiceUrl = ValueNotifier<String?>(null);

class VoiceMessageBubble extends StatefulWidget {
  final String url;
  final bool isMe;
  final Color accent;
  final Color textColor;

  /// SYS//: автозапуск, когда сообщение последнее в чате.
  final bool autoplay;

  /// Детерминированная «волна» (0..1) — одинаковая для одного url.
  final List<double>? bars;

  const VoiceMessageBubble({
    super.key,
    required this.url,
    required this.isMe,
    required this.accent,
    required this.textColor,
    this.autoplay = false,
    this.bars,
  });

  @override
  State<VoiceMessageBubble> createState() => _VoiceMessageBubbleState();
}

class _VoiceMessageBubbleState extends State<VoiceMessageBubble>
    with SingleTickerProviderStateMixin {
  final AudioPlayer _player = AudioPlayer();

  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  late final List<double> _bars = widget.bars ?? _defaultBars(widget.url);

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  double _speed = 1.0;

  StreamSubscription<void>? _completeSub;

  @override
  void initState() {
    super.initState();
    _player.onPositionChanged.listen((p) {
      if (mounted) setState(() => _position = p);
    });
    _player.onDurationChanged.listen((d) {
      if (mounted) setState(() => _duration = d);
    });
    _player.onPlayerStateChanged.listen((s) {
      if (!mounted) return;
      setState(() => _playing = s == PlayerState.playing);
      if (s == PlayerState.playing) {
        _pulse.repeat(reverse: true);
        activeVoiceUrl.value = widget.url;
      } else {
        _pulse.stop();
        if (activeVoiceUrl.value == widget.url) activeVoiceUrl.value = null;
      }
    });
    _completeSub = _player.onPlayerComplete.listen((_) async {
      if (!mounted) return;
      await _player.seek(Duration.zero);
      setState(() => _position = Duration.zero);
    });

    activeVoiceUrl.addListener(_onOtherStarted);

    if (widget.autoplay) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _toggle());
    }
  }

  /// Останавливаемся, если заиграло другое сообщение.
  void _onOtherStarted() {
    final active = activeVoiceUrl.value;
    if (active != null && active != widget.url && _playing) {
      _player.pause();
    }
  }

  @override
  void dispose() {
    activeVoiceUrl.removeListener(_onOtherStarted);
    _completeSub?.cancel();
    _pulse.dispose();
    _player.dispose();
    super.dispose();
  }

  static List<double> _defaultBars(String seed) {
    // SYS//: псевдо-волна, стабильная для одного url.
    var h = seed.hashCode & 0x7fffffff;
    return List<double>.generate(26, (i) {
      h = (h * 1103515245 + 12345) & 0x7fffffff;
      return 0.28 + (h % 100) / 100 * 0.72;
    });
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      return;
    }
    try {
      if (_player.state == PlayerState.paused) {
        await _player.resume();
      } else {
        await _player.play(UrlSource(widget.url));
      }
      await _player.setPlaybackRate(_speed);
    } catch (e) {
      debugPrint('SYS// VOICE: play failed: $e');
    }
  }

  Future<void> _seekTo(double fraction) async {
    if (_duration.inMilliseconds == 0) return;
    final target = Duration(
      milliseconds: (fraction.clamp(0.0, 1.0) * _duration.inMilliseconds).round(),
    );
    await _player.seek(target);
    if (mounted) setState(() => _position = target);
  }

  Future<void> _cycleSpeed() async {
    const speeds = [1.0, 1.5, 2.0];
    final idx = speeds.indexOf(_speed);
    _speed = speeds[(idx + 1) % speeds.length];
    await _player.setPlaybackRate(_speed);
    if (mounted) setState(() {});
  }

  String _fmt(Duration d) {
    final m = d.inMinutes;
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get _progress => _duration.inMilliseconds == 0
      ? 0
      : (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final accent = widget.accent;
    final dim = widget.textColor.withValues(alpha: 0.35);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Кнопка play/pause с пульсацией.
          GestureDetector(
            onTap: _toggle,
            child: AnimatedBuilder(
              animation: _pulse,
              builder: (context, _) {
                final scale = _playing ? 1 + 0.06 * _pulse.value : 1.0;
                return Transform.scale(
                  scale: scale,
                  child: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: accent.withValues(alpha: _playing ? 0.22 : 0.12),
                      border: Border.all(
                        color: accent.withValues(alpha: _playing ? 0.8 : 0.4),
                        width: 1.4,
                      ),
                    ),
                    child: Icon(
                      _playing ? Icons.pause : Icons.play_arrow,
                      color: accent,
                      size: 22,
                    ),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // Волна + прогресс (тап/свайп = перемотка).
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) {
                  final box = context.findRenderObject() as RenderBox?;
                  if (box == null) return;
                  // Смещение относительно начала волны.
                  final local = d.localPosition;
                  _seekTo(local.dx / 132);
                },
                onHorizontalDragUpdate: (d) {
                  final delta = d.delta.dx / 132;
                  _seekTo(_progress + delta);
                },
                child: SizedBox(
                  width: 132,
                  height: 30,
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      // Столбики.
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: List.generate(_bars.length, (i) {
                          final reached =
                              _progress * _bars.length > i;
                          // «Дыхание» активных столбиков.
                          final breathe = _playing && reached
                              ? 1 + 0.18 * _pulse.value
                              : 1.0;
                          return Container(
                            width: 2.6,
                            height: (4 + _bars[i] * 20) * breathe,
                            decoration: BoxDecoration(
                              color: reached ? accent : dim,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          );
                        }),
                      ),
                      // Тонкая полоса прогресса снизу.
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: _progress,
                            minHeight: 2,
                            backgroundColor: dim.withValues(alpha: 0.4),
                            valueColor: AlwaysStoppedAnimation<Color>(accent),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _fmt(_playing || _position > Duration.zero
                        ? _position
                        : _duration),
                    style: TextStyle(
                      color: widget.textColor.withValues(alpha: 0.75),
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 10),
                  // Кнопка скорости.
                  GestureDetector(
                    onTap: _cycleSpeed,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: accent.withValues(alpha: 0.45),
                        ),
                      ),
                      child: Text(
                        _speed == 1.0 ? '1x' : '${_speed}x',
                        style: TextStyle(
                          color: accent,
                          fontSize: 9.5,
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
