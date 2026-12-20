import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/app_theme_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppThemeService Visual Modes Tests', () {
    final themeService = AppThemeService();

    test('Initializes with Apple Glass flagship default or saved mode', () async {
      await themeService.init();
      expect(themeService.currentMode, isNotNull);
      expect(themeService.currentTheme, isNotNull);
    });

    test('Switching to Dark Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.dark);
      expect(themeService.currentMode, AppVisualMode.dark);
      expect(themeService.isDark, isTrue);
      expect(themeService.isNormal, isFalse);
      expect(themeService.isGlass, isFalse);
      expect(themeService.primaryTextColor, equals(const Color(0xFFF5F5F7)));
    });

    test('Switching to Normal (Light) Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.normal);
      expect(themeService.currentMode, AppVisualMode.normal);
      expect(themeService.isNormal, isTrue);
      expect(themeService.isDark, isFalse);
      expect(themeService.isGlass, isFalse);
      expect(themeService.primaryTextColor, equals(const Color(0xFF1D1D1F)));
    });

    test('Switching to Apple Glass Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.appleGlass);
      expect(themeService.currentMode, AppVisualMode.appleGlass);
      expect(themeService.isGlass, isTrue);
      expect(themeService.isDark, isFalse);
      expect(themeService.isNormal, isFalse);
    });

    test('Switching to Emerald Pine Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.emeraldPine);
      expect(themeService.currentMode, AppVisualMode.emeraldPine);
      expect(themeService.isDark, isTrue);
      expect(themeService.isEmerald, isTrue);
      expect(themeService.primaryTextColor, equals(const Color(0xFFDAF1DE)));
      expect(themeService.pageBackgroundColor, equals(const Color(0xFF051F20)));
    });

    test('Switching to Midnight Slate Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.midnightNavy);
      expect(themeService.currentMode, AppVisualMode.midnightNavy);
      expect(themeService.isDark, isTrue);
      expect(themeService.isNavy, isTrue);
      expect(themeService.primaryTextColor, equals(const Color(0xFFCCD0CF)));
      expect(themeService.pageBackgroundColor, equals(const Color(0xFF06141B)));
    });

    test('Switching to Rose Dusk Mode updates state and color helpers', () async {
      await themeService.setMode(AppVisualMode.roseDusk);
      expect(themeService.currentMode, AppVisualMode.roseDusk);
      expect(themeService.isDark, isTrue);
      expect(themeService.isRose, isTrue);
      expect(themeService.primaryTextColor, equals(const Color(0xFFF7EFE7)));
      expect(themeService.pageBackgroundColor, equals(const Color(0xFF3E3239)));
    });

    test('cycleNextMode iterates through all 6 curated visual modes', () async {
      await themeService.setMode(AppVisualMode.normal);
      expect(themeService.currentMode, AppVisualMode.normal);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.dark);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.appleGlass);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.emeraldPine);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.midnightNavy);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.roseDusk);

      await themeService.cycleNextMode();
      expect(themeService.currentMode, AppVisualMode.normal);
    });

    test('ThemeData objects are valid and complete for all 6 themes', () {
      expect(themeService.lightTheme.brightness, equals(Brightness.light));
      expect(themeService.darkTheme.brightness, equals(Brightness.dark));
      expect(themeService.glassTheme, isNotNull);
      expect(themeService.emeraldTheme.brightness, equals(Brightness.dark));
      expect(themeService.navyTheme.brightness, equals(Brightness.dark));
      expect(themeService.roseTheme.brightness, equals(Brightness.dark));

      for (final theme in [
        themeService.lightTheme,
        themeService.darkTheme,
        themeService.glassTheme,
        themeService.emeraldTheme,
        themeService.navyTheme,
        themeService.roseTheme,
      ]) {
        expect(theme.tabBarTheme.indicatorColor, isNotNull);
        expect(theme.navigationBarTheme.indicatorColor, isNotNull);
        expect(theme.navigationRailTheme.indicatorColor, isNotNull);
        expect(theme.segmentedButtonTheme.style, isNotNull);
      }
    });

    test('tab color helpers adapt dynamically to all 6 visual modes', () async {
      await themeService.setMode(AppVisualMode.normal);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabSelectedTextColor, equals(Colors.white));

      await themeService.setMode(AppVisualMode.dark);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF0A84FF)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF0A84FF)));
      expect(themeService.tabSelectedTextColor, equals(Colors.white));

      await themeService.setMode(AppVisualMode.appleGlass);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabSelectedTextColor, equals(Colors.white));

      await themeService.setMode(AppVisualMode.emeraldPine);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF235347)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF8EB69B)));
      expect(themeService.tabSelectedTextColor, equals(const Color(0xFFDAF1DE)));

      await themeService.setMode(AppVisualMode.midnightNavy);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF253745)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF9BA8AB)));
      expect(themeService.tabSelectedTextColor, equals(const Color(0xFFCCD0CF)));

      await themeService.setMode(AppVisualMode.roseDusk);
      expect(themeService.tabSelectedColor, equals(const Color(0xFF6B5560)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFFC7A9A3)));
      expect(themeService.tabSelectedTextColor, equals(const Color(0xFFF7EFE7)));
    });
  });
}
