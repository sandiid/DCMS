import 'package:flutter/material.dart';

/// Shared DCMS industrial design system: dark surfaces, restrained blue
/// highlights, comfortable controls and touch targets.
abstract final class DcmsPalette {
  static const background = Color(0xFF090F19);
  static const surface = Color(0xFF111C2B);
  static const surfaceRaised = Color(0xFF19273A);
  static const border = Color(0xFF2C3C50);
  static const blue = Color(0xFF3B82F6);
  static const blueLight = Color(0xFF8AB4FF);
  static const amber = Color(0xFFF5B942);
  static const teal = Color(0xFF34D3B0);
  static const text = Color(0xFFF3F7FD);
  static const secondary = Color(0xFF9BAEC4);
}

ThemeData buildDcmsTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: DcmsPalette.blue,
    brightness: Brightness.dark,
    surface: DcmsPalette.surface,
  ).copyWith(
    primary: DcmsPalette.blue,
    onPrimary: Colors.white,
    surface: DcmsPalette.surface,
    onSurface: DcmsPalette.text,
    outline: DcmsPalette.border,
    secondary: DcmsPalette.teal,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: DcmsPalette.background,
    appBarTheme: const AppBarTheme(
      backgroundColor: DcmsPalette.background,
      foregroundColor: DcmsPalette.text,
      scrolledUnderElevation: 0,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        color: DcmsPalette.text,
      ),
    ),
    cardTheme: CardThemeData(
      color: DcmsPalette.surface,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: DcmsPalette.border, width: 0.6),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: DcmsPalette.surface,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 16, vertical: 15,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: DcmsPalette.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: DcmsPalette.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: DcmsPalette.blue, width: 1.6,
        ),
      ),
      hintStyle: const TextStyle(color: DcmsPalette.secondary),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: DcmsPalette.blue,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 48),
        foregroundColor: DcmsPalette.text,
        side: const BorderSide(color: DcmsPalette.border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
        ),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: DcmsPalette.blueLight),
    ),
    navigationBarTheme: NavigationBarThemeData(
      height: 72,
      backgroundColor: DcmsPalette.surface,
      indicatorColor: DcmsPalette.blue.withValues(alpha: 0.16),
      elevation: 0,
      labelTextStyle: WidgetStateProperty.resolveWith<TextStyle>((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontSize: 10,
          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          color: selected ? DcmsPalette.blueLight : DcmsPalette.secondary,
        );
      }),
      iconTheme: WidgetStateProperty.resolveWith<IconThemeData>((states) {
        final selected = states.contains(WidgetState.selected);
        return IconThemeData(
          size: 22,
          color: selected ? DcmsPalette.blueLight : DcmsPalette.secondary,
        );
      }),
    ),
    dividerTheme: const DividerThemeData(
      color: DcmsPalette.border,
      thickness: 0.7,
    ),
  );
}
