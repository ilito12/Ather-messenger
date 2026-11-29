// SYS//: Запись видео-кружка — как в Telegram, в стиле Ather.
//
// • видоискатель обрезан по форме (круг / квадрат / пузырь / своя форма);
// • никакой квадратной рамки: только мягкое свечение по контуру;
// • переворот камеры (фронтальная ↔ тыловая);
// • отмена без отправки: кнопка ✕ или свайп влево по кнопке записи;
// • полупрозрачный фон, моноширинный таймер в #3EE68A.
import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/widgets/circle_note_painter.dart';

const int kCircleNoteMaxSeconds = 60;
const Color kAtherAccent = Color(0xFF3EE68A);

class CircleNoteRecorder extends StatefulWidget {
  const CircleNoteRecorder({super.key});

  @override
  State<CircleNoteRecorder> createState() => _CircleNoteRecorderState();
}

class _CircleNoteRecorderState extends State<CircleNoteRecorder> {
  CameraController? _controller;
  List<CameraDescription> _cameras = const [];
  int _cameraIndex = 0;

  bool _initializing = true;
  bool _switching = false;
  bool _recording = false;
  bool _busy = false;
  bool _isFrontCamera = true;
  String? _error;

  int _seconds = 0;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // SYS//: диагностика реального потока формы: что уйдёт в сообщение.
    debugPrint(
      'SYS// CIRCLE REC: shapeKey=${CustomShapeStore.messageShapeKey ?? "(none)"}, '
      'points=${CustomShapeStore.points.value?.length ?? 0}, '
      'useCustom=${CircleStyleStore.style.value.useCustomShape}',
    );
    _initCamera();
  }

  Future<void> _initCamera({int? index}) async {
    try {
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isEmpty) {
        setState(() {
          _initializing = false;
          _error = 'Камера не найдена';
        });
        return;
      }

      final target = index ?? _preferredCameraIndex();
      final description = _cameras[target];
      final isFront = description.lensDirection == CameraLensDirection.front;

      // SYS//: ВАЖНО. Сначала полностью освобождаем прошлый контроллер,
      // иначе на Android два CameraController одновременно дают чёрный
      // preview при переключении front/back.
      final previous = _controller;
      _controller = null;
      await previous?.dispose();

      final controller = CameraController(
        description,
        ResolutionPreset.medium, // ≈480p
        enableAudio: true,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();
      try {
        await controller.lockCaptureOrientation();
      } catch (_) {
        // SYS//: на десктопе может быть не поддержано.
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _cameraIndex = target;
        _isFrontCamera = isFront;
        _initializing = false;
        _switching = false;
        _error = null;
      });
    } catch (e) {
      debugPrint('SYS// CIRCLE: camera init failed: $e');
      if (!mounted) return;
      setState(() {
        _initializing = false;
        _switching = false;
        _error = 'Не удалось открыть камеру: $e';
      });
    }
  }

  /// Индекс камеры по умолчанию из настроек кружков.
  int _preferredCameraIndex() {
    final preferred = CircleStyleStore.style.value.defaultCamera;
    final wanted = preferred == CircleCamera.front
        ? CameraLensDirection.front
        : CameraLensDirection.back;

    final idx = _cameras.indexWhere((c) => c.lensDirection == wanted);
    if (idx >= 0) return idx;

    // Нет нужной камеры — берём любую доступную.
    return 0;
  }

  /// Переворот камеры. Во время записи недоступен.
  Future<void> _flipCamera() async {
    if (_recording || _switching || _cameras.length < 2) return;
    setState(() => _switching = true);
    final next = (_cameraIndex + 1) % _cameras.length;
    await _initCamera(index: next);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _controller?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _recording || _busy) return;

    try {
      await c.startVideoRecording();
      if (!mounted) return;
      setState(() {
        _recording = true;
        _seconds = 0;
      });
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
        if (!mounted) return;
        setState(() => _seconds++);
        if (_seconds >= kCircleNoteMaxSeconds) {
          _stop(send: true);
        }
      });
    } catch (e) {
      debugPrint('SYS// CIRCLE: start failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Не удалось начать запись: $e')),
        );
      }
    }
  }

  Future<void> _stop({required bool send}) async {
    final c = _controller;
    if (c == null || !_recording || _busy) return;

    _busy = true;
    _ticker?.cancel();

    try {
      final file = await c.stopVideoRecording();
      if (!mounted) return;
      setState(() {
        _recording = false;
        _busy = false;
      });

      if (send && _seconds >= 1) {
        Navigator.pop<File>(context, File(file.path));
        return;
      }

      try {
        final f = File(file.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      if (mounted) setState(() => _seconds = 0);
    } catch (e) {
      debugPrint('SYS// CIRCLE: stop failed: $e');
      if (mounted) {
        setState(() {
          _recording = false;
          _busy = false;
        });
      }
    }
  }

  Future<void> _cancelAll() async {
    if (_recording) {
      await _stop(send: false);
    }
    if (mounted) Navigator.pop(context);
  }

  String get _timeLabel {
    final m = (_seconds ~/ 60).toString().padLeft(2, '0');
    final s = (_seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get _progress =>
      (_seconds / kCircleNoteMaxSeconds).clamp(0.0, 1.0);

  @override
  Widget build(BuildContext context) {
    final style = CircleStyleStore.style.value;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Затемнённая камера на фоне (без рамок и подложек).
          Positioned.fill(
            child: Opacity(
              opacity: 0.35,
              child: _buildPreview(kAtherAccent),
            ),
          ),
          // Лёгкое затемнение сверху/снизу, чтобы текст читался.
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.55),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.65),
                  ],
                  stops: const [0.0, 0.45, 1.0],
                ),
              ),
            ),
          ),
          SafeArea(
            child: Column(
              children: [
                _topBar(),
                const Spacer(),
                _viewfinder(style),
                const Spacer(),
                _controls(),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 6, 16, 0),
      child: Row(
        children: [
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white70, size: 22),
            tooltip: 'Отмена',
            onPressed: _cancelAll,
          ),
          const Spacer(),
          if (_recording)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const _PulsingDot(),
                  const SizedBox(width: 8),
                  Text(
                    _timeLabel,
                    style: const TextStyle(
                      color: kAtherAccent,
                      fontSize: 13,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.0,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _viewfinder(CircleStyle style) {
    const size = 300.0;
    // SYS//: превью и запись идут в той же форме, что уйдёт в сообщении.
    final shapeKey = CustomShapeStore.messageShapeKey;

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // Видео обрезано по форме — никаких прямоугольных границ.
          ClipPath(
            clipper: CircleClip(style.shape, shapeKey: shapeKey),
            child: SizedBox(
              width: size,
              height: size,
              child: _buildPreview(kAtherAccent),
            ),
          ),
          // Мягкое свечение по контуру вместо жёсткой рамки.
          IgnorePointer(
            child: CustomPaint(
              size: const Size(size, size),
              painter: _GlowOutlinePainter(
                shape: style.shape,
                shapeKey: shapeKey,
                color: kAtherAccent.withValues(alpha: 0.55),
              ),
            ),
          ),
          // Кольцо прогресса записи.
          if (_recording)
            IgnorePointer(
              child: CustomPaint(
                size: const Size(size, size),
                painter: CircleRingPainter(
                  style: style,
                  progress: _progress,
                  pulse: 0,
                  accent: kAtherAccent,
                ),
              ),
            ),
          if (_switching)
            const CircularProgressIndicator(color: kAtherAccent, strokeWidth: 2),
        ],
      ),
    );
  }

  Widget _controls() {
    if (_recording) {
      return Column(
        children: [
          Text(
            'влево — отмена · ${kCircleNoteMaxSeconds - _seconds} с',
            style: TextStyle(
              color: kAtherAccent.withValues(alpha: 0.7),
              fontSize: 11,
              fontFamily: 'monospace',
              letterSpacing: 0.6,
            ),
          ),
          const SizedBox(height: 18),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // SYS//: свайп влево по этой кнопке = отмена.
              _SwipeCancelButton(
                onCancel: () => _stop(send: false),
                child: _roundButton(
                  icon: Icons.delete_outline,
                  color: Colors.white24,
                  iconColor: Colors.white,
                  size: 56,
                  onTap: () => _stop(send: false),
                ),
              ),
              const SizedBox(width: 40),
              _roundButton(
                icon: Icons.send,
                color: kAtherAccent,
                iconColor: Colors.black,
                size: 72,
                onTap: () => _stop(send: true),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      children: [
        Text(
          'удерживайте для записи · ${kCircleNoteMaxSeconds} с макс.',
          style: TextStyle(
            color: kAtherAccent.withValues(alpha: 0.6),
            fontSize: 11,
            fontFamily: 'monospace',
            letterSpacing: 0.6,
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // Переворот камеры.
            _roundButton(
              icon: Icons.flip_camera_ios_outlined,
              color: Colors.white.withValues(alpha: 0.12),
              iconColor: Colors.white70,
              size: 52,
              onTap: _cameras.length > 1 ? _flipCamera : null,
            ),
            const SizedBox(width: 28),
            _roundButton(
              icon: Icons.videocam,
              color: kAtherAccent,
              iconColor: Colors.black,
              size: 78,
              onTap: _start,
            ),
            const SizedBox(width: 28),
            // Индикатор активной камеры (фронт/тыл).
            SizedBox(
              width: 52,
              height: 52,
              child: Center(
                child: Text(
                  _isFrontCamera ? 'FRONT' : 'BACK',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.35),
                    fontSize: 8,
                    fontFamily: 'monospace',
                    letterSpacing: 1.2,
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPreview(Color accent) {
    if (_initializing) {
      return ColoredBox(
        color: Colors.black26,
        child: Center(child: CircularProgressIndicator(color: accent)),
      );
    }
    if (_error != null) {
      return ColoredBox(
        color: Colors.black26,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
        ),
      );
    }
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return const ColoredBox(color: Colors.black26);
    }

    final preview = FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: c.value.previewSize?.height ?? 480,
        height: c.value.previewSize?.width ?? 480,
        child: CameraPreview(c),
      ),
    );

    // SYS//: фронтальная камера зеркалится (как в Telegram), тыловая — нет.
    if (!_isFrontCamera) return preview;
    return Transform(
      alignment: Alignment.center,
      transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
      child: preview,
    );
  }

  Widget _roundButton({
    required IconData icon,
    required Color color,
    required Color iconColor,
    required double size,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedOpacity(
        opacity: onTap == null ? 0.4 : 1,
        duration: const Duration(milliseconds: 150),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            boxShadow: [
              if (onTap != null)
                BoxShadow(
                  color: color.withValues(alpha: 0.3),
                  blurRadius: 18,
                  spreadRadius: 2,
                ),
            ],
          ),
          child: Icon(icon, color: iconColor, size: size * 0.42),
        ),
      ),
    );
  }
}

/// Пульсирующая красная точка «REC».
class _PulsingDot extends StatefulWidget {
  const _PulsingDot();

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: Tween<double>(begin: 0.35, end: 1).animate(_c),
      child: Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: Colors.redAccent,
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// Мягкое свечение по контуру формы (без жёсткой рамки).
class _GlowOutlinePainter extends CustomPainter {
  final CircleShape shape;
  final String? shapeKey;
  final Color color;

  _GlowOutlinePainter({required this.shape, this.shapeKey, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final path = CircleClip(shape, shapeKey: shapeKey).getClip(size);

    final glow = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 8
      ..color = color.withValues(alpha: 0.22)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10);
    canvas.drawPath(path, glow);

    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color.withValues(alpha: 0.65);
    canvas.drawPath(path, line);
  }

  @override
  bool shouldRepaint(covariant _GlowOutlinePainter old) =>
      old.color != color || old.shape != shape || old.shapeKey != shapeKey;
}

/// Свайп влево по кнопке = отмена записи.
class _SwipeCancelButton extends StatelessWidget {
  final VoidCallback onCancel;
  final Widget child;

  const _SwipeCancelButton({required this.onCancel, required this.child});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onHorizontalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) < -200) onCancel();
      },
      child: child,
    );
  }
}
