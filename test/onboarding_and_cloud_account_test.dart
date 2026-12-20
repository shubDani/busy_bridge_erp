import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/screens/onboarding/startup_wizard_screen.dart';
import 'package:busy_bridge_erp/services/app_crypto_service.dart';
import 'package:busy_bridge_erp/services/cloud_account_service.dart';
import 'package:busy_bridge_erp/services/supabase_config.dart';
import 'package:busy_bridge_erp/utils/app_storage_helper.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Isolated App Storage, Cloud Config & Per-Device User Persistence', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('busybridge_onboarding_test_');
      AppStorageHelper.setDirectoryForTesting(tempDir);
      SupabaseConfig.resetInMemoryForTesting();
      AppCryptoService().resetToDefault();
      CloudAccountService().resetForTesting();
    });

    tearDown(() async {
      AppStorageHelper.setDirectoryForTesting(null);
      SupabaseConfig.resetInMemoryForTesting();
      AppCryptoService().resetToDefault();
      CloudAccountService().resetForTesting();
      try {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      } catch (_) {}
    });

    test('SupabaseConfig saves URL, Anon Key & AES seed cleanly and exports/parses mobile pairing bundle', () async {
      await SupabaseConfig.saveAndInitialize(
        url: 'https://demo-project.supabase.co/',
        anonKey: 'anon-public-jwt-token-123',
        cryptoSeed: 'CUSTOM-VAULT-SEED-2026',
        initializeSdk: false,
      );

      expect(SupabaseConfig.url, equals('https://demo-project.supabase.co'));
      expect(SupabaseConfig.anonKey, equals('anon-public-jwt-token-123'));
      expect(SupabaseConfig.cryptoSeed, equals('CUSTOM-VAULT-SEED-2026'));
      expect(SupabaseConfig.isConfigured, isTrue);

      final pairingCode = SupabaseConfig.exportMobilePairingBundle(email: 'owner@shop.com');
      expect(pairingCode, startsWith('BB-PAIR-1:'));

      final parsed = SupabaseConfig.parseMobilePairingBundle(pairingCode);
      expect(parsed['url'], equals('https://demo-project.supabase.co'));
      expect(parsed['anonKey'], equals('anon-public-jwt-token-123'));
      expect(parsed['cryptoSeed'], equals('CUSTOM-VAULT-SEED-2026'));
      expect(parsed['email'], equals('owner@shop.com'));

      // Reset runtime & verify loadSavedConfig reloads from disk and updates crypto key
      SupabaseConfig.resetInMemoryForTesting();
      AppCryptoService().resetToDefault();
      await SupabaseConfig.loadSavedConfig();

      expect(SupabaseConfig.url, equals('https://demo-project.supabase.co'));
      expect(SupabaseConfig.cryptoSeed, equals('CUSTOM-VAULT-SEED-2026'));
    });

    test('CloudAccountService remembers user across restarts and clears clean on switch user', () async {
      final acct = CloudAccountService();
      await acct.init();
      expect(acct.isSetupCompleted, isFalse);

      await acct.setOfflineProfile(displayName: 'Billing Counter 1');
      await acct.completeOnboarding(syncedAt: DateTime(2026, 12, 20));

      expect(acct.isSetupCompleted, isTrue);
      expect(acct.currentState.displayName, equals('Billing Counter 1'));

      // Simulate restart
      acct.resetForTesting();
      await acct.init();
      expect(acct.isSetupCompleted, isTrue);
      expect(acct.currentState.displayName, equals('Billing Counter 1'));

      // Switch user clears setupCompleted & local session files
      await File('${tempDir.path}/local_inventory.json').writeAsString('[{"id":"x"}]');
      await acct.signOutAndSwitchUser(clearLocalData: true);

      expect(acct.isSetupCompleted, isFalse);
      expect(acct.currentState.hasUserAccount, isFalse);
      expect(await File('${tempDir.path}/local_inventory.json').exists(), isFalse);
    });

    testWidgets('StartupWizardScreen renders Step 1 Supabase Guide and completes offline setup flow', (tester) async {
      bool launched = false;
      await tester.pumpWidget(
        MaterialApp(
          home: StartupWizardScreen(
            onCompleted: () => launched = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Step 1: Supabase Cloud Setup + Complete Guide
      expect(find.text('Step 1 — Connect Your Own Supabase Cloud'), findsOneWidget);
      expect(find.text('Full Step-by-Step Guide: Create Your Free Supabase Database'), findsOneWidget);
      expect(find.text('Copy Setup SQL'), findsOneWidget);

      // Continue offline to Step 2
      final offlineBtn = find.text('Skip Cloud (Offline Only)');
      await tester.ensureVisible(offlineBtn);
      await tester.tap(offlineBtn);
      await tester.pumpAndSettle();

      expect(find.text('Step 2 — Create Local Device Profile'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'My Test Shop PC');
      final saveLocalBtn = find.text('Save Local Profile');
      await tester.ensureVisible(saveLocalBtn);
      await tester.tap(saveLocalBtn);
      await tester.pump();
      for (int i = 0; i < 20 && find.textContaining('Step 3').evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }

      // Step 3: BUSY Sync + iOS/Android Guide
      expect(find.textContaining('Step 3 —'), findsOneWidget);
      expect(find.text('How to Make Data Online on Android & iOS Phones'), findsOneWidget);

      // Skip sync -> Step 4
      final skipSyncBtn = find.text('Skip Sync for Now');
      await tester.ensureVisible(skipSyncBtn);
      await tester.tap(skipSyncBtn);
      await tester.pumpAndSettle();

      expect(find.text('Ready to Launch BusyBridge ERP!'), findsOneWidget);
      final launchBtn = find.text('Start BusyBridge ERP');
      await tester.ensureVisible(launchBtn);
      await tester.tap(launchBtn);
      await tester.pump();
      for (int i = 0; i < 20 && !launched; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }

      expect(launched, isTrue);
      expect(CloudAccountService().isSetupCompleted, isTrue);
      expect(CloudAccountService().currentState.displayName, equals('My Test Shop PC'));
    });
  });
}
