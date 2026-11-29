import 'package:flutter/material.dart';

class MatrixTheme {
  static const Color background = Color(0xFF090D0A);
  static const Color cardBg = Color(0xFF121A14);
  static const Color accentGreen = Color(0xFF00FF66);
  static const Color borderGreen = Color(0xFF1E2E21);
  static const Color textMuted = Color(0xFF8DA993);

  static ThemeData get theme {
    return ThemeData.dark().copyWith(
      scaffoldBackgroundColor: background,
      colorScheme: const ColorScheme.dark(
        primary: accentGreen,
        surface: cardBg,
        onSurface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: background,
        elevation: 0,
        iconTheme: IconThemeData(color: accentGreen),
        titleTextStyle: TextStyle(
          fontFamily: 'monospace',
          color: accentGreen,
          fontSize: 16,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.5,
        ),
      ),
    );
  }
}