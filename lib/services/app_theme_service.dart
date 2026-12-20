import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// The 6 distinct visual experience modes supported by BusyBridge ERP:
/// 1. [normal]       - Clean, solid Apple Light mode (high contrast for bright day/warehouse use).
/// 2. [dark]         - Sleek Apple Pro Dark mode (deep space-gray/black for low-light & night work).
/// 3. [appleGlass]   - Modern macOS Sequoia / visionOS Frosted Liquid Glass with specular highlights.
/// 4. [emeraldPine]  - Deep Forest Emerald & Sage green theme (#051F20, #0B2B26, #163832, #235347, #8EB69B, #DAF1DE).
/// 5. [midnightNavy] - Arctic Midnight Slate & Steel blue theme (#06141B, #11212D, #253745, #4A5C6A, #9BA8AB, #CCD0CF).
/// 6. [roseDusk]     - Warm Plum Mauve & Linen Rose theme (#3E3239, #6B5560, #9E8189, #C7A9A3, #E8D2C4, #F7EFE7).
enum AppVisualMode {
  normal,
  dark,
  appleGlass,
  emeraldPine,
  midnightNavy,
  roseDusk,
}

extension AppVisualModeExtension on AppVisualMode {
  String get displayName {
    switch (this) {
      case AppVisualMode.normal:
        return 'Normal (Light)';
      case AppVisualMode.dark:
        return 'Pro Dark';
      case AppVisualMode.appleGlass:
        return 'Apple Glass';
      case AppVisualMode.emeraldPine:
        return 'Emerald Pine';
      case AppVisualMode.midnightNavy:
        return 'Midnight Slate';
      case AppVisualMode.roseDusk:
        return 'Rose Dusk';
    }
  }

  String get shortName {
    switch (this) {
      case AppVisualMode.normal:
        return 'Light';
      case AppVisualMode.dark:
        return 'Dark';
      case AppVisualMode.appleGlass:
        return 'Glass';
      case AppVisualMode.emeraldPine:
        return 'Emerald';
      case AppVisualMode.midnightNavy:
        return 'Midnight';
      case AppVisualMode.roseDusk:
        return 'Rose';
    }
  }

  String get description {
    switch (this) {
      case AppVisualMode.normal:
        return 'Solid high-contrast Apple Light theme. Best for bright warehouse and daytime.';
      case AppVisualMode.dark:
        return 'Deep Apple Pro Dark theme. Best for night shifts, low light, and OLED displays.';
      case AppVisualMode.appleGlass:
        return 'macOS Sequoia Frosted Liquid Glass with translucent chrome & specular highlights.';
      case AppVisualMode.emeraldPine:
        return 'Deep Forest Emerald & Sage green theme for focused warehouse and back-office operations.';
      case AppVisualMode.midnightNavy:
        return 'Arctic Midnight Slate & Steel blue theme for sleek low-fatigue night usage.';
      case AppVisualMode.roseDusk:
        return 'Warm Plum Mauve & Linen Rose theme for soft elegance and contrast.';
    }
  }

  IconData get icon {
    switch (this) {
      case AppVisualMode.normal:
        return Icons.wb_sunny_rounded;
      case AppVisualMode.dark:
        return Icons.nightlight_round;
      case AppVisualMode.appleGlass:
        return Icons.auto_awesome;
      case AppVisualMode.emeraldPine:
        return Icons.park_rounded;
      case AppVisualMode.midnightNavy:
        return Icons.waves_rounded;
      case AppVisualMode.roseDusk:
        return Icons.spa_rounded;
    }
  }

  /// 6-stop palette preview colors matching the exact theme specs
  List<Color> get paletteColors {
    switch (this) {
      case AppVisualMode.normal:
        return const [
          Color(0xFFF5F5F7),
          Color(0xFFFFFFFF),
          Color(0xFFE5E5EA),
          Color(0xFF007AFF),
          Color(0xFF5856D6),
          Color(0xFF1D1D1F),
        ];
      case AppVisualMode.dark:
        return const [
          Color(0xFF0E0E10),
          Color(0xFF161618),
          Color(0xFF1C1C1E),
          Color(0xFF2C2C2E),
          Color(0xFF0A84FF),
          Color(0xFFF5F5F7),
        ];
      case AppVisualMode.appleGlass:
        return const [
          Color(0xFFEDF2F9),
          Color(0xFFEBF1F9),
          Color(0xFFFFFFFF),
          Color(0xFF007AFF),
          Color(0xFF5856D6),
          Color(0xFF1D1D1F),
        ];
      case AppVisualMode.emeraldPine:
        return const [
          Color(0xFF051F20),
          Color(0xFF0B2B26),
          Color(0xFF163832),
          Color(0xFF235347),
          Color(0xFF8EB69B),
          Color(0xFFDAF1DE),
        ];
      case AppVisualMode.midnightNavy:
        return const [
          Color(0xFF06141B),
          Color(0xFF11212D),
          Color(0xFF253745),
          Color(0xFF4A5C6A),
          Color(0xFF9BA8AB),
          Color(0xFFCCD0CF),
        ];
      case AppVisualMode.roseDusk:
        return const [
          Color(0xFF3E3239),
          Color(0xFF6B5560),
          Color(0xFF9E8189),
          Color(0xFFC7A9A3),
          Color(0xFFE8D2C4),
          Color(0xFFF7EFE7),
        ];
    }
  }

  Color get previewCardColor {
    switch (this) {
      case AppVisualMode.normal:
        return Colors.white;
      case AppVisualMode.dark:
        return const Color(0xFF1C1C1E);
      case AppVisualMode.appleGlass:
        return const Color(0xFF1A233A);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF0B2B26);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF11212D);
      case AppVisualMode.roseDusk:
        return const Color(0xFF504049);
    }
  }

  Color get previewBorderColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFFE5E5EA);
      case AppVisualMode.dark:
        return const Color(0xFF38383A);
      case AppVisualMode.appleGlass:
        return const Color(0xFF5856D6).withValues(alpha: 0.5);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF235347);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF4A5C6A);
      case AppVisualMode.roseDusk:
        return const Color(0xFF9E8189);
    }
  }

  Color get previewTextColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFF1D1D1F);
      case AppVisualMode.dark:
        return const Color(0xFFF5F5F7);
      case AppVisualMode.appleGlass:
        return Colors.white;
      case AppVisualMode.emeraldPine:
        return const Color(0xFFDAF1DE);
      case AppVisualMode.midnightNavy:
        return const Color(0xFFCCD0CF);
      case AppVisualMode.roseDusk:
        return const Color(0xFFF7EFE7);
    }
  }

  Color get previewAccentColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFF007AFF);
      case AppVisualMode.dark:
        return const Color(0xFF0A84FF);
      case AppVisualMode.appleGlass:
        return const Color(0xFF38BDF8);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF8EB69B);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF9BA8AB);
      case AppVisualMode.roseDusk:
        return const Color(0xFFC7A9A3);
    }
  }

  /// Active tab/item background fill color for navigation, sidebars, and segmented tabs
  Color get tabSelectedColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFF007AFF);
      case AppVisualMode.dark:
        return const Color(0xFF0A84FF);
      case AppVisualMode.appleGlass:
        return const Color(0xFF007AFF);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF235347);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF253745);
      case AppVisualMode.roseDusk:
        return const Color(0xFF6B5560);
    }
  }

  /// Active tab text and icon color for high contrast against [tabSelectedColor]
  Color get tabSelectedTextColor {
    switch (this) {
      case AppVisualMode.normal:
      case AppVisualMode.dark:
      case AppVisualMode.appleGlass:
        return Colors.white;
      case AppVisualMode.emeraldPine:
        return const Color(0xFFDAF1DE);
      case AppVisualMode.midnightNavy:
        return const Color(0xFFCCD0CF);
      case AppVisualMode.roseDusk:
        return const Color(0xFFF7EFE7);
    }
  }

  /// Indicator / highlight accent for tab bars, bottom nav bars, and active badges
  Color get tabIndicatorColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFF007AFF);
      case AppVisualMode.dark:
        return const Color(0xFF0A84FF);
      case AppVisualMode.appleGlass:
        return const Color(0xFF007AFF);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF8EB69B);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF9BA8AB);
      case AppVisualMode.roseDusk:
        return const Color(0xFFC7A9A3);
    }
  }

  /// Soft translucent background for tab hover, unselected pills, or navigation indicator pills
  Color get tabSelectedSoftColor {
    switch (this) {
      case AppVisualMode.normal:
        return const Color(0xFF007AFF).withValues(alpha: 0.16);
      case AppVisualMode.dark:
        return const Color(0xFF0A84FF).withValues(alpha: 0.22);
      case AppVisualMode.appleGlass:
        return const Color(0xFF007AFF).withValues(alpha: 0.16);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF8EB69B).withValues(alpha: 0.22);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF9BA8AB).withValues(alpha: 0.22);
      case AppVisualMode.roseDusk:
        return const Color(0xFFC7A9A3).withValues(alpha: 0.22);
    }
  }
}

class AppThemeService {
  static final AppThemeService _instance = AppThemeService._internal();
  factory AppThemeService() => _instance;
  AppThemeService._internal();

  static const String _configFileName = 'app_theme_config.json';

  AppVisualMode _currentMode = AppVisualMode.appleGlass; // Flagship default
  bool _initialized = false;

  final ValueNotifier<AppVisualMode> modeNotifier =
      ValueNotifier<AppVisualMode>(AppVisualMode.appleGlass);

  AppVisualMode get currentMode => _currentMode;
  bool get isNormal => _currentMode == AppVisualMode.normal;
  bool get isDark =>
      _currentMode == AppVisualMode.dark ||
      _currentMode == AppVisualMode.emeraldPine ||
      _currentMode == AppVisualMode.midnightNavy ||
      _currentMode == AppVisualMode.roseDusk;
  bool get isStandardDark => _currentMode == AppVisualMode.dark;
  bool get isGlass => _currentMode == AppVisualMode.appleGlass;
  bool get isEmerald => _currentMode == AppVisualMode.emeraldPine;
  bool get isNavy => _currentMode == AppVisualMode.midnightNavy;
  bool get isRose => _currentMode == AppVisualMode.roseDusk;

  Future<void> init() async {
    if (_initialized) return;
    try {
      File? foundFile;

      // 1. Try Documents directory
      try {
        final dir = await getApplicationDocumentsDirectory();
        final docFile = File('${dir.path}/$_configFileName');
        if (await docFile.exists()) {
          foundFile = docFile;
        }
      } catch (_) {}

      // 2. Try current working directory fallback
      if (foundFile == null) {
        try {
          final localFile = File('${Directory.current.path}/$_configFileName');
          if (await localFile.exists()) {
            foundFile = localFile;
          }
        } catch (_) {}
      }

      if (foundFile != null) {
        final content = await foundFile.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        final modeStr = map['visualMode']?.toString() ?? 'appleGlass';
        _currentMode = _parseMode(modeStr);
        modeNotifier.value = _currentMode;
      }
    } catch (e) {
      debugPrint('AppThemeService init notice: $e');
    } finally {
      _initialized = true;
    }
  }

  AppVisualMode _parseMode(String value) {
    switch (value) {
      case 'normal':
      case 'light':
        return AppVisualMode.normal;
      case 'dark':
        return AppVisualMode.dark;
      case 'appleGlass':
      case 'glass':
        return AppVisualMode.appleGlass;
      case 'emeraldPine':
      case 'emerald':
      case 'pine':
        return AppVisualMode.emeraldPine;
      case 'midnightNavy':
      case 'midnight':
      case 'navy':
        return AppVisualMode.midnightNavy;
      case 'roseDusk':
      case 'rose':
      case 'dusk':
        return AppVisualMode.roseDusk;
      default:
        return AppVisualMode.appleGlass;
    }
  }

  Future<void> setMode(AppVisualMode mode) async {
    if (_currentMode == mode) return;
    _currentMode = mode;
    modeNotifier.value = mode;
    await _saveConfig();
  }

  Future<void> cycleNextMode() async {
    const modes = AppVisualMode.values;
    final nextIndex = (modes.indexOf(_currentMode) + 1) % modes.length;
    await setMode(modes[nextIndex]);
  }

  Future<void> _saveConfig() async {
    final data = {
      'visualMode': _currentMode.name,
      'updatedAt': DateTime.now().toIso8601String(),
    };
    final jsonStr = jsonEncode(data);

    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$_configFileName');
      await file.writeAsString(jsonStr, flush: true);
    } catch (_) {}

    try {
      final localFile = File('${Directory.current.path}/$_configFileName');
      await localFile.writeAsString(jsonStr, flush: true);
    } catch (_) {}
  }

  // =========================================================================
  // THEME DATA DEFINITIONS
  // =========================================================================

  ThemeData get currentTheme {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return lightTheme;
      case AppVisualMode.dark:
        return darkTheme;
      case AppVisualMode.appleGlass:
        return glassTheme;
      case AppVisualMode.emeraldPine:
        return emeraldTheme;
      case AppVisualMode.midnightNavy:
        return navyTheme;
      case AppVisualMode.roseDusk:
        return roseTheme;
    }
  }

  /// 1. NORMAL (APPLE CLEAN LIGHT) THEME
  ThemeData get lightTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF5F5F7), // Apple System Grouped Canvas
      cardColor: Colors.white,
      canvasColor: const Color(0xFFF5F5F7),
      dividerColor: const Color(0xFFE5E5EA),
      dividerTheme: _dividerTheme(const Color(0xFFE5E5EA)),
      textTheme: _textTheme(const Color(0xFF1D1D1F), const Color(0xFF8E8E93)),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF007AFF),
        primary: const Color(0xFF007AFF),
        secondary: const Color(0xFF5856D6),
        surface: Colors.white,
        surfaceContainerHighest: const Color(0xFFF2F2F7),
        outline: const Color(0xFFE5E5EA),
        brightness: Brightness.light,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.white,
        foregroundColor: Color(0xFF1D1D1F),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xFF1D1D1F),
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFFE5E5EA), width: 0.8),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFFE5E5EA), width: 0.8),
        ),
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF2F2F7),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFFE5E5EA), width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF007AFF), width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF8E8E93), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(const Color(0xFF007AFF), Colors.white),
      filledButtonTheme: _filledButtonTheme(const Color(0xFF007AFF), Colors.white),
      outlinedButtonTheme: _outlinedButtonTheme(const Color(0xFF1D1D1F), const Color(0xFFD1D1D6)),
      scrollbarTheme: _scrollbarTheme(const Color(0xFF8E8E93)),
      tooltipTheme: _tooltipTheme(const Color(0xFF1D1D1F), Colors.white),
      tabBarTheme: _tabBarTheme(const Color(0xFF007AFF), const Color(0xFF007AFF), const Color(0xFF8E8E93)),
      navigationBarTheme: _navigationBarTheme(Colors.white, const Color(0xFF007AFF).withValues(alpha: 0.16), const Color(0xFF007AFF), const Color(0xFF8E8E93)),
      navigationRailTheme: _navigationRailTheme(const Color(0xFFFBFBFD), const Color(0xFF007AFF), Colors.white, const Color(0xFF8E8E93)),
      segmentedButtonTheme: _segmentedButtonTheme(const Color(0xFF007AFF), Colors.white, const Color(0xFF1D1D1F)),
    );
  }

  /// 2. DARK (APPLE PRO DARK) THEME
  ThemeData get darkTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0E0E10), // Apple OLED Deep Space Black
      cardColor: const Color(0xFF1C1C1E),
      canvasColor: const Color(0xFF0E0E10),
      dividerColor: const Color(0xFF38383A),
      dividerTheme: _dividerTheme(const Color(0xFF38383A)),
      textTheme: _textTheme(const Color(0xFFF5F5F7), const Color(0xFF98989D)),
      colorScheme: const ColorScheme(
        brightness: Brightness.dark,
        primary: Color(0xFF0A84FF), // Apple Dark Mode Blue
        onPrimary: Colors.white,
        secondary: Color(0xFF5E5CE6), // Apple Indigo Dark
        onSecondary: Colors.white,
        error: Color(0xFFFF453A),
        onError: Colors.white,
        surface: Color(0xFF1C1C1E), // Apple System Card Dark
        onSurface: Color(0xFFF5F5F7),
        surfaceContainerHighest: Color(0xFF2C2C2E),
        outline: Color(0xFF38383A),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF161618),
        foregroundColor: Color(0xFFF5F5F7),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: Color(0xFFF5F5F7),
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF1C1C1E),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: Color(0xFF38383A), width: 0.8),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: Color(0xFF38383A), width: 0.8),
        ),
        backgroundColor: const Color(0xFF1C1C1E),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF2C2C2E),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF38383A), width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF0A84FF), width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF98989D), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(const Color(0xFF0A84FF), Colors.white),
      filledButtonTheme: _filledButtonTheme(const Color(0xFF0A84FF), Colors.white),
      outlinedButtonTheme: _outlinedButtonTheme(const Color(0xFFF5F5F7), const Color(0xFF48484A)),
      scrollbarTheme: _scrollbarTheme(const Color(0xFF636366)),
      tooltipTheme: _tooltipTheme(const Color(0xFF2C2C2E), Colors.white),
      tabBarTheme: _tabBarTheme(const Color(0xFF0A84FF), const Color(0xFF0A84FF), const Color(0xFF8E8E93)),
      navigationBarTheme: _navigationBarTheme(const Color(0xFF161618), const Color(0xFF0A84FF).withValues(alpha: 0.22), const Color(0xFF0A84FF), const Color(0xFF8E8E93)),
      navigationRailTheme: _navigationRailTheme(const Color(0xFF161618), const Color(0xFF0A84FF), Colors.white, const Color(0xFF8E8E93)),
      segmentedButtonTheme: _segmentedButtonTheme(const Color(0xFF0A84FF), Colors.white, const Color(0xFFF5F5F7)),
    );
  }

  /// 3. APPLE GLASS (FROSTED LIQUID GLASS VIBRANCY) THEME
  ThemeData get glassTheme {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFEDF2F9), // Ambient Light Canvas for glass refraction
      cardColor: Colors.white.withValues(alpha: 0.78),
      canvasColor: const Color(0xFFEDF2F9),
      dividerColor: Colors.white.withValues(alpha: 0.55),
      dividerTheme: _dividerTheme(Colors.white.withValues(alpha: 0.55)),
      textTheme: _textTheme(const Color(0xFF1D1D1F), const Color(0xFF8E8E93)),
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF007AFF),
        primary: const Color(0xFF007AFF),
        secondary: const Color(0xFF5856D6),
        surface: Colors.white.withValues(alpha: 0.85),
        surfaceContainerHighest: Colors.white.withValues(alpha: 0.65),
        outline: Colors.white.withValues(alpha: 0.6),
        brightness: Brightness.light,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white.withValues(alpha: 0.75),
        foregroundColor: const Color(0xFF1D1D1F),
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          color: Color(0xFF1D1D1F),
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.78),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.6), width: 1.0),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.7), width: 1.2),
        ),
        backgroundColor: Colors.white.withValues(alpha: 0.92),
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.65),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.5), width: 0.8),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.5), width: 0.8),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFF007AFF), width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF8E8E93), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(const Color(0xFF007AFF), Colors.white),
      filledButtonTheme: _filledButtonTheme(const Color(0xFF007AFF), Colors.white),
      outlinedButtonTheme: _outlinedButtonTheme(const Color(0xFF1D1D1F), Colors.white.withValues(alpha: 0.7)),
      scrollbarTheme: _scrollbarTheme(const Color(0xFF8E8E93)),
      tooltipTheme: _tooltipTheme(const Color(0xFF1D1D1F).withValues(alpha: 0.92), Colors.white),
      tabBarTheme: _tabBarTheme(const Color(0xFF007AFF), const Color(0xFF007AFF), const Color(0xFF8E8E93)),
      navigationBarTheme: _navigationBarTheme(Colors.white.withValues(alpha: 0.75), const Color(0xFF007AFF).withValues(alpha: 0.16), const Color(0xFF007AFF), const Color(0xFF8E8E93)),
      navigationRailTheme: _navigationRailTheme(Colors.white.withValues(alpha: 0.75), const Color(0xFF007AFF), Colors.white, const Color(0xFF8E8E93)),
      segmentedButtonTheme: _segmentedButtonTheme(const Color(0xFF007AFF), Colors.white, const Color(0xFF1D1D1F)),
    );
  }

  /// 4. EMERALD PINE (DEEP FOREST GREEN) THEME
  ThemeData get emeraldTheme {
    const bg = Color(0xFF051F20);
    const surface = Color(0xFF0B2B26);
    const container = Color(0xFF163832);
    const border = Color(0xFF235347);
    const accent = Color(0xFF8EB69B);
    const textPrimary = Color(0xFFDAF1DE);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      cardColor: surface,
      canvasColor: bg,
      dividerColor: border,
      dividerTheme: _dividerTheme(border),
      textTheme: _textTheme(textPrimary, accent),
      colorScheme: const ColorScheme(
        brightness: Brightness.dark,
        primary: accent,
        onPrimary: Color(0xFF051F20),
        secondary: Color(0xFF235347),
        onSecondary: textPrimary,
        error: Color(0xFFFF453A),
        onError: Colors.white,
        surface: surface,
        onSurface: textPrimary,
        surfaceContainerHighest: container,
        outline: border,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: border, width: 0.9),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: border, width: 0.9),
        ),
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: container,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border, width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: accent, width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF5B8A6E), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(accent, const Color(0xFF051F20)),
      filledButtonTheme: _filledButtonTheme(accent, const Color(0xFF051F20)),
      outlinedButtonTheme: _outlinedButtonTheme(textPrimary, border),
      scrollbarTheme: _scrollbarTheme(accent),
      tooltipTheme: _tooltipTheme(container, textPrimary),
      tabBarTheme: _tabBarTheme(accent, accent, const Color(0xFF5B8A6E)),
      navigationBarTheme: _navigationBarTheme(surface, accent.withValues(alpha: 0.22), accent, const Color(0xFF5B8A6E)),
      navigationRailTheme: _navigationRailTheme(surface, accent, const Color(0xFF051F20), const Color(0xFF5B8A6E)),
      segmentedButtonTheme: _segmentedButtonTheme(border, textPrimary, const Color(0xFF5B8A6E)),
    );
  }

  /// 5. MIDNIGHT SLATE (ARCTIC NAVY & STEEL BLUE) THEME
  ThemeData get navyTheme {
    const bg = Color(0xFF06141B);
    const surface = Color(0xFF11212D);
    const container = Color(0xFF253745);
    const border = Color(0xFF4A5C6A);
    const accent = Color(0xFF9BA8AB);
    const textPrimary = Color(0xFFCCD0CF);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      cardColor: surface,
      canvasColor: bg,
      dividerColor: border,
      dividerTheme: _dividerTheme(border),
      textTheme: _textTheme(textPrimary, accent),
      colorScheme: const ColorScheme(
        brightness: Brightness.dark,
        primary: accent,
        onPrimary: Color(0xFF06141B),
        secondary: border,
        onSecondary: textPrimary,
        error: Color(0xFFFF453A),
        onError: Colors.white,
        surface: surface,
        onSurface: textPrimary,
        surfaceContainerHighest: container,
        outline: border,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: border, width: 0.9),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: border, width: 0.9),
        ),
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: container,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: border, width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: accent, width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFF6B7E8C), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(accent, const Color(0xFF06141B)),
      filledButtonTheme: _filledButtonTheme(accent, const Color(0xFF06141B)),
      outlinedButtonTheme: _outlinedButtonTheme(textPrimary, border),
      scrollbarTheme: _scrollbarTheme(accent),
      tooltipTheme: _tooltipTheme(container, textPrimary),
      tabBarTheme: _tabBarTheme(accent, accent, const Color(0xFF6B7E8C)),
      navigationBarTheme: _navigationBarTheme(surface, accent.withValues(alpha: 0.22), accent, const Color(0xFF6B7E8C)),
      navigationRailTheme: _navigationRailTheme(surface, accent, const Color(0xFF06141B), const Color(0xFF6B7E8C)),
      segmentedButtonTheme: _segmentedButtonTheme(container, textPrimary, const Color(0xFF6B7E8C)),
    );
  }

  /// 6. ROSE DUSK (PLUM MAUVE & LINEN ROSE) THEME
  ThemeData get roseTheme {
    const bg = Color(0xFF3E3239);
    const surface = Color(0xFF504049);
    const container = Color(0xFF6B5560);
    const border = Color(0xFF9E8189);
    const accent = Color(0xFFC7A9A3);
    const textPrimary = Color(0xFFF7EFE7);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bg,
      cardColor: surface,
      canvasColor: bg,
      dividerColor: border,
      dividerTheme: _dividerTheme(border),
      textTheme: _textTheme(textPrimary, accent),
      colorScheme: const ColorScheme(
        brightness: Brightness.dark,
        primary: accent,
        onPrimary: Color(0xFF3E3239),
        secondary: container,
        onSecondary: textPrimary,
        error: Color(0xFFFF453A),
        onError: Colors.white,
        surface: surface,
        onSurface: textPrimary,
        surfaceContainerHighest: container,
        outline: border,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: surface,
        foregroundColor: textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
      ),
      cardTheme: CardThemeData(
        color: surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: border.withValues(alpha: 0.6), width: 0.9),
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: border.withValues(alpha: 0.6), width: 0.9),
        ),
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: container,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: border.withValues(alpha: 0.6), width: 0.9),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: accent, width: 1.5),
        ),
        hintStyle: const TextStyle(color: Color(0xFFBCA6AA), fontSize: 13),
      ),
      elevatedButtonTheme: _elevatedButtonTheme(accent, const Color(0xFF3E3239)),
      filledButtonTheme: _filledButtonTheme(accent, const Color(0xFF3E3239)),
      outlinedButtonTheme: _outlinedButtonTheme(textPrimary, border.withValues(alpha: 0.7)),
      scrollbarTheme: _scrollbarTheme(accent),
      tooltipTheme: _tooltipTheme(container, textPrimary),
      tabBarTheme: _tabBarTheme(accent, accent, const Color(0xFFBCA6AA)),
      navigationBarTheme: _navigationBarTheme(surface, accent.withValues(alpha: 0.22), accent, const Color(0xFFBCA6AA)),
      navigationRailTheme: _navigationRailTheme(surface, accent, const Color(0xFF3E3239), const Color(0xFFBCA6AA)),
      segmentedButtonTheme: _segmentedButtonTheme(container, textPrimary, const Color(0xFFBCA6AA)),
    );
  }

  // =========================================================================
  // COLOR ACCESSORS & HELPERS
  // =========================================================================

  Color get primaryTextColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFF1D1D1F);
      case AppVisualMode.dark:
        return const Color(0xFFF5F5F7);
      case AppVisualMode.appleGlass:
        return const Color(0xFF1D1D1F);
      case AppVisualMode.emeraldPine:
        return const Color(0xFFDAF1DE);
      case AppVisualMode.midnightNavy:
        return const Color(0xFFCCD0CF);
      case AppVisualMode.roseDusk:
        return const Color(0xFFF7EFE7);
    }
  }

  Color get secondaryTextColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFF8E8E93);
      case AppVisualMode.dark:
        return const Color(0xFF98989D);
      case AppVisualMode.appleGlass:
        return const Color(0xFF8E8E93);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF8EB69B);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF9BA8AB);
      case AppVisualMode.roseDusk:
        return const Color(0xFFE8D2C4);
    }
  }

  Color get pageBackgroundColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFFF5F5F7);
      case AppVisualMode.dark:
        return const Color(0xFF0E0E10);
      case AppVisualMode.appleGlass:
        return Colors.transparent;
      case AppVisualMode.emeraldPine:
        return const Color(0xFF051F20);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF06141B);
      case AppVisualMode.roseDusk:
        return const Color(0xFF3E3239);
    }
  }

  Color get headerBackgroundColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return Colors.white;
      case AppVisualMode.dark:
        return const Color(0xFF161618);
      case AppVisualMode.appleGlass:
        return Colors.white.withValues(alpha: 0.75);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF0B2B26);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF11212D);
      case AppVisualMode.roseDusk:
        return const Color(0xFF504049);
    }
  }

  Color get sidebarBackgroundColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFFFBFBFD);
      case AppVisualMode.dark:
        return const Color(0xFF161618);
      case AppVisualMode.appleGlass:
        return Colors.white.withValues(alpha: 0.68);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF0B2B26);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF11212D);
      case AppVisualMode.roseDusk:
        return const Color(0xFF504049);
    }
  }

  Color get cardBackgroundColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return Colors.white;
      case AppVisualMode.dark:
        return const Color(0xFF1C1C1E);
      case AppVisualMode.appleGlass:
        return Colors.white.withValues(alpha: 0.78);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF0B2B26);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF11212D);
      case AppVisualMode.roseDusk:
        return const Color(0xFF504049);
    }
  }

  Color get borderColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFFE5E5EA);
      case AppVisualMode.dark:
        return const Color(0xFF38383A);
      case AppVisualMode.appleGlass:
        return Colors.white.withValues(alpha: 0.55);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF235347);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF4A5C6A);
      case AppVisualMode.roseDusk:
        return const Color(0xFF9E8189).withValues(alpha: 0.5);
    }
  }

  Color get inputFillColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFFF2F2F7);
      case AppVisualMode.dark:
        return const Color(0xFF2C2C2E);
      case AppVisualMode.appleGlass:
        return Colors.white.withValues(alpha: 0.65);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF163832);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF253745);
      case AppVisualMode.roseDusk:
        return const Color(0xFF6B5560).withValues(alpha: 0.5);
    }
  }

  Color get accentColor {
    switch (_currentMode) {
      case AppVisualMode.normal:
        return const Color(0xFF007AFF);
      case AppVisualMode.dark:
        return const Color(0xFF0A84FF);
      case AppVisualMode.appleGlass:
        return const Color(0xFF007AFF);
      case AppVisualMode.emeraldPine:
        return const Color(0xFF8EB69B);
      case AppVisualMode.midnightNavy:
        return const Color(0xFF9BA8AB);
      case AppVisualMode.roseDusk:
        return const Color(0xFFC7A9A3);
    }
  }

  Color get tabSelectedColor => _currentMode.tabSelectedColor;
  Color get tabSelectedTextColor => _currentMode.tabSelectedTextColor;
  Color get tabIndicatorColor => _currentMode.tabIndicatorColor;
  Color get tabSelectedSoftColor => _currentMode.tabSelectedSoftColor;

  // Common divider and typography styles
  static DividerThemeData _dividerTheme(Color color) {
    return DividerThemeData(
      color: color,
      thickness: 1,
      space: 1,
    );
  }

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

  // Common button styles
  static ElevatedButtonThemeData _elevatedButtonTheme(Color bg, Color fg) {
    return ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: bg,
        foregroundColor: fg,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
      ),
    );
  }

  static FilledButtonThemeData _filledButtonTheme(Color bg, Color fg) {
    return FilledButtonThemeData(
      style: FilledButton.styleFrom(
        elevation: 0,
        backgroundColor: bg,
        foregroundColor: fg,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
      ),
    );
  }

  static OutlinedButtonThemeData _outlinedButtonTheme(Color fg, Color border) {
    return OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        foregroundColor: fg,
        side: BorderSide(color: border, width: 1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, letterSpacing: -0.2),
      ),
    );
  }

  static ScrollbarThemeData _scrollbarTheme(Color thumbColor) {
    return ScrollbarThemeData(
      thumbColor: WidgetStateProperty.all(thumbColor.withValues(alpha: 0.4)),
      radius: const Radius.circular(100),
      thickness: WidgetStateProperty.all(5),
      interactive: true,
    );
  }

  static TooltipThemeData _tooltipTheme(Color bg, Color fg) {
    return TooltipThemeData(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      textStyle: TextStyle(
        color: fg,
        fontSize: 12,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
      ),
    );
  }

  static TabBarThemeData _tabBarTheme(Color indicator, Color label, Color unselectedLabel) {
    return TabBarThemeData(
      indicatorColor: indicator,
      labelColor: label,
      unselectedLabelColor: unselectedLabel,
      indicatorSize: TabBarIndicatorSize.tab,
      labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      unselectedLabelStyle: const TextStyle(fontWeight: FontWeight.w500, fontSize: 13),
    );
  }

  static NavigationBarThemeData _navigationBarTheme(Color bg, Color indicator, Color activeIcon, Color inactiveIcon) {
    return NavigationBarThemeData(
      backgroundColor: bg,
      elevation: 0,
      indicatorColor: indicator,
      iconTheme: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return IconThemeData(color: activeIcon);
        }
        return IconThemeData(color: inactiveIcon);
      }),
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) {
          return TextStyle(color: activeIcon, fontWeight: FontWeight.bold, fontSize: 11);
        }
        return TextStyle(color: inactiveIcon, fontSize: 11);
      }),
    );
  }

  static NavigationRailThemeData _navigationRailTheme(Color bg, Color indicator, Color activeIcon, Color inactiveIcon) {
    return NavigationRailThemeData(
      backgroundColor: bg,
      elevation: 0,
      indicatorColor: indicator,
      selectedIconTheme: IconThemeData(color: activeIcon),
      unselectedIconTheme: IconThemeData(color: inactiveIcon),
      selectedLabelTextStyle: TextStyle(color: indicator, fontWeight: FontWeight.bold, fontSize: 11),
      unselectedLabelTextStyle: TextStyle(color: inactiveIcon, fontSize: 10),
    );
  }

  static SegmentedButtonThemeData _segmentedButtonTheme(Color selectedBg, Color selectedFg, Color unselectedFg) {
    return SegmentedButtonThemeData(
      style: ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return selectedBg;
          return null;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return selectedFg;
          return unselectedFg;
        }),
      ),
    );
  }
}
