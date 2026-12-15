import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

abstract final class NogorColors {
  static const primary = Color(0xFF0A6CFF);
  static const accent = Color(0xFFFFB800);
  static const danger = Color(0xFFE53935);
  static const success = Color(0xFF16A34A);
  static const background = Color(0xFFF7F9FC);
  static const surface = Color(0xFFFFFFFF);
  static const text = Color(0xFF0F172A);
  static const muted = Color(0xFF64748B);
}

ThemeData buildNogorTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: NogorColors.primary,
  ).copyWith(
    primary: NogorColors.primary,
    onPrimary: Colors.white,
    secondary: NogorColors.accent,
    onSecondary: NogorColors.text,
    surface: NogorColors.surface,
    onSurface: NogorColors.text,
    error: NogorColors.danger,
    onError: Colors.white,
  );

  final textTheme = ThemeData.light().textTheme.apply(
    fontFamily: GoogleFonts.notoSansBengali().fontFamily,
    bodyColor: NogorColors.text,
    displayColor: NogorColors.text,
  );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: NogorColors.background,
    fontFamily: GoogleFonts.notoSansBengali().fontFamily,
    textTheme: textTheme,
    appBarTheme: const AppBarTheme(
      backgroundColor: NogorColors.surface,
      foregroundColor: NogorColors.text,
      elevation: 0,
      scrolledUnderElevation: 1,
      centerTitle: false,
    ),
    cardTheme: CardThemeData(
      color: NogorColors.surface,
      elevation: 1,
      shadowColor: NogorColors.text.withValues(alpha: 0.08),
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: NogorColors.primary,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: NogorColors.primary,
        side: const BorderSide(color: NogorColors.primary),
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: NogorColors.primary,
        minimumSize: const Size(44, 44),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: NogorColors.background,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: NogorColors.muted.withValues(alpha: 0.35)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: NogorColors.muted.withValues(alpha: 0.35)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: NogorColors.primary, width: 1.6),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: NogorColors.danger),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      labelStyle: const TextStyle(color: NogorColors.muted),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: NogorColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    chipTheme: ChipThemeData(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      labelStyle: const TextStyle(fontWeight: FontWeight.w600),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: NogorColors.text,
      contentTextStyle: const TextStyle(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      behavior: SnackBarBehavior.floating,
    ),
    dividerTheme: DividerThemeData(
      color: NogorColors.muted.withValues(alpha: 0.2),
      space: 1,
    ),
    listTileTheme: const ListTileThemeData(
      iconColor: NogorColors.muted,
      textColor: NogorColors.text,
    ),
  );
}
