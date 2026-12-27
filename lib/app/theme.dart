import 'dart:io';

import 'package:flutter/material.dart';

/// 1:1 复刻现有 AeroBox (Color.kt) 的 Material 3 深浅色板，
/// 并针对 Windows / macOS / Linux 优化中文字体栈与卡片精细描边，保证 6 端统一高级感。
class LkzTheme {
  // ── Dark 配色（截图主视觉） ──
  static const darkPrimary = Color(0xFFAEC6FF);
  static const darkOnPrimary = Color(0xFF002F66);
  static const darkSecondary = Color(0xFFBBC7DB);
  static const darkOnSecondary = Color(0xFF263141);
  static const darkError = Color(0xFFFFB4AB);
  static const darkOnError = Color(0xFF690005);
  static const darkBackground = Color(0xFF111418);
  static const darkSurface = Color(0xFF111418);
  static const darkSurfaceContainerLow = Color(0xFF1A1C20);
  static const darkSurfaceContainerHigh = Color(0xFF22252B);
  static const darkOnSurface = Color(0xFFE2E2E9);
  static const darkOnSurfaceVariant = Color(0xFFC3C6CF);
  static const darkOutline = Color(0xFF8D9199);
  static const darkSecondaryContainer = Color(0xFF3E4759);
  static const darkTertiaryContainer = Color(0xFF5B3F5B);

  // ── Light 配色 ──
  static const lightPrimary = Color(0xFF385E9D);
  static const lightOnPrimary = Color(0xFFFFFFFF);
  static const lightSecondary = Color(0xFF565E71);
  static const lightOnSecondary = Color(0xFFFFFFFF);
  static const lightError = Color(0xFFBA1A1A);
  static const lightOnError = Color(0xFFFFFFFF);
  static const lightBackground = Color(0xFFF9F9FF);
  static const lightSurface = Color(0xFFF9F9FF);
  static const lightSurfaceContainerLow = Color(0xFFF3F3FA);
  static const lightSurfaceContainerHigh = Color(0xFFE9EBF5);
  static const lightOnSurface = Color(0xFF1A1C20);
  static const lightOnSurfaceVariant = Color(0xFF44474F);
  static const lightOutline = Color(0xFF74777F);
  static const lightSecondaryContainer = Color(0xFFDAE2F9);
  static const lightTertiaryContainer = Color(0xFFFFD8E8);

  /// 平台清晰中文字体栈：消除 Windows 默认无衬线字体渲染发虚问题。
  static String? get _fontFamily {
    try {
      if (Platform.isWindows) return 'Microsoft YaHei UI';
      if (Platform.isMacOS) return 'PingFang SC';
    } catch (_) {}
    return null;
  }

  static const List<String> _fontFallback = [
    'Microsoft YaHei UI',
    'PingFang SC',
    'Noto Sans CJK SC',
    'Segoe UI',
    'sans-serif',
  ];

  static ThemeData darkTheme({Color? dynamicSeed}) {
    if (dynamicSeed != null) {
      final dyn = ColorScheme.fromSeed(
        seedColor: dynamicSeed,
        brightness: Brightness.dark,
        surface: darkSurface,
      );
      return _buildTheme(dyn.copyWith(
        surfaceContainerLow: darkSurfaceContainerLow,
        surfaceContainerHigh: darkSurfaceContainerHigh,
      ));
    }
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: darkPrimary,
      onPrimary: darkOnPrimary,
      secondary: darkSecondary,
      onSecondary: darkOnSecondary,
      secondaryContainer: darkSecondaryContainer,
      onSecondaryContainer: darkOnSurface,
      tertiaryContainer: darkTertiaryContainer,
      error: darkError,
      onError: darkOnError,
      surface: darkSurface,
      onSurface: darkOnSurface,
      onSurfaceVariant: darkOnSurfaceVariant,
      outline: darkOutline,
      surfaceContainerLow: darkSurfaceContainerLow,
      surfaceContainerHigh: darkSurfaceContainerHigh,
    );
    return _buildTheme(scheme);
  }

  static ThemeData lightTheme({Color? dynamicSeed}) {
    if (dynamicSeed != null) {
      final dyn = ColorScheme.fromSeed(
        seedColor: dynamicSeed,
        brightness: Brightness.light,
      );
      return _buildTheme(dyn);
    }
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: lightPrimary,
      onPrimary: lightOnPrimary,
      secondary: lightSecondary,
      onSecondary: lightOnSecondary,
      secondaryContainer: lightSecondaryContainer,
      onSecondaryContainer: lightOnSurface,
      tertiaryContainer: lightTertiaryContainer,
      error: lightError,
      onError: lightOnError,
      surface: lightSurface,
      onSurface: lightOnSurface,
      onSurfaceVariant: lightOnSurfaceVariant,
      outline: lightOutline,
      surfaceContainerLow: lightSurfaceContainerLow,
      surfaceContainerHigh: lightSurfaceContainerHigh,
    );
    return _buildTheme(scheme);
  }

  static ThemeData _buildTheme(ColorScheme scheme) {
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: _fontFamily,
      fontFamilyFallback: _fontFallback,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.secondaryContainer,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
          );
        }),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.onPrimary;
          }
          return scheme.outline;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return scheme.primary;
          }
          return scheme.surfaceContainerHigh;
        }),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
      ),
    );
    return base;
  }
}
