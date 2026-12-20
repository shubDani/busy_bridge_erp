import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import '../utils/utils.dart';
import 'supabase_service.dart';

class BackupService {
  /// Creates a timestamped JSON backup of all items and audit logs
  static Future<void> createBackup(BuildContext context) async {
    try {
      AppOverlay.showLoader(context, "Generating database backup...");
      final db = SupabaseService();
      final items = db.currentItems;

      final dir = await getApplicationDocumentsDirectory();
      final logsFile = File('${dir.path}/local_logs.json');
      List<dynamic> logsJson = [];
      if (await logsFile.exists()) {
        final str = await logsFile.readAsString();
        if (str.trim().isNotEmpty) {
          try {
            logsJson = jsonDecode(str);
          } catch (_) {}
        }
      }

      final backupData = {
        'version': '1.0',
        'appName': 'BusyBridge ERP',
        'timestamp': DateTime.now().toIso8601String(),
        'itemsCount': items.length,
        'logsCount': logsJson.length,
        'items': items.map((e) => e.toMap()).toList(),
        'logs': logsJson,
      };

      final jsonStr = const JsonEncoder.withIndent('  ').convert(backupData);
      final timestamp = DateTime.now().toString().replaceAll(RegExp(r'[^0-9]'), '_').substring(0, 15);
      final filename = 'BUSYBRIDGE_DB_BACKUP_$timestamp.json';

      // 1. Save in user's Documents/BusyBridge_Backups directory
      final defaultBackupDir = Directory('${dir.path}/BusyBridge_Backups');
      if (!await defaultBackupDir.exists()) {
        await defaultBackupDir.create(recursive: true);
      }
      final localBackupFile = File('${defaultBackupDir.path}/$filename');
      await localBackupFile.writeAsString(jsonStr, flush: true);

      // 2. Save in workspace backups directory as well
      String? wsPath;
      try {
        final wsBackupDir = Directory('backups');
        if (!await wsBackupDir.exists()) {
          await wsBackupDir.create(recursive: true);
        }
        final wsFile = File('backups/$filename');
        await wsFile.writeAsString(jsonStr, flush: true);
        wsPath = wsFile.path;
      } catch (_) {}

      if (context.mounted) AppOverlay.hideLoader(context);

      if (context.mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green, size: 28),
                SizedBox(width: 8),
                Text('Backup Complete', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Successfully backed up ${items.length} inventory items and ${logsJson.length} audit logs.',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                const Text('Saved backup to Documents folder:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                Text(localBackupFile.path, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                if (wsPath != null) ...[
                  const SizedBox(height: 8),
                  const Text('Project workspace copy:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  Text(wsPath, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppOverlay.hideLoader(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Backup Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  /// Restores items and logs from a selected backup JSON file
  static Future<void> restoreBackup(BuildContext context) async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (picked == null) {
        return;
      }

      final bytes = await picked.readAsBytes();
      final content = utf8.decode(bytes);
      final Map<String, dynamic> data = jsonDecode(content);

      if (!data.containsKey('items')) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Invalid backup file format (missing items).'), backgroundColor: Colors.red),
          );
        }
        return;
      }

      final List rawItems = data['items'] ?? [];
      final List rawLogs = data['logs'] ?? [];

      if (context.mounted) {
        final confirm = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 28),
                SizedBox(width: 8),
                Text('Confirm Database Restore', style: TextStyle(fontWeight: FontWeight.bold)),
              ],
            ),
            content: Text(
              'Restoring will replace the current database with ${rawItems.length} items and ${rawLogs.length} audit logs from the selected backup.\n\nAre you sure you want to proceed?',
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Yes, Restore'),
              ),
            ],
          ),
        );

        if (confirm != true) return;
      }

      if (context.mounted) AppOverlay.showLoader(context, "Restoring database from backup...");

      final dir = await getApplicationDocumentsDirectory();
      final dbFile = File('${dir.path}/local_inventory.json');
      final logsFile = File('${dir.path}/local_logs.json');

      final itemsJsonStr = jsonEncode(rawItems);
      final logsJsonStr = jsonEncode(rawLogs);

      await dbFile.writeAsString(itemsJsonStr, flush: true);
      await logsFile.writeAsString(logsJsonStr, flush: true);

      // Also sync to CWD if desktop
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        try {
          await File('local_inventory.json').writeAsString(itemsJsonStr, flush: true);
          await File('local_logs.json').writeAsString(logsJsonStr, flush: true);
        } catch (_) {}
      }

      // Reload memory state and notify listeners
      final db = SupabaseService();
      await db.reloadFromDisk();

      if (context.mounted) {
        AppOverlay.hideLoader(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle, color: Colors.green, size: 26),
                SizedBox(width: 8),
                Text('Restore Successful'),
              ],
            ),
            content: Text('Successfully restored ${rawItems.length} items and ${rawLogs.length} audit logs.'),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                },
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppOverlay.hideLoader(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Restore Error: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }
}
