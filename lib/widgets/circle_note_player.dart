// SYS//: Воспроизведение видео-кружка: клип по форме, кольцо прогресса,
// перемотка свайпом по кружку (как в Telegram).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/widgets/circle_note_painter.dart';

class CircleNotePlayer extends StatefulWidget {
  final String url;
  final double size;

  /// SYS//: форма, с которой кружок был отправлен (`custom:<base64>` или
  /// имя пресета). `null` — использовать локальные настройки.
  final String? shapeKey;

  /// SYS//: авто-проигрывание при появлении в ленте (как в Telegram).
  final bool autoplay;

  /// SYS//: звук при авто-проигрывании (обычно выключен).
  final bool startMuted;

  const CircleNotePlayer({
    super.key,
    required this.url,
    this.size = 220,
    this.shapeKey,
    this.autoplay = false,
    this.startMuted = true,
  });

  @override
  State<CircleNotePlayer> createState() => _CircleNotePlayerState();
}

class _CircleNotePlayerState extends State<CircleNotePlayer> {
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _failed = false;
  bool _playing = false;

  double _progress = 0;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;

  /// Пока идёт перемотка — показываем всплывающее время.
  bool _seeking = false;

  @override
  void initState() {
    super.initState();
    debugPrint(
      'SYS// CIRCLE PLAYER: shapeKey=${widget.shapeKey ?? "(local preset)"} '
      'url=${widget.url}',
    );
    _init();
  }

  Future<void> _init() async {
    try {
      // SYS//: `local:` — файл ещё не загружен (оптимистичный кружок).
      final VideoPlayerController c;
      if (widget.url.startsWith('local:')) {
        c = VideoPlayerController.file(File(widget.url.substring(6)));
      } else {
        c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
      }
      await c.initialize();
      await c.setLooping(true);
      c.addListener(_onTick);
      if (!mounted) {
        await c.dispose();
        return;
      }
      setState(() {
        _controller = c;
        _ready = true;
        _duration = c.value.duration;
      });

      // SYS//: автозапуск без звука, как в Telegram.
      if (widget.autoplay || widget.url.startsWith('local:')) {
        try {
          if (widget.startMuted) await c.setVolume(0);
          await c.play();
          if (mounted) setState(() => _playing = true);
        } catch (e) {
          debugPrint('SYS// CIRCLE: autoplay failed: $e');
        }
      }
    } catch (e) {
      debugPrint('SYS// CIRCLE: player init failed: $e');
      if (mounted) setState(() => _failed = true);
    }
  }

  /// SYS//: при замене локального файла на серверный URL контроллер
  /// пересоздаётся — иначе плеер показывал бы старое видео из кэша.
  @override
  void didUpdateWidget(covariant CircleNotePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url || oldWidget.shapeKey != widget.shapeKey) {
      _controller?.removeListener(_onTick);
      _controller?.dispose();
      _controller = null;
      setState(() {
        _ready = false;
        _failed = false;
        _playing = false;
        _progress = 0;
        _position = Duration.zero;
        _duration = Duration.zero;
      });
      _init();
    }
  }

  void _onTick() {
    final c = _controller;
    if (c == null || !mounted) return;
    if (_seeking) return; // не дёргаем прогресс во время перемотки
    final d = c.value.duration;
    final p = c.value.position;
    setState(() {
      _duration = d;
      _position = p;
      _progress = d.inMilliseconds == 0
          ? 0
          : (p.inMilliseconds / d.inMilliseconds).clamp(0.0, 1.0);
      _playing = c.value.isPlaying;
    });
  }

  @override
  void dispose() {
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _togglePlay() async {
    final c = _controller;
    if (c == null) return;
    if (c.value.isPlaying) {
      await c.pause();
    } else {
      // SYS//: ручное воспроизведение — со звуком.
      await c.setVolume(1);
      await c.play();
    }
    if (mounted) setState(() => _playing = c.value.isPlaying);
  }

  /// Перемотка: горизонтальный свайп по кружку.
  void _seekBy(double dx) {
    final c = _controller;
    if (c == null || _duration.inMilliseconds == 0) return;

    // Полный круг = вся длительность, свайп по ширине кружка — 100%.
    final deltaMs = (dx / widget.size) * _duration.inMilliseconds;
    final target = (_position.inMilliseconds + deltaMs)
        .clamp(0, _duration.inMilliseconds)
        .toInt();

    setState(() {
      _seeking = true;
      _position = Duration(milliseconds: target);
      _progress = target / _duration.inMilliseconds;
    });

    c.seekTo(Duration(milliseconds: target));
  }

  String _fmt(Duration d) {
    final m = d.inMinutes.toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final style = CircleStyleStore.style.value;
    const accent = Color(0xFF3EE68A);

    if (_failed) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: const Icon(Icons.broken_image, color: Colors.white24, size: 40),
      );
    }

    return GestureDetector(
      onTap: _ready ? _togglePlay : null,
      onHorizontalDragUpdate: _ready ? (d) => _seekBy(d.delta.dx) : null,
      onHorizontalDragEnd: _ready
          ? (_) {
              setState(() => _seeking = false);
              // После перемотки продолжаем с нового места.
              if (_playing) _controller?.play();
            }
          : null,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            // SYS//: перерисовываем клип при смене формы/точек, иначе старый
            // ClipPath остаётся на экране до переоткрытия чата.
            AnimatedBuilder(
              animation: Listenable.merge(
                  [CustomShapeStore.points, CircleStyleStore.style]),
              child: Container(
                width: widget.size,
                height: widget.size,
                color: Colors.black26,
                child: _ready && _controller != null
                    ? FittedBox(
                        fit: BoxFit.cover,
                        child: SizedBox(
                          width: _controller!.value.size.width,
                          height: _controller!.value.size.height,
                          child: VideoPlayer(_controller!),
                        ),
                      )
                    : const Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accent,
                          ),
                        ),
                      ),
              ),
              builder: (context, child) => ClipPath(
                clipper: CircleClip(
                  CircleStyleStore.style.value.shape,
                  shapeKey: widget.shapeKey,
                ),
                child: child,
              ),
            ),
            if (_ready)
              IgnorePointer(
                child: CustomPaint(
                  size: Size(widget.size, widget.size),
                  painter: CircleRingPainter(
                    style: style,
                    progress: _progress,
                    pulse: 0,
                    accent: accent,
                  ),
                ),
              ),
            // Иконка play/pause по центру.
            if (_ready && !_playing)
              IgnorePointer(
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.black.withValues(alpha: 0.45),
                  ),
                  child: const Icon(Icons.play_arrow, color: Colors.white, size: 26),
                ),
              ),
            // Всплывающее время при перемотке.
            if (_seeking)
              Positioned(
                bottom: 12,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '${_fmt(_position)} / ${_fmt(_duration)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
