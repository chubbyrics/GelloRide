import 'package:flutter/material.dart';

/// Clean white screens with bright blue actions.
class Brand {
  static const deep = Color(0xFF0A2E8A);
  static const blue = Color(0xFF1463FF);
  static const sky = Color(0xFF12B5F5);
  static const ice = Color(0xFFE8F1FF);
  static const muted = Color(0xFF5B6784);
  static const accent = Color(0xFFFF7A1A);
  static const background = Color(0xFFF6F8FC);
}

ThemeData brandTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.blue).copyWith(
    primary: Brand.blue,
    onPrimary: Colors.white,
    secondary: Brand.accent,
    onSecondary: Colors.white,
    secondaryContainer: Brand.ice,
    onSecondaryContainer: Brand.deep,
    surface: Colors.white,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.white,
      foregroundColor: Brand.deep,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE3E8F2)),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Brand.background,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}

const heroGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Brand.deep, Brand.blue, Brand.sky],
);
