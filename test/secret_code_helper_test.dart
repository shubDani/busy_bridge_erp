import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/app_settings_service.dart';
import 'package:busy_bridge_erp/utils/secret_code_helper.dart';
import 'package:busy_bridge_erp/widgets/labels/secret_code_config_dialog.dart';

void main() {
  group('SecretCodeConfig Generator Tests', () {
    test('Default configuration generates random 4-digit codes', () {
      const cfg = SecretCodeConfig.defaultConfig;
      final generated = <String>{};
      for (int i = 0; i < 20; i++) {
        final code = cfg.generate();
        expect(RegExp(r'^\d{4}$').hasMatch(code), isTrue, reason: 'Invalid code: $code');
        generated.add(code);
      }
      expect(generated.length, greaterThan(5));
    });

    test('Random alphanumeric mode supports prefix and custom length', () {
      const cfg = SecretCodeConfig(
        mode: SecretCodeMode.randomAlphanumeric,
        length: 6,
        prefix: 'BB-',
      );
      final code = cfg.generate(random: Random(42));
      expect(code.startsWith('BB-'), isTrue);
      expect(code.length, equals(9));
      expect(RegExp(r'^BB-[A-Z0-9]{6}$').hasMatch(code), isTrue);
    });

    test('Fixed custom mode returns exact trimmed uppercase user code', () {
      const cfg = SecretCodeConfig(
        mode: SecretCodeMode.fixedCustom,
        customValue: '  prm-2026  ',
      );
      expect(cfg.generate(), equals('PRM-2026'));
    });
  });

  group('AppSettingsService SecretCodeConfig Persistence', () {
    test('Persists custom secret code rule for next app startup', () async {
      final tempDir = await Directory.systemTemp.createTemp('secret_cfg_test_');
      try {
        final file = File('${tempDir.path}/app_settings.json');
        final settings = AppSettingsService();
        settings.setConfigFileForTesting(file);
        await settings.init();

        const customRule = SecretCodeConfig(
          mode: SecretCodeMode.fixedCustom,
          length: 5,
          prefix: 'INV-',
          customValue: 'MYCODE77',
        );
        await settings.setSecretCodeConfig(customRule);

        // Simulate next startup
        settings.setConfigFileForTesting(file);
        await settings.init();

        expect(settings.defaultSecretCodeConfig.mode, equals(SecretCodeMode.fixedCustom));
        expect(settings.defaultSecretCodeConfig.customValue, equals('MYCODE77'));
        expect(settings.generateDefaultSecretCode(), equals('MYCODE77'));
      } finally {
        AppSettingsService().setConfigFileForTesting(null);
        await tempDir.delete(recursive: true);
      }
    });
  });

  group('SecretCodeConfigDialog Widget Tests', () {
    testWidgets('User can create own custom secret code and save as default', (tester) async {
      SecretCodeConfigResult? captured;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () async {
                  captured = await showDialog<SecretCodeConfigResult>(
                    context: context,
                    builder: (_) => const SecretCodeConfigDialog(
                      initialConfig: SecretCodeConfig.defaultConfig,
                    ),
                  );
                },
                child: const Text('Configure Secret'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Configure Secret'));
      await tester.pumpAndSettle();

      // Switch dropdown to "My Own Custom Secret Code"
      await tester.tap(find.byKey(const ValueKey('sec_mode_random_numeric')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('My Own Custom Secret Code').last);
      await tester.pumpAndSettle();

      // Enter user's custom secret code
      await tester.enterText(find.byType(TextField).last, 'SHOP-99');
      await tester.pumpAndSettle();

      expect(find.text('SHOP-99'), findsWidgets);

      // Save as default
      await tester.tap(find.text('Save Default'));
      await tester.pumpAndSettle();

      expect(captured, isNotNull);
      expect(captured!.saveAsDefault, isTrue);
      expect(captured!.config.mode, equals(SecretCodeMode.fixedCustom));
      expect(captured!.generatedCode, equals('SHOP-99'));
    });
  });
}
