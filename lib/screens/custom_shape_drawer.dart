// SYS//: Рисование собственной формы кружка пальцем/мышкой.
//
// Контур сохраняется как нормализованный список точек (0..1), поэтому он
// одинаково выглядит на любом размере кружка и в любом разрешении экрана.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:ather_messenger/models/circle_style.dart';
import 'package:ather_messenger/theme/theme_provider.dart';

/// Хранилище пользовательской формы.
class CustomShapeStore {
  CustomShapeStore._();

  static const String prefsKey = 'circle_custom_shape_v1';

  static final ValueNotifier<List<Offset>?> points =
      ValueNotifier<List<Offset>?>(null);

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(prefsKey);
      if (raw != null && raw.isNotEmpty) {
        final pts = decode(raw);
        if (pts != null && isValid(pts)) {
          points.value = pts;
          debugPrint('SYS// SHAPE LOADED: ${pts.length} points');
        } else {
          debugPrint('SYS// SHAPE LOAD: stored contour is invalid, ignored');
        }
      }
    } catch (e) {
      debugPrint('SYS// SHAPE: load error: $e');
    }
  }

  static Future<bool> save(List<Offset> normalized) async {
    // SYS//: сохраняем только валидную форму — иначе в чате молча рисовался
    // стандартный круг, хотя превью в настройках показывало контур.
    final pts = _sanitize(normalized);
    if (pts == null) {
      debugPrint(
        'SYS// SHAPE SAVE: rejected (points=${normalized.length}, '
        'area=${_area(normalized).toStringAsFixed(4)})',
      );
      return false;
    }

    points.value = pts;

    // SYS//: нарисовали форму → принудительно включаем её использование.
    final style = CircleStyleStore.style.value;
    if (!style.useCustomShape) {
      await CircleStyleStore.save(style.copyWith(useCustomShape: true));
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(prefsKey, encode(pts));
      debugPrint(
        'SYS// SHAPE SAVED: ${pts.length} points, '
        'area=${_area(pts).toStringAsFixed(3)}, key=${compactKey?.length ?? 0}B',
      );
      return true;
    } catch (e) {
      debugPrint('SYS// SHAPE: save error: $e');
      return false;
    }
  }

  /// Убирает дубли, при необходимости замыкает контур и режет лишние точки.
  static List<Offset>? _sanitize(List<Offset> raw) {
    final cleaned = <Offset>[];
    for (final p in raw) {
      final clamped = Offset(p.dx.clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0));
      if (cleaned.isNotEmpty && (cleaned.last - clamped).distance < 0.004) {
        continue;
      }
      cleaned.add(clamped);
    }
    if (cleaned.length < 4) return null;
    if (_area(cleaned) < 0.005) return null;

    // Замыкаем: контур, нарисованный «на глаз», не должен отвергаться.
    if ((cleaned.first - cleaned.last).distance > 0.01) {
      cleaned.add(cleaned.first);
    }

    // Не больше 120 точек: сообщение с ключом должно остаться компактным.
    if (cleaned.length > 120) {
      final step = (cleaned.length / 120).ceil();
      final thinned = <Offset>[
        for (var i = 0; i < cleaned.length; i += step) cleaned[i],
      ];
      if ((thinned.last - thinned.first).distance > 0.01) {
        thinned.add(thinned.first);
      }
      return thinned;
    }
    return cleaned;
  }

  static double _area(List<Offset> pts) {
    if (pts.length < 3) return 0;
    var area = 0.0;
    for (var i = 0; i < pts.length; i++) {
      final a = pts[i];
      final b = pts[(i + 1) % pts.length];
      area += a.dx * b.dy - b.dx * a.dy;
    }
    return area.abs() / 2;
  }

  static Future<void> clear() async {
    points.value = null;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(prefsKey);
    } catch (_) {
      // SYS//: не критично.
    }
  }

  /// `x1,y1;x2,y2;…` с 4 знаками — компактно и достаточно точно.
  static String encode(List<Offset> pts) => pts
      .map((p) => '${p.dx.toStringAsFixed(4)},${p.dy.toStringAsFixed(4)}')
      .join(';');

  static List<Offset>? decode(String raw) {
    try {
      final result = <Offset>[];
      for (final pair in raw.split(';')) {
        final parts = pair.split(',');
        if (parts.length != 2) continue;
        final x = double.tryParse(parts[0]);
        final y = double.tryParse(parts[1]);
        if (x == null || y == null) continue;
        result.add(Offset(x.clamp(0.0, 1.0), y.clamp(0.0, 1.0)));
      }
      return result.length >= 3 ? result : null;
    } catch (_) {
      return null;
    }
  }

  /// Строит Path из нормализованных точек в заданном размере.
  static Path buildPath(List<Offset> normalized, Size size) {
    final path = Path();
    if (normalized.length < 3) return path;

    final pts = normalized
        .map((p) => Offset(p.dx * size.width, p.dy * size.height))
        .toList();

    path.moveTo(pts.first.dx, pts.first.dy);
    // Сглаживание: квадратичные кривые через середины отрезков.
    for (var i = 1; i < pts.length - 1; i++) {
      final mid = Offset(
        (pts[i].dx + pts[i + 1].dx) / 2,
        (pts[i].dy + pts[i + 1].dy) / 2,
      );
      path.quadraticBezierTo(pts[i].dx, pts[i].dy, mid.dx, mid.dy);
    }
    path.lineTo(pts.last.dx, pts.last.dy);
    path.close();
    return path;
  }

  /// SYS//: мягкая проверка контура.
  ///
  /// Раньше требовалось ≥8 точек, ≥4% площади и зазор ≤12% — обычный
  /// «нарисованный на глаз» контур это не проходил, и чат молча рисовал круг.
  /// Теперь достаточно 4 точек и 0.5% площади; незамкнутость не важна —
  /// `buildPath` замыкает контур сам.
  static bool isValid(List<Offset>? pts) {
    if (pts == null || pts.length < 4) return false;
    return _area(pts) >= 0.005;
  }

  /// SYS//: лог без спама — только при изменении результата.
  static String? _lastPathLog;

  static void _logPath(Path? path, String detail) {
    final line =
        'SYS// SHAPE PATH: ${path == null ? "null → preset" : "custom"} ($detail)';
    if (line == _lastPathLog) return;
    _lastPathLog = line;
    debugPrint(line);
  }

  /// Путь для использования в CustomClipper.
  ///
  /// Возвращает `null`, если пользователь отключил свою форму или контур
  /// не прошёл валидацию — тогда рисуется стандартный круг.
  static Path? pathFor(Size size) {
    if (!CircleStyleStore.style.value.useCustomShape) {
      _logPath(null, 'disabled in settings');
      return null;
    }

    final pts = points.value;
    if (!isValid(pts)) {
      _logPath(null, 'invalid points (${pts?.length ?? 0})');
      return null;
    }

    try {
      final path = buildPath(pts!, size);
      _logPath(path, 'custom ${pts.length} pts');
      return path;
    } catch (_) {
      return null;
    }
  }

  /// Служебное: есть ли валидная сохранённая форма.
  static bool get hasValidShape => isValid(points.value);

  /// SYS//: компактный ключ формы для сообщения: `custom:<base64url>`.
  ///
  /// 2 байта на точку (x/y, 0..255) → ~170 символов даже для 60 точек.
  /// Благодаря этому получатель видит форму отправителя, а не свою.
  static String? get compactKey {
    final pts = points.value;
    if (!isValid(pts)) return null;

    final bytes = Uint8List(pts!.length * 2);
    for (var i = 0; i < pts.length; i++) {
      bytes[i * 2] = (pts[i].dx * 255).round().clamp(0, 255);
      bytes[i * 2 + 1] = (pts[i].dy * 255).round().clamp(0, 255);
    }
    return 'custom:${base64Url.encode(bytes).replaceAll('=', '')}';
  }

  /// Обратный разбор ключа из сообщения. `null` — если это не custom-форма.
  static List<Offset>? decodeKey(String? key) {
    if (key == null || !key.startsWith('custom:')) return null;
    try {
      final raw = base64Url.normalize(key.substring(7));
      final bytes = base64Url.decode(raw);
      if (bytes.length < 6 || bytes.length.isOdd) return null;
      final result = <Offset>[];
      for (var i = 0; i + 1 < bytes.length; i += 2) {
        result.add(Offset(bytes[i] / 255.0, bytes[i + 1] / 255.0));
      }
      return isValid(result) ? result : null;
    } catch (_) {
      return null;
    }
  }

  /// Ключ формы, который уходит вместе с сообщением.
  ///
  /// `circle`/`squircle`/`droplet` — если своя форма выключена или невалидна.
  static String? get messageShapeKey {
    final style = CircleStyleStore.style.value;
    if (style.useCustomShape) {
      final custom = compactKey;
      if (custom != null) return custom;
    }
    return style.shape.name;
  }
}

/// Клиппер пользовательской формы (null → стандартная).
class CustomShapeClipper extends CustomClipper<Path> {
  const CustomShapeClipper();

  @override
  Path getClip(Size size) {
    final custom = CustomShapeStore.pathFor(size);
    if (custom != null) return custom;
    // Фолбэк — круг.
    return Path()..addOval(Offset.zero & size);
  }

  @override
  bool shouldReclip(covariant CustomShapeClipper oldClipper) => true;
}

/// Экран рисования формы.
class CustomShapeDrawer extends StatefulWidget {
  const CustomShapeDrawer({super.key});

  @override
  State<CustomShapeDrawer> createState() => _CustomShapeDrawerState();
}

class _CustomShapeDrawerState extends State<CustomShapeDrawer> {
  final List<Offset> _points = [];
  Offset? _cursor;

  void _addPoint(Offset local, Size size) {
    final normalized = Offset(
      (local.dx / size.width).clamp(0.0, 1.0),
      (local.dy / size.height).clamp(0.0, 1.0),
    );
    // Не засоряем список точками ближе 0.5% — сглаживание и так есть.
    if (_points.isNotEmpty) {
      final last = _points.last;
      final dx = (normalized.dx - last.dx).abs() * size.width;
      final dy = (normalized.dy - last.dy).abs() * size.height;
      if (dx + dy < 2.0) return;
    }
    setState(() => _points.add(normalized));
  }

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
          '// ФОРМА КРУЖКА',
          style: TextStyle(
            color: primary,
            fontFamily: 'monospace',
            fontWeight: FontWeight.w700,
            letterSpacing: 1.1,
            fontSize: 13,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Очистить',
            icon: Icon(Icons.refresh, color: primary),
            onPressed: () => setState(() {
              _points.clear();
              _cursor = null;
            }),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
            child: Text(
              'Нарисуйте замкнутый контур пальцем или мышкой.\n'
              'Он станет формой ваших видео-кружков.',
              style: TextStyle(
                color: primary.withValues(alpha: 0.6),
                fontSize: 11.5,
                height: 1.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final size = Size(
                        constraints.maxWidth,
                        constraints.maxHeight,
                      );
                      return GestureDetector(
                        onPanStart: (d) => _addPoint(d.localPosition, size),
                        onPanUpdate: (d) {
                          _addPoint(d.localPosition, size);
                          setState(() => _cursor = d.localPosition);
                        },
                        onPanEnd: (_) => setState(() => _cursor = null),
                        onTapDown: (d) => _addPoint(d.localPosition, size),
                        child: Container(
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: primary.withValues(alpha: 0.35),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(16),
                            child: CustomPaint(
                              painter: _ShapePainter(
                                points: _points,
                                accent: primary,
                                cursor: _cursor,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => setState(() {
                      _points.clear();
                      _cursor = null;
                    }),
                    icon: const Icon(Icons.close, size: 18),
                    label: const Text('ОЧИСТИТЬ'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.grey,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.15),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _points.length < 3
                          ? null
                          : () async {
                              final ok = await CustomShapeStore.save(_points);
                              if (!context.mounted) return;
                              if (!ok) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Форма слишком маленькая — нарисуйте контур побольше.',
                                    ),
                                    backgroundColor: Colors.orangeAccent,
                                  ),
                                );
                                return;
                              }
                              // SYS//: контур сохранён и включён — форма
                              // сразу применяется к записи и рендеру.
                              Navigator.pop(context, true);
                            },
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text(
                        'СОХРАНИТЬ',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.6,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: primary,
                        foregroundColor: Colors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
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
}

class _ShapePainter extends CustomPainter {
  final List<Offset> points;
  final Color accent;
  final Offset? cursor;

  _ShapePainter({
    required this.points,
    required this.accent,
    this.cursor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Сетка-подсказка.
    final grid = Paint()
      ..color = accent.withValues(alpha: 0.07)
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final dx = size.width * i / 4;
      final dy = size.height * i / 4;
      canvas.drawLine(Offset(dx, 0), Offset(dx, size.height), grid);
      canvas.drawLine(Offset(0, dy), Offset(size.width, dy), grid);
    }

    // Круг-ориентир.
    final guide = Paint()
      ..color = accent.withValues(alpha: 0.12)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    canvas.drawOval(Offset.zero & size, guide);

    if (points.isEmpty) {
      final text = TextPainter(
        text: TextSpan(
          text: 'нарисуйте здесь',
          style: TextStyle(
            color: accent.withValues(alpha: 0.35),
            fontSize: 12,
            fontFamily: 'monospace',
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(
        canvas,
        Offset(
          (size.width - text.width) / 2,
          (size.height - text.height) / 2,
        ),
      );
      return;
    }

    final path = CustomShapeStore.buildPath(points, size);

    // Заливка + контур.
    canvas.drawPath(
      path,
      Paint()..color = accent.withValues(alpha: 0.14),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round,
    );

    // Точка под курсором.
    if (cursor != null) {
      canvas.drawCircle(
        cursor!,
        5,
        Paint()..color = accent.withValues(alpha: 0.6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ShapePainter old) =>
      old.points.length != points.length || old.cursor != cursor;
}

/// Превью сохранённой формы (для настроек).
class CustomShapePreview extends StatelessWidget {
  final double size;
  final Color color;

  const CustomShapePreview({
    super.key,
    this.size = 48,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<Offset>?>(
      valueListenable: CustomShapeStore.points,
      builder: (context, pts, _) {
        if (pts == null) {
          return Icon(Icons.gesture, color: color.withValues(alpha: 0.5), size: size * 0.6);
        }
        return SizedBox(
          width: size,
          height: size,
          child: CustomPaint(
            painter: _ShapePainter(points: pts, accent: color),
          ),
        );
      },
    );
  }
}
