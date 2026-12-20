import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import '../models/app_update_model.dart';
import '../services/app_update_service.dart';

class AppUpdateDialog extends StatefulWidget {
  final AppUpdateInfo updateInfo;

  const AppUpdateDialog({super.key, required this.updateInfo});

  static Future<void> show(BuildContext context, AppUpdateInfo info) async {
    await showDialog(
      context: context,
      barrierDismissible: !info.isMandatory,
      builder: (ctx) => AppUpdateDialog(updateInfo: info),
    );
  }

  @override
  State<AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<AppUpdateDialog> {
  final AppUpdateService _updateService = AppUpdateService();
  bool _isDownloading = false;
  bool _isReadyToInstall = false;
  String _errorText = '';

  @override
  void initState() {
    super.initState();
    _updateService.downloadProgressNotifier.addListener(_onProgressChanged);
    _updateService.statusNotifier.addListener(_onStatusChanged);
  }

  @override
  void dispose() {
    _updateService.downloadProgressNotifier.removeListener(_onProgressChanged);
    _updateService.statusNotifier.removeListener(_onStatusChanged);
    super.dispose();
  }

  void _onProgressChanged() {
    if (mounted) setState(() {});
  }

  void _onStatusChanged() {
    if (mounted) {
      setState(() {
        _isDownloading = _updateService.status == UpdateStatus.downloading;
        _isReadyToInstall = _updateService.status == UpdateStatus.readyToInstall;
        if (_updateService.status == UpdateStatus.error) {
          _errorText = _updateService.statusMessage;
        }
      });
    }
  }

  Future<void> _startDownload() async {
    if (Platform.isIOS) {
      final success = await _updateService.applyUpdateAndRestart();
      if (!success && mounted) {
        setState(() {
          _errorText = _updateService.statusMessage.isNotEmpty
              ? _updateService.statusMessage
              : 'Could not open iOS update link.';
        });
      }
      return;
    }

    setState(() {
      _isDownloading = true;
      _errorText = '';
    });

    final file = await _updateService.downloadUpdate(info: widget.updateInfo);
    if (file == null && mounted) {
      setState(() {
        _isDownloading = false;
        _errorText = _updateService.statusMessage.isNotEmpty
            ? _updateService.statusMessage
            : 'Download failed. Please check your internet connection.';
      });
    }
  }

  Future<void> _applyAndRestart() async {
    final success = await _updateService.applyUpdateAndRestart();
    if (!success && mounted) {
      setState(() {
        _errorText = _updateService.statusMessage;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final isDesktop = screenWidth > 600;
    final info = widget.updateInfo;
    final progress = _updateService.downloadProgress;
    final progressPercent = (progress * 100).toInt();

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isDesktop ? 520 : screenWidth * 0.95,
          maxHeight: 640,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Header Row: Rocket Icon, Title & Badge
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF2563EB), Color(0xFF4F46E5)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF2563EB).withValues(alpha: 0.3),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.rocket_launch_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                  ).animate().scale(curve: Curves.elasticOut, duration: 600.ms),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Text(
                              'Software Update',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E293B),
                                letterSpacing: -0.3,
                              ),
                            ),
                            const Spacer(),
                            if (!info.isMandatory && !_isDownloading)
                              IconButton(
                                icon: const Icon(Icons.close_rounded, size: 20, color: Color(0xFF94A3B8)),
                                onPressed: () => Navigator.of(context).pop(),
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'A new version of BusyBridge ERP is available.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: Colors.blueGrey.shade600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Version Comparison Pill Box
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'CURRENT',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF64748B)),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          info.displayCurrentVersion,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                        ),
                      ],
                    ),
                    const Icon(Icons.arrow_forward_rounded, size: 18, color: Color(0xFF94A3B8)),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Text(
                          'LATEST RELEASE',
                          style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w700, color: Color(0xFF16A34A)),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Text(
                              info.displayLatestVersion,
                              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                            ),
                            if (info.formattedFileSize.isNotEmpty) ...[
                              const SizedBox(width: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF16A34A).withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  info.formattedFileSize,
                                  style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF16A34A)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // What's New Heading
              const Text(
                'What’s New in this update:',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF475569),
                ),
              ),
              const SizedBox(height: 6),

              // Changelog Box
              Flexible(
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: SingleChildScrollView(
                    child: Text(
                      info.releaseNotes.trim(),
                      style: const TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                ),
              ),

              if (!info.hasDownloadUrlForCurrentPlatform && !_isDownloading && !_isReadyToInstall) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline_rounded, color: Color(0xFFD97706), size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'No download URL was provided for ${Platform.isWindows ? 'Windows' : Platform.isAndroid ? 'Android' : 'iOS'}. Please ask your administrator to provide the package link.',
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFF92400E)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              if (_errorText.isNotEmpty) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.error_outline_rounded, color: Color(0xFFDC2626), size: 16),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _errorText,
                          style: const TextStyle(fontSize: 11.5, color: Color(0xFFB91C1C)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              // Download Progress Bar (visible during or after download)
              if (_isDownloading || _isReadyToInstall) ...[
                const SizedBox(height: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _isReadyToInstall ? 'Ready to Apply' : 'Downloading Update...',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.bold, color: Color(0xFF475569)),
                        ),
                        Text(
                          _isReadyToInstall ? '100%' : '$progressPercent%',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: _isReadyToInstall ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 8,
                        backgroundColor: const Color(0xFFE2E8F0),
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _isReadyToInstall ? const Color(0xFF16A34A) : const Color(0xFF2563EB),
                        ),
                      ),
                    ),
                  ],
                ),
              ],

              const SizedBox(height: 18),

              // Action Buttons
              Row(
                children: [
                  if (!info.isMandatory && !_isReadyToInstall) ...[
                    Expanded(
                      flex: 1,
                      child: OutlinedButton(
                        onPressed: _isDownloading ? null : () => Navigator.of(context).pop(),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: Color(0xFFCBD5E1)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        child: const Text(
                          'Later',
                          style: TextStyle(color: Color(0xFF64748B), fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    flex: 2,
                    child: _isReadyToInstall
                        ? ElevatedButton.icon(
                            onPressed: _applyAndRestart,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF16A34A),
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              elevation: 2,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: const Icon(Icons.restart_alt_rounded, size: 18),
                            label: Text(
                              Platform.isWindows ? 'Restart & Apply Update' : 'Install Update Now',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                          )
                        : ElevatedButton.icon(
                            onPressed: (!info.hasDownloadUrlForCurrentPlatform || _isDownloading)
                                ? null
                                : _startDownload,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                              disabledBackgroundColor: const Color(0xFFE2E8F0),
                              disabledForegroundColor: const Color(0xFF94A3B8),
                              padding: const EdgeInsets.symmetric(vertical: 13),
                              elevation: 2,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            icon: _isDownloading
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : Icon(
                                    info.hasDownloadUrlForCurrentPlatform
                                        ? (Platform.isIOS ? Icons.open_in_new_rounded : Icons.download_rounded)
                                        : Icons.link_off_rounded,
                                    size: 18,
                                  ),
                            label: Text(
                              _isDownloading
                                  ? 'Downloading...'
                                  : !info.hasDownloadUrlForCurrentPlatform
                                      ? 'Package Link Missing'
                                      : (Platform.isIOS ? 'Open Update on iOS' : 'Update Now'),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                            ),
                          ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

