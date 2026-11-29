import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/screens/custom_shape_drawer.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/widgets/circle_note_painter.dart';

/// SYS//: вкладка «КРУЖКИ» в кастомизации — форма, рамка, фон, своя форма.
class CirclesTab extends StatefulWidget {
  const CirclesTab({super.key});

  @override
  State<CirclesTab> createState() => _CirclesTabState();
}

class _CirclesTabState extends State<CirclesTab> {
  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return ValueListenableBuilder<CircleStyle>(
      valueListenable: CircleStyleStore.style,
      builder: (context, style, _) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _preview(style, primary, surface),
            const SizedBox(height: 18),
            _header('КАМЕРА В ЖИВУЮ', primary),
            _card(
              surface: surface,
              primary: primary,
              child: _CameraShapePreview(style: style, primary: primary),
            ),
            const SizedBox(height: 16),
            _header('ЗАПИСЬ', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Column(
                children: [
                  _toggleRow(
                    icon: Icons.cameraswitch_outlined,
                    title: 'Камера по умолчанию',
                    subtitle: style.defaultCamera == CircleCamera.front
                        ? 'Фронтальная'
                        : 'Задняя',
                    primary: primary,
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (final cam in CircleCamera.values)
                          Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: _chip(
                              label: cam == CircleCamera.front ? 'ФРОНТ' : 'ТЫЛ',
                              selected: style.defaultCamera == cam,
                              primary: primary,
                              onTap: () => CircleStyleStore.save(
                                style.copyWith(defaultCamera: cam),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Divider(color: Colors.white10, height: 18),
                  _toggleRow(
                    icon: Icons.play_circle_outline,
                    title: 'Авто-проигрывание',
                    subtitle: 'Кружки и ГС играют при открытии чата',
                    primary: primary,
                    trailing: Switch(
                      value: style.autoplayMedia,
                      activeColor: primary,
                      onChanged: (v) => CircleStyleStore.save(
                        style.copyWith(autoplayMedia: v),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _header('ФОРМА', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final shape in CircleShape.values)
                    _chip(
                      label: _shapeName(shape),
                      selected: style.shape == shape,
                      primary: primary,
                      onTap: () => CircleStyleStore.save(
                        style.copyWith(shape: shape),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _header('РАМКА', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final ring in CircleRing.values)
                    _chip(
                      label: _ringName(ring),
                      selected: style.ring == ring,
                      primary: primary,
                      onTap: () => CircleStyleStore.save(
                        style.copyWith(ring: ring),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _header('ФОН', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final bg in CircleBackground.values)
                    _chip(
                      label: _bgName(bg),
                      selected: style.background == bg,
                      primary: primary,
                      onTap: () => CircleStyleStore.save(
                        style.copyWith(background: bg),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _header('СВОЯ ФОРМА', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Column(
                children: [
                  _toggleRow(
                    icon: Icons.gesture,
                    title: 'Использовать мою форму',
                    subtitle: 'Если выключено — стандартный круг',
                    primary: primary,
                    trailing: Switch(
                      value: style.useCustomShape,
                      activeColor: primary,
                      onChanged: (v) => CircleStyleStore.save(
                        style.copyWith(useCustomShape: v),
                      ),
                    ),
                  ),
                  const Divider(color: Colors.white10, height: 18),
                  Row(
                    children: [
                      CustomShapePreview(size: 46, color: primary),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Text(
                          'Нарисуйте контур пальцем или мышкой — он станет формой кружков.',
                          style: TextStyle(color: Colors.white70, fontSize: 11.5, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => const CustomShapeDrawer(),
                            ),
                          ),
                          icon: const Icon(Icons.gesture, size: 18),
                          label: const Text('НАРИСОВАТЬ'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: primary,
                            side: BorderSide(color: primary.withValues(alpha: 0.4)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      ValueListenableBuilder<List<Offset>?>(
                        valueListenable: CustomShapeStore.points,
                        builder: (context, pts, _) => IconButton(
                          tooltip: 'Сбросить форму',
                          onPressed: pts == null
                              ? null
                              : () async {
                                  await CustomShapeStore.clear();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Своя форма удалена'),
                                      ),
                                    );
                                  }
                                },
                          icon: Icon(
                            Icons.restart_alt,
                            color: pts == null
                                ? Colors.white24
                                : Colors.white70,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            _header('ПРЕДПРОСМОТР', primary),
            _card(
              surface: surface,
              primary: primary,
              child: Row(
                children: [
                  for (final shape in CircleShape.values) ...[
                    _miniPreview(shape, style, primary, surface),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _preview(CircleStyle style, Color primary, Color surface) {
    return Center(
      child: SizedBox(
        width: 160,
        height: 160,
        child: Stack(
          alignment: Alignment.center,
          children: [
            ClipPath(
              clipper: CircleClip(style.shape,
                  shapeKey: CustomShapeStore.messageShapeKey),
              child: Container(
                width: 160,
                height: 160,
                decoration: CircleBackgroundBox.decoration(
                  style.background,
                  primary,
                  surface,
                ),
                child: Center(
                  child: Icon(
                    Icons.videocam,
                    color: primary.withValues(alpha: 0.55),
                    size: 44,
                  ),
                ),
              ),
            ),
            IgnorePointer(
              child: CustomPaint(
                size: const Size(160, 160),
                painter: CircleRingPainter(
                  style: style,
                  progress: 0.62,
                  pulse: 0,
                  accent: ringColor(style.ring, primary),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniPreview(
    CircleShape shape,
    CircleStyle style,
    Color primary,
    Color surface,
  ) {
    final active = style.shape == shape;
    return GestureDetector(
      onTap: () => CircleStyleStore.save(style.copyWith(shape: shape)),
      child: Container(
        width: 58,
        height: 58,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? primary : primary.withValues(alpha: 0.15),
            width: active ? 2 : 1,
          ),
        ),
        child: Center(
          child: ClipPath(
            clipper: CircleClip(shape,
                shapeKey: CustomShapeStore.messageShapeKey),
            child: Container(
              width: 40,
              height: 40,
              color: primary.withValues(alpha: 0.25),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required Color primary,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? primary.withValues(alpha: 0.15) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? primary : primary.withValues(alpha: 0.2),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? primary : Colors.white70,
            fontSize: 11.5,
            fontFamily: 'monospace',
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            letterSpacing: 0.6,
          ),
        ),
      ),
    );
  }

  Widget _header(String title, Color primary) {    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
      child: Text(
        '// $title',
        style: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontWeight: FontWeight.w700,
          fontSize: 11,
          fontFamily: 'monospace',
          letterSpacing: 1.2,
        ),
      ),
    );
  }

  Widget _card({
    required Color surface,
    required Color primary,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: child,
    );
  }

  String _shapeName(CircleShape s) => switch (s) {
        CircleShape.circle => 'Круг',
        CircleShape.squircle => 'Квадрат',
        CircleShape.droplet => 'Пузырь',
      };

  String _ringName(CircleRing r) => switch (r) {
        CircleRing.neon => 'Неон',
        CircleRing.gold => 'Золото',
        CircleRing.pulse => 'Пульс',
        CircleRing.none => 'Без рамки',
      };

  String _bgName(CircleBackground b) => switch (b) {
        CircleBackground.transparent => 'Прозрачный',
        CircleBackground.glass => 'Блюр',
        CircleBackground.themed => 'Тема',
      };

  Widget _toggleRow({
    required IconData icon,
    required String title,
    required String subtitle,
    required Color primary,
    required Widget trailing,
  }) {
    return Row(
      children: [
        Icon(icon, color: primary, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                subtitle,
                style: const TextStyle(
                  color: Colors.grey,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        trailing,
      ],
    );
  }
}

/// SYS//: живое превью камеры внутри выбранной формы.
///
/// Если камера недоступна (нет разрешения, Windows без плагина) —
/// показываем аккуратную заглушку, а не падаем.
class _CameraShapePreview extends StatefulWidget {
  final CircleStyle style;
  final Color primary;

  const _CameraShapePreview({required this.style, required this.primary});

  @override
  State<_CameraShapePreview> createState() => _CameraShapePreviewState();
}

class _CameraShapePreviewState extends State<_CameraShapePreview> {
  CameraController? _controller;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) {
        if (mounted) {
          setState(() {
            _loading = false;
            _failed = true;
          });
        }
        return;
      }

      final preferred = widget.style.defaultCamera == CircleCamera.front
          ? CameraLensDirection.front
          : CameraLensDirection.back;
      final cam = cameras.firstWhere(
        (c) => c.lensDirection == preferred,
        orElse: () => cameras.first,
      );

      final controller = CameraController(
        cam,
        ResolutionPreset.low,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _loading = false;
      });
    } catch (e) {
      debugPrint('SYS// CIRCLE: preview failed: $e');
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = widget.primary;

    return Row(
      children: [
        SizedBox(
          width: 108,
          height: 108,
          child: ClipPath(
            clipper: CircleClip(widget.style.shape,
                shapeKey: CustomShapeStore.messageShapeKey),
            child: _content(primary),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Text(
            _failed
                ? 'Живое превью недоступно:\nнет разрешения или камеры.'
                : 'Так будет выглядеть ваш кружок с текущей формой и рамкой.',
            style: const TextStyle(
              color: Colors.white60,
              fontSize: 11.5,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(Color primary) {
    if (_loading) {
      return ColoredBox(
        color: Colors.black26,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: primary),
          ),
        ),
      );
    }
    final c = _controller;
    if (_failed || c == null || !c.value.isInitialized) {
      return ColoredBox(
        color: primary.withValues(alpha: 0.08),
        child: Icon(
          Icons.videocam_off_outlined,
          color: primary.withValues(alpha: 0.5),
          size: 28,
        ),
      );
    }

    final preview = FittedBox(
      fit: BoxFit.cover,
      child: SizedBox(
        width: c.value.previewSize?.height ?? 240,
        height: c.value.previewSize?.width ?? 240,
        child: CameraPreview(c),
      ),
    );

    // Зеркалим фронталку, как в экране записи.
    final isFront = widget.style.defaultCamera == CircleCamera.front;
    return isFront
        ? Transform(
            alignment: Alignment.center,
            transform: Matrix4.diagonal3Values(-1.0, 1.0, 1.0),
            child: preview,
          )
        : preview;
  }
}
