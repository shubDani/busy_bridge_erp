import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/app_update_model.dart';
import 'package:busy_bridge_erp/services/app_update_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('In-App Update Module Tests', () {
    test('Version comparison correctly identifies newer releases', () {
      // Newer build number
      expect(AppUpdateInfo.compareVersions('1.0.0', 2, '1.0.0', 1), isTrue);

      // Newer minor version
      expect(AppUpdateInfo.compareVersions('1.1.0', 1, '1.0.0', 1), isTrue);

      // Newer patch version
      expect(AppUpdateInfo.compareVersions('1.0.5', 1, '1.0.0', 1), isTrue);

      // Newer major version
      expect(AppUpdateInfo.compareVersions('2.0.0', 1, '1.9.9', 99), isTrue);

      // Same version
      expect(AppUpdateInfo.compareVersions('1.0.0', 1, '1.0.0', 1), isFalse);

      // Older version
      expect(AppUpdateInfo.compareVersions('0.9.0', 1, '1.0.0', 1), isFalse);
    });

    test('AppUpdateInfo serialization and deserialization works cleanly', () {
      final json = {
        'version': '1.2.0',
        'buildNumber': 5,
        'releaseNotes': '• Major update\n• Faster performance',
        'releaseDate': '2026-10-24T10:00:00.000',
        'windowsUrl': 'https://example.com/update.zip',
        'androidUrl': 'https://example.com/update.apk',
        'iosUrl': 'https://example.com/ios',
        'fileSizeBytes': 25600000, // ~24.4 MB
        'isMandatory': true,
        'channel': 'Production (Stable)',
      };

      final info = AppUpdateInfo.fromJson(
        json,
        currentVer: '1.0.0',
        currentBuild: 1,
      );

      expect(info.hasUpdate, isTrue);
      expect(info.latestVersion, equals('1.2.0'));
      expect(info.latestBuildNumber, equals(5));
      expect(info.isMandatory, isTrue);
      expect(info.formattedFileSize, equals('24.4 MB'));
      expect(info.windowsDownloadUrl, equals('https://example.com/update.zip'));
      expect(info.androidDownloadUrl, equals('https://example.com/update.apk'));

      final mapped = info.toMap();
      expect(mapped['version'], equals('1.2.0'));
      expect(mapped['buildNumber'], equals(5));
      expect(mapped['isMandatory'], isTrue);
    });

    test('AppUpdateService reports baseline current version properly', () {
      final service = AppUpdateService();
      expect(service.displayCurrentVersion, equals('v${AppUpdateService.currentVersion}+${AppUpdateService.currentBuildNumber}'));
      expect(service.status, equals(UpdateStatus.idle));
      expect(service.downloadProgress, equals(0.0));
    });

    test('Formatted file size handles KB and MB thresholds', () {
      const kbInfo = AppUpdateInfo(
        currentVersion: '1.0.0',
        currentBuildNumber: 1,
        latestVersion: '1.0.1',
        latestBuildNumber: 2,
        releaseNotes: 'Fix',
        fileSizeBytes: 512 * 1024,
        hasUpdate: true,
      );
      expect(kbInfo.formattedFileSize, equals('512 KB'));

      const mbInfo = AppUpdateInfo(
        currentVersion: '1.0.0',
        currentBuildNumber: 1,
        latestVersion: '1.0.1',
        latestBuildNumber: 2,
        releaseNotes: 'Fix',
        fileSizeBytes: 15 * 1024 * 1024,
        hasUpdate: true,
      );
      expect(mbInfo.formattedFileSize, equals('15.0 MB'));
    });
  });
}

