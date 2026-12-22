import 'package:flutter/material.dart';

/// Comic-book-inspired "PanelPop" design system for Skaldfold.
///
/// Defaults to **dark mode** across all screens with bold ink borders,
/// crisp comic-panel surfaces, and Nordic amber/ice accents.
class PanelPopTheme {
  PanelPopTheme._();

  // Brand & accent palette.
  static const Color runeAmber = Color(0xFFF5A623);
  static const Color runeGold = Color(0xFFFFD166);
  static const Color frostCyan = Color(0xFF4CC9F0);
  static const Color panelCrimson = Color(0xFFE63946);
  static const Color panelMint = Color(0xFF2EC4B6);

  // Dark mode surfaces (default).
  static const Color darkBg = Color(0xFF0E1015);
  static const Color darkSurface = Color(0xFF171A23);
  static const Color darkCard = Color(0xFF1F2430);
  static const Color darkInk = Color(0xFF07080B);
  static const Color darkText = Color(0xFFF3F5FA);
  static const Color darkMuted = Color(0xFF9BA3B4);

  // Light mode surfaces.
  static const Color lightBg = Color(0xFFF7F2E8);
  static const Color lightSurface = Color(0xFFFFFBF2);
  static const Color lightCard = Color(0xFFFFFFFF);
  static const Color lightInk = Color(0xFF161820);
  static const Color lightText = Color(0xFF161820);
  static const Color lightMuted = Color(0xFF5A6070);

  /// Width breakpoint distinguishing phone layouts from iPad/tablet layouts.
  static const double tabletBreakpoint = 700.0;

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: runeAmber,
      onPrimary: darkInk,
      secondary: frostCyan,
      onSecondary: darkInk,
      error: panelCrimson,
      surface: darkSurface,
      onSurface: darkText,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: darkBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkSurface,
        foregroundColor: darkText,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: darkCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF2E3546), width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: runeAmber,
          foregroundColor: darkInk,
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: darkInk, width: 2),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: darkText,
          side: const BorderSide(color: Color(0xFF3E475C), width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkCard,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF2E3546), width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF2E3546), width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: runeAmber, width: 2),
        ),
      ),
    );
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: runeAmber,
      onPrimary: lightInk,
      secondary: Color(0xFF0077B6),
      onSecondary: Colors.white,
      error: panelCrimson,
      surface: lightSurface,
      onSurface: lightText,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: lightBg,
      appBarTheme: const AppBarTheme(
        backgroundColor: lightSurface,
        foregroundColor: lightText,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: lightCard,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: lightInk, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: runeAmber,
          foregroundColor: lightInk,
          textStyle: const TextStyle(fontWeight: FontWeight.w800),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: lightInk, width: 2),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: lightText,
          side: const BorderSide(color: lightInk, width: 2),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightCard,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: lightInk, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: lightInk, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: runeAmber, width: 2.5),
        ),
      ),
    );
  }
}
