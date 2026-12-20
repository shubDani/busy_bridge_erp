import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/busy_sql_sync_service.dart';
import '../../services/windows_startup_service.dart';

class BusySqlSyncDialog extends StatefulWidget {
  const BusySqlSyncDialog({super.key});

  @override
  State<BusySqlSyncDialog> createState() => _BusySqlSyncDialogState();
}

class _BusySqlSyncDialogState extends State<BusySqlSyncDialog> {
  final BusySqlSyncService _syncService = BusySqlSyncService();

  late final TextEditingController _serverController;
  late final TextEditingController _dbController;
  late final TextEditingController _userController;
  late final TextEditingController _passController;

  String _authType = 'windows';
  int _intervalSeconds = 60;
  bool _isAutoSync = false;
  bool _autoStartWithWindows = true;
  bool _isRegistryActive = false;

  bool _isTesting = false;
  bool _isSyncing = false;
  String? _statusMessage;
  bool? _isSuccess;
  BusySyncResult? _lastResult;

  @override
  void initState() {
    super.initState();
    _isSyncing = _syncService.isSyncing;
    _syncService.isSyncingNotifier.addListener(_onSyncStateChanged);
    final cfg = _syncService.config;
    // Check if local BUSY installation has LAN server settings
    final detected = BusySqlSyncService.autoDetectLanConfig();
    final effectiveCfg = detected ?? cfg;

    _serverController = TextEditingController(text: effectiveCfg.server);
    _dbController = TextEditingController(text: effectiveCfg.database);
    _userController = TextEditingController(text: effectiveCfg.username);
    _passController = TextEditingController(text: effectiveCfg.password);
    _authType = effectiveCfg.authType;
    _intervalSeconds = cfg.syncIntervalSeconds;
    _isAutoSync = cfg.isAutoSyncEnabled;
    _autoStartWithWindows = cfg.autoStartWithWindows;

    if (Platform.isWindows) {
      WindowsStartupService.isAutoStartEnabled().then((active) {
        if (mounted) setState(() => _isRegistryActive = active);
      });
    }
  }

  void _onSyncStateChanged() {
    if (!mounted) return;
    setState(() => _isSyncing = _syncService.isSyncing);
  }

  void _autoDetectConfig() {
    final detected = BusySqlSyncService.autoDetectLanConfig();
    if (detected != null) {
      setState(() {
        _serverController.text = detected.server;
        _dbController.text = detected.database;
        _authType = detected.authType;
        _userController.text = detected.username;
        _passController.text = detected.password;
        _statusMessage =
            'Auto-detected settings from local BUSY installation (${detected.server} / ${detected.database})!';
        _isSuccess = true;
      });
    } else {
      setState(() {
        _statusMessage = r'Could not locate C:\BusyWin\SYSTEM\Server.Txt on this workstation.';
        _isSuccess = false;
      });
    }
  }

  @override
  void dispose() {
    _syncService.isSyncingNotifier.removeListener(_onSyncStateChanged);
    _serverController.dispose();
    _dbController.dispose();
    _userController.dispose();
    _passController.dispose();
    super.dispose();
  }

  BusySqlConfig _buildConfig() {
    return _syncService.config.copyWith(
      server: _serverController.text.trim(),
      database: _dbController.text.trim(),
      authType: _authType,
      username: _userController.text.trim(),
      password: _passController.text.trim(),
      syncIntervalSeconds: _intervalSeconds,
      isAutoSyncEnabled: _isAutoSync,
      autoStartWithWindows: _autoStartWithWindows,
    );
  }

  Future<void> _testConnection() async {
    setState(() {
      _isTesting = true;
      _statusMessage = 'Connecting to BUSY SQL Server with read-only NOLOCK...';
      _isSuccess = null;
    });

    final cfg = _buildConfig();
    final res = await _syncService.testConnection(cfg);

    if (!mounted) return;

    setState(() {
      _isTesting = false;
      _isSuccess = res['success'] == true;
      if (_isSuccess == true) {
        _statusMessage =
            'Connected to ${res['database']} on ${res['server']}! Found ${res['itemCount']} items in Master1.';
      } else {
        final message = res['message']?.toString() ?? 'Connection failed.';
        final normalized = message.toLowerCase();
        _statusMessage =
            normalized.contains('cannot open database') ||
                normalized.contains('login failed')
            ? '$message\n\nCheck that Database Name matches the BUSY company database and that this SQL or Windows login has permission to open it.'
            : message;
      }
    });

    if (_isSuccess == true) {
      await _syncService.saveConfig(cfg);
    }
  }

  Future<void> _runSyncNow() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sync all BUSY data?'),
        content: const Text(
          'This reads the BUSY item catalog and full voucher history. Sales, challan, and sales-return history since 1 Apr 2022 also informs reorder estimates; historical demand is analyzed separately and does not itself change current stock. Current BUSY stock transactions are reconciled into the app ledger. BUSY will not be modified.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('No'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes, sync'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    final cfg = _buildConfig();
    await _syncService.saveConfig(cfg);

    setState(() {
      _isSyncing = true;
      _statusMessage =
          'Reading BUSY catalog and reconciling voucher history...';
      _isSuccess = null;
    });

    final res = await _syncService.runLiveSync(fullSync: true);

    if (!mounted) return;

    setState(() {
      _isSyncing = false;
      _lastResult = res;
      _isSuccess = res.success;
      _statusMessage = res.message;
    });
  }

  Future<void> _stopSync() async {
    try {
      await _syncService.stopSync();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = error.toString();
        _isSuccess = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      backgroundColor: Colors.white,
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 8 : 20,
        vertical: compact ? 12 : 24,
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Padding(
          padding: EdgeInsets.all(compact ? 16 : 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [Color(0xFF0F172A), Color(0xFF2563EB)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.sync_alt_rounded,
                        color: Colors.white,
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 14),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'BUSY SQL Live Sync Bridge',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                          Text(
                            'Real-time non-locking sync for Challans, Bills & Purchases',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF64748B),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, color: Color(0xFF94A3B8)),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Industrial Safety Notice Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF0FDF4),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFBBF7D0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.lock_outline_rounded,
                        size: 20,
                        color: Color(0xFF16A34A),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Strict 100% Read-Only: BusyBridge ERP only reads data from BUSY and never writes, modifies, or deletes any BUSY records. Zero-Lock WITH (NOLOCK) queries (<15ms) ensure counter billing speed is 100% unaffected.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: Color(0xFF15803D),
                            fontWeight: FontWeight.w600,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Auto-Detect from Local BUSY Row
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 8,
                  children: [
                    const Text(
                      'SQL Connection Settings',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1E293B),
                      ),
                    ),
                    InkWell(
                      onTap: _autoDetectConfig,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.auto_fix_high_rounded,
                              size: 14,
                              color: Color(0xFF2563EB),
                            ),
                            SizedBox(width: 6),
                            Text(
                              'Auto-Detect from Local BUSY',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),

                // SQL Connection Fields
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _serverController,
                        style: const TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                        ),
                        decoration: InputDecoration(
                          labelText: 'SQL Server Instance',
                          hintText: r'SERVER\SQL2017 or 192.168.1.100\SQL2017',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _dbController,
                        style: const TextStyle(
                          fontSize: 13,
                          fontFamily: 'monospace',
                        ),
                        decoration: InputDecoration(
                          labelText: 'Database Name',
                          hintText: 'BusyComp0001_db1',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.lan_rounded,
                        size: 14,
                        color: Color(0xFF64748B),
                      ),
                      const SizedBox(width: 6),
                      const Expanded(
                        child: Text(
                          r'Tip: Use "Auto-Detect" or enter LAN Server (e.g. SERVER\SQL2017) & DB',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                      InkWell(
                        onTap: () {
                          setState(() {
                            _serverController.text = r'localhost\SQL2017';
                            _dbController.text = 'BusyComp0001_db1';
                            _authType = 'sql';
                            _userController.text = 'SA';
                            _passController.text = '';
                          });
                        },
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 2,
                          ),
                          child: Text(
                            'Quick Fill',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF2563EB),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Authentication Toggle
                Row(
                  children: [
                    const Text(
                      'Authentication: ',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF475569),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text(
                        'Windows Auth (Trusted)',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected: _authType == 'windows',
                      onSelected: (val) =>
                          setState(() => _authType = 'windows'),
                    ),
                    const SizedBox(width: 8),
                    ChoiceChip(
                      label: const Text(
                        'SQL Server Auth (sa)',
                        style: TextStyle(fontSize: 11.5),
                      ),
                      selected: _authType == 'sql',
                      onSelected: (val) => setState(() => _authType = 'sql'),
                    ),
                  ],
                ),

                if (_authType == 'sql') ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _userController,
                          decoration: InputDecoration(
                            labelText: 'User ID',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _passController,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: 'Password',
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],

                const SizedBox(height: 16),
                const Divider(),
                const SizedBox(height: 10),

                // Auto Sync Controls
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 8,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Background Auto-Sync',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        Text(
                          'Quietly syncs deltas every $_intervalSeconds seconds in background',
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    Switch(
                      value: _isAutoSync,
                      activeTrackColor: const Color(0xFF2563EB),
                      onChanged: (val) {
                        setState(() => _isAutoSync = val);
                        _syncService.saveConfig(
                          _buildConfig().copyWith(isAutoSyncEnabled: val),
                        );
                      },
                    ),
                  ],
                ),

                if (_isAutoSync) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Text(
                        'Sync Interval: ',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      for (final sec in [30, 60, 120, 300])
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: ChoiceChip(
                            label: Text(
                              sec < 60
                                  ? '${sec}s'
                                  : '${sec ~/ 60}m${sec == 60 ? ' (Rec)' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: _intervalSeconds == sec
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: _intervalSeconds == sec,
                            onSelected: (selected) {
                              if (selected) {
                                setState(() => _intervalSeconds = sec);
                                _syncService.saveConfig(
                                  _buildConfig().copyWith(
                                    syncIntervalSeconds: sec,
                                  ),
                                );
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ],

                if (Platform.isWindows) ...[
                  const SizedBox(height: 12),
                  // Windows Auto-Start on Boot Card
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(6),
                                    decoration: BoxDecoration(
                                      color: _isRegistryActive
                                          ? const Color(0xFFDCFCE7)
                                          : const Color(0xFFE2E8F0),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Icon(
                                      Icons.power_settings_new_rounded,
                                      size: 16,
                                      color: _isRegistryActive
                                          ? const Color(0xFF16A34A)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Auto-Start with Windows (Desktop)',
                                          style: TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF0F172A),
                                          ),
                                        ),
                                        Text(
                                          _isRegistryActive
                                              ? 'Active in Windows Registry - Starts on PC boot automatically'
                                              : 'Starts on PC boot to continuously read BUSY updates',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: _isRegistryActive
                                                ? const Color(0xFF15803D)
                                                : const Color(0xFF64748B),
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Switch(
                              value: _autoStartWithWindows,
                              activeTrackColor: const Color(0xFF16A34A),
                              onChanged: (val) async {
                                setState(() => _autoStartWithWindows = val);
                                await WindowsStartupService.setAutoStart(val);
                                final active =
                                    await WindowsStartupService.isAutoStartEnabled();
                                if (mounted) {
                                  setState(() => _isRegistryActive = active);
                                }
                                await _syncService.saveConfig(
                                  _buildConfig().copyWith(
                                    autoStartWithWindows: val,
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Multi-PC Safe Concurrency: Host PC (with BUSY SQL) and LAN Client PCs can both keep this app open simultaneously. Idempotent voucher tracking guarantees zero duplicate deductions or conflicts across machines.',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Color(0xFF475569),
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Status Message Box
                if (_isSyncing) ...[
                  const SizedBox(height: 14),
                  ValueListenableBuilder<BusySyncProgress>(
                    valueListenable: _syncService.progressNotifier,
                    builder: (context, progress, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LinearProgressIndicator(
                          value: progress.fraction > 0
                              ? progress.fraction
                              : null,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          progress.total > 0
                              ? '${progress.message} (${progress.completed}/${progress.total})'
                              : progress.message,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF1E40AF),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_statusMessage != null) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: _isSuccess == true
                          ? const Color(0xFFECFDF5)
                          : _isSuccess == false
                          ? const Color(0xFFFEF2F2)
                          : const Color(0xFFEFF6FF),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _isSuccess == true
                            ? const Color(0xFFA7F3D0)
                            : _isSuccess == false
                            ? const Color(0xFFFECACA)
                            : const Color(0xFFBFDBFE),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          _isSuccess == true
                              ? Icons.check_circle_rounded
                              : _isSuccess == false
                              ? Icons.error_rounded
                              : Icons.sync_rounded,
                          size: 16,
                          color: _isSuccess == true
                              ? const Color(0xFF059669)
                              : _isSuccess == false
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF2563EB),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _statusMessage!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: _isSuccess == true
                                  ? const Color(0xFF065F46)
                                  : _isSuccess == false
                                  ? const Color(0xFF991B1B)
                                  : const Color(0xFF1E40AF),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                // Last Sync Summary Badges
                if (_lastResult != null && _lastResult!.success) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'LAST SYNC METRICS:',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF64748B),
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            _buildMetricChip(
                              'New SKUs',
                              '+${_lastResult!.newItemsCount}',
                              const Color(0xFF2563EB),
                            ),
                            _buildMetricChip(
                              'Prices Updated',
                              '${_lastResult!.pricesUpdatedCount}',
                              const Color(0xFF0D9488),
                            ),
                            _buildMetricChip(
                              'Challans',
                              '${_lastResult!.challansProcessed}',
                              const Color(0xFFD97706),
                            ),
                            _buildMetricChip(
                              'Invoices',
                              '${_lastResult!.invoicesProcessed}',
                              const Color(0xFF0284C7),
                            ),
                            _buildMetricChip(
                              'Purchases',
                              '+${_lastResult!.purchasesProcessed}',
                              const Color(0xFF059669),
                            ),
                            _buildMetricChip(
                              'Sales Returns',
                              '+${_lastResult!.salesReturnsProcessed}',
                              const Color(0xFF7C3AED),
                            ),
                            _buildMetricChip(
                              'Purchase Returns',
                              '-${_lastResult!.purchaseReturnsProcessed}',
                              const Color(0xFFE11D48),
                            ),
                            _buildMetricChip(
                              'Stock Journals',
                              '${_lastResult!.stockJournalsProcessed}',
                              const Color(0xFF9333EA),
                            ),
                            _buildMetricChip(
                              'Double-Deductions Prevented',
                              '${_lastResult!.doubleDeductionsPrevented}',
                              const Color(0xFF16A34A),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 22),

                // Footer Buttons
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      icon: _isTesting
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.cable_rounded, size: 16),
                      label: Text(
                        _isTesting ? 'Testing...' : 'Test Connection',
                      ),
                      onPressed: (_isTesting || _isSyncing)
                          ? null
                          : _testConnection,
                    ),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Close'),
                        ),
                        const SizedBox(width: 4),
                        ElevatedButton.icon(
                          icon: _isSyncing
                              ? const Icon(Icons.stop_rounded, size: 16)
                              : const Icon(Icons.sync_rounded, size: 16),
                          label: Text(
                            _isSyncing ? 'Stop Sync' : 'Sync All from BUSY',
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _isSyncing
                                ? const Color(0xFFDC2626)
                                : const Color(0xFF2563EB),
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: _isTesting
                              ? null
                              : (_isSyncing ? _stopSync : _runSyncNow),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricChip(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: const TextStyle(fontSize: 11, color: Color(0xFF475569)),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.bold,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}
