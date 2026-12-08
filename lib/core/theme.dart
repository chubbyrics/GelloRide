import 'package:flutter/material.dart';

/// Bright blue theme.
class Brand {
  static const deep = Color(0xFF0A2E8A);
  static const blue = Color(0xFF1463FF);
  static const sky = Color(0xFF12B5F5);
  static const ice = Color(0xFFDCEBFF);
  static const muted = Color(0xFF4A5A80);
  static const accent = Color(0xFFFF7A1A);
  static const background = Color(0xFFF3F7FF);
}

const brandBackground = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Brand.blue, Brand.sky, Brand.background],
    stops: [0, 0.28, 0.55],
  ),
);

const heroGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Brand.deep, Brand.blue, Brand.sky],
);

ThemeData brandTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.blue).copyWith(
    primary: Brand.blue,
    onPrimary: Colors.white,
    secondary: Brand.accent,
    onSecondary: Colors.white,
    secondaryContainer: Brand.ice,
    onSecondaryContainer: Brand.deep,
    surface: Brand.background,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.blue,
      foregroundColor: Colors.white,
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: shape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        backgroundColor: Colors.white,
        shape: shape,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
    ),
  );
}
