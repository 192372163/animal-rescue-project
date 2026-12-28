import 'package:flutter/material.dart';

abstract final class PawColors {
  static const forest = Color(0xFF145C46);
  static const teal = Color(0xFF168C80);
  static const emergency = Color(0xFFE5484D);
  static const ivory = Color(0xFFF7F8F3);
  static const ink = Color(0xFF172B24);
  static const muted = Color(0xFF64748B);
  static const border = Color(0xFFE2E8E4);
}

abstract final class PawTheme {
  static ThemeData get light => ThemeData(
    useMaterial3: true,
    brightness: Brightness.light,
    scaffoldBackgroundColor: PawColors.ivory,
    colorScheme: ColorScheme.fromSeed(
      seedColor: PawColors.forest,
      brightness: Brightness.light,
      primary: PawColors.forest,
      secondary: PawColors.teal,
      surface: Colors.white,
      error: PawColors.emergency,
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      headlineMedium: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      titleLarge: TextStyle(fontWeight: FontWeight.w800),
      titleMedium: TextStyle(fontWeight: FontWeight.w700),
    ),
    cardTheme: const CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(20)),
        side: BorderSide(color: PawColors.border),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PawColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: PawColors.border),
      ),
    ),
  );

  static ThemeData get dark => ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF0D1714),
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFF58D6A9),
      secondary: PawColors.teal,
      surface: Color(0xFF16231E),
      error: Color(0xFFFF6268),
    ),
    textTheme: const TextTheme(
      headlineLarge: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
      ),
      headlineMedium: TextStyle(
        fontWeight: FontWeight.w800,
        letterSpacing: -0.5,
      ),
      titleLarge: TextStyle(fontWeight: FontWeight.w800),
      titleMedium: TextStyle(fontWeight: FontWeight.w700),
    ),
  );
}
