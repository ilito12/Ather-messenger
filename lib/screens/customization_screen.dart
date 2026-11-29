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
import 'package:ather_messenger/services/premium_service.dart';
import 'package:ather_messenger/screens/premium_screen.dart';
import 'package:ather_messenger/screens/customization/circles_tab.dart';

/// ═══════════════════════════════════════════════════════════════════════════
///  ЕДИНЫЙ ЭКРАН КАСТОМИЗАЦИИ
///  Вкладки: ТЕМА · ОБОИ · ЖЕСТЫ · ЧАТЫ
/// ═══════════════════════════════════════════════════════════════════════════
class CustomizationScreen extends StatefulWidget {
  const CustomizationScreen({super.key});

  @override
  State<CustomizationScreen> createState() => _CustomizationScreenState();
}

class _CustomizationScreenState extends State<CustomizationScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tab;

  @override
  void initState() {
    super.initState();
    _tab = TabController(length: 5, vsync: this);
  }

  @override
  void dispose() {
    _tab.dispose();
    super.dispose();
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
          '// КАСТОМИЗАЦИЯ',
          style: TextStyle(
            color: primary,
            fontWeight: FontWeight.w700,
            fontFamily: 'monospace',
            letterSpacing: 1.2,
            fontSize: 14,
          ),
        ),
        bottom: TabBar(
          controller: _tab,
          isScrollable: true,
          labelColor: primary,
          unselectedLabelColor: primary.withValues(alpha: 0.45),
          indicatorColor: primary,
          indicatorWeight: 2,
          labelStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 11.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
          ),
          unselectedLabelStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
            letterSpacing: 1.0,
          ),
          tabs: const [
            Tab(text: 'ТЕМА'),
            Tab(text: 'ОБОИ'),
            Tab(text: 'ЖЕСТЫ'),
            Tab(text: 'ЧАТЫ'),
            Tab(text: 'КРУЖКИ'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tab,
        children: const [
          _ThemeTab(),
          _WallpaperTab(),
          _GesturesTab(),
          _ChatsTab(),
          CirclesTab(),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 1. TAB — ТЕМА (стили · шрифт · бабблы)
// ═══════════════════════════════════════════════════════════════════════════
class _ThemeTab extends StatelessWidget {
  const _ThemeTab();

  static const List<Map<String, dynamic>> _presets = [
    {'name': 'Matrix Green', 'primary': Color(0xFF3EE68A), 'bg': Color(0xFF030604)},
    {'name': 'Cyber Neon', 'primary': Color(0xFF00E5FF), 'bg': Color(0xFF0A1118)},
    {'name': 'Monochrome', 'primary': Colors.white, 'bg': Color(0xFF000000)},
    {'name': 'Sunset Orange', 'primary': Color(0xFFFF6B00), 'bg': Color(0xFF140A00)},
    {'name': 'Indigo & Yantar', 'primary': Color(0xFFF7B801), 'bg': Color(0xFF3D348B)},
    {'name': 'Crimson & Black', 'primary': Color(0xFFD00000), 'bg': Color(0xFF000000)},
    {'name': 'Graphite & Sand', 'primary': Color(0xFFE9C46A), 'bg': Color(0xFF264653)},
    {'name': 'Turquoise & Orange', 'primary': Color(0xFFF4A261), 'bg': Color(0xFF2A9D8F)},
    {'name': 'Dark Blue & Magenta', 'primary': Color(0xFFF72585), 'bg': Color(0xFF1B263B)},
  ];

  static const List<Color> _bubbleColorPresets = [
    Color(0xFF3EE68A),
    Color(0xFF8AB4F8),
    Color(0xFFFF6B00),
    Color(0xFFE91E63),
    Color(0xFF9C27B0),
    Color(0xFF00BCD4),
    Color(0xFFFFFFFF),
    Color(0xFF1A2A1F),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _header('ЦВЕТОВЫЕ ПАРЫ', primary),
        GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            childAspectRatio: 2.0,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: _presets.length,
          itemBuilder: (context, i) {
            final item = _presets[i];
            final presetPrimary = item['primary'] as Color;
            final presetBg = item['bg'] as Color;

            final isSelected = theme.primaryColor.toARGB32() == presetPrimary.toARGB32() &&
                theme.backgroundColor.toARGB32() == presetBg.toARGB32();

            return GestureDetector(
              onTap: () => theme.setThemeColors(presetPrimary, presetBg),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isSelected ? presetPrimary : Colors.white24,
                    width: isSelected ? 2.0 : 1.0,
                  ),
                  boxShadow: isSelected
                      ? [BoxShadow(color: presetPrimary.withValues(alpha: 0.3), blurRadius: 8)]
                      : null,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(6),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [presetPrimary, presetBg],
                          stops: const [0.5, 0.5],
                        ),
                        border: Border.all(color: Colors.white24, width: 1),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item['name'],
                        style: TextStyle(
                          color: isSelected ? presetPrimary : Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),

        const SizedBox(height: 20),
        _header('ШРИФТ И ТЕКСТ', primary),
        _card(
          surface: surface,
          primary: primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Шрифт приложения',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: kAppFonts.map((f) {
                  final selected = theme.fontId == f.id;
                  final premiumFont = f.id != 'matrix' && f.id != 'system';
                  return ChoiceChip(
                    label: Text(
                      f.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: selected ? primary : Colors.white70,
                      ),
                    ),
                    selected: selected,
                    selectedColor: primary.withValues(alpha: 0.22),
                    backgroundColor: Colors.white10,
                    side: BorderSide(
                      color: selected ? primary : Colors.white24,
                      width: selected ? 1.4 : 1.0,
                    ),
                    onSelected: (_) async {
                      if (premiumFont) {
                        bool premium = false;
                        try {
                          final limits = await PremiumService().getUserLimits();
                          premium = limits['is_premium'] == true;
                        } catch (_) {
                          premium = false;
                        }

                        if (!premium) {
                          if (!context.mounted) return;
                          final go = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: theme.surfaceColor,
                              title: Text(
                                '🔒 Кастомные шрифты',
                                style: TextStyle(color: primary, fontSize: 15),
                              ),
                              content: const Text(
                                'Смена шрифта доступна в Ather Premium.',
                                style: TextStyle(fontSize: 13),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('ПОЗЖЕ'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('PREMIUM'),
                                ),
                              ],
                            ),
                          );
                          if (go == true && context.mounted) {
                            await Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const PremiumScreen(),
                              ),
                            );
                          }
                          return;
                        }
                      }
                      theme.setFontId(f.id);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  theme.applyCase('Пример текста — Ather 123'),
                  style: TextStyle(
                    fontFamily: theme.fontFamily,
                    fontFamilyFallback: theme.fontFamilyFallback,
                    color: Colors.white,
                    fontSize: theme.fontSize,
                  ),
                ),
              ),
              const Divider(color: Colors.white10, height: 24),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: Icon(Icons.text_fields, color: primary),
                title: const Text(
                  'ВСЕ ЗАГЛАВНЫМИ',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                ),
                subtitle: const Text(
                  'Текст сообщений будет в верхнем регистре',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
                activeColor: primary,
                value: theme.uppercase,
                onChanged: theme.setUppercase,
              ),
              const Divider(color: Colors.white10, height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Размер шрифта сообщений',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    '${theme.fontSize.toInt()} px',
                    style: TextStyle(color: primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Slider(
                value: theme.fontSize,
                min: 12,
                max: 22,
                divisions: 10,
                activeColor: primary,
                inactiveColor: Colors.white12,
                onChanged: theme.setFontSize,
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),
        _header('БАББЛЫ СООБЩЕНИЙ', primary),
        _card(
          surface: surface,
          primary: primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Цвет моих сообщений',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _colorRow(
                presets: _bubbleColorPresets,
                selected: theme.ownBubbleColor,
                onPick: theme.setOwnBubbleColor,
              ),
              const Divider(color: Colors.white10),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Цвет сообщений собеседника',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              _colorRow(
                presets: _bubbleColorPresets,
                selected: theme.peerBubbleColor,
                onPick: theme.setPeerBubbleColor,
              ),
              const Divider(color: Colors.white10),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 6),
                child: Text(
                  'Цвет текста (мои / собеседника)',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(
                    child: _colorChip(
                      context: context,
                      color: theme.ownTextColor,
                      label: 'Мой',
                      onPick: theme.setOwnTextColor,
                      primary: primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _colorChip(
                      context: context,
                      color: theme.peerTextColor,
                      label: 'Его',
                      onPick: theme.setPeerTextColor,
                      primary: primary,
                    ),
                  ),
                ],
              ),
              const Divider(color: Colors.white10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Радиус скругления',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${theme.bubbleRadius.toInt()}',
                    style: TextStyle(color: primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Slider(
                value: theme.bubbleRadius,
                min: 0,
                max: 24,
                divisions: 12,
                activeColor: primary,
                inactiveColor: Colors.white12,
                onChanged: theme.setBubbleRadius,
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'Прозрачность бабблов',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    '${(theme.bubbleOpacity * 100).toInt()}%',
                    style: TextStyle(color: primary, fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              Slider(
                value: theme.bubbleOpacity,
                min: 0.05,
                max: 1.0,
                divisions: 19,
                activeColor: primary,
                inactiveColor: Colors.white12,
                onChanged: theme.setBubbleOpacity,
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),
        _header('ЭФФЕКТЫ', primary),
        _card(
          surface: surface,
          primary: primary,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.auto_awesome, color: primary),
            title: const Text(
              'Матричная анимация',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
            subtitle: const Text(
              'Подсветка активных окон',
              style: TextStyle(color: Colors.grey, fontSize: 12),
            ),
            activeColor: primary,
            value: theme.matrixAnimations,
            onChanged: theme.setMatrixAnimations,
          ),
        ),
      ],
    );
  }

  Widget _header(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
      child: Text(
        '// $title',
        style: TextStyle(
          color: primary.withValues(alpha: 0.7),
          fontWeight: FontWeight.w700,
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: child,
    );
  }

  Widget _colorRow({
    required List<Color> presets,
    required Color selected,
    required ValueChanged<Color> onPick,
  }) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: presets.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final c = presets[i];
          final isSel = c.toARGB32() == selected.toARGB32();
          return GestureDetector(
            onTap: () => onPick(c),
            child: Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSel ? Colors.white : Colors.white24,
                  width: isSel ? 2.5 : 1,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _colorChip({
    required BuildContext context,
    required Color color,
    required String label,
    required ValueChanged<Color> onPick,
    required Color primary,
  }) {
    return GestureDetector(
      onTap: () => _showColorPickerDialog(context, label, color, onPick, primary),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white10,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.white24),
        ),
        child: Row(
          children: [
            Container(
              width: 20,
              height: 20,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white24),
              ),
            ),
            const SizedBox(width: 8),
            Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
          ],
        ),
      ),
    );
  }

  void _showColorPickerDialog(
      BuildContext context,
      String title,
      Color current,
      ValueChanged<Color> onPick,
      Color primary,
      ) {
    final controller = TextEditingController(
      text: current.toARGB32().toRadixString(16).padLeft(8, '0').substring(2).toUpperCase(),
    );
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Theme.of(ctx).colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: primary.withValues(alpha: 0.3)),
        ),
        title: Text(title,
            style: TextStyle(color: primary, fontFamily: 'monospace', fontWeight: FontWeight.w700)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Введите HEX без # (например FF6600)',
              style: TextStyle(color: Colors.grey, fontSize: 11),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              style: const TextStyle(color: Colors.white),
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                prefixText: '#  ',
                prefixStyle: TextStyle(color: Colors.white70),
                hintText: 'FF6600',
                hintStyle: TextStyle(color: Colors.grey),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('Отмена', style: TextStyle(color: primary.withValues(alpha: 0.7))),
          ),
          TextButton(
            onPressed: () {
              try {
                final hex = controller.text.replaceAll('#', '').trim();
                if (hex.length == 6) {
                  onPick(Color(int.parse('FF$hex', radix: 16)));
                } else if (hex.length == 8) {
                  onPick(Color(int.parse(hex, radix: 16)));
                }
              } catch (_) {}
              Navigator.pop(ctx);
            },
            child: Text('ОК', style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 2. TAB — ОБОИ
// ═══════════════════════════════════════════════════════════════════════════
class _WallpaperTab extends StatefulWidget {
  const _WallpaperTab();

  @override
  State<_WallpaperTab> createState() => _WallpaperTabState();
}

class _WallpaperTabState extends State<_WallpaperTab> {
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
        const SnackBar(content: Text('Автоматика Mood активирована :)')),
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

    return ListView(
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
                border: Border.all(color: primary.withValues(alpha: 0.3), width: 1.2),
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
            style: TextStyle(color: primary, fontSize: 12, fontWeight: FontWeight.w700),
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
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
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
                        : primary.withValues(alpha: 0.16),
                    width: theme.wallpaperType == 'image' ? 1.4 : 1.0,
                  ),
                ),
                child: ListTile(
                  leading: Icon(Icons.photo_library, color: primary),
                  title: const Text(
                    'Своё фото',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
                  ),
                  subtitle: Text(
                    theme.wallpaperImagePath != null
                        ? 'Фото установлено — нажмите для замены'
                        : 'Выбрать из галереи',
                    style: const TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                  trailing: theme.wallpaperType == 'image'
                      ? Icon(Icons.check_circle, color: primary, size: 20)
                      : const Icon(Icons.arrow_forward_ios, color: Colors.white38, size: 14),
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
          color: primary.withValues(alpha: 0.75),
          fontWeight: FontWeight.w700,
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
        border: Border.all(color: primary.withValues(alpha: 0.16)),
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
                color: isSelected ? primary : primary.withValues(alpha: 0.16),
                width: isSelected ? 1.4 : 1.0,
              ),
            ),
            child: ListTile(
              leading: Icon(icon, color: primary),
              title: Text(
                title,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14),
              ),
              subtitle: Text(
                subtitle,
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              trailing: isSelected ? Icon(Icons.check_circle, color: primary, size: 20) : null,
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
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
              Text(display, style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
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
    _controller = AnimationController(vsync: this, duration: const Duration(seconds: 10))..repeat();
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
      base = f.existsSync() ? Image.file(f, fit: BoxFit.cover) : Container(color: widget.bg);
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
        imageFilter: ImageFilter.blur(sigmaX: widget.blur.toDouble(), sigmaY: widget.blur.toDouble()),
        child: base,
      );
    }

    if (widget.dim > 0) {
      base = Stack(
        children: [
          base,
          Positioned.fill(child: Container(color: Colors.black.withValues(alpha: widget.dim / 100))),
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
  _PPainter({required this.particles, required this.color, required this.isMatrix});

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

// ═══════════════════════════════════════════════════════════════════════════
// 3. TAB — ЖЕСТЫ
// ═══════════════════════════════════════════════════════════════════════════
class _GesturesTab extends StatelessWidget {
  const _GesturesTab();

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;

    return ListView(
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

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome, color: primary, size: 20),
                  const SizedBox(width: 12),
                  const Text('Стиль появления', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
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

        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.speed, color: primary, size: 20),
                  const SizedBox(width: 12),
                  const Text('Скорость анимации', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('${theme.animationSpeed.toStringAsFixed(1)}x', style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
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
              const Text('0.5x — медленнее, 2.0x — быстрее', style: TextStyle(color: Colors.grey, fontSize: 11)),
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
              border: Border.all(color: primary.withValues(alpha: 0.16)),
            ),
            child: _AnimationPreview(
              key: ValueKey('preview_${theme.messageAnimationStyle}_${theme.animationSpeed}'),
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
    );
  }

  Widget _sectionHeader(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: TextStyle(color: primary.withValues(alpha: 0.7), fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.1),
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
        border: Border.all(color: primary.withValues(alpha: 0.16)),
      ),
      child: SwitchListTile(
        secondary: Icon(icon, color: primary),
        title: Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle, style: const TextStyle(color: Colors.grey, fontSize: 12)),
        activeColor: primary,
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  Widget _styleChip(String label, String key, Color primary, ThemeProvider theme) {
    final selected = theme.messageAnimationStyle == key;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      selectedColor: primary.withValues(alpha: 0.22),
      backgroundColor: Colors.white10,
      side: BorderSide(color: selected ? primary : Colors.white24, width: selected ? 1.4 : 1.0),
      labelStyle: TextStyle(color: selected ? primary : Colors.white70, fontWeight: FontWeight.w600),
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

class _PreviewBubbleState extends State<_PreviewBubble> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    final speed = widget.speed <= 0 ? 1.0 : widget.speed;
    final durationMs = (700 / speed).round();
    _ctrl = AnimationController(vsync: this, duration: Duration(milliseconds: durationMs));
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
        double glow;
        if (t < 0.3) {
          glow = t / 0.3;
        } else if (t < 0.5) {
          glow = 1.0;
        } else {
          glow = 1.0 - (t - 0.5) / 0.5;
        }
        return _bubble(glow: glow, gx: _glitchShift(), opacity: fade, scale: scale, slideY: slideY);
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
    final theme = Provider.of<ThemeProvider>(context, listen: false);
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
              borderRadius: BorderRadius.circular(theme.bubbleRadius),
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
            child: Text(
              theme.applyCase('Привет, как дела?'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontFamily: theme.fontFamily,
                fontFamilyFallback: theme.fontFamilyFallback,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════
// 4. TAB — ЧАТЫ
// ═══════════════════════════════════════════════════════════════════════════
class _ChatsTab extends StatelessWidget {
  const _ChatsTab();

  @override
  Widget build(BuildContext context) {
    final theme = Provider.of<ThemeProvider>(context);
    final primary = theme.primaryColor;
    final surface = theme.surfaceColor;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _header('СПИСОК ЧАТОВ', primary),
        _card(
          surface: surface,
          primary: primary,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.density_small, color: primary),
            title: const Text('Компактный режим', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: const Text('Уменьшенные отступы в списке чатов', style: TextStyle(color: Colors.grey, fontSize: 12)),
            activeColor: primary,
            value: theme.compactMode,
            onChanged: theme.setCompactMode,
          ),
        ),
        const SizedBox(height: 20),
        _header('СООБЩЕНИЯ', primary),
        _card(
          surface: surface,
          primary: primary,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Размер шрифта', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 13)),
                  Text('${theme.fontSize.toInt()} px', style: TextStyle(color: primary, fontWeight: FontWeight.w700)),
                ],
              ),
              Slider(
                value: theme.fontSize,
                min: 12,
                max: 22,
                divisions: 10,
                activeColor: primary,
                inactiveColor: Colors.white12,
                onChanged: theme.setFontSize,
              ),
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: primary.withValues(alpha: 0.16)),
                ),
                child: Text(
                  'Пример сообщения в чате',
                  style: TextStyle(color: Colors.white, fontSize: theme.fontSize, fontFamily: theme.fontFamily),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        _card(
          surface: surface,
          primary: primary,
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(Icons.visibility_off_outlined, color: primary),
            title: const Text('Скрывать статус прочтения',
                style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            subtitle: const Text('Не показывать галочки «прочитано»',
                style: TextStyle(color: Colors.grey, fontSize: 12)),
            activeColor: primary,
            value: theme.hideReadStatus,
            onChanged: theme.setHideReadStatus,
          ),
        ),
      ],
    );
  }

  Widget _header(String title, Color primary) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, bottom: 8, top: 8),
      child: Text(
        '// $title',
        style: TextStyle(color: primary.withValues(alpha: 0.7), fontWeight: FontWeight.w700, fontSize: 11, letterSpacing: 1.2),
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
}