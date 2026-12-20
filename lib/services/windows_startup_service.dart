import 'dart:io';
import 'package:flutter/foundation.dart';

/// Service managing Windows Desktop Auto-Start on PC boot.
/// Registers or unregisters the application in HKCU\Software\Microsoft\Windows\CurrentVersion\Run
/// so that the software automatically launches on Windows startup and syncs BUSY updates in the background.
class WindowsStartupService {
  static const String appRegistryKey = 'BusyBridgeERP';
  static const String runRegistryPath = r'HKCU\Software\Microsoft\Windows\CurrentVersion\Run';

  /// Checks if the application is currently registered to start with Windows.
  static Future<bool> isAutoStartEnabled() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run(
        'reg',
        ['query', runRegistryPath, '/v', appRegistryKey],
      );
      return result.exitCode == 0 && result.stdout.toString().contains(appRegistryKey);
    } catch (e) {
      debugPrint('Error checking Windows auto-start: $e');
      return false;
    }
  }

  /// Enables automatic startup on Windows boot.
  static Future<bool> enableAutoStart({String? executablePath}) async {
    if (!Platform.isWindows) return false;
    try {
      String exePath = executablePath ?? Platform.resolvedExecutable;

      // If running via 'flutter run' or dart during dev, locate built release or debug runner exe
      if (exePath.toLowerCase().endsWith('dart.exe') || exePath.toLowerCase().endsWith('flutter.bat')) {
        final currentDir = Directory.current.path;
        final candidate = '$currentDir\\build\\windows\\x64\\runner\\Debug\\busy_bridge_erp.exe';
        if (File(candidate).existsSync()) {
          exePath = candidate;
        } else {
          final relCandidate = '$currentDir\\build\\windows\\x64\\runner\\Release\\busy_bridge_erp.exe';
          if (File(relCandidate).existsSync()) {
            exePath = relCandidate;
          }
        }
      }

      final quotedCommand = '"$exePath" --background';
      final result = await Process.run(
        'reg',
        ['add', runRegistryPath, '/v', appRegistryKey, '/t', 'REG_SZ', '/d', quotedCommand, '/f'],
      );

      final success = result.exitCode == 0;
      if (success) {
        debugPrint('Windows Auto-Start enabled successfully for: $quotedCommand');
      } else {
        final errorMsg = result.stderr.toString().trim();
        debugPrint('Failed to enable Windows Auto-Start: $errorMsg');
        if (errorMsg.contains('Access is denied')) {
          throw StateError('Administrative permissions are required to enable auto-start. Please run as administrator.');
        } else {
          throw StateError('Failed to enable auto-start: $errorMsg');
        }
      }
      return success;
    } catch (e) {
      debugPrint('Error enabling Windows auto-start: $e');
      return false;
    }
  }

  /// Disables automatic startup on Windows boot.
  static Future<bool> disableAutoStart() async {
    if (!Platform.isWindows) return false;
    try {
      final result = await Process.run(
        'reg',
        ['delete', runRegistryPath, '/v', appRegistryKey, '/f'],
      );
      final success = result.exitCode == 0 || result.stderr.toString().contains('unable to find');
      if (success) {
        debugPrint('Windows Auto-Start disabled successfully.');
      }
      return success;
    } catch (e) {
      debugPrint('Error disabling Windows auto-start: $e');
      return false;
    }
  }

  /// Toggles auto-start state based on [enable].
  static Future<bool> setAutoStart(bool enable, {String? executablePath}) async {
    if (enable) {
      return await enableAutoStart(executablePath: executablePath);
    } else {
      return await disableAutoStart();
    }
  }
}

