import 'dart:convert';
import 'dart:io';

/// Status of the in-app update lifecycle
enum UpdateStatus {
  idle,
  checking,
  updateAvailable,
  upToDate,
  downloading,
  readyToInstall,
  installing,
  error,
}

/// Metadata describing an app release / update package
class AppUpdateInfo {
  final String currentVersion;
  final int currentBuildNumber;
  final String latestVersion;
  final int latestBuildNumber;
  final String releaseNotes;
  final DateTime? releaseDate;
  final String? windowsDownloadUrl;
  final String? androidDownloadUrl;
  final String? iosDownloadUrl;
  final int? fileSizeBytes;
  final bool isMandatory;
  final bool hasUpdate;
  final String channel;

  const AppUpdateInfo({
    required this.currentVersion,
    required this.currentBuildNumber,
    required this.latestVersion,
    required this.latestBuildNumber,
    required this.releaseNotes,
    this.releaseDate,
    this.windowsDownloadUrl,
    this.androidDownloadUrl,
    this.iosDownloadUrl,
    this.fileSizeBytes,
    this.isMandatory = false,
    required this.hasUpdate,
    this.channel = 'Production (Stable)',
  });

  String get displayCurrentVersion => 'v$currentVersion+$currentBuildNumber';
  String get displayLatestVersion => 'v$latestVersion+$latestBuildNumber';

  String get formattedFileSize {
    if (fileSizeBytes == null || fileSizeBytes! <= 0) return '';
    final mb = fileSizeBytes! / (1024 * 1024);
    if (mb >= 1.0) {
      return '${mb.toStringAsFixed(1)} MB';
    }
    final kb = fileSizeBytes! / 1024;
    return '${kb.toStringAsFixed(0)} KB';
  }

  String? get downloadUrlForCurrentPlatform {
    if (Platform.isWindows) {
      final u = windowsDownloadUrl?.trim();
      return (u != null && u.isNotEmpty) ? u : null;
    } else if (Platform.isAndroid) {
      final u = androidDownloadUrl?.trim();
      return (u != null && u.isNotEmpty) ? u : null;
    } else if (Platform.isIOS) {
      final u = iosDownloadUrl?.trim();
      return (u != null && u.isNotEmpty) ? u : null;
    }
    return null;
  }

  bool get hasDownloadUrlForCurrentPlatform =>
      downloadUrlForCurrentPlatform != null;

  Map<String, dynamic> toMap() => {
    'version': latestVersion,
    'buildNumber': latestBuildNumber,
    'releaseNotes': releaseNotes,
    'releaseDate': (releaseDate ?? DateTime.now()).toIso8601String(),
    'windowsUrl': windowsDownloadUrl ?? '',
    'androidUrl': androidDownloadUrl ?? '',
    'iosUrl': iosDownloadUrl ?? '',
    'fileSizeBytes': fileSizeBytes ?? 0,
    'isMandatory': isMandatory,
    'channel': channel,
  };

  String toJson() => jsonEncode(toMap());

  factory AppUpdateInfo.fromJson(
    Map<String, dynamic> json, {
    required String currentVer,
    required int currentBuild,
  }) {
    final latestVer = json['version']?.toString() ?? currentVer;
    final latestBuild = (json['buildNumber'] as num?)?.toInt() ?? currentBuild;
    final notes = json['releaseNotes']?.toString() ?? '• Performance enhancements and stability fixes';
    final dateStr = json['releaseDate']?.toString();
    final date = dateStr != null ? DateTime.tryParse(dateStr) : null;
    final winUrl = json['windowsUrl']?.toString();
    final apkUrl = json['androidUrl']?.toString();
    final iosUrl = json['iosUrl']?.toString();
    final size = (json['fileSizeBytes'] as num?)?.toInt();
    final mandatory = json['isMandatory'] == true;
    final chan = json['channel']?.toString() ?? 'Production (Stable)';

    final isNewer = compareVersions(latestVer, latestBuild, currentVer, currentBuild);

    return AppUpdateInfo(
      currentVersion: currentVer,
      currentBuildNumber: currentBuild,
      latestVersion: latestVer,
      latestBuildNumber: latestBuild,
      releaseNotes: notes,
      releaseDate: date,
      windowsDownloadUrl: winUrl,
      androidDownloadUrl: apkUrl,
      iosDownloadUrl: iosUrl,
      fileSizeBytes: size,
      isMandatory: mandatory,
      hasUpdate: isNewer,
      channel: chan,
    );
  }

  static bool compareVersions(String latestVer, int latestBuild, String currentVer, int currentBuild) {
    if (latestBuild > currentBuild) return true;
    if (latestBuild < currentBuild && latestVer == currentVer) return false;

    final lParts = latestVer.replaceAll(RegExp(r'[^0-9.]'), '').split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final cParts = currentVer.replaceAll(RegExp(r'[^0-9.]'), '').split('.').map((e) => int.tryParse(e) ?? 0).toList();

    for (int i = 0; i < 3; i++) {
      final l = i < lParts.length ? lParts[i] : 0;
      final c = i < cParts.length ? cParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }
}

