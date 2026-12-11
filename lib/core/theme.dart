import 'package:flutter/material.dart';

/// Colors sampled from the GelloRide logo and mascot.
class Brand {
  static const deep = Color(0xFF34495F); // dark slate, headings
  static const blue = Color(0xFF4F6D92); // "Gello" blue, main actions
  static const sky = Color(0xFF7FA8B4); // mascot teal
  static const ice = Color(0xFFE3EDEA); // mint tint
  static const muted = Color(0xFF66778A);
  static const accent = Color(0xFFC9775A); // "Ride" terracotta
  static const peach = Color(0xFFF8E3CC);
  static const background = Color(0xFFF4F5EE); // cream
}

/// The soft cream, mint and peach backdrop used in the artwork.
const brandBackground = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0xFFE6E5DB), Color(0xFFDCEAE4), Brand.peach],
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
        backgroundColor: Colors.white,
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
