import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Resolves BusyBridge ERP's dedicated writable data directory.
///
/// Uses `<Documents>/BusyBridgeERP` so app caches, configs, and local ledgers
/// stay cleanly isolated from unrelated files in the user's `Documents` folder.
class AppStorageHelper {
  static const String folderName = 'BusyBridgeERP';
  static Directory? _testingOverrideDir;

  @visibleForTesting
  static void setDirectoryForTesting(Directory? dir) {
    _testingOverrideDir = dir;
  }

  static Future<Directory> getDataDirectory() async {
    if (_testingOverrideDir != null) {
      if (!await _testingOverrideDir!.exists()) {
        await _testingOverrideDir!.create(recursive: true);
      }
      return _testingOverrideDir!;
    }

    try {
      final docs = await getApplicationDocumentsDirectory();
      final appDir = Directory('${docs.path}${Platform.pathSeparator}$folderName');
      if (!await appDir.exists()) {
        await appDir.create(recursive: true);
      }
      return appDir;
    } catch (_) {
      final fallback = Directory('${Directory.current.path}${Platform.pathSeparator}$folderName');
      if (!await fallback.exists()) {
        await fallback.create(recursive: true);
      }
      return fallback;
    }
  }

  static Future<File> getDataFile(String fileName) async {
    final dir = await getDataDirectory();
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }
}
