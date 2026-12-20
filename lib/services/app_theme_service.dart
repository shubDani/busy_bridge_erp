import 'package:flutter/material.dart';

/// Unified modern visual theme used across BusyBridge ERP:
/// Luminous Frosted Liquid Glass (macOS Sequoia / visionOS-inspired high-contrast light glass).
enum AppVisualMode {
  appleGlass,
}

extension AppVisualModeExtension on AppVisualMode {
  String get displayName => 'Apple Glass';
  String get shortName => 'Glass';
  String get description =>
      'Modern Frosted Liquid Glass with high-contrast slate typography and specular card highlights.';
  IconData get icon => Icons.auto_awesome;

  Color get tabSelectedColor => const Color(0xFF007AFF);
  Color get tabSelectedTextColor => Colors.white;
  Color get tabIndicatorColor => const Color(0xFF007AFF);
  Color get tabSelectedSoftColor => const Color(0xFF007AFF).withValues(alpha: 0.16);
}

class AppThemeService {
  static final AppThemeService _instance = AppThemeService._internal();
  factory AppThemeService() => _instance;
  AppThemeService._internal();

  final ValueNotifier<AppVisualMode> modeNotifier =
      ValueNotifier<AppVisualMode>(AppVisualMode.appleGlass);

  AppVisualMode get currentMode => AppVisualMode.appleGlass;
  bool get isNormal => false;
  bool get isDark => false;
  bool get isGlass => true;

  Future<void> init() async {}

  Future<void> setMode(AppVisualMode mode) async {}

  Future<void> cycleNextMode() async {}

  ThemeData get currentTheme => glassTheme;

  /// Unified Flagship Modern Apple Glass Theme
  ThemeData get glassTheme {
    const primaryInk = Color(0xFF0F172A);
    const secondaryInk = Color(0xFF64748B);
    const accentBlue = Color(0xFF007AFF);
    const accentIndigo = Color(0xFF5856D6);
    const canvasBg = Color(0xFFEDF2F9);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: canvasBg,
      cardColor: Colors.white.withValues(alpha: 0.82),
      canvasColor: canvasBg,
      dividerColor: const Color(0xFFCBD5E1).withValues(alpha: 0.65),
      dividerTheme: DividerThemeData(
        color: const Color(0xFFCBD5E1).withValues(alpha: 0.65),
        thickness: 1,
        space: 1,
      ),
      textTheme: _textTheme(primaryInk, secondaryInk),
      colorScheme: ColorScheme.fromSeed(
        seedColor: accentBlue,
        primary: accentBlue,
        secondary: accentIndigo,
        surface: Colors.white.withValues(alpha: 0.88),
        surfaceContainerHighest: Colors.white.withValues(alpha: 0.68),
        outline: const Color(0xFFCBD5E1),
        brightness: Brightness.light,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white.withValues(alpha: 0.80),
        foregroundColor: primaryInk,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: primaryInk,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.82),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.72), width: 1.0),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.75), width: 1.2),
        ),
        backgroundColor: Colors.white.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.72),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: const Color(0xFFCBD5E1).withValues(alpha: 0.65), width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: const Color(0xFFCBD5E1).withValues(alpha: 0.65), width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: accentBlue, width: 1.5),
        ),
        hintStyle: const TextStyle(color: secondaryInk, fontSize: 13),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: accentBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          backgroundColor: accentBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          foregroundColor: primaryInk,
          side: const BorderSide(color: Color(0xFFCBD5E1), width: 1),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(secondaryInk.withValues(alpha: 0.4)),
        radius: const Radius.circular(100),
        thickness: WidgetStateProperty.all(5),
        interactive: true,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: primaryInk.withValues(alpha: 0.94),
          borderRadius: BorderRadius.circular(8),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.14),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        textStyle: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.2,
        ),
      ),
      tabBarTheme: const TabBarThemeData(
        indicatorColor: accentBlue,
        labelColor: accentBlue,
        unselectedLabelColor: secondaryInk,
        indicatorSize: TabBarIndicatorSize.tab,
        labelStyle: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        unselectedLabelStyle: TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.80),
        elevation: 0,
        indicatorColor: accentBlue.withValues(alpha: 0.16),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const IconThemeData(color: accentBlue);
          }
          return const IconThemeData(color: secondaryInk);
        }),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return const TextStyle(color: accentBlue, fontWeight: FontWeight.bold, fontSize: 11);
          }
          return const TextStyle(color: secondaryInk, fontSize: 11);
        }),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.80),
        elevation: 0,
        indicatorColor: accentBlue,
        selectedIconTheme: const IconThemeData(color: Colors.white),
        unselectedIconTheme: const IconThemeData(color: secondaryInk),
        selectedLabelTextStyle: const TextStyle(color: accentBlue, fontWeight: FontWeight.bold, fontSize: 11),
        unselectedLabelTextStyle: const TextStyle(color: secondaryInk, fontSize: 10),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return accentBlue;
            return null;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return Colors.white;
            return primaryInk;
          }),
        ),
      ),
    );
  }

  // =========================================================================
  // UNIFIED COLOR ACCESSORS
  // =========================================================================

  Color get primaryTextColor => const Color(0xFF0F172A);
  Color get secondaryTextColor => const Color(0xFF64748B);
  Color get pageBackgroundColor => Colors.transparent;
  Color get headerBackgroundColor => Colors.white.withValues(alpha: 0.80);
  Color get sidebarBackgroundColor => Colors.white.withValues(alpha: 0.72);
  Color get cardBackgroundColor => Colors.white.withValues(alpha: 0.82);
  Color get borderColor => const Color(0xFFCBD5E1).withValues(alpha: 0.70);
  Color get inputFillColor => Colors.white.withValues(alpha: 0.72);
  Color get accentColor => const Color(0xFF007AFF);

  Color get tabSelectedColor => currentMode.tabSelectedColor;
  Color get tabSelectedTextColor => currentMode.tabSelectedTextColor;
  Color get tabIndicatorColor => currentMode.tabIndicatorColor;
  Color get tabSelectedSoftColor => currentMode.tabSelectedSoftColor;

  static TextTheme _textTheme(Color primary, Color secondary) {
    return TextTheme(
      displayLarge: TextStyle(color: primary, fontWeight: FontWeight.bold),
      displayMedium: TextStyle(color: primary, fontWeight: FontWeight.bold),
      displaySmall: TextStyle(color: primary, fontWeight: FontWeight.bold),
      headlineLarge: TextStyle(color: primary, fontWeight: FontWeight.bold),
      headlineMedium: TextStyle(color: primary, fontWeight: FontWeight.w600),
      headlineSmall: TextStyle(color: primary, fontWeight: FontWeight.w600),
      titleLarge: TextStyle(color: primary, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(color: primary, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(color: primary, fontWeight: FontWeight.w500),
      bodyLarge: TextStyle(color: primary),
      bodyMedium: TextStyle(color: primary),
      bodySmall: TextStyle(color: secondary),
      labelLarge: TextStyle(color: primary, fontWeight: FontWeight.w600),
      labelMedium: TextStyle(color: secondary),
      labelSmall: TextStyle(color: secondary),
    );
  }
}
