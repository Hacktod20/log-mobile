import 'package:flutter/material.dart';

abstract final class LogBrand {
  static const ink = Color(0xFF111114);
  static const paper = Color(0xFFFFFFFF);
  static const mist = Color(0xFFF2F2F3);
  static const graphite = Color(0xFF5A5A60);
  static const blue = Color(0xFF4DA2FF);
  static const darkSurface = Color(0xFF202024);
  static const darkMuted = Color(0xFFBDBDC4);
  static const darkDivider = Color(0xFF74747B);

  static Color mutedText(Brightness brightness) =>
      brightness == Brightness.light ? graphite : darkMuted;

  static ThemeData theme(Brightness brightness) {
    final isLight = brightness == Brightness.light;
    final surface = isLight ? paper : darkSurface;
    final foreground = isLight ? ink : paper;

    final colorScheme =
        ColorScheme.fromSeed(seedColor: blue, brightness: brightness).copyWith(
          primary: blue,
          onPrimary: ink,
          secondary: blue,
          onSecondary: ink,
          surface: surface,
          onSurface: foreground,
        );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: isLight ? mist : ink,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: blue,
          foregroundColor: ink,
          minimumSize: const Size.fromHeight(54),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: isLight ? ink : paper,
          minimumSize: const Size(48, 48),
        ),
      ),
      dividerColor: isLight ? const Color(0xFFE0E0E2) : darkDivider,
    );
  }
}
