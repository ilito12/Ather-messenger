import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:ather_messenger/theme/theme_provider.dart';
import 'package:ather_messenger/services/mood_service.dart';

class LiveWallpaperScreen extends StatefulWidget {
  const LiveWallpaperScreen({super.key});

  @override
  State<LiveWallpaperScreen> createState() => _LiveWallpaperScreenState();
}

class _LiveWallpaperScreenState extends State<LiveWallpaperScreen> {
  bool _moodAutoSwitch = false;
  StreamSubscription<DayMood>? _moodSubscription;

  @override
  void dispose() {
    _moodSubscription?.cancel();
    super.dispose();
  }

  void _toggleMoodAutoSwitch(bool val) {
    setState(() => _moodAutoSwitch = val);
    _moodSubscription?.cancel();

    if (val) {
      MoodService.init();
      _moodSubscription = MoodService.stream.listen((_) {
        if (mounted) setState(() {});
      });

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Автоматика Mood активирована! :)')),
      );
    }
  }

  Future<void> _pickImageFromGallery(ThemeProvider theme) async {
    final picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (image == null) return;

    try {
      final dir = await getApplicationDocumentsDirectory();
      final wallpapersDir = Directory('${dir.path}/wallpapers');
      if (!await wallpapersDir.exists()) {
        await wallpapersDir.create(recursive: true);
      }

      final ext = image.path.split('.').last;
      final newPath =
          '${wallpapersDir.path}/wallpaper_${DateTime.now().millisecondsSinceEpoch}.$ext';

      await File(image.path).copy(newPath);
      await theme.setWallpaperImagePath(newPath);
      await theme.setWallpaperType('image');

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Своё фото установлено на обои :)')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Ошибка: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final bg = theme.backgroundColor;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: surface,
        iconTheme: IconThemeData(color: primary),
        title: Text(
          '// ЖИВЫЕ ОБОИ',
          style: TextStyle(
            color: primary,
            fontWeight: FontWeight.bold,
            letterSpacing: 1.2,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionHeader('ПРЕДПРОСМОТР', primary),
          Center(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Container(
                width: 220,
                height: 320,
                decoration: BoxDecoration(
                  border: Border.all(color: primary.withValues(alpha: 0.4), width: 1.5),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: _WallpaperPreview(
                  type: theme.wallpaperType,
                  imagePath: theme.wallpaperImagePath,
                  primary: primary,
                  bg: bg,
                  blur: theme.wallpaperBlur,
                  dim: theme.wallpaperDim,
                  opacity: theme.wallpaperOpacity,
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Center(
            child: Text(
              _typeLabel(theme.wallpaperType),
              style: TextStyle(
                  color: primary, fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),

          const SizedBox(height: 20),
          _sectionHeader('АВТОМАТИКА MOOD', primary),
          _card(
            surface: surface,
            primary: primary,
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.mood, color: primary),
              title: const Text(
                'Динамическая смена по Mood',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'Текущее время суток: ${MoodService.currentMood.name.toUpperCase()}',
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              activeColor: primary,
              value: _moodAutoSwitch,
              onChanged: _toggleMoodAutoSwitch,
            ),
          ),

          const SizedBox(height: 20),
          _sectionHeader('ТИП ОБОЕВ', primary),

          _optionTile(
            theme: theme,
            typeKey: 'none',
            title: 'Без обоев',
            subtitle: 'Простой цвет темы',
            icon: Icons.block,
          ),
          _optionTile(
            theme: theme,
            typeKey: 'matrix',
            title: 'Матричный дождь',
            subtitle: 'Падающие символы в стиле терминала',
            icon: Icons.code,
          ),
          _optionTile(
            theme: theme,
            typeKey: 'particles',
            title: 'Светящиеся частицы',
            subtitle: 'Плавный дрейф микро-частиц',
            icon: Icons.grain,
          ),
          _optionTile(
            theme: theme,
            typeKey: 'gradient',
            title: 'Анимированный градиент',
            subtitle: 'Мягкий перелив глубоких тонов',
            icon: Icons.gradient,
          ),

          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Material(
              color: surface.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _pickImageFromGallery(theme),
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.wallpaperType == 'image'
                          ? primary
                          : primary.withValues(alpha: 0.2),
                      width: theme.wallpaperType == 'image' ? 1.5 : 1.0,
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(Icons.photo_library, color: primary),
                    title: const Text(
                      'Своё фото',
                      style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14),
                    ),
                    subtitle: Text(
                      theme.wallpaperImagePath != null
                          ? 'Фото установлено — нажмите для замены'
                          : 'Выбрать из галереи',
                      style: const TextStyle(color: Colors.grey, fontSize: 12),
                    ),
                    trailing: theme.wallpaperType == 'image'
                        ? Icon(Icons.check_circle, color: primary, size: 20)
                        : const Icon(Icons.arrow_forward_ios,
                        color: Colors.white38, size: 14),
                  ),
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),
          _sectionHeader('ЭФФЕКТЫ', primary),
          _card(
            surface: surface,
            primary: primary,
            child: Column(
              children: [
                _slider(
                  label: 'Размытие',
                  value: theme.wallpaperBlur.toDouble(),
                  min: 0,
                  max: 30,
                  divisions: 30,
                  display: '${theme.wallpaperBlur}',
                  primary: primary,
                  onChanged: (v) => theme.setWallpaperBlur(v.toInt()),
                ),
                const Divider(color: Colors.white10, height: 1),
                _slider(
                  label: 'Затемнение',
                  value: theme.wallpaperDim.toDouble(),
                  min: 0,
                  max: 80,
                  divisions: 16,
                  display: '${theme.wallpaperDim}%',
                  primary: primary,
                  onChanged: (v) => theme.setWallpaperDim(v.toInt()),
                ),
                const Divider(color: Colors.white10, height: 1),
                _slider(
                  label: 'Прозрачность',
                  value: theme.wallpaperOpacity,
                  min: 0.1,
                  max: 1.0,
                  divisions: 18,
                  display: '${(theme.wallpaperOpacity * 100).toInt()}%',
                  primary: primary,
                  onChanged: theme.setWallpaperOpacity,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _typeLabel(String type) {
    switch (type) {
      case 'matrix':
        return 'Матричный дождь';
      case 'particles':
        return 'Светящиеся частицы';
      case 'gradient':
        return 'Анимированный градиент';
      case 'image':
        return 'Своё фото';
      case 'none':
      default:
        return 'Без обоев';
    }
  }

  Widget _sectionHeader(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
      child: Text(
        '// $title',
        style: TextStyle(
          color: primary.withValues(alpha: 0.8),
          fontWeight: FontWeight.bold,
          fontSize: 11,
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.3)),
      ),
      child: child,
    );
  }

  Widget _optionTile({
    required ThemeProvider theme,
    required String typeKey,
    required String title,
    required String subtitle,
    required IconData icon,
  }) {
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;
    final isSelected = theme.wallpaperType == typeKey;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Material(
        color: surface.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => theme.setWallpaperType(typeKey),
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isSelected ? primary : primary.withValues(alpha: 0.2),
                width: isSelected ? 1.5 : 1.0,
              ),
            ),
            child: ListTile(
              leading: Icon(icon, color: primary),
              title: Text(
                title,
                style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 14),
              ),
              subtitle: Text(
                subtitle,
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              trailing: isSelected
                  ? Icon(Icons.check_circle, color: primary, size: 20)
                  : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _slider({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required Color primary,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.bold)),
              Text(display,
                  style: TextStyle(
                      color: primary, fontWeight: FontWeight.bold)),
            ],
          ),
          Slider(
            value: value,
            min: min,
            max: max,
            divisions: divisions,
            activeColor: primary,
            inactiveColor: Colors.white12,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }
}

// ==========================================
// ПРЕВЬЮ ОБОЕВ
// ==========================================

class _WallpaperPreview extends StatefulWidget {
  final String type;
  final String? imagePath;
  final Color primary;
  final Color bg;
  final int blur;
  final int dim;
  final double opacity;

  const _WallpaperPreview({
    required this.type,
    required this.imagePath,
    required this.primary,
    required this.bg,
    required this.blur,
    required this.dim,
    required this.opacity,
  });

  @override
  State<_WallpaperPreview> createState() => _WallpaperPreviewState();
}

class _WallpaperPreviewState extends State<_WallpaperPreview>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  final List<_PP> _particles = [];
  final Random _rnd = Random();

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
    _controller.addListener(_tick);
    _initParticles();
  }

  void _initParticles() {
    _particles.clear();
    for (int i = 0; i < 25; i++) {
      _particles.add(_PP(
        x: _rnd.nextDouble(),
        y: _rnd.nextDouble(),
        speed: 0.002 + _rnd.nextDouble() * 0.005,
        size: 2.0 + _rnd.nextDouble() * 2.5,
        opacity: 0.2 + _rnd.nextDouble() * 0.6,
        charOffset: _rnd.nextInt(96),
      ));
    }
  }

  void _tick() {
    if (!mounted) return;
    for (var p in _particles) {
      p.y += p.speed;
      if (p.y > 1.0) {
        p.y = 0.0;
        p.x = _rnd.nextDouble();
      }
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_tick);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget base;

    if (widget.type == 'image' && widget.imagePath != null) {
      final f = File(widget.imagePath!);
      base = f.existsSync()
          ? Image.file(f, fit: BoxFit.cover)
          : Container(color: widget.bg);
    } else if (widget.type == 'gradient') {
      base = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final a = _controller.value * 2 * pi;
          return Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment(cos(a), sin(a)),
                end: Alignment(-cos(a), -sin(a)),
                colors: [
                  widget.primary.withValues(alpha: 0.25),
                  Colors.black,
                  widget.primary.withValues(alpha: 0.08),
                ],
              ),
            ),
          );
        },
      );
    } else if (widget.type == 'matrix' || widget.type == 'particles') {
      base = AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          return Container(
            color: Colors.black,
            child: CustomPaint(
              painter: _PPainter(
                particles: _particles,
                color: widget.primary,
                isMatrix: widget.type == 'matrix',
              ),
            ),
          );
        },
      );
    } else {
      base = Container(color: widget.bg);
    }

    if (widget.blur > 0) {
      base = ImageFiltered(
        imageFilter: ImageFilter.blur(
            sigmaX: widget.blur.toDouble(), sigmaY: widget.blur.toDouble()),
        child: base,
      );
    }

    if (widget.dim > 0) {
      base = Stack(
        children: [
          base,
          Positioned.fill(
            child: Container(color: Colors.black.withValues(alpha: widget.dim / 100)),
          ),
        ],
      );
    }

    if (widget.opacity < 1.0) {
      base = Opacity(opacity: widget.opacity, child: base);
    }

    return base;
  }
}

class _PP {
  double x, y, speed, size, opacity;
  int charOffset;
  _PP({
    required this.x,
    required this.y,
    required this.speed,
    required this.size,
    required this.opacity,
    required this.charOffset,
  });
}

class _PPainter extends CustomPainter {
  final List<_PP> particles;
  final Color color;
  final bool isMatrix;
  _PPainter({
    required this.particles,
    required this.color,
    required this.isMatrix,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var p in particles) {
      final dx = p.x * size.width;
      final dy = p.y * size.height;
      paint.color = color.withValues(alpha: p.opacity);

      if (isMatrix) {
        final tp = TextPainter(
          text: TextSpan(
            text: String.fromCharCode(0x30A0 + p.charOffset),
            style: TextStyle(
              color: paint.color,
              fontSize: p.size * 4.0,
              fontFamily: 'monospace',
              fontWeight: FontWeight.bold,
            ),
          ),
          textDirection: TextDirection.ltr,
        );
        tp.layout();
        tp.paint(canvas, Offset(dx, dy));
      } else {
        canvas.drawCircle(Offset(dx, dy), p.size, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PPainter oldDelegate) => true;
}