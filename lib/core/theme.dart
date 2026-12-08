import 'package:flutter/material.dart';

/// Colors taken from the GelloRide logo and mascot.
class Brand {
  static const navy = Color(0xFF2E4663);
  static const slate = Color(0xFF55728F);
  static const terracotta = Color(0xFFA9634A);
  static const clay = Color(0xFFC98E74);
  static const sage = Color(0xFF8DB39B);
  static const mint = Color(0xFFDDEBE4);
  static const peach = Color(0xFFF6E3CF);
  static const cream = Color(0xFFF5F3EC);
}

const brandBackground = BoxDecoration(
  gradient: LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Brand.cream, Brand.mint, Brand.peach],
  ),
);

ThemeData brandTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: Brand.navy).copyWith(
    primary: Brand.navy,
    onPrimary: Colors.white,
    secondary: Brand.terracotta,
    onSecondary: Colors.white,
    secondaryContainer: Brand.mint,
    onSecondaryContainer: Brand.navy,
    surface: Brand.cream,
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: Brand.cream,
    appBarTheme: const AppBarTheme(
      backgroundColor: Brand.cream,
      foregroundColor: Brand.navy,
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
