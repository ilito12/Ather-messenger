import 'package:flutter/material.dart';

class AtherColors {
  static Color primary = const Color(0xFF3EE68A);
  static Color surface = const Color(0xFF0D1612);
  static Color background = const Color(0xFF030604);

  // Вычисляем цвет карточек на основе фона (делаем чуть светлее)
  static Color get cardSurface => Color.alphaBlend(Colors.white.withValues(alpha: 0.05), background);

  static Color get cyanAccent => primary;
  static Color get cyanGlow => primary;

  static const Color error = Color(0xFFFF5566);

  // Текст автоматически подстраивается под фон (светлый на темном, темный на светлом)
  static Color get textMain => background.computeLuminance() < 0.5 ? Colors.white : Colors.black;
  static Color get textSecondary => textMain.withValues(alpha: 0.6);
  static Color get textMuted => textMain.withValues(alpha: 0.4);

  static Color get inputBg => Color.alphaBlend(Colors.white.withValues(alpha: 0.02), background);

  static void updateColors({
    required Color newPrimary,
    required Color newSurface,
    required Color newBackground,
  }) {
    primary = newPrimary;
    surface = newSurface;
    background = newBackground;
  }
}

class AppTheme {
  static ThemeData get darkTheme {
    return ThemeData(
      brightness: AtherColors.background.computeLuminance() < 0.5 ? Brightness.dark : Brightness.light,
      scaffoldBackgroundColor: AtherColors.background,
      primaryColor: AtherColors.primary,
      colorScheme: ColorScheme(
        brightness: AtherColors.background.computeLuminance() < 0.5 ? Brightness.dark : Brightness.light,
        primary: AtherColors.primary,
        onPrimary: AtherColors.background,
        secondary: AtherColors.primary,
        onSecondary: AtherColors.background,
        error: AtherColors.error,
        onError: Colors.white,
        surface: AtherColors.surface,
        onSurface: AtherColors.textMain,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: AtherColors.surface,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: AtherColors.primary),
      ),
    );
  }
}