import 'package:flutter/material.dart';

class AppTheme {
  // Тёмная тема
  static const bg    = Color(0xFF0E0F13);
  static const bg2   = Color(0xFF15171D);
  static const bg3   = Color(0xFF1D2028);
  static const bg4   = Color(0xFF282C36);
  static const text  = Color(0xFFF0F0F0);
  static const text2 = Color(0xFF999999);
  static const text3 = Color(0xFF555555);
  static const bord  = Color(0xFF292D38);
  static const bord2 = Color(0xFF3B4050);
  static const white = Color(0xFFB9A2FF);
  static const ok    = Color(0xFF4CAF50);
  static const err   = Color(0xFFF44336);

  static ThemeData get dark => _buildTheme(
    brightness: Brightness.dark,
    scaffoldBg: bg, surfaceBg: bg2, surface2: bg3,
    textColor: text, text2Color: text2, text3Color: text3,
    borderColor: bord, border2Color: bord2,
    primaryColor: white, onPrimary: Color(0xFF120D20),
  );

  static ThemeData get light => _buildTheme(
    brightness: Brightness.light,
    scaffoldBg: const Color(0xFFF5F5F5),
    surfaceBg: Colors.white,
    surface2: const Color(0xFFF0F0F0),
    textColor: const Color(0xFF111111),
    text2Color: const Color(0xFF555555),
    text3Color: const Color(0xFF999999),
    borderColor: const Color(0xFFDDDDDD),
    border2Color: const Color(0xFFBBBBBB),
    primaryColor: const Color(0xFF6D4BC3),
    onPrimary: Colors.white,
  );

  static ThemeData _buildTheme({
    required Brightness brightness,
    required Color scaffoldBg,
    required Color surfaceBg,
    required Color surface2,
    required Color textColor,
    required Color text2Color,
    required Color text3Color,
    required Color borderColor,
    required Color border2Color,
    required Color primaryColor,
    required Color onPrimary,
  }) => ThemeData(
    brightness: brightness,
    scaffoldBackgroundColor: scaffoldBg,
    colorScheme: ColorScheme(
      brightness: brightness,
      surface: surfaceBg, onSurface: textColor,
      primary: primaryColor, onPrimary: onPrimary,
      secondary: surface2, onSecondary: textColor,
      error: err, onError: Colors.white,
      surfaceContainerHighest: surface2,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: surfaceBg, foregroundColor: textColor, elevation: 0,
      centerTitle: false,
      iconTheme: IconThemeData(color: text2Color, size: 20),
      titleTextStyle: TextStyle(color: textColor, fontSize: 15, fontWeight: FontWeight.w600),
    ),
    drawerTheme: DrawerThemeData(backgroundColor: surfaceBg, scrimColor: Colors.black54, width: 260),
    dividerTheme: DividerThemeData(color: borderColor, thickness: 1, space: 1),
    cardTheme: CardThemeData(
      color: surface2, elevation: 0, margin: const EdgeInsets.only(bottom: 2),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8), side: BorderSide(color: borderColor)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true, fillColor: surface2, isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      border: OutlineInputBorder(borderSide: BorderSide(color: borderColor), borderRadius: BorderRadius.circular(8)),
      enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: borderColor), borderRadius: BorderRadius.circular(8)),
      focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: border2Color), borderRadius: BorderRadius.circular(8)),
      hintStyle: TextStyle(color: text3Color, fontSize: 13),
      labelStyle: TextStyle(color: text2Color, fontSize: 12),
    ),
    textTheme: TextTheme(
      bodyLarge: TextStyle(color: textColor, fontSize: 14, height: 1.6),
      bodyMedium: TextStyle(color: textColor, fontSize: 13, height: 1.6),
      bodySmall: TextStyle(color: text2Color, fontSize: 12),
      titleLarge: TextStyle(color: textColor, fontSize: 20, fontWeight: FontWeight.bold),
      titleMedium: TextStyle(color: textColor, fontSize: 15, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(color: text2Color, fontSize: 12, fontWeight: FontWeight.w500),
      labelLarge: TextStyle(color: textColor, fontSize: 13, fontWeight: FontWeight.w500),
    ),
    iconTheme: IconThemeData(color: text2Color, size: 18),
    elevatedButtonTheme: ElevatedButtonThemeData(style: ElevatedButton.styleFrom(
      backgroundColor: primaryColor, foregroundColor: onPrimary, elevation: 0,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    )),
    outlinedButtonTheme: OutlinedButtonThemeData(style: OutlinedButton.styleFrom(
      foregroundColor: text2Color, side: BorderSide(color: border2Color),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    )),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: text2Color)),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: primaryColor, foregroundColor: onPrimary, elevation: 2, shape: const CircleBorder()),
    dialogTheme: DialogThemeData(
      backgroundColor: surfaceBg,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: border2Color)),
      titleTextStyle: TextStyle(color: textColor, fontSize: 16, fontWeight: FontWeight.w600),
      contentTextStyle: TextStyle(color: text2Color, fontSize: 13),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: surfaceBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: surface2, contentTextStyle: TextStyle(color: textColor, fontSize: 12),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(8))),
      behavior: SnackBarBehavior.floating,
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primaryColor : text3Color),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? border2Color : surface2),
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? primaryColor : surface2),
      checkColor: WidgetStateProperty.all(onPrimary),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: surface2, labelStyle: TextStyle(color: text2Color, fontSize: 11),
      side: BorderSide(color: borderColor),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    popupMenuTheme: PopupMenuThemeData(color: surface2, textStyle: TextStyle(color: textColor, fontSize: 13)),
  );
}
