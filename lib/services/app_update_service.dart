import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/app_update_model.dart';
import '../widgets/app_update_dialog.dart';
import 'app_settings_service.dart';
import 'supabase_service.dart';

/// Comprehensive In-App Update Service for Windows PC, Android, and iOS.
/// Handles background version checks, user confirmation prompt, live download
/// progress, and 1-click automatic file-swap and restart on Windows / APK installer on Android.
class AppUpdateService {
  static final AppUpdateService _instance = AppUpdateService._internal();
  factory AppUpdateService() => _instance;
  AppUpdateService._internal();

  /// Current compiled application version & build number
  static const String currentVersion = '1.3.1';
  static const int currentBuildNumber = 4;
  String get displayCurrentVersion => 'v$currentVersion+$currentBuildNumber';

  final ValueNotifier<UpdateStatus> statusNotifier = ValueNotifier<UpdateStatus>(UpdateStatus.idle);
  final ValueNotifier<double> downloadProgressNotifier = ValueNotifier<double>(0.0);
  final ValueNotifier<String> statusMessageNotifier = ValueNotifier<String>('');
  final ValueNotifier<int> bytesReceivedNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> totalBytesNotifier = ValueNotifier<int>(0);

  AppUpdateInfo? latestUpdateInfo;
  File? _downloadedFile;

  UpdateStatus get status => statusNotifier.value;
  double get downloadProgress => downloadProgressNotifier.value;
  String get statusMessage => statusMessageNotifier.value;

  /// Checks if a new software update is available from Supabase cloud registry
  Future<AppUpdateInfo?> checkForUpdate({bool manual = false}) async {
    statusNotifier.value = UpdateStatus.checking;
    statusMessageNotifier.value = 'Checking for software updates...';

    try {
      final client = SupabaseService().client;
      Map<String, dynamic>? remoteJson;

      if (client != null) {
        try {
          // Query __app_version_info from items table
          final res = await client
              .from('items')
              .select('id, name')
              .eq('id', '__app_version_info')
              .maybeSingle()
              .timeout(const Duration(seconds: 4));

          if (res != null && res['name'] != null) {
            final raw = res['name'].toString();
            final decoded = jsonDecode(raw);
            if (decoded is Map) {
              remoteJson = Map<String, dynamic>.from(decoded);
            }
          }
        } catch (e) {
          debugPrint('AppUpdateService supabase check notice: $e');
        }
      }

      // Fallback: Check local disk cache if cloud is temporarily unreachable
      remoteJson ??= await _loadCachedUpdateInfo();

      if (remoteJson == null) {
        // App is on current baseline
        final fallbackInfo = AppUpdateInfo(
          currentVersion: currentVersion,
          currentBuildNumber: currentBuildNumber,
          latestVersion: currentVersion,
          latestBuildNumber: currentBuildNumber,
          releaseNotes: 'You are running the latest version of the application.',
          releaseDate: DateTime.now(),
          hasUpdate: false,
        );
        latestUpdateInfo = fallbackInfo;
        statusNotifier.value = UpdateStatus.upToDate;
        statusMessageNotifier.value = 'Your application is up to date ($displayCurrentVersion).';
        return fallbackInfo;
      }

      final info = AppUpdateInfo.fromJson(
        remoteJson,
        currentVer: currentVersion,
        currentBuild: currentBuildNumber,
      );

      latestUpdateInfo = info;
      await _saveCachedUpdateInfo(remoteJson);

      if (info.hasUpdate) {
        statusNotifier.value = UpdateStatus.updateAvailable;
        statusMessageNotifier.value = 'New update available: ${info.displayLatestVersion}';
      } else {
        statusNotifier.value = UpdateStatus.upToDate;
        statusMessageNotifier.value = 'Your application is up to date ($displayCurrentVersion).';
      }

      return info;
    } catch (e) {
      debugPrint('AppUpdateService check error: $e');
      statusNotifier.value = UpdateStatus.error;
      statusMessageNotifier.value = 'Could not verify updates at this time.';
      return null;
    }
  }

  /// Downloads the update payload with live progress reporting
  Future<File?> downloadUpdate({
    AppUpdateInfo? info,
    void Function(double progress, int received, int total)? onProgress,
  }) async {
    final targetInfo = info ?? latestUpdateInfo;
    if (targetInfo == null) return null;

    String? downloadUrl;
    String fileExt = 'zip';

    if (Platform.isWindows) {
      downloadUrl = targetInfo.windowsDownloadUrl;
      fileExt = 'zip';
    } else if (Platform.isAndroid) {
      downloadUrl = targetInfo.androidDownloadUrl;
      fileExt = 'apk';
    } else if (Platform.isIOS) {
      downloadUrl = targetInfo.iosDownloadUrl;
      fileExt = 'ipa';
    }

    if (downloadUrl == null || downloadUrl.trim().isEmpty) {
      statusNotifier.value = UpdateStatus.error;
      statusMessageNotifier.value = 'No download link available for this platform.';
      return null;
    }

    statusNotifier.value = UpdateStatus.downloading;
    statusMessageNotifier.value = 'Downloading update package...';
    downloadProgressNotifier.value = 0.0;
    bytesReceivedNotifier.value = 0;
    totalBytesNotifier.value = targetInfo.fileSizeBytes ?? 0;

    HttpClient? client;
    try {
      final saveFile = await _getUpdatePackageFile(fileExt);
      if (await saveFile.exists()) {
        await saveFile.delete();
      }

      client = HttpClient();
      final uri = Uri.parse(downloadUrl);
      final request = await client.getUrl(uri);
      final response = await request.close();

      if (response.statusCode != 200) {
        throw HttpException('Server responded with HTTP ${response.statusCode}');
      }

      final contentLength = response.contentLength;
      final expectedTotal = contentLength > 0 ? contentLength : (targetInfo.fileSizeBytes ?? 0);
      totalBytesNotifier.value = expectedTotal;

      final sink = saveFile.openWrite();
      int received = 0;

      await for (final chunk in response) {
        sink.add(chunk);
        received += chunk.length;
        bytesReceivedNotifier.value = received;

        if (expectedTotal > 0) {
          final p = (received / expectedTotal).clamp(0.0, 1.0);
          downloadProgressNotifier.value = p;
          onProgress?.call(p, received, expectedTotal);
        }
      }

      await sink.flush();
      await sink.close();

      _downloadedFile = saveFile;
      downloadProgressNotifier.value = 1.0;
      statusNotifier.value = UpdateStatus.readyToInstall;
      statusMessageNotifier.value = 'Update downloaded successfully! Ready to apply.';
      return saveFile;
    } catch (e) {
      debugPrint('AppUpdateService download error: $e');
      statusNotifier.value = UpdateStatus.error;
      statusMessageNotifier.value = 'Failed to download update: $e';
      return null;
    } finally {
      client?.close();
    }
  }

  /// Automatically applies the update and restarts the software in < 3 seconds
  Future<bool> applyUpdateAndRestart() async {
    final file = _downloadedFile;
    if (file == null || !await file.exists()) {
      statusMessageNotifier.value = 'No downloaded update package found.';
      return false;
    }

    statusNotifier.value = UpdateStatus.installing;
    statusMessageNotifier.value = 'Applying update and restarting...';

    if (Platform.isWindows) {
      return await _applyWindowsUpdate(file);
    } else if (Platform.isAndroid) {
      return await _applyAndroidUpdate(file);
    } else if (Platform.isIOS) {
      return await _applyIosUpdate();
    }

    return false;
  }

  /// Windows 1-Click Silent Auto-Updater:
  /// Writes a lightweight detachment script that waits 2 seconds, extracts files into the app directory,
  /// restarts the application, and exits cleanly.
  Future<bool> _applyWindowsUpdate(File zipFile) async {
    try {
      final exePath = Platform.resolvedExecutable;
      final appDir = File(exePath).parent.path;
      final tempDir = Directory.systemTemp;
      final updateWorkDir = Directory('${tempDir.path}\\busy_bridge_update');
      if (!await updateWorkDir.exists()) {
        await updateWorkDir.create(recursive: true);
      }

      final scriptFile = File('${updateWorkDir.path}\\apply_update.bat');

      // Windows detachment batch script
      final scriptContent = '''
@echo off
chcp 65001 >nul
echo [BusyBridge ERP In-App Updater]
echo Waiting for application to terminate...
timeout /t 2 /nobreak >nul

echo Extracting update package...
powershell -Command "Expand-Archive -Path '${zipFile.path.replaceAll("'", "''")}' -DestinationPath '${appDir.replaceAll("'", "''")}' -Force"

echo Restarting application...
start "" "${exePath.replaceAll('"', '""')}"

timeout /t 1 /nobreak >nul
del "%~f0"
exit
''';

      await scriptFile.writeAsString(scriptContent);

      // Launch the detachment script in background
      await Process.start(
        'cmd.exe',
        ['/c', scriptFile.path],
        mode: ProcessStartMode.detached,
      );

      // Gracefully terminate current process so files can be cleanly overwritten
      exit(0);
    } catch (e) {
      debugPrint('AppUpdateService Windows apply error: $e');
      statusNotifier.value = UpdateStatus.error;
      statusMessageNotifier.value = 'Failed to apply update: $e';
      return false;
    }
  }

  /// Android Update: Triggers installation via system package installer intent
  Future<bool> _applyAndroidUpdate(File apkFile) async {
    try {
      final info = latestUpdateInfo;
      // If direct web URL is available, opening it triggers the native browser/system download & install
      if (info?.androidDownloadUrl != null && info!.androidDownloadUrl!.startsWith('http')) {
        final webUri = Uri.parse(info.androidDownloadUrl!);
        if (await canLaunchUrl(webUri)) {
          await launchUrl(webUri, mode: LaunchMode.externalApplication);
          return true;
        }
      }

      final uri = Uri.file(apkFile.path);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return true;
      }
      return false;
    } catch (e) {
      debugPrint('AppUpdateService Android apply error: $e');
      statusNotifier.value = UpdateStatus.error;
      statusMessageNotifier.value = 'Could not launch package installer: $e';
      return false;
    }
  }

  /// iOS Update: Deep links to TestFlight / App Store or triggers Shorebird OTA reload
  Future<bool> _applyIosUpdate() async {
    final info = latestUpdateInfo;
    if (info?.iosDownloadUrl != null && info!.iosDownloadUrl!.isNotEmpty) {
      final uri = Uri.parse(info.iosDownloadUrl!);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
        return true;
      }
    }
    return false;
  }

  /// Admin feature: Publishes a new version release to Supabase cloud registry
  Future<bool> publishNewRelease({
    required String newVersion,
    required int newBuildNumber,
    required String releaseNotes,
    String? windowsUrl,
    String? androidUrl,
    String? iosUrl,
    int? fileSizeBytes,
    bool isMandatory = false,
  }) async {
    try {
      final client = SupabaseService().client;
      if (client == null) return false;

      final payload = {
        'version': newVersion,
        'buildNumber': newBuildNumber,
        'releaseNotes': releaseNotes,
        'releaseDate': DateTime.now().toIso8601String(),
        'windowsUrl': windowsUrl ?? '',
        'androidUrl': androidUrl ?? '',
        'iosUrl': iosUrl ?? '',
        'fileSizeBytes': fileSizeBytes ?? 0,
        'isMandatory': isMandatory,
        'channel': 'Production (Stable)',
      };

      await client.from('items').upsert({
        'id': '__app_version_info',
        'name': jsonEncode(payload),
      }).timeout(const Duration(seconds: 8));

      await _saveCachedUpdateInfo(payload);
      await checkForUpdate(manual: true);
      return true;
    } catch (e) {
      debugPrint('AppUpdateService publish error: $e');
      return false;
    }
  }

  Future<File> _getUpdatePackageFile(String ext) async {
    try {
      final tempDir = Directory.systemTemp;
      final sep = Platform.pathSeparator;
      final updateDir = Directory('${tempDir.path}${sep}busy_bridge_update');
      if (!await updateDir.exists()) {
        await updateDir.create(recursive: true);
      }
      return File('${updateDir.path}${sep}update_package.$ext');
    } catch (_) {
      return File('update_package.$ext');
    }
  }

  Future<File> _getUpdateCacheFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/app_update_cache.json');
    } catch (_) {
      return File('app_update_cache.json');
    }
  }

  Future<void> _saveCachedUpdateInfo(Map<String, dynamic> map) async {
    try {
      final file = await _getUpdateCacheFile();
      await file.writeAsString(jsonEncode(map));
    } catch (_) {}
  }

  Future<Map<String, dynamic>?> _loadCachedUpdateInfo() async {
    try {
      final file = await _getUpdateCacheFile();
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is Map) {
        return Map<String, dynamic>.from(decoded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// Non-blocking startup update check (runs 3 seconds after app launch)
  void checkOnStartup(BuildContext context) {
    if (!AppSettingsService().isAutoCheckUpdates) return;

    Future.delayed(const Duration(seconds: 3), () async {
      final info = await checkForUpdate(manual: false);
      if (info != null && info.hasUpdate && context.mounted) {
        // Trigger update prompt
        showUpdateDialog(context, info);
      }
    });
  }

  /// Displays the interactive in-app update prompt dialog
  void showUpdateDialog(BuildContext context, AppUpdateInfo info) {
    AppUpdateDialog.show(context, info);
  }
}
