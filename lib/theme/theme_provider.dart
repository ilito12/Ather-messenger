import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ather_messenger/theme/app_theme.dart';

/// Вариант шрифта приложения.
///
/// [id] хранится в SharedPreferences, [label] показывается в UI.
/// Google Fonts грузятся в рантайме, поэтому оффлайн приложение
/// просто откатывается на системный шрифт — без падений.
class AppFontOption {
  final String id;
  final String label;

  const AppFontOption(this.id, this.label);
}

const List<AppFontOption> kAppFonts = [
  AppFontOption('matrix', 'MATRIX MONO'),
  AppFontOption('inter', 'INTER'),
  AppFontOption('manrope', 'MANROPE'),
  AppFontOption('rubik', 'RUBIK'),
  AppFontOption('oswald', 'OSWALD'),
  AppFontOption('system', 'СИСТЕМНЫЙ'),
];

class ThemeProvider extends ChangeNotifier {
  bool _disposed = false;

  // Основные цвета темы
  Color _primaryColor = const Color(0xFF3EE68A); // Matrix Green
  Color _backgroundColor = const Color(0xFF030604); // Dark bg

  // Флаги и настройки
  bool _notifications = true;
  bool _soundEffects = true;
  bool _matrixAnimations = true;
  bool _gesturesEnabled = true;
  bool _hapticEnabled = true;
  bool _swipeToReplyEnabled = true;
  bool _messageAnimationsEnabled = true;
  bool _hideReadStatus = false;
  double _animationSpeed = 1.0;
  String _messageAnimationStyle = 'neon_glitch';

  String _wallpaperType = 'matrix';
  String? _wallpaperImagePath;
  int _wallpaperBlur = 0;
  int _wallpaperDim = 0;
  double _wallpaperOpacity = 1.0;

  double _fontSize = 14.0;
  bool _compactMode = false;
  String _locale = 'ru';

  /// Выбранный шрифт (id из [kAppFonts]).
  String _fontId = 'matrix';

  /// «ВСЕ ЗАГЛАВНЫМИ» — применяется к тексту сообщений.
  bool _uppercase = false;

  Color _ownBubbleColor = const Color(0xFF3EE68A);
  Color _peerBubbleColor = const Color(0xFF1A2A1F);
  Color _ownTextColor = Colors.black;
  Color _peerTextColor = Colors.white;
  double _bubbleRadius = 12.0;
  double _bubbleOpacity = 0.2;
  String _quickReaction = '❤️';

  ThemeProvider() {
    _loadSettingsFromPrefs();
  }

  // ---------- Getters ----------
  Color get primaryColor => _primaryColor;
  Color get backgroundColor => _backgroundColor;

  // Цвет поверхности вычисляется на лету (чуть светлее фона)
  Color get surfaceColor => Color.alphaBlend(Colors.white.withValues(alpha: 0.08), _backgroundColor);

  // Для совместимости со старым кодом
  String get styleName => 'Custom';

  /// Id выбранного шрифта.
  String get fontId => _fontId;

  /// Разрешённое семейство для ThemeData / TextStyle.
  ///
  /// Вызов google-метода инициирует подгрузку шрифта; до завершения
  /// Flutter покажет системный fallback и сам перерисует после загрузки.
  String get fontFamily {
    final style = _googleFontStyle();
    return style?.fontFamily ?? 'Roboto';
  }

  List<String>? get fontFamilyFallback => _googleFontStyle()?.fontFamilyFallback;

  /// «ВСЕ ЗАГЛАВНЫМИ».
  bool get uppercase => _uppercase;

  /// Применяет регистр к пользовательскому тексту.
  String applyCase(String text) => _uppercase ? text.toUpperCase() : text;

  /// Стиль выбранного Google-шрифта (null — системный).
  TextStyle? _googleFontStyle() {
    switch (_fontId) {
      case 'inter':
        return GoogleFonts.inter();
      case 'manrope':
        return GoogleFonts.manrope();
      case 'rubik':
        return GoogleFonts.rubik();
      case 'oswald':
        return GoogleFonts.oswald();
      case 'matrix':
        return GoogleFonts.jetBrainsMono();
      case 'system':
      default:
        return null;
    }
  }

  bool get notifications => _notifications;
  bool get soundEffects => _soundEffects;
  bool get matrixAnimations => _matrixAnimations;
  bool get gesturesEnabled => _gesturesEnabled;
  bool get hapticEnabled => _hapticEnabled;
  bool get swipeToReplyEnabled => _swipeToReplyEnabled;
  bool get messageAnimationsEnabled => _messageAnimationsEnabled;
  /// SYS//: скрывать «прочитано» (галочки) — как в Telegram.
  bool get hideReadStatus => _hideReadStatus;
  double get animationSpeed => _animationSpeed;
  String get messageAnimationStyle => _messageAnimationStyle;
  String get quickReaction => _quickReaction;

  String get wallpaperType => _wallpaperType;
  String? get wallpaperImagePath => _wallpaperImagePath;
  int get wallpaperBlur => _wallpaperBlur;
  int get wallpaperDim => _wallpaperDim;
  double get wallpaperOpacity => _wallpaperOpacity;

  double get fontSize => _fontSize;
  bool get compactMode => _compactMode;
  String get locale => _locale;
  bool get isRussian => _locale == 'ru';

  Color get ownBubbleColor => _ownBubbleColor;
  Color get peerBubbleColor => _peerBubbleColor;
  Color get ownTextColor => _ownTextColor;
  Color get peerTextColor => _peerTextColor;
  double get bubbleRadius => _bubbleRadius;
  double get bubbleOpacity => _bubbleOpacity;

  ThemeData get currentTheme {
    final primary = _primaryColor;
    final surface = surfaceColor;
    final bg = _backgroundColor;

    AtherColors.updateColors(
      newPrimary: primary,
      newSurface: surface,
      newBackground: bg,
    );

    final isDark = bg.computeLuminance() < 0.5;

    return ThemeData(
      brightness: isDark ? Brightness.dark : Brightness.light,
      fontFamily: fontFamily,
      scaffoldBackgroundColor: bg,
      primaryColor: primary,
      cardColor: surface,
      canvasColor: bg,
      colorScheme: ColorScheme(
        brightness: isDark ? Brightness.dark : Brightness.light,
        primary: primary,
        onPrimary: bg,
        secondary: primary,
        onSecondary: bg,
        surface: surface,
        onSurface: AtherColors.textMain,
        error: const Color(0xFFFF5566),
        onError: Colors.white,
      ),
      textTheme: ThemeData(brightness: isDark ? Brightness.dark : Brightness.light).textTheme.apply(
        fontFamily: fontFamily,
        fontFamilyFallback: fontFamilyFallback,
        bodyColor: AtherColors.textMain,
        displayColor: AtherColors.textMain,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: surface,
        foregroundColor: primary,
        elevation: 0,
        iconTheme: IconThemeData(color: primary),
        titleTextStyle: TextStyle(
          fontFamily: fontFamily,
          color: primary,
          fontSize: 18,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.1,
        ),
      ),
    );
  }

  // ---------- Load ----------
  Future<void> _loadSettingsFromPrefs() async {
    final p = await SharedPreferences.getInstance();

    // Загружаем цвета (если их нет — ставим дефолт)
    final primaryVal = p.getInt('theme_primary_color');
    final bgVal = p.getInt('theme_bg_color');
    if (primaryVal != null) _primaryColor = Color(primaryVal);
    if (bgVal != null) _backgroundColor = Color(bgVal);

    _matrixAnimations = p.getBool('matrix_animations') ?? true;
    _gesturesEnabled = p.getBool('gestures_enabled') ?? true;
    _hapticEnabled = p.getBool('haptic_enabled') ?? true;
    _swipeToReplyEnabled = p.getBool('swipe_to_reply_enabled') ?? true;
    _messageAnimationsEnabled = p.getBool('message_animations_enabled') ?? true;
    _hideReadStatus = p.getBool('hide_read_status') ?? false;
    _animationSpeed = p.getDouble('animation_speed') ?? 1.0;
    _messageAnimationStyle = p.getString('message_animation_style') ?? 'neon_glitch';
    _quickReaction = p.getString('quick_reaction') ?? '❤️';
    _wallpaperType = p.getString('wallpaper_type') ?? 'matrix';
    _wallpaperImagePath = p.getString('wallpaper_image_path');
    _wallpaperBlur = p.getInt('wallpaper_blur') ?? 0;
    _wallpaperDim = p.getInt('wallpaper_dim') ?? 0;
    _wallpaperOpacity = p.getDouble('wallpaper_opacity') ?? 1.0;
    _fontSize = p.getDouble('font_size') ?? 14.0;
    _compactMode = p.getBool('compact_mode') ?? false;
    _locale = p.getString('locale') ?? 'ru';
    _fontId = p.getString('theme_font_id') ?? 'matrix';
    _uppercase = p.getBool('theme_uppercase') ?? false;

    _ownBubbleColor = _parseColor(p.getInt('own_bubble_color')) ?? const Color(0xFF3EE68A);
    _peerBubbleColor = _parseColor(p.getInt('peer_bubble_color')) ?? const Color(0xFF1A2A1F);
    _ownTextColor = _parseColor(p.getInt('own_text_color')) ?? Colors.black;
    _peerTextColor = _parseColor(p.getInt('peer_text_color')) ?? Colors.white;
    _bubbleRadius = p.getDouble('bubble_radius') ?? 12.0;
    _bubbleOpacity = p.getDouble('bubble_opacity') ?? 0.2;

    AtherColors.updateColors(
      newPrimary: _primaryColor,
      newSurface: surfaceColor,
      newBackground: _backgroundColor,
    );

    // Тёплый старт шрифта: грузим в фоне, UI не ждёт сеть.
    _googleFontStyle();
    unawaited(GoogleFonts.pendingFonts().then((_) {
      if (!_disposed) notifyListeners();
    }).catchError((_) {}));

    notifyListeners();
  }

  Color? _parseColor(int? v) {
    if (v == null) return null;
    return Color(v);
  }

  // ---------- Setters ----------

  // НОВЫЙ МЕТОД: Установка пары цветов
  Future<void> setThemeColors(Color primary, Color background) async {
    _primaryColor = primary;
    _backgroundColor = background;

    final p = await SharedPreferences.getInstance();
    await p.setInt('theme_primary_color', primary.toARGB32());
    await p.setInt('theme_bg_color', background.toARGB32());

    AtherColors.updateColors(
      newPrimary: _primaryColor,
      newSurface: surfaceColor,
      newBackground: _backgroundColor,
    );

    notifyListeners();
  }

  Future<void> setMatrixAnimations(bool v) async {
    _matrixAnimations = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('matrix_animations', v);
    notifyListeners();
  }

  Future<void> setGesturesEnabled(bool v) async {
    _gesturesEnabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('gestures_enabled', v);
    notifyListeners();
  }

  Future<void> setHapticEnabled(bool v) async {
    _hapticEnabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('haptic_enabled', v);
    notifyListeners();
  }

  Future<void> setSwipeToReplyEnabled(bool v) async {
    _swipeToReplyEnabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('swipe_to_reply_enabled', v);
    notifyListeners();
  }

  Future<void> setMessageAnimationsEnabled(bool v) async {
    _messageAnimationsEnabled = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('message_animations_enabled', v);
    notifyListeners();
  }

  Future<void> setHideReadStatus(bool v) async {
    _hideReadStatus = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('hide_read_status', v);
    notifyListeners();
  }

  Future<void> setAnimationSpeed(double v) async {
    _animationSpeed = v.clamp(0.5, 2.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('animation_speed', _animationSpeed);
    notifyListeners();
  }

  Future<void> setMessageAnimationStyle(String style) async {
    const allowed = ['neon_glitch', 'slide', 'none'];
    if (!allowed.contains(style)) return;
    _messageAnimationStyle = style;
    final p = await SharedPreferences.getInstance();
    await p.setString('message_animation_style', style);
    notifyListeners();
  }

  Future<void> setQuickReaction(String emoji) async {
    _quickReaction = emoji;
    final p = await SharedPreferences.getInstance();
    await p.setString('quick_reaction', emoji);
    notifyListeners();
  }

  Future<void> setWallpaperType(String t) async {
    _wallpaperType = t;
    final p = await SharedPreferences.getInstance();
    await p.setString('wallpaper_type', t);
    notifyListeners();
  }

  Future<void> setWallpaperImagePath(String? path) async {
    _wallpaperImagePath = path;
    final p = await SharedPreferences.getInstance();
    if (path == null) {
      await p.remove('wallpaper_image_path');
    } else {
      await p.setString('wallpaper_image_path', path);
    }
    notifyListeners();
  }

  Future<void> setWallpaperBlur(int v) async {
    _wallpaperBlur = v.clamp(0, 30);
    final p = await SharedPreferences.getInstance();
    await p.setInt('wallpaper_blur', _wallpaperBlur);
    notifyListeners();
  }

  Future<void> setWallpaperDim(int v) async {
    _wallpaperDim = v.clamp(0, 80);
    final p = await SharedPreferences.getInstance();
    await p.setInt('wallpaper_dim', _wallpaperDim);
    notifyListeners();
  }

  Future<void> setWallpaperOpacity(double v) async {
    _wallpaperOpacity = v.clamp(0.0, 1.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('wallpaper_opacity', _wallpaperOpacity);
    notifyListeners();
  }

  Future<void> setFontSize(double v) async {
    _fontSize = v.clamp(12.0, 22.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('font_size', _fontSize);
    notifyListeners();
  }

  /// Смена шрифта. Дожидаемся загрузки Google Fonts, потом перерисовываем.
  Future<void> setFontId(String id) async {
    if (!kAppFonts.any((f) => f.id == id)) return;
    _fontId = id;
    final p = await SharedPreferences.getInstance();
    await p.setString('theme_font_id', id);
    notifyListeners();

    try {
      await GoogleFonts.pendingFonts().timeout(const Duration(seconds: 6));
      if (!_disposed) notifyListeners();
    } catch (_) {
      // Нет сети — остаёмся на системном fallback, это нормально.
    }
  }

  Future<void> setUppercase(bool v) async {
    _uppercase = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('theme_uppercase', v);
    notifyListeners();
  }

  Future<void> setCompactMode(bool v) async {
    _compactMode = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('compact_mode', v);
    notifyListeners();
  }

  Future<void> setLocale(String code) async {
    _locale = code;
    final p = await SharedPreferences.getInstance();
    await p.setString('locale', code);
    notifyListeners();
  }

  Future<void> setNotifications(bool v) async {
    _notifications = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('notifications', v);
    notifyListeners();
  }

  Future<void> setSoundEffects(bool v) async {
    _soundEffects = v;
    final p = await SharedPreferences.getInstance();
    await p.setBool('sound_effects', v);
    notifyListeners();
  }

  Future<void> setOwnBubbleColor(Color c) async {
    _ownBubbleColor = c;
    final p = await SharedPreferences.getInstance();
    await p.setInt('own_bubble_color', c.toARGB32());
    notifyListeners();
  }

  Future<void> setPeerBubbleColor(Color c) async {
    _peerBubbleColor = c;
    final p = await SharedPreferences.getInstance();
    await p.setInt('peer_bubble_color', c.toARGB32());
    notifyListeners();
  }

  Future<void> setOwnTextColor(Color c) async {
    _ownTextColor = c;
    final p = await SharedPreferences.getInstance();
    await p.setInt('own_text_color', c.toARGB32());
    notifyListeners();
  }

  Future<void> setPeerTextColor(Color c) async {
    _peerTextColor = c;
    final p = await SharedPreferences.getInstance();
    await p.setInt('peer_text_color', c.toARGB32());
    notifyListeners();
  }

  Future<void> setBubbleRadius(double v) async {
    _bubbleRadius = v.clamp(0.0, 24.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('bubble_radius', _bubbleRadius);
    notifyListeners();
  }

  Future<void> setBubbleOpacity(double v) async {
    _bubbleOpacity = v.clamp(0.0, 1.0);
    final p = await SharedPreferences.getInstance();
    await p.setDouble('bubble_opacity', _bubbleOpacity);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}