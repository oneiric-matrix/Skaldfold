import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Exact "Skaldfold / PanelPop" design tokens exported from Stitch.
class PanelPopTheme {
  PanelPopTheme._();

  // Brand & accent tokens.
  static const Color cobaltHero = Color(0xFF1D4ED8);
  static const Color tangerinePop = Color(0xFFF97316);
  static const Color tangerineDark = Color(0xFFEC6A06);
  static const Color periwinkle = Color(0xFFB7C4FF);
  static const Color onPeriwinkle = Color(0xFF002682);
  static const Color coralSignOut = Color(0xFFFFB59C);
  static const Color onCoralSignOut = Color(0xFF5C1900);

  // Dark palette (default).
  static const Color darkBg = Color(0xFF0C1324);
  static const Color darkSurfaceLowest = Color(0xFF070E1F);
  static const Color darkSurfaceLow = Color(0xFF141B2D);
  static const Color darkSurface = Color(0xFF181F31);
  static const Color darkSurfaceHigh = Color(0xFF232A3C);
  static const Color darkBorder = Color(0xFF434655);
  static const Color darkText = Color(0xFFDBE2FB);
  static const Color darkMuted = Color(0xFFC4C5D7);
  static const Color darkOutline = Color(0xFF8E90A0);

  // Light palette.
  static const Color lightBg = Color(0xFFFAF8FF);
  static const Color lightSurfaceLowest = Color(0xFFFFFFFF);
  static const Color lightSurfaceLow = Color(0xFFF2F3FF);
  static const Color lightSurface = Color(0xFFEAEDFF);
  static const Color lightBorder = Color(0xFF141B2D);
  static const Color lightText = Color(0xFF141B2D);
  static const Color lightMuted = Color(0xFF434655);
  static const Color lightPrimary = Color(0xFF0037B0);

  static const double tabletBreakpoint = 700.0;

  static TextStyle display(double size, {Color? color}) {
    return GoogleFonts.bangers(
      fontSize: size,
      fontWeight: FontWeight.w400,
      letterSpacing: 0.75,
      color: color,
    ).copyWith(fontFamilyFallback: const ['Roboto']);
  }

  static TextStyle mono(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w600,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color,
    ).copyWith(fontFamilyFallback: const ['Roboto']);
  }

  static ThemeData dark() {
    const scheme = ColorScheme.dark(
      primary: periwinkle,
      onPrimary: onPeriwinkle,
      primaryContainer: cobaltHero,
      onPrimaryContainer: Color(0xFFCAD3FF),
      secondary: Color(0xFFFFB690),
      onSecondary: Color(0xFF552100),
      secondaryContainer: tangerineDark,
      onSecondaryContainer: Color(0xFF421800),
      tertiary: coralSignOut,
      onTertiary: onCoralSignOut,
      error: Color(0xFFFFB4AB),
      surface: darkBg,
      onSurface: darkText,
      surfaceContainerLow: darkSurfaceLow,
      surfaceContainer: darkSurface,
      surfaceContainerHigh: darkSurfaceHigh,
      outline: darkOutline,
      outlineVariant: darkBorder,
    );

    final baseText = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData.dark().textTheme,
    ).apply(
      bodyColor: darkText,
      displayColor: darkText,
      fontFamilyFallback: const ['Roboto'],
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: darkBg,
      textTheme: baseText,
      appBarTheme: const AppBarTheme(
        backgroundColor: darkBg,
        foregroundColor: darkText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: darkSurfaceLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: darkBorder, width: 1.25),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: darkSurface,
        hintStyle: const TextStyle(color: darkOutline),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: darkBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: periwinkle, width: 1.8),
        ),
      ),
      dividerTheme: const DividerThemeData(color: darkBorder, thickness: 1),
    );
  }

  static ThemeData light() {
    const scheme = ColorScheme.light(
      primary: lightPrimary,
      onPrimary: Colors.white,
      primaryContainer: cobaltHero,
      onPrimaryContainer: Color(0xFFCAD3FF),
      secondary: Color(0xFF9D4300),
      onSecondary: Colors.white,
      secondaryContainer: tangerinePop,
      onSecondaryContainer: Color(0xFF5C2400),
      tertiary: coralSignOut,
      onTertiary: onCoralSignOut,
      error: Color(0xFFBA1A1A),
      surface: lightBg,
      onSurface: lightText,
      surfaceContainerLow: lightSurfaceLow,
      surfaceContainer: lightSurface,
      surfaceContainerHigh: lightSurfaceLowest,
      outline: Color(0xFF747686),
      outlineVariant: lightBorder,
    );

    final baseText = GoogleFonts.plusJakartaSansTextTheme(
      ThemeData.light().textTheme,
    ).apply(
      bodyColor: lightText,
      displayColor: lightText,
      fontFamilyFallback: const ['Roboto'],
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: lightBg,
      textTheme: baseText,
      appBarTheme: const AppBarTheme(
        backgroundColor: lightBg,
        foregroundColor: lightText,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: lightSurfaceLowest,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: lightBorder, width: 1.5),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: lightSurfaceLowest,
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: lightBorder, width: 1.5),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: lightBorder, width: 1.5),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: cobaltHero, width: 2),
        ),
      ),
      dividerTheme: const DividerThemeData(color: lightBorder, thickness: 1),
    );
  }
}
