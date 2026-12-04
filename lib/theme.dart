import 'package:flutter/material.dart';

const background = Color(0xFF0E1116);
const panel = Color(0xFF171C24);
const side = Color(0xFF151A22);
const line = Color(0xFF232A35);
const outline = Color(0xFF2E3745);
const chosen = Color(0xFF232C3A);
const ink = Color(0xFFE8ECF2);
const muted = Color(0xFF9AA4B2);
const accent = Color(0xFFFF8A4C);
const link = Color(0xFF6CB6FF);
const danger = Color(0xFFFF8A8A);

/// Text on tags, and the original title and date under a title.
const soft = Color(0xFFC5CCD8);
const faint = Color(0xB39AA4B2);

/// A control that cannot be used.
const offText = Color(0xFF5F6671);
const offLine = Color(0xFF2A303A);

ThemeData appTheme() {
  const shape = RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(10)));
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: 'Segoe UI',
    scaffoldBackgroundColor: background,
    colorScheme: const ColorScheme.dark(primary: accent, onPrimary: background, surface: background, onSurface: ink),
    dialogTheme: const DialogThemeData(backgroundColor: side),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(shape: shape, minimumSize: const Size(44, 44)),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        shape: shape,
        minimumSize: const Size(44, 44),
        foregroundColor: ink,
        backgroundColor: panel,
        side: const BorderSide(color: outline),
      ),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: link, shape: shape)),
    inputDecorationTheme: const InputDecorationTheme(
      filled: true,
      fillColor: panel,
      isDense: true,
      hintStyle: TextStyle(color: muted),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: outline)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(12)), borderSide: BorderSide(color: ink, width: 2)),
    ),
  );
}
