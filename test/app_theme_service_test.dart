import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/app_theme_service.dart';
import 'package:busy_bridge_erp/widgets/apple_glass_card.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Unified Modern Apple Glass Theme Tests', () {
    final themeService = AppThemeService();

    test('Only the single flagship Modern Apple Glass mode exists', () async {
      await themeService.init();
      expect(AppVisualMode.values, equals([AppVisualMode.appleGlass]));
      expect(themeService.currentMode, equals(AppVisualMode.appleGlass));
      expect(themeService.isGlass, isTrue);
      expect(themeService.isDark, isFalse);
      expect(themeService.isNormal, isFalse);
    });

    test('ThemeData, navigation indicators, and high-contrast color tokens are complete', () {
      final theme = themeService.currentTheme;
      expect(theme.brightness, equals(Brightness.light));
      expect(theme.tabBarTheme.indicatorColor, isNotNull);
      expect(theme.navigationBarTheme.indicatorColor, isNotNull);
      expect(theme.navigationRailTheme.indicatorColor, isNotNull);
      expect(theme.segmentedButtonTheme.style, isNotNull);

      expect(themeService.primaryTextColor, equals(const Color(0xFF0F172A)));
      expect(themeService.secondaryTextColor, equals(const Color(0xFF64748B)));
      expect(themeService.accentColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabSelectedColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabIndicatorColor, equals(const Color(0xFF007AFF)));
      expect(themeService.tabSelectedTextColor, equals(Colors.white));
    });

    testWidgets('AppleGlassCard renders cleanly in unified Apple Glass theme', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: themeService.currentTheme,
          home: const Scaffold(
            body: AppleGlassCard(
              padding: EdgeInsets.all(16),
              child: Text('Modern Glass Card'),
            ),
          ),
        ),
      );

      expect(find.text('Modern Glass Card'), findsOneWidget);
    });
  });
}
