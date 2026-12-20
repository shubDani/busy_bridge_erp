import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';

import '../models/models.dart';
import '../utils/app_storage_helper.dart';
import 'party_ledger_service.dart';
import 'supabase_service.dart';
import 'windows_startup_service.dart';

/// Simple async mutex for preventing concurrent sync operations
/// (Replaces package:async/async.dart AsyncLock to avoid extra dependency)
class AsyncLock {
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();
  bool _locked = false;

  Future<T> synchronized<T>(FutureOr<T> Function() action) async {
    final completer = Completer<void>();
    _waiters.add(completer);

    // Wait until we're at the front and can acquire the lock
    while (true) {
      if (!_locked && _waiters.first == completer) {
        _locked = true;
        _waiters.removeFirst();
        break;
      }
      await completer.future;
    }

    try {
      return await action();
    } finally {
      _locked = false;
      if (_waiters.isNotEmpty) {
        _waiters.first.complete();
      }
    }
  }
}

class BusySqlConfig {
  final String server;
  final String database;
  final String authType; // 'windows' or 'sql'
  final String username;
  final String password;
  final int syncIntervalSeconds;
  final bool isAutoSyncEnabled;
  final bool autoStartWithWindows;
  final DateTime? lastSyncTime;
  final int? lastSyncVchCode;
  final int? changeTrackingVersion;
  final bool enableChangeDetection;
  final int changeDetectionIntervalSeconds;

  BusySqlConfig({
    this.server = r'localhost\SQL2017',
    this.database = 'BusyComp0001_db1',
    this.authType = 'sql',
    this.username = 'SA',
    this.password = '',
    this.syncIntervalSeconds = 300, // 5 minutes default (was 60)
    this.isAutoSyncEnabled = false,
    this.autoStartWithWindows = true,
    this.lastSyncTime,
    this.lastSyncVchCode,
    this.changeTrackingVersion,
    this.enableChangeDetection = false, // Default false to prevent high polling overhead on BUSY
    this.changeDetectionIntervalSeconds = 10,
  });

  factory BusySqlConfig.fromMap(Map<String, dynamic> map) {
    DateTime? lastSync;
    if (map['lastSyncTime'] != null) {
      lastSync = DateTime.tryParse(map['lastSyncTime'].toString());
    }
    return BusySqlConfig(
      server: map['server'] ?? r'localhost\SQL2017',
      database: map['database'] ?? 'BusyComp0001_db1',
      authType: map['authType'] ?? 'sql',
      username: map['username'] ?? 'SA',
      password: map['password'] ?? '',
      syncIntervalSeconds: map['syncIntervalSeconds'] is int
          ? map['syncIntervalSeconds']
          : 120, // 2 minutes default
      isAutoSyncEnabled: map['isAutoSyncEnabled'] == true,
      autoStartWithWindows:
          map['autoStartWithWindows'] != false, // Default true on desktop
      lastSyncTime: lastSync,
      lastSyncVchCode: int.tryParse(map['lastSyncVchCode']?.toString() ?? ''),
      changeTrackingVersion: int.tryParse(map['changeTrackingVersion']?.toString() ?? ''),
      enableChangeDetection: map['enableChangeDetection'] == true, // Explicit opt-in only
      changeDetectionIntervalSeconds: map['changeDetectionIntervalSeconds'] is int
          ? map['changeDetectionIntervalSeconds']
          : 10,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'server': server,
      'database': database,
      'authType': authType,
      'username': username,
      'password': password,
      'syncIntervalSeconds': syncIntervalSeconds,
      'isAutoSyncEnabled': isAutoSyncEnabled,
      'autoStartWithWindows': autoStartWithWindows,
      'lastSyncTime': lastSyncTime?.toIso8601String(),
      'lastSyncVchCode': lastSyncVchCode,
      'changeTrackingVersion': changeTrackingVersion,
      'enableChangeDetection': enableChangeDetection,
      'changeDetectionIntervalSeconds': changeDetectionIntervalSeconds,
    };
  }

  BusySqlConfig copyWith({
    String? server,
    String? database,
    String? authType,
    String? username,
    String? password,
    int? syncIntervalSeconds,
    bool? isAutoSyncEnabled,
    bool? autoStartWithWindows,
    DateTime? lastSyncTime,
    int? lastSyncVchCode,
    int? changeTrackingVersion,
    bool? enableChangeDetection,
    int? changeDetectionIntervalSeconds,
  }) {
    return BusySqlConfig(
      server: server ?? this.server,
      database: database ?? this.database,
      authType: authType ?? this.authType,
      username: username ?? this.username,
      password: password ?? this.password,
      syncIntervalSeconds: syncIntervalSeconds ?? this.syncIntervalSeconds,
      isAutoSyncEnabled: isAutoSyncEnabled ?? this.isAutoSyncEnabled,
      autoStartWithWindows: autoStartWithWindows ?? this.autoStartWithWindows,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      lastSyncVchCode: lastSyncVchCode ?? this.lastSyncVchCode,
      changeTrackingVersion: changeTrackingVersion ?? this.changeTrackingVersion,
      enableChangeDetection: enableChangeDetection ?? this.enableChangeDetection,
      changeDetectionIntervalSeconds: changeDetectionIntervalSeconds ?? this.changeDetectionIntervalSeconds,
    );
  }

  String buildConnectionString() {
    if (authType == 'windows') {
      return 'Server=$server;Database=$database;Trusted_Connection=True;Encrypt=False;TrustServerCertificate=True;Connection Timeout=10;Application Name=BusyBridge_ERP_Sync;';
    } else {
      return 'Server=$server;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=10;Application Name=BusyBridge_ERP_Sync;';
    }
  }
}

class BusySyncResult {
  final bool success;
  final String message;
  final int newItemsCount;
  final int pricesUpdatedCount;
  final int challansProcessed;
  final int invoicesProcessed;
  final int purchasesProcessed;
  final int salesReturnsProcessed;
  final int purchaseReturnsProcessed;
  final int stockJournalsProcessed;
  final int doubleDeductionsPrevented;
  final DateTime syncTimestamp;

  BusySyncResult({
    required this.success,
    required this.message,
    this.newItemsCount = 0,
    this.pricesUpdatedCount = 0,
    this.challansProcessed = 0,
    this.invoicesProcessed = 0,
    this.purchasesProcessed = 0,
    this.salesReturnsProcessed = 0,
    this.purchaseReturnsProcessed = 0,
    this.stockJournalsProcessed = 0,
    this.doubleDeductionsPrevented = 0,
    DateTime? syncTimestamp,
  }) : syncTimestamp = syncTimestamp ?? DateTime.now();
}

class BusySyncProgress {
  final bool isRunning;
  final double fraction;
  final String message;
  final int completed;
  final int total;

  const BusySyncProgress({
    this.isRunning = false,
    this.fraction = 0,
    this.message = '',
    this.completed = 0,
    this.total = 0,
  });
}

class BusySyncActivity {
  final DateTime timestamp;
  final String type;
  final String summary;
  final Map<String, dynamic> details;

  const BusySyncActivity({
    required this.timestamp,
    required this.type,
    required this.summary,
    required this.details,
  });

  factory BusySyncActivity.fromMap(Map<String, dynamic> map) {
    return BusySyncActivity(
      timestamp:
          DateTime.tryParse(map['timestamp']?.toString() ?? '') ??
          DateTime.now(),
      type: map['type']?.toString() ?? 'BUSY',
      summary: map['summary']?.toString() ?? '',
      details: Map<String, dynamic>.from(map['details'] as Map? ?? const {}),
    );
  }

  Map<String, dynamic> toMap() => {
    'timestamp': timestamp.toIso8601String(),
    'type': type,
    'summary': summary,
    'details': details,
  };
}

class _BusySyncProcessingInput {
  final List<Map<String, dynamic>> rawMasters;
  final List<Map<String, dynamic>> rawVouchers;
  final List<ItemModel> currentCatalog;
  final List<StockLogModel> currentLogs;
  final bool reconcileStockFromBusy;
  final SendPort progressPort;

  const _BusySyncProcessingInput({
    required this.rawMasters,
    required this.rawVouchers,
    required this.currentCatalog,
    required this.currentLogs,
    required this.reconcileStockFromBusy,
    required this.progressPort,
  });
}

class _BusySyncProcessingOutput {
  final BusySyncResult result;
  final List<ItemModel> changedItems;
  final List<StockLogModel> changedLogs;

  const _BusySyncProcessingOutput({
    required this.result,
    required this.changedItems,
    required this.changedLogs,
  });
}

Map<String, dynamic> _decodeBusySqlResponse(String json) =>
    Map<String, dynamic>.from(jsonDecode(json) as Map);

_BusySyncProcessingOutput _processBusySyncInBackground(
  _BusySyncProcessingInput input,
) {
  final changedItemsById = <String, ItemModel>{};
  final changedLogs = <StockLogModel>[];
  final result = BusySqlSyncService.processRawBusyData(
    rawMasters: input.rawMasters,
    rawVouchers: input.rawVouchers,
    currentCatalog: input.currentCatalog,
    currentLogs: input.currentLogs,
    reconcileStockFromBusy: input.reconcileStockFromBusy,
    onItemAdded: (item) => changedItemsById[item.id] = item,
    onItemUpdated: (item) => changedItemsById[item.id] = item,
    onLogAdded: changedLogs.add,
    onProgress: (stage, completed, total) {
      input.progressPort.send([stage, completed, total]);
    },
  );
  return _BusySyncProcessingOutput(
    result: result,
    changedItems: changedItemsById.values.toList(),
    changedLogs: changedLogs,
  );
}

/// Service managing non-intrusive, read-only live sync between
/// BUSY Microsoft SQL Server and BusyBridge ERP.
class BusySqlSyncService {
  static final BusySqlSyncService _instance = BusySqlSyncService._internal();
  factory BusySqlSyncService() => _instance;
  BusySqlSyncService._internal();

  BusySqlConfig _config = BusySqlConfig();
  BusySqlConfig get config => _config;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;
  Process? _activeSyncProcess;
  bool _cancelRequested = false;
  Completer<void>? _syncStopped;

  Timer? _periodicTimer;
  final ValueNotifier<BusySyncResult?> lastSyncResultNotifier =
      ValueNotifier<BusySyncResult?>(null);
  final ValueNotifier<bool> isSyncingNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<BusySyncProgress> progressNotifier = ValueNotifier(
    const BusySyncProgress(),
  );
  final ValueNotifier<DateTime?> nextSyncTimeNotifier =
      ValueNotifier<DateTime?>(null);
  final ValueNotifier<List<BusySyncActivity>> activityNotifier = ValueNotifier(
    const [],
  );
  bool _activityLoaded = false;

  // Change detection state
  int? _lastChangeTrackingVersion;
  Timer? _changeDetectionTimer;
  final AsyncLock _syncLock = AsyncLock(); // prevents concurrent sync races
  static const Set<String> _fullSyncRequiredTables = {'FULL_SYNC_REQUIRED'};

  bool get isPeriodicSyncActive =>
      _periodicTimer != null && _periodicTimer!.isActive;

  Future<void> prepareForDataWipe() async {
    if (_isSyncing) {
      throw StateError(
        'Wait for the current BUSY sync to finish before wiping data.',
      );
    }
    stopPeriodicSync();
  }

  Future<void> stopSync() async {
    if (!_isSyncing) return;
    _cancelRequested = true;
    final process = _activeSyncProcess;
    if (process != null) {
      process.kill();
    }
    progressNotifier.value = BusySyncProgress(
      isRunning: true,
      fraction: progressNotifier.value.fraction,
      message: 'Stopping BUSY sync safely...',
      completed: progressNotifier.value.completed,
      total: progressNotifier.value.total,
    );
    await _syncStopped?.future;
  }

  Future<void> waitForSyncToStop() async {
    if (_isSyncing) await _syncStopped?.future;
  }

  Future<void> resetAfterDataWipe() async {
    if (_isSyncing) {
      throw StateError('Cannot reset BUSY sync state while a sync is running.');
    }
    stopPeriodicSync();
    final clearedConfig = BusySqlConfig(
      server: _config.server,
      database: _config.database,
      authType: _config.authType,
      username: _config.username,
      password: _config.password,
      syncIntervalSeconds: _config.syncIntervalSeconds,
      isAutoSyncEnabled: false,
      autoStartWithWindows: _config.autoStartWithWindows,
    );

    final dir = await AppStorageHelper.getDataDirectory();
    final configFile = File('${dir.path}/busy_sql_config.json');
    final activityFile = File('${dir.path}/busy_sync_activity.json');
    await configFile.writeAsString(
      jsonEncode(clearedConfig.toMap()),
      flush: true,
    );
    await activityFile.writeAsString('[]', flush: true);

    _config = clearedConfig;
    _activityLoaded = true;
    activityNotifier.value = const [];
    lastSyncResultNotifier.value = null;
  }

  static bool _sameBusyLog(StockLogModel first, StockLogModel second) {
    return first.id == second.id &&
        first.itemId == second.itemId &&
        first.itemName == second.itemName &&
        first.action == second.action &&
        (first.change - second.change).abs() < 0.0001 &&
        first.unit == second.unit &&
        first.timestamp == second.timestamp &&
        first.partyName == second.partyName &&
        first.voucherType == second.voucherType &&
        first.voucherNo == second.voucherNo &&
        first.refChallanNos == second.refChallanNos &&
        (first.rate - second.rate).abs() < 0.0001 &&
        first.affectsStock == second.affectsStock;
  }

  static bool _sameItem(ItemModel first, ItemModel second) {
    return first.id == second.id &&
        first.name == second.name &&
        first.group == second.group &&
        (first.stock - second.stock).abs() < 0.0001 &&
        first.unit == second.unit &&
        first.alias == second.alias &&
        (first.salePrice - second.salePrice).abs() < 0.0001 &&
        (first.purchasePrice - second.purchasePrice).abs() < 0.0001 &&
        first.hsnCode == second.hsnCode &&
        first.mrp == second.mrp &&
        first.format == second.format &&
        first.packagingParentId == second.packagingParentId &&
        (first.packagingFactor - second.packagingFactor).abs() < 0.0001 &&
        first.lastSupplier == second.lastSupplier &&
        (first.lastPurchaseRate - second.lastPurchaseRate).abs() < 0.0001;
  }

  static List<Map<String, dynamic>> normalizeSqlRows(dynamic value) {
    if (value == null) return [];
    if (value is List) {
      return value.map((row) => Map<String, dynamic>.from(row as Map)).toList();
    }
    if (value is Map) {
      return [Map<String, dynamic>.from(value)];
    }
    throw FormatException(
      'Expected BUSY SQL rows as a JSON object or array, received ${value.runtimeType}.',
    );
  }

  static List<Map<String, dynamic>> aggregateVoucherLines(
    List<Map<String, dynamic>> rows,
  ) {
    final aggregated = <Map<String, dynamic>>[];
    final indexesByKey = <String, int>{};
    final quantities = <double>[];
    final weightedRates = <double>[];
    final stockChanges = <double>[];

    double numberValue(dynamic value) {
      if (value is num) return value.toDouble();
      return double.tryParse(value?.toString() ?? '') ?? 0.0;
    }

    for (final row in rows) {
      final voucherCode = (row['vch_code'] ?? row['VchCode'] ?? '')
          .toString()
          .trim();
      final itemCode = (row['busy_item_code'] ?? row['ItemCode'] ?? '')
          .toString()
          .trim();
      final quantity = numberValue(row['qty']);
      final rate = numberValue(row['rate']);
      final isStockJournal =
          int.tryParse((row['vch_type'] ?? row['VchType'] ?? '0').toString()) ==
          8;
      final stockChange = isStockJournal
          ? numberValue(row['stock_change'] ?? row['signed_qty'] ?? quantity)
          : 0.0;
      if (voucherCode.isEmpty || itemCode.isEmpty) {
        aggregated.add(Map<String, dynamic>.from(row));
        quantities.add(isStockJournal ? stockChange.abs() : quantity);
        weightedRates.add(quantity * rate);
        stockChanges.add(stockChange);
        continue;
      }

      final key = '${voucherCode.toLowerCase()}|${itemCode.toLowerCase()}';
      final index = indexesByKey[key];
      if (index == null) {
        indexesByKey[key] = aggregated.length;
        aggregated.add(Map<String, dynamic>.from(row));
        quantities.add(isStockJournal ? stockChange.abs() : quantity);
        weightedRates.add(quantity * rate);
        stockChanges.add(stockChange);
      } else {
        quantities[index] += isStockJournal ? stockChange.abs() : quantity;
        weightedRates[index] += quantity * rate;
        stockChanges[index] += stockChange;
        aggregated[index]['qty'] = isStockJournal
            ? stockChanges[index].abs()
            : quantities[index];
      }
    }

    for (var index = 0; index < aggregated.length; index++) {
      final isStockJournal =
          int.tryParse(
            (aggregated[index]['vch_type'] ??
                    aggregated[index]['VchType'] ??
                    '0')
                .toString(),
          ) ==
          8;
      if (isStockJournal) {
        aggregated[index]['qty'] = stockChanges[index].abs();
        aggregated[index]['stock_change'] = stockChanges[index];
      }
      if (quantities[index] > 0) {
        aggregated[index]['rate'] = weightedRates[index] / quantities[index];
      }
    }
    return aggregated;
  }

  /// Starts the periodic background sync timer
  void startPeriodicSync() {
    if (_periodicTimer != null && _periodicTimer!.isActive) return;

    final intervalSeconds = _config.syncIntervalSeconds > 0
        ? _config.syncIntervalSeconds
        : 60;
    final interval = Duration(seconds: intervalSeconds);
    nextSyncTimeNotifier.value = DateTime.now().add(interval);

    _periodicTimer = Timer.periodic(interval, (_) async {
      await runLiveSync();
      nextSyncTimeNotifier.value = DateTime.now().add(interval);
    });

    // Also trigger an immediate initial sync in background after a brief delay
    Future.delayed(const Duration(seconds: 2), () {
      if (_config.isAutoSyncEnabled) {
        runLiveSync();
      }
    });

    debugPrint(
      'BusySqlSyncService: Periodic background sync started (every ${intervalSeconds}s).',
    );
  }

  /// Stops the periodic background sync timer
  void stopPeriodicSync() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
    nextSyncTimeNotifier.value = null;
    stopChangeDetection(); // Also stop change detection
    debugPrint('BusySqlSyncService: Periodic background sync stopped.');
  }

  // ===========================================================================
  // CHANGE DETECTION ENGINE (SQL Server Change Tracking)
  // ===========================================================================

  /// Verifies database connectivity before sync operations
  Future<void> verifyConnection() async {
    if (!Platform.isWindows) return;
    final connStr = _config.buildConnectionString().replaceAll("'", "''");
    final psScript = r'''
Add-Type -AssemblyName System.Data
$ErrorActionPreference = 'Stop'
try {
    $conn = New-Object System.Data.SqlClient.SqlConnection('__CONN_STR__')
    $conn.Open()
    $cmd = $conn.CreateCommand()
    $cmd.CommandText = "SELECT 1"
    $cmd.ExecuteNonQuery() | Out-Null
    $conn.Close()
    @{ success = $true } | ConvertTo-Json
} catch {
    @{ success = $false, message = $_.Exception.Message } | ConvertTo-Json
}
'''.replaceAll('__CONN_STR__', connStr);
    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        psScript,
      ]);
      final out = result.stdout.toString().trim();
      if (out.startsWith('{')) {
        final map = jsonDecode(out) as Map<String, dynamic>;
        if (map['success'] != true) {
          throw Exception('DB unreachable: ${map['message']}');
        }
      } else if (result.exitCode != 0) {
        throw Exception('DB connection failed: ${result.stderr}');
      }
    } catch (e) {
      throw Exception('Connection verification error: $e');
    }
  }

  /// Checks for changes using SQL Server Change Tracking
  /// Returns (hasChanges, newVersion, changedTables)
  /// If version gap detected (offline > retention), returns FULL_SYNC_REQUIRED
  Future<(bool, int?, Set<String>)> checkForBusyChanges() async {
    if (!Platform.isWindows) {
      return (false, null, <String>{});
    }

    final connStr = _config.buildConnectionString().replaceAll("'", "''");
    final lastVersion = _lastChangeTrackingVersion ?? 0;

    final psScript = r'''
Add-Type -AssemblyName System.Data
$ErrorActionPreference = 'Stop'
try {
    $conn = New-Object System.Data.SqlClient.SqlConnection('__CONN_STR__')
    $conn.Open()

    # Get current change tracking version
    $cmdVer = $conn.CreateCommand()
    $cmdVer.CommandText = "SELECT CHANGE_TRACKING_CURRENT_VERSION() AS current_version"
    $readerVer = $cmdVer.ExecuteReader()
    $currentVersion = 0
    if ($readerVer.Read()) { $currentVersion = $readerVer.GetInt64(0) }
    $readerVer.Close()

    # Get minimum valid version (for gap detection)
    $cmdMin = $conn.CreateCommand()
    $cmdMin.CommandText = "SELECT CHANGE_TRACKING_MIN_VALID_VERSION(OBJECT_ID('Tran1')) AS min_version"
    $readerMin = $cmdMin.ExecuteReader()
    $minValidVersion = 0
    if ($readerMin.Read()) { $minValidVersion = $readerMin.GetInt64(0) }
    $readerMin.Close()

    # Check each table for changes
    $changedTables = @()
    $tables = @('Tran1', 'Tran2', 'Master1', 'Folio1', 'MasterAddressInfo')
    foreach ($table in $tables) {
        $cmd = $conn.CreateCommand()
        $cmd.CommandText = "SELECT COUNT(1) FROM CHANGETABLE(CHANGES $table, $lastVersion) CT"
        $count = $cmd.ExecuteScalar()
        if ($count -ne $null -and [int64]$count -gt 0) {
            $changedTables += $table
        }
    }

    $conn.Close()

    # Check for version gap (offline longer than retention)
    $versionGap = $lastVersion -lt $minValidVersion

    @{
        success = $true
        currentVersion = $currentVersion
        minValidVersion = $minValidVersion
        lastVersion = $lastVersion
        changedTables = $changedTables
        versionGap = $versionGap
    } | ConvertTo-Json
} catch {
    @{ success = $false, message = $_.Exception.Message } | ConvertTo-Json
}
'''.replaceAll('__CONN_STR__', connStr).replaceAll('$lastVersion', lastVersion.toString());

    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        psScript,
      ]);
      final out = result.stdout.toString().trim();
      if (!out.startsWith('{')) {
        debugPrint('checkForBusyChanges: Unexpected output: $out');
        return (false, null, <String>{});
      }
      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) {
        debugPrint('checkForBusyChanges failed: ${map['message']}');
        if (map['message']?.toString().contains('Change tracking is not enabled') == true) {
          debugPrint('Stopping change detection timer because SQL Server Change Tracking is not enabled on this database.');
          stopChangeDetection();
        }
        return (false, null, <String>{});
      }

      final currentVersion = map['currentVersion'] as int? ?? 0;
      final minValidVersion = map['minValidVersion'] as int? ?? 0;
      final changedTablesRaw = map['changedTables'] as List? ?? [];
      final changedTables = changedTablesRaw.map((t) => t.toString()).toSet();
      final versionGap = map['versionGap'] == true;

      debugPrint('Change detection: currentVersion=$currentVersion, minValidVersion=$minValidVersion, lastVersion=$lastVersion, changedTables=$changedTables, versionGap=$versionGap');

      // Version gap detected - need full sync fallback
      if (versionGap) {
        debugPrint('Change tracking version gap detected (last: $lastVersion, minValid: $minValidVersion). Triggering full sync fallback.');
        return (true, currentVersion, _fullSyncRequiredTables);
      }

      // No changes
      if (changedTables.isEmpty) {
        return (false, currentVersion, <String>{});
      }

      return (true, currentVersion, changedTables);
    } catch (e) {
      debugPrint('checkForBusyChanges error: $e');
      return (false, null, <String>{});
    }
  }

  /// Parses change tracking JSON response (pure function for testability)
  static (bool hasChanges, int? newVersion, Set<String> changedTables) parseChangeTrackingResponse(Map<String, dynamic> json) {
    final success = json['success'] == true;
    if (!success) return (false, null, <String>{});
    final newVersion = json['currentVersion'] as int?;
    final changedTablesRaw = json['changedTables'] as List? ?? [];
    final changedTables = changedTablesRaw.map((t) => t.toString()).toSet();
    final hasChanges = changedTables.isNotEmpty;
    return (hasChanges, newVersion, changedTables);
  }

  /// Starts the 3-second change detection heartbeat
  void startChangeDetection() {
    if (!_config.enableChangeDetection) {
      debugPrint('Change detection disabled via config.');
      return;
    }
    if (_changeDetectionTimer != null && _changeDetectionTimer!.isActive) {
      debugPrint('Change detection already running.');
      return;
    }

    final intervalSeconds = _config.changeDetectionIntervalSeconds.clamp(1, 30);
    final interval = Duration(seconds: intervalSeconds);

    _changeDetectionTimer = Timer.periodic(interval, (_) async {
      // Skip if already syncing
      if (_isSyncing) {
        debugPrint('Change detection skipped: sync already in progress.');
        return;
      }

      final (hasChanges, newVersion, changedTables) = await checkForBusyChanges();

      if (!hasChanges) {
        // No changes, just update version if we got one
        if (newVersion != null && newVersion > (_lastChangeTrackingVersion ?? 0)) {
          _lastChangeTrackingVersion = newVersion;
          await _persistChangeTrackingVersion();
        }
        return;
      }

      debugPrint('Change detected in: $changedTables — triggering immediate delta sync');

      // Handle version gap (full sync required)
      if (changedTables == _fullSyncRequiredTables) {
        debugPrint('Version gap detected — running full sync to re-establish baseline.');
        final result = await runLiveSync(fullSync: true);
        if (result.success && newVersion != null) {
          _lastChangeTrackingVersion = newVersion;
          await _persistChangeTrackingVersion();
        }
        return;
      }

      // Store candidate version, only commit on successful sync
      final candidateVersion = newVersion;
      try {
        await _syncLock.synchronized(() => runLiveSync(fullSync: false));
        // Only advance version on successful sync
        if (candidateVersion != null && candidateVersion > (_lastChangeTrackingVersion ?? 0)) {
          _lastChangeTrackingVersion = candidateVersion;
          await _persistChangeTrackingVersion();
        }
      } catch (e) {
        debugPrint('Change detection sync failed, version not advanced: $e');
        // Version NOT advanced - will retry on next heartbeat
      }
    });

    debugPrint('BusySqlSyncService: Change detection started (every ${intervalSeconds}s).');
  }

  /// Stops the change detection heartbeat
  void stopChangeDetection() {
    _changeDetectionTimer?.cancel();
    _changeDetectionTimer = null;
    debugPrint('BusySqlSyncService: Change detection stopped.');
  }

  /// Persists change tracking version to config (atomic temp+rename)
  Future<void> _persistChangeTrackingVersion() async {
    if (_lastChangeTrackingVersion == null) return;
    try {
      final dir = await AppStorageHelper.getDataDirectory();
      final configFile = File('${dir.path}/busy_sql_config.json');
      final tempFile = File('${dir.path}/busy_sql_config.json.tmp');

      final updatedConfig = _config.copyWith(changeTrackingVersion: _lastChangeTrackingVersion);
      await tempFile.writeAsString(jsonEncode(updatedConfig.toMap()), flush: true);
      await tempFile.rename(configFile.path); // Atomic on Windows
      _config = updatedConfig;
    } catch (e) {
      debugPrint('Failed to persist change tracking version: $e');
    }
  }

  /// Loads change tracking version from config
  void _loadChangeTrackingVersion() {
    _lastChangeTrackingVersion = _config.changeTrackingVersion;
    if (_lastChangeTrackingVersion != null) {
      debugPrint('Loaded change tracking version: $_lastChangeTrackingVersion');
    }
  }

  /// Loads configuration from local persistent storage
  Future<void> loadConfig() async {
    try {
      final dir = await AppStorageHelper.getDataDirectory();
      await _loadActivity(File('${dir.path}/busy_sync_activity.json'));
      final file = File('${dir.path}/busy_sql_config.json');
      if (await file.exists()) {
        final content = await file.readAsString();
        final map = jsonDecode(content) as Map<String, dynamic>;
        final loaded = BusySqlConfig.fromMap(map);
        // If config has legacy or blank defaults, upgrade automatically to detected LAN configuration
        if (loaded.server == r'.\SQLEXPRESS' ||
            loaded.password.isEmpty ||
            loaded.database == 'BUSYDATA') {
          final detected = autoDetectLanConfig();
          if (detected != null) {
            _config = detected.copyWith(
              isAutoSyncEnabled: loaded.isAutoSyncEnabled,
              autoStartWithWindows: loaded.autoStartWithWindows,
              syncIntervalSeconds: loaded.syncIntervalSeconds,
            );
            await saveConfig(_config);
          } else {
            _config = loaded;
          }
        } else {
          _config = loaded;
        }
      } else {
        // Pre-populate LAN Server.Txt values only, keeping Auto-Sync OFF until user connects/syncs in Setup
        final detected = autoDetectLanConfig();
        if (detected != null) {
          _config = detected.copyWith(
            isAutoSyncEnabled: false,
            autoStartWithWindows: false,
          );
          await saveConfig(_config);
        }
      }

      // Sync Windows startup registry state if enabled
      if (Platform.isWindows && _config.autoStartWithWindows) {
        final isRegistered = await WindowsStartupService.isAutoStartEnabled();
        if (!isRegistered) {
          await WindowsStartupService.enableAutoStart();
        }
      }

      // Automatically launch background sync if enabled on desktop
      if (Platform.isWindows && _config.isAutoSyncEnabled) {
        startPeriodicSync();
      }

      // Load change tracking version and start change detection if enabled
      _loadChangeTrackingVersion();
      if (Platform.isWindows && _config.enableChangeDetection) {
        startChangeDetection();
      }
    } catch (e) {
      debugPrint('Error loading BusySqlConfig: $e');
    }
  }

  Future<void> _loadActivity(File file) async {
    if (_activityLoaded) return;
    _activityLoaded = true;
    if (!await file.exists()) return;
    final decoded = jsonDecode(await file.readAsString()) as List;
    final cutoff = DateTime.now().subtract(const Duration(hours: 2));
    final activities =
        decoded
            .map(
              (entry) => BusySyncActivity.fromMap(
                Map<String, dynamic>.from(entry as Map),
              ),
            )
            .where((entry) => entry.timestamp.isAfter(cutoff))
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    activityNotifier.value = List.unmodifiable(activities);
    if (activities.length != decoded.length) {
      await file.writeAsString(
        jsonEncode(activities.map((entry) => entry.toMap()).toList()),
        flush: true,
      );
    }
  }

  Future<void> _recordActivity(List<BusySyncActivity> incoming) async {
    final dir = await AppStorageHelper.getDataDirectory();
    final file = File('${dir.path}/busy_sync_activity.json');
    await _loadActivity(file);
    final cutoff = DateTime.now().subtract(const Duration(hours: 2));
    final current = activityNotifier.value;
    if (incoming.isEmpty) {
      final filtered = current.where((entry) => entry.timestamp.isAfter(cutoff)).toList();
      if (filtered.length == current.length) {
        // Nothing changed or expired, avoid redundant disk write
        return;
      }
      activityNotifier.value = List.unmodifiable(filtered);
      await file.writeAsString(
        jsonEncode(filtered.map((entry) => entry.toMap()).toList()),
        flush: true,
      );
      return;
    }
    final activities =
        [
            ...incoming,
            ...current,
          ].where((entry) => entry.timestamp.isAfter(cutoff)).toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
    activityNotifier.value = List.unmodifiable(activities);
    await file.writeAsString(
      jsonEncode(activities.map((entry) => entry.toMap()).toList()),
      flush: true,
    );
  }

  Future<void> pruneActivity() => _recordActivity(const []);

  /// Saves configuration to local persistent storage
  Future<void> saveConfig(BusySqlConfig newConfig) async {
    final oldConfig = _config;
    _config = newConfig;

    // Manage periodic background sync timer
    if (newConfig.isAutoSyncEnabled) {
      if (oldConfig.syncIntervalSeconds != newConfig.syncIntervalSeconds ||
          _periodicTimer == null) {
        stopPeriodicSync();
        startPeriodicSync();
      }
    } else {
      stopPeriodicSync();
    }

    // Manage change detection timer
    if (newConfig.enableChangeDetection != oldConfig.enableChangeDetection ||
        newConfig.changeDetectionIntervalSeconds != oldConfig.changeDetectionIntervalSeconds) {
      if (newConfig.enableChangeDetection) {
        startChangeDetection();
      } else {
        stopChangeDetection();
      }
    }

    // Manage Windows Auto-Start on PC boot
    if (Platform.isWindows &&
        newConfig.autoStartWithWindows != oldConfig.autoStartWithWindows) {
      await WindowsStartupService.setAutoStart(newConfig.autoStartWithWindows);
    }

    try {
      final dir = await AppStorageHelper.getDataDirectory();
      final file = File('${dir.path}/busy_sql_config.json');
      // Atomic write: write to temp file then rename
      final tempFile = File('${dir.path}/busy_sql_config.json.tmp');
      await tempFile.writeAsString(jsonEncode(newConfig.toMap()), flush: true);
      await tempFile.rename(file.path);
    } catch (e) {
      debugPrint('Error saving BusySqlConfig: $e');
    }
  }

  /// Attempts to automatically detect BUSY SQL Server LAN configuration
  /// from local BUSY installation files (e.g. C:\BusyWin\SYSTEM\Server.Txt).
  static BusySqlConfig? autoDetectLanConfig() {
    try {
      final possibleDrives = ['C', 'D', 'E', 'F'];
      File? serverTxtFile;
      for (final drive in possibleDrives) {
        final f = File('$drive:\\BusyWin\\SYSTEM\\Server.Txt');
        if (f.existsSync()) {
          serverTxtFile = f;
          break;
        }
      }

      if (serverTxtFile == null) return null;

      final content = serverTxtFile.readAsStringSync().trim();
      final tokens = content.split(';');
      if (tokens.length < 4) return null;

      final server = tokens[1].trim();
      final username = tokens[2].trim();
      final password = tokens[3].trim();

      // Find active company database name
      String dbName = 'BusyComp0001_db1';
      final busyWinDir = serverTxtFile.parent.parent;
      if (busyWinDir.existsSync()) {
        final compReg = RegExp(r'Comp(\d{4})\((\d{4})', caseSensitive: false);
        for (final entry in busyWinDir.listSync()) {
          if (entry is File) {
            final match = compReg.firstMatch(entry.path);
            if (match != null) {
              final compNum = match.group(1);
              final yr = match.group(2);
              dbName = 'BusyComp${compNum}_db1$yr';
              break;
            }
          }
        }
      }

      return BusySqlConfig(
        server: server,
        database: dbName,
        authType: 'sql',
        username: username,
        password: password,
      );
    } catch (e) {
      debugPrint('Error auto-detecting BUSY LAN config: $e');
      return null;
    }
  }

  /// Tests connectivity to Microsoft SQL Server using PowerShell ADO.NET
  Future<Map<String, dynamic>> testConnection(BusySqlConfig testCfg) async {
    if (!Platform.isWindows) {
      return {
        'success': false,
        'message': 'Direct SQL Server connection is currently supported on Windows workstations.',
      };
    }

    final connStr = testCfg.buildConnectionString().replaceAll("'", "''");
    final psScript =
        '''
Add-Type -AssemblyName System.Data
\$ErrorActionPreference = 'Stop'
try {
    \$conn = New-Object System.Data.SqlClient.SqlConnection('$connStr')
    \$conn.Open()
    \$cmd = \$conn.CreateCommand()
    \$cmd.CommandText = "SELECT DB_NAME() AS db, @@SERVERNAME AS srv, (SELECT COUNT(1) FROM Master1 WITH (NOLOCK) WHERE MasterType = 6) AS item_count"
    \$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
    \$dataset = New-Object System.Data.DataSet
    \$adapter.Fill(\$dataset) | Out-Null
    \$conn.Close()
    
    \$row = \$dataset.Tables[0].Rows[0]
    @{
        success = \$true
        database = \$row["db"]
        server = \$row["srv"]
        itemCount = \$row["item_count"]
        message = "Connected to BUSY database successfully over LAN!"
    } | ConvertTo-Json
} catch {
    @{
        success = \$false
        message = \$_.Exception.Message
    } | ConvertTo-Json
}
''';

    try {
      final result = await Process.run('powershell', [
        '-NoProfile',
        '-Command',
        psScript,
      ]);

      final out = result.stdout.toString().trim();
      if (out.isNotEmpty && out.startsWith('{')) {
        final map = jsonDecode(out) as Map<String, dynamic>;
        return {
          'success': map['success'] == true,
          'message': map['message']?.toString() ?? '',
          'itemCount': map['itemCount'],
          'server': map['server'],
          'database': map['database'],
        };
      }
      return {
        'success': false,
        'message': result.stderr.toString().isNotEmpty
            ? result.stderr.toString()
            : 'Failed to query SQL Server.',
      };
    } catch (e) {
      return {'success': false, 'message': 'Execution error: $e'};
    }
  }

  /// Core Pure Business Logic for Delta Ingestion.
  /// Decoupled from I/O so it is 100% deterministic and testable.
  static BusySyncResult processRawBusyData({
    required List<Map<String, dynamic>> rawMasters,
    required List<Map<String, dynamic>> rawVouchers,
    required List<ItemModel> currentCatalog,
    required List<StockLogModel> currentLogs,
    required void Function(ItemModel newItem) onItemAdded,
    required void Function(ItemModel updatedItem) onItemUpdated,
    required void Function(StockLogModel newLog) onLogAdded,
    bool reconcileStockFromBusy = false,
    void Function(String stage, int completed, int total)? onProgress,
  }) {
    int newItemsCount = 0;
    int pricesUpdatedCount = 0;
    int challansCount = 0;
    int invoicesCount = 0;
    int purchasesCount = 0;
    int salesReturnsCount = 0;
    int purchaseReturnsCount = 0;
    int stockJournalsCount = 0;
    int doubleDeductionPrevented = 0;
    final Map<String, StockLogModel> existingLogsById = {
      for (final log in currentLogs) log.id: log,
    };

    // Index existing catalog by Name, Alias, and ID for quick lookup
    final Map<String, ItemModel> itemByName = {};
    final Map<String, ItemModel> itemByCode = {};

    for (final it in currentCatalog) {
      itemByName[it.name.toLowerCase().trim()] = it;
      if (it.alias.isNotEmpty) {
        itemByCode[it.alias.toLowerCase().trim()] = it;
      }
      itemByCode[it.id.toLowerCase().trim()] = it;
    }

    // 1. DISCOVER NEW ITEMS & SYNC DAILY PRICING FROM BUSY MASTER1
    // (MRP, Sale Price, and Pur Price including Bill Rate + Transport Cost)
    for (var masterIndex = 0; masterIndex < rawMasters.length; masterIndex++) {
      final rawM = rawMasters[masterIndex];
      if (masterIndex == 0 ||
          masterIndex + 1 == rawMasters.length ||
          (masterIndex + 1) % 100 == 0) {
        onProgress?.call(
          'Updating item catalog',
          masterIndex + 1,
          rawMasters.length,
        );
      }
      final busyCode = (rawM['busy_code'] ?? rawM['Code'] ?? '').toString();
      final name = (rawM['item_name'] ?? rawM['Name'] ?? '').toString().trim();
      final alias = (rawM['alias'] ?? rawM['Alias'] ?? '').toString().trim();
      final group = (rawM['parent_group'] ?? rawM['Group'] ?? 'General')
          .toString()
          .trim();
      final unit = (rawM['unit'] ?? rawM['Unit'] ?? 'PCS').toString().trim();
      final opBal = (rawM['opening_stock'] is num)
          ? (rawM['opening_stock'] as num).toDouble()
          : 0.0;

      // Extract pricing from BUSY Master1
      // BUSY stores MRP in D2, sale price in D3, and purchase price in D4.
      final purPriceRaw =
          rawM['pur_price'] ?? rawM['PurPrice'] ?? rawM['D4'] ?? 0;
      final purPrice = (purPriceRaw is num)
          ? purPriceRaw.toDouble()
          : (double.tryParse(purPriceRaw.toString()) ?? 0.0);

      final lastPurRateRaw =
          rawM['last_pur_rate'] ?? rawM['LastPurRate'] ?? 0;
      final lastPurRate = (lastPurRateRaw is num)
          ? lastPurRateRaw.toDouble()
          : (double.tryParse(lastPurRateRaw.toString()) ?? 0.0);

      final lastSupplier =
          (rawM['last_supplier'] ?? rawM['LastSupplier'] ?? '').toString().trim();
      final lastPurDate =
          (rawM['last_pur_date'] ?? rawM['LastPurDate'] ?? '').toString().trim();
      final lastPurVchNo =
          (rawM['last_pur_vch_no'] ?? rawM['LastPurVchNo'] ?? '').toString().trim();

      final salePriceRaw =
          rawM['sale_price'] ?? rawM['SalePrice'] ?? rawM['D3'] ?? 0;
      final salePrice = (salePriceRaw is num)
          ? salePriceRaw.toDouble()
          : (double.tryParse(salePriceRaw.toString()) ?? 0.0);

      final mrpRaw = rawM['mrp'] ?? rawM['MRP'] ?? rawM['D2'] ?? '';
      String mrpString = '';
      if (mrpRaw is num) {
        if (mrpRaw > 0) {
          mrpString = (mrpRaw % 1 == 0)
              ? mrpRaw.toInt().toString()
              : mrpRaw.toStringAsFixed(2);
        }
      } else if (mrpRaw != null && mrpRaw.toString().trim().isNotEmpty) {
        final parsed = double.tryParse(mrpRaw.toString());
        if (parsed != null && parsed > 0) {
          mrpString = (parsed % 1 == 0)
              ? parsed.toInt().toString()
              : parsed.toStringAsFixed(2);
        } else {
          mrpString = mrpRaw.toString().trim();
        }
      }
      final hsnCode =
          (rawM['hsn_code'] ??
                  rawM['hsnCode'] ??
                  rawM['HSNCode'] ??
                  rawM['HSN'] ??
                  '')
              .toString()
              .trim();
      final hsnCodeAvailable =
          rawM['hsn_code_available'] == true ||
          rawM['hsn_code_available']?.toString() == '1' ||
          rawM['hsn_code_available']?.toString().toLowerCase() == 'true' ||
          rawM.containsKey('hsn_code') ||
          rawM.containsKey('hsnCode') ||
          rawM.containsKey('HSNCode') ||
          rawM.containsKey('HSN');

      if (name.isEmpty) continue;

      final existing =
          itemByName[name.toLowerCase()] ??
          itemByCode[alias.toLowerCase()] ??
          itemByCode[busyCode.toLowerCase()];
      if (existing == null) {
        // Brand new SKU created in BUSY
        final effectivePurPrice = purPrice > 0 ? purPrice : lastPurRate;
        final newItem = ItemModel(
          id: 'busy_$busyCode',
          name: name,
          alias: alias,
          group: group,
          unit: unit,
          stock: opBal,
          mrp: mrpString,
          hsnCode: hsnCode,
          salePrice: salePrice,
          purchasePrice: effectivePurPrice,
          lastPurchaseRate: lastPurRate,
          lastSupplier: lastSupplier,
          lastPurchaseDate: lastPurDate,
          lastPurchaseInvoice: lastPurVchNo,
        );
        itemByName[name.toLowerCase()] = newItem;
        if (newItem.alias.isNotEmpty) {
          itemByCode[newItem.alias.toLowerCase()] = newItem;
        }
        itemByCode[newItem.id.toLowerCase()] = newItem;
        if (busyCode.isNotEmpty) {
          itemByCode[busyCode.toLowerCase()] = newItem;
        }
        onItemAdded(newItem);
        newItemsCount++;
      } else {
        if (busyCode.isNotEmpty) {
          itemByCode[busyCode.toLowerCase()] = existing;
        }
        final effectivePurPrice = purPrice > 0
            ? purPrice
            : (existing.purchasePrice > 0 ? existing.purchasePrice : lastPurRate);
        final effectiveLastPurRate = lastPurRate > 0
            ? lastPurRate
            : existing.lastPurchaseRate;
        final effectiveLastSupplier = lastSupplier.isNotEmpty
            ? lastSupplier
            : existing.lastSupplier;
        final effectiveLastDate = lastPurDate.isNotEmpty
            ? lastPurDate
            : existing.lastPurchaseDate;
        final effectiveLastInvoice = lastPurVchNo.isNotEmpty
            ? lastPurVchNo
            : existing.lastPurchaseInvoice;

        final updated = existing.copyWith(
          name: name,
          alias: alias,
          group: group,
          unit: unit,
          mrp: mrpString,
          hsnCode: hsnCodeAvailable ? hsnCode : existing.hsnCode,
          salePrice: salePrice > 0 ? salePrice : existing.salePrice,
          purchasePrice: effectivePurPrice,
          lastPurchaseRate: effectiveLastPurRate,
          lastSupplier: effectiveLastSupplier,
          lastPurchaseDate: effectiveLastDate,
          lastPurchaseInvoice: effectiveLastInvoice,
        );
        final hasChanges =
            updated.name != existing.name ||
            updated.alias != existing.alias ||
            updated.group != existing.group ||
            updated.unit != existing.unit ||
            updated.mrp != existing.mrp ||
            updated.hsnCode != existing.hsnCode ||
            (updated.salePrice - existing.salePrice).abs() > 0.001 ||
            (updated.purchasePrice - existing.purchasePrice).abs() > 0.001 ||
            (updated.lastPurchaseRate - existing.lastPurchaseRate).abs() > 0.001 ||
            updated.lastSupplier != existing.lastSupplier ||
            updated.lastPurchaseDate != existing.lastPurchaseDate ||
            updated.lastPurchaseInvoice != existing.lastPurchaseInvoice;
        if (hasChanges) {
          itemByName[name.toLowerCase()] = updated;
          if (updated.alias.isNotEmpty) {
            itemByCode[updated.alias.toLowerCase()] = updated;
          }
          itemByCode[updated.id.toLowerCase()] = updated;
          if (busyCode.isNotEmpty) {
            itemByCode[busyCode.toLowerCase()] = updated;
          }
          onItemUpdated(updated);
          pricesUpdatedCount++;
        }
      }
    }

    // Index previous challan movements to detect conversions and prevent double deductions
    // Store lowercase trimmed voucher numbers for exact case-insensitive matching
    final Set<String> processedChallanNos = {};
    for (final log in currentLogs) {
      if (log.voucherNo.isNotEmpty &&
          log.voucherType.toLowerCase() == 'challan') {
        processedChallanNos.add(log.voucherNo.trim().toLowerCase());
      }
    }

    // 2. PROCESS VOUCHERS (CHALLANS, INVOICES, PURCHASES, SALES/PURCHASE RETURNS)
    final aggregatedVouchers = aggregateVoucherLines(rawVouchers);
    for (
      var voucherIndex = 0;
      voucherIndex < aggregatedVouchers.length;
      voucherIndex++
    ) {
      final vch = aggregatedVouchers[voucherIndex];
      if (voucherIndex == 0 ||
          voucherIndex + 1 == aggregatedVouchers.length ||
          (voucherIndex + 1) % 100 == 0) {
        onProgress?.call(
          'Reconciling vouchers',
          voucherIndex + 1,
          aggregatedVouchers.length,
        );
      }
      final vchCode = (vch['vch_code'] ?? vch['VchCode'] ?? '').toString();
      final vchType =
          int.tryParse((vch['vch_type'] ?? vch['VchType'] ?? '0').toString()) ??
          0;
      final vchNo = (vch['vch_no'] ?? vch['VchNo'] ?? '').toString().trim();
      final partyName =
          (vch['party_name'] ?? vch['PartyName'] ?? 'Counter Party')
              .toString()
              .trim();
      final itemName = (vch['item_name'] ?? vch['ItemName'] ?? '')
          .toString()
          .trim();
      final busyItemCode = (vch['busy_item_code'] ?? vch['ItemCode'] ?? '')
          .toString()
          .trim();
      final qty = (vch['qty'] is num)
          ? (vch['qty'] as num).toDouble()
          : (double.tryParse((vch['qty'] ?? '0').toString()) ?? 0.0);
      final stockChangeRaw = vch['stock_change'] ?? vch['signed_qty'];
      final stockChange = stockChangeRaw is num
          ? stockChangeRaw.toDouble()
          : double.tryParse(stockChangeRaw?.toString() ?? '') ?? 0.0;
      final rateRaw = (vch['rate'] is num)
          ? (vch['rate'] as num).toDouble()
          : (double.tryParse((vch['rate'] ?? '0').toString()) ?? 0.0);
      final amountRaw = (vch['amount'] is num)
          ? (vch['amount'] as num).toDouble()
          : (double.tryParse((vch['amount'] ?? '0').toString()) ?? 0.0);
      final rate = rateRaw > 0 ? rateRaw : (qty > 0 && amountRaw > 0 ? amountRaw / qty : 0.0);
      final refChallanNo = (vch['ref_challan_no'] ?? vch['RefChallanNo'] ?? '')
          .toString()
          .trim();
      final affectsStockRaw = vch['affects_stock'] ?? vch['AffectStock'] ?? 1;
      final busyAffectsStock =
          (affectsStockRaw == 1 || affectsStockRaw == true);

      // Parse voucher timestamp
      DateTime vchDate = DateTime.now();
      if (vch['vch_date'] != null) {
        vchDate =
            DateTime.tryParse(vch['vch_date'].toString()) ?? DateTime.now();
      }

      if (qty <= 0 && vchType != 8) continue;
      if (vchType == 8 && stockChange.abs() <= 0.0001) continue;

      // Locate item in catalog
      ItemModel? targetItem =
          itemByCode[busyItemCode.toLowerCase()] ??
          itemByName[itemName.toLowerCase()];
      if (targetItem == null) {
        // Fallback create item if not yet present
        targetItem = ItemModel(
          id: 'busy_$busyItemCode',
          name: itemName.isNotEmpty ? itemName : 'Item #$busyItemCode',
          unit: 'PCS',
          stock: 0.0,
        );
        itemByName[targetItem.name.toLowerCase()] = targetItem;
        onItemAdded(targetItem);
        newItemsCount++;
      }

      // Check if this exact voucher entry was already processed
      final logId = 'busy_${vchCode}_$busyItemCode';
      if (existingLogsById.containsKey(
        StockLogModel.busyDeletionMarkerId(logId),
      )) {
        continue;
      }
      final previousLog = existingLogsById[logId];
      if (previousLog != null) {
        targetItem = targetItem.copyWith(
          stock: targetItem.stock - previousLog.change,
        );
        itemByName[targetItem.name.toLowerCase()] = targetItem;
        itemByCode[targetItem.id.toLowerCase()] = targetItem;
      }

      void emitLog(StockLogModel log) {
        final previous = existingLogsById[log.id];
        if (previous == null || !_sameBusyLog(previous, log)) {
          onLogAdded(log);
        }
        existingLogsById[log.id] = log;
      }

      // =========================================================================
      // RULE 1: MATERIAL ISSUE TO PARTY / DELIVERY CHALLAN (BUSY VchType = 11)
      // Stock leaves warehouse physically. DEDUCT STOCK IMMEDIATELY.
      // Challans can stay on hold for multiple days before being billed.
      // =========================================================================
      if (vchType == 11) {
        final newStock = targetItem.stock - qty;
        final updatedItem = targetItem.copyWith(stock: newStock);
        itemByName[targetItem.name.toLowerCase()] = updatedItem;
        if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

        final log = StockLogModel(
          id: logId,
          itemId: targetItem.id,
          itemName: targetItem.name,
          action: 'Challan #$vchNo to $partyName',
          change: -qty,
          balance: newStock,
          unit: targetItem.unit,
          timestamp: vchDate,
          partyName: partyName,
          voucherType: 'Challan',
          voucherNo: vchNo,
          rate: rate,
          affectsStock: true,
          quantity: qty,
        );
        emitLog(log);
        processedChallanNos.add(vchNo.toLowerCase());
        challansCount++;
      }
      // =========================================================================
      // RULE 2: SALES INVOICE / BILL (BUSY VchType = 9 or VchType = 1)
      // Check if converted from one or multiple prior delivery challans (VchType 11).
      // PREVENT DOUBLE DEDUCTION GUARANTEE.
      // =========================================================================
      else if (vchType == 9 || vchType == 1) {
        // Parse individual challan tokens if multiple challans are combined
        final challanTokens = refChallanNo
            .split(RegExp(r'[,/|\s]+'))
            .map((s) => s.replaceAll(RegExp(r'[^0-9a-zA-Z\-_]'), '').trim())
            .where((s) => s.isNotEmpty)
            .toList();

        final matchesExistingChallan = challanTokens.any(
          (t) => processedChallanNos.contains(t.toLowerCase()),
        );

        final isBilledFromChallan =
            !busyAffectsStock ||
            refChallanNo.isNotEmpty ||
            matchesExistingChallan ||
            processedChallanNos.contains(vchNo.toLowerCase());

        if (isBilledFromChallan) {
          // GUARD TRIGGERED: Stock was already decremented when the challan(s) were issued.
          // DO NOT DEDUCT STOCK AGAIN!
          doubleDeductionPrevented++;

          final refText = challanTokens.isNotEmpty
              ? challanTokens.map((t) => '#$t').join(', ')
              : (refChallanNo.isNotEmpty ? '#$refChallanNo' : '#$vchNo');

          final log = StockLogModel(
            id: logId,
            itemId: targetItem.id,
            itemName: targetItem.name,
            action:
                'Invoice #$vchNo to $partyName (Billed from Challan $refText)',
            change: 0.0, // 0 Stock change
            balance: targetItem.stock,
            unit: targetItem.unit,
            timestamp: vchDate,
            partyName: partyName,
            voucherType: 'Invoice',
            voucherNo: vchNo,
            refChallanNos: refChallanNo.isNotEmpty
                ? refChallanNo
                : (matchesExistingChallan ? challanTokens.join(', ') : ''),
            rate: rate,
            affectsStock: false, // Flagged: no extra deduction
            quantity: qty,
          );
          emitLog(log);
          invoicesCount++;
        } else {
          // STANDALONE DIRECT INVOICE (No prior challan): Deduct stock normally
          final newStock = targetItem.stock - qty;
          final updatedItem = targetItem.copyWith(stock: newStock);
          itemByName[targetItem.name.toLowerCase()] = updatedItem;
          if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

          final log = StockLogModel(
            id: logId,
            itemId: targetItem.id,
            itemName: targetItem.name,
            action: 'Invoice #$vchNo to $partyName (Direct Sale)',
            change: -qty,
            balance: newStock,
            unit: targetItem.unit,
            timestamp: vchDate,
            partyName: partyName,
            voucherType: 'Invoice',
            voucherNo: vchNo,
            rate: rate,
            affectsStock: true,
            quantity: qty,
          );
          emitLog(log);
          invoicesCount++;
        }
      }
      // =========================================================================
      // RULE 3: PURCHASE INVOICE / INWARD (VchType = 2)
      // Goods arrive from vendor. ADD STOCK + SAVE SUPPLIER MEMORY FOR POs
      // =========================================================================
      else if (vchType == 2) {
        final newStock = targetItem.stock + qty;
        final dateFormatted =
            "${vchDate.day.toString().padLeft(2, '0')}-${vchDate.month.toString().padLeft(2, '0')}-${vchDate.year}";

        // Save supplier memory onto item for automated procurement & RFQ
        final updatedItem = targetItem.copyWith(
          stock: newStock,
          lastSupplier: partyName,
          lastPurchaseRate: rate,
          lastPurchaseDate: dateFormatted,
          lastPurchaseInvoice: vchNo,
          purchasePrice: targetItem.purchasePrice > 0
              ? targetItem.purchasePrice
              : (rate > 0 ? rate : targetItem.purchasePrice),
        );
        itemByName[targetItem.name.toLowerCase()] = updatedItem;
        if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

        final log = StockLogModel(
          id: logId,
          itemId: targetItem.id,
          itemName: targetItem.name,
          action: 'Purchase #$vchNo from $partyName',
          change: qty,
          balance: newStock,
          unit: targetItem.unit,
          timestamp: vchDate,
          partyName: partyName,
          voucherType: 'Purchase',
          voucherNo: vchNo,
          rate: rate,
          affectsStock: true,
          quantity: qty,
        );
        emitLog(log);
        purchasesCount++;
      }
      // =========================================================================
      // RULE 4: SALES RETURN / CREDIT NOTE (VchType = 3)
      // Customer returns goods to warehouse. ADD STOCK INWARD (+)
      // =========================================================================
      else if (vchType == 3) {
        final newStock = targetItem.stock + qty;
        final updatedItem = targetItem.copyWith(stock: newStock);
        itemByName[targetItem.name.toLowerCase()] = updatedItem;
        if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

        final log = StockLogModel(
          id: logId,
          itemId: targetItem.id,
          itemName: targetItem.name,
          action: 'Sales Return #$vchNo from $partyName',
          change: qty, // Positive return inward
          balance: newStock,
          unit: targetItem.unit,
          timestamp: vchDate,
          partyName: partyName,
          voucherType: 'Sales Return',
          voucherNo: vchNo,
          rate: rate,
          affectsStock: true,
          quantity: qty,
        );
        emitLog(log);
        salesReturnsCount++;
      }
      // =========================================================================
      // RULE 5: PURCHASE RETURN / DEBIT NOTE (VchType = 4 or VchType = 10)
      // Returning defective / excess goods back to vendor. DEDUCT STOCK OUTWARD (-)
      // =========================================================================
      else if (vchType == 4 || vchType == 10) {
        final newStock = targetItem.stock - qty;
        final updatedItem = targetItem.copyWith(stock: newStock);
        itemByName[targetItem.name.toLowerCase()] = updatedItem;
        if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

        final log = StockLogModel(
          id: logId,
          itemId: targetItem.id,
          itemName: targetItem.name,
          action: 'Purchase Return #$vchNo to $partyName',
          change: -qty, // Negative return outward
          balance: newStock,
          unit: targetItem.unit,
          timestamp: vchDate,
          partyName: partyName,
          voucherType: 'Purchase Return',
          voucherNo: vchNo,
          rate: rate,
          affectsStock: true,
          quantity: qty,
        );
        emitLog(log);
        purchaseReturnsCount++;
      }
      // BUSY Stock Journal (VchType = 8) stores inbound and outbound
      // quantities with their direction in Tran2.D1.
      else if (vchType == 8) {
        final newStock = targetItem.stock + stockChange;
        final updatedItem = targetItem.copyWith(stock: newStock);
        itemByName[targetItem.name.toLowerCase()] = updatedItem;
        if (!_sameItem(targetItem, updatedItem)) onItemUpdated(updatedItem);

        final isStockIn = stockChange > 0;
        final log = StockLogModel(
          id: logId,
          itemId: targetItem.id,
          itemName: targetItem.name,
          action:
              'Stock Journal #$vchNo ${isStockIn ? 'in' : 'out'} (${isStockIn ? '+' : ''}$stockChange)',
          change: stockChange,
          balance: newStock,
          unit: targetItem.unit,
          timestamp: vchDate,
          partyName: partyName,
          voucherType: 'Stock Journal',
          voucherNo: vchNo,
          quantity: stockChange.abs(),
          rate: rate,
          affectsStock: true,
        );
        emitLog(log);
        stockJournalsCount++;
      }
    }

    if (reconcileStockFromBusy) {
      final Map<String, double> appOnlyAdjustmentByItemId = {};
      for (final log in currentLogs) {
        if (log.affectsStock &&
            !log.isDeletedBusyLogMarker &&
            !log.id.startsWith('busy_') &&
            log.voucherType.toLowerCase() != 'stock reconciliation') {
          appOnlyAdjustmentByItemId[log.itemId] =
              (appOnlyAdjustmentByItemId[log.itemId] ?? 0.0) + log.change;
        }
      }

      for (final rawMaster in rawMasters) {
        final rawStock = rawMaster['current_stock'];
        final busyStock = rawStock is num
            ? rawStock.toDouble()
            : double.tryParse(rawStock?.toString() ?? '');
        if (busyStock == null) continue;

        final busyCode = (rawMaster['busy_code'] ?? rawMaster['Code'] ?? '')
            .toString();
        final name = (rawMaster['item_name'] ?? rawMaster['Name'] ?? '')
            .toString()
            .trim()
            .toLowerCase();
        final item =
            (busyCode.isNotEmpty ? itemByCode[busyCode.toLowerCase()] : null) ??
            itemByName[name];
        if (item == null) continue;

        final appOnlyAdjustment = appOnlyAdjustmentByItemId[item.id] ?? 0.0;
        final reconciledStock = busyStock + appOnlyAdjustment;
        final correction = reconciledStock - item.stock;
        if (correction.abs() <= 0.0001) continue;

        final correctedItem = item.copyWith(stock: reconciledStock);
        itemByName[item.name.trim().toLowerCase()] = correctedItem;
        itemByCode[item.id.toLowerCase()] = correctedItem;
        if (busyCode.isNotEmpty) {
          itemByCode[busyCode.toLowerCase()] = correctedItem;
        }
        onItemUpdated(correctedItem);
        onLogAdded(
          StockLogModel(
            id: 'stock_reconciliation_${item.id}_${DateTime.now().microsecondsSinceEpoch}',
            itemId: item.id,
            itemName: item.name,
            action:
                'Full BUSY sync stock reconciliation (${correction > 0 ? '+' : ''}${correction.toStringAsFixed(2)})',
            change: correction,
            balance: reconciledStock,
            unit: item.unit,
            timestamp: DateTime.now(),
            voucherType: 'Stock Reconciliation',
            voucherNo: 'Full BUSY Sync',
            affectsStock: true,
          ),
        );
      }
    }

    return BusySyncResult(
      success: true,
      message: 'Sync completed successfully.',
      newItemsCount: newItemsCount,
      pricesUpdatedCount: pricesUpdatedCount,
      challansProcessed: challansCount,
      invoicesProcessed: invoicesCount,
      purchasesProcessed: purchasesCount,
      salesReturnsProcessed: salesReturnsCount,
      purchaseReturnsProcessed: purchaseReturnsCount,
      stockJournalsProcessed: stockJournalsCount,
      doubleDeductionsPrevented: doubleDeductionPrevented,
    );
  }

  /// Executes live delta sync from BUSY SQL Server to Supabase Cloud and local state
  Future<BusySyncResult> runLiveSync({bool fullSync = false}) async {
    if (_isSyncing) {
      return BusySyncResult(
        success: false,
        message: 'Sync is already running in background.',
      );
    }

    _isSyncing = true;
    _cancelRequested = false;
    _syncStopped = Completer<void>();
    isSyncingNotifier.value = true;
    progressNotifier.value = const BusySyncProgress(
      isRunning: true,
      fraction: 0.02,
      message: 'Preparing BUSY sync...',
    );
    final dbService = SupabaseService();

    try {
      if (!Platform.isWindows) {
        final result = BusySyncResult(
          success: false,
          message: 'Direct SQL Server connection is currently supported on Windows workstations.',
        );
        lastSyncResultNotifier.value = result;
        return result;
      }
      if (_cancelRequested) {
        return _cancelledSyncResult();
      }

      final connStr = _config.buildConnectionString().replaceAll("'", "''");
      final lastSyncDateStr = _config.lastSyncTime != null
          ? _config.lastSyncTime!
                .toIso8601String()
                .substring(0, 19)
                .replaceAll('T', ' ')
          : '1970-01-01 00:00:00';

      // Scheduled sync applies voucher deltas. A confirmed full sync also
      // reconciles BUSY-linked stock against BUSY's calculated on-hand total.
      final masterQuery = buildMasterQuery(includeCurrentStock: fullSync);

      // BUSY may leave CreationTime/ModificationTime at 1900, so also track
      // voucher codes and recheck a recent date window for backdated entries.
      // Use Change Tracking for precise delta queries when version available
      final tranQuery = buildTranQueryWithChangeTracking(
        lastSyncDateStr,
        fullSync: fullSync,
        lastSyncVchCode: _config.lastSyncVchCode,
        changeTrackingVersion: fullSync ? null : _lastChangeTrackingVersion,
      );

      final psScript =
          '''
Add-Type -AssemblyName System.Data
\$ErrorActionPreference = 'Stop'
try {
    \$conn = New-Object System.Data.SqlClient.SqlConnection('$connStr')
    \$conn.Open()
    # Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
    \$cmdIso = \$conn.CreateCommand()
    \$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
    \$cmdIso.ExecuteNonQuery() | Out-Null

    [Console]::Error.WriteLine('SYNC_PROGRESS|0.08|Connected to BUSY SQL Server')

    # Detect an HSN-named item-master column without assuming a BUSY schema version.
    \$cmdC = \$conn.CreateCommand()
    \$cmdC.CommandText = "SELECT c.name FROM sys.columns c INNER JOIN sys.objects o ON o.object_id = c.object_id WHERE o.name = 'Master1' AND o.type = 'U' AND o.schema_id = SCHEMA_ID()"
    \$adapterC = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmdC)
    \$datasetC = New-Object System.Data.DataSet
    \$adapterC.Fill(\$datasetC) | Out-Null
    \$availableColumns = @(\$datasetC.Tables[0].Rows | ForEach-Object { \$_.name.ToString() })
    \$hsnCandidates = @('HSNCode', 'HSN', 'HSNNo', 'GSTHSNCode', 'HSNNumber', 'HSN_Code')
    \$hsnColumn = \$hsnCandidates | Where-Object { \$availableColumns -contains \$_ } | Select-Object -First 1
    if (-not \$hsnColumn) {
        \$hsnColumn = \$availableColumns | Where-Object { \$_ -match '(?i)HSN' } | Select-Object -First 1
    }
    \$masterSql = "$masterQuery"
    if (\$hsnColumn) {
        \$hsnSelect = "COALESCE(CAST(m.[\$hsnColumn] AS NVARCHAR(50)), '') AS hsn_code, CAST(1 AS BIT) AS hsn_code_available"
        \$masterSql = \$masterSql -replace "CAST\\('' AS NVARCHAR\\(50\\)\\) AS hsn_code,\\s*CAST\\(0 AS BIT\\) AS hsn_code_available", \$hsnSelect
    }

    # 1. Fetch Masters
    \$cmdM = \$conn.CreateCommand()
    \$cmdM.CommandText = \$masterSql
    \$adapterM = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmdM)
    \$datasetM = New-Object System.Data.DataSet
    \$adapterM.Fill(\$datasetM) | Out-Null
    [Console]::Error.WriteLine('SYNC_PROGRESS|0.28|Read ' + \$datasetM.Tables[0].Rows.Count + ' BUSY item masters')

    # 2. Fetch Transactions
    \$cmdT = \$conn.CreateCommand()
    \$cmdT.CommandText = "$tranQuery"
    \$adapterT = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmdT)
    \$datasetT = New-Object System.Data.DataSet
    \$adapterT.Fill(\$datasetT) | Out-Null
    [Console]::Error.WriteLine('SYNC_PROGRESS|0.52|Read ' + \$datasetT.Tables[0].Rows.Count + ' BUSY voucher rows')

    \$conn.Close()

\$response = [ordered]@{
    success = \$true
    masters = @(
        foreach (\$row in \$datasetM.Tables[0].Rows) {
            \$record = [ordered]@{}
            foreach (\$column in \$datasetM.Tables[0].Columns) {
                \$value = \$row[\$column]
                if (\$value -is [System.DBNull]) { \$value = \$null }
                \$record[\$column.ColumnName] = \$value
            }
            [pscustomobject]\$record
        }
    )
    vouchers = @(
        foreach (\$row in \$datasetT.Tables[0].Rows) {
            \$record = [ordered]@{}
            foreach (\$column in \$datasetT.Tables[0].Columns) {
                \$value = \$row[\$column]
                if (\$value -is [System.DBNull]) { \$value = \$null }
                \$record[\$column.ColumnName] = \$value
            }
            [pscustomobject]\$record
        }
    )
}
ConvertTo-Json -InputObject \$response -Depth 8 -Compress
} catch {
    @{
        success = \$false
        message = \$_.Exception.Message
    } | ConvertTo-Json -Depth 4 -Compress
}
''';

      progressNotifier.value = const BusySyncProgress(
        isRunning: true,
        fraction: 0.05,
        message: 'Connecting to BUSY and reading catalog and vouchers...',
      );
      final process = await Process.start('powershell', [
        '-NoProfile',
        '-Command',
        psScript,
      ]);
      _activeSyncProcess = process;
      if (_cancelRequested) process.kill();

      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrBuffer = StringBuffer();
      final stderrDone = Completer<void>();
      process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            (line) {
              const marker = 'SYNC_PROGRESS|';
              if (line.startsWith(marker)) {
                final parts = line.substring(marker.length).split('|');
                if (parts.length >= 2) {
                  final fraction = double.tryParse(parts[0]);
                  if (fraction != null && !_cancelRequested) {
                    progressNotifier.value = BusySyncProgress(
                      isRunning: true,
                      fraction: fraction.clamp(0, 1),
                      message: parts.sublist(1).join('|'),
                    );
                  }
                }
              } else {
                stderrBuffer.writeln(line);
              }
            },
            onError: (Object error) => stderrBuffer.writeln(error),
            onDone: () => stderrDone.complete(),
            cancelOnError: false,
          );
      final results = await Future.wait<Object>([
        stdoutFuture,
        process.exitCode,
      ]);
      await stderrDone.future;
      _activeSyncProcess = null;
      final out = (results[0] as String).trim();
      final exitCode = results[1] as int;
      if (_cancelRequested) return _cancelledSyncResult();

      if (exitCode != 0 || !out.startsWith('{')) {
        final result = BusySyncResult(
          success: false,
          message: stderrBuffer.isNotEmpty
              ? stderrBuffer.toString().trim()
              : 'Failed to query BUSY SQL.',
        );
        lastSyncResultNotifier.value = result;
        progressNotifier.value = BusySyncProgress(message: result.message);
        return result;
      }

      final jsonResp = await compute(_decodeBusySqlResponse, out);
      if (jsonResp['success'] != true) {
        final result = BusySyncResult(
          success: false,
          message: jsonResp['message']?.toString() ?? 'SQL Query failed.',
        );
        lastSyncResultNotifier.value = result;
        progressNotifier.value = BusySyncProgress(message: result.message);
        return result;
      }

      final rawMasters = normalizeSqlRows(jsonResp['masters']);
      final rawVouchers = normalizeSqlRows(jsonResp['vouchers']);
      progressNotifier.value = BusySyncProgress(
        isRunning: true,
        fraction: 0.56,
        message:
            'Loaded ${rawMasters.length} items and ${rawVouchers.length} voucher rows; preparing updates...',
        completed: 0,
        total: rawMasters.length + rawVouchers.length,
      );

      // Fast-path: no changes detected by Change Tracking
      if (!fullSync && rawVouchers.isEmpty && rawMasters.isEmpty) {
        final noChangesResult = BusySyncResult(
          success: true,
          message: 'No changes since last sync.',
          syncTimestamp: DateTime.now(),
        );
        lastSyncResultNotifier.value = noChangesResult;
        progressNotifier.value = BusySyncProgress(
          fraction: 1,
          message: 'No changes since last sync.',
        );
        return noChangesResult;
      }

      if (rawMasters.isEmpty) {
        final emptyResult = BusySyncResult(
          success: false,
          message: 'BUSY returned no inventory items. No changes were applied; check the selected company database and SQL connection.',
        );
        lastSyncResultNotifier.value = emptyResult;
        return emptyResult;
      }

      final currentCatalog = List<ItemModel>.from(dbService.inventory);
      final currentLogs = List<StockLogModel>.from(dbService.allLogs);

      final progressPort = ReceivePort();
      final progressSubscription = progressPort.listen((message) {
        if (_cancelRequested || message is! List || message.length != 3) {
          return;
        }
        final stage = message[0] as String;
        final completed = message[1] as int;
        final total = message[2] as int;
        final isMasterStage = stage == 'Updating item catalog';
        final fraction = isMasterStage
            ? 0.56 + (total == 0 ? 0 : completed / total) * 0.18
            : 0.74 + (total == 0 ? 0 : completed / total) * 0.18;
        progressNotifier.value = BusySyncProgress(
          isRunning: true,
          fraction: fraction,
          message: '$stage: $completed / $total',
          completed: completed,
          total: total,
        );
      });
      final activities = <BusySyncActivity>[];
      final existingItemsById = {
        for (final item in currentCatalog) item.id: item,
      };
      final rawVouchersByLogId = {
        for (final voucher in rawVouchers)
          'busy_${(voucher['vch_code'] ?? voucher['VchCode'] ?? '').toString()}_'
                  '${(voucher['busy_item_code'] ?? voucher['ItemCode'] ?? '').toString()}':
              voucher,
      };
      progressNotifier.value = BusySyncProgress(
        isRunning: true,
        fraction: 0.54,
        message: 'Processing BUSY history in the background...',
        completed: 0,
        total: rawMasters.length + rawVouchers.length,
      );
      late final _BusySyncProcessingOutput processing;
      try {
        processing = await compute(
          _processBusySyncInBackground,
          _BusySyncProcessingInput(
            rawMasters: rawMasters,
            rawVouchers: rawVouchers,
            currentCatalog: currentCatalog,
            currentLogs: currentLogs,
            reconcileStockFromBusy: fullSync,
            progressPort: progressPort.sendPort,
          ),
        );
      } finally {
        await progressSubscription.cancel();
        progressPort.close();
      }
      final syncResult = processing.result;
      final itemsToUpsertById = {
        for (final item in processing.changedItems) item.id: item,
      };
      final logsToAdd = processing.changedLogs;
      for (final log in logsToAdd.take(1000)) {
        final rawVoucher = rawVouchersByLogId[log.id] ?? const {};
        activities.add(
          BusySyncActivity(
            timestamp: DateTime.now(),
            type: log.voucherType.isEmpty ? 'BUSY record' : log.voucherType,
            summary: log.action,
            details: {
              ...rawVoucher,
              'itemId': log.itemId,
              'qty': log.change.abs(),
              'stockChange': log.change,
              'stockBalance': log.balance,
              'itemName': log.itemName,
              'partyName': log.partyName,
              'voucherNo': log.voucherNo,
              'refChallanNos': log.refChallanNos,
              'change': log.change,
              'balance': log.balance,
              'unit': log.unit,
              'voucherDate': log.timestamp.toIso8601String(),
              'affectsStock': log.affectsStock,
            },
          ),
        );
      }
      final itemActivities = <String, BusySyncActivity>{
        for (final item in itemsToUpsertById.values)
          item.id: BusySyncActivity(
            timestamp: DateTime.now(),
            type: existingItemsById.containsKey(item.id)
                ? 'Item updated'
                : 'Item added',
            summary: item.name,
            details: _busyItemActivityDetails(item),
          ),
      };
      if (_cancelRequested) return _cancelledSyncResult();

      itemsToUpsertById.removeWhere((id, item) {
        final original = existingItemsById[id];
        return original != null && _sameItem(original, item);
      });
      itemActivities.removeWhere((id, _) => !itemsToUpsertById.containsKey(id));
      activities.addAll(itemActivities.values.take(1000 - activities.length));
      progressNotifier.value = const BusySyncProgress(
        isRunning: true,
        fraction: 0.88,
        message: 'Saving inventory and history...',
      );
      await dbService.applyBusySync(
        itemsToUpsertById.values.toList(),
        logsToAdd,
        shouldCancel: () => _cancelRequested,
        onProgress: (stage, completed, total) {
          final fraction = 0.88 + (total == 0 ? 0 : completed / total) * 0.11;
          progressNotifier.value = BusySyncProgress(
            isRunning: true,
            fraction: fraction.clamp(0, 0.99),
            message: '$stage: $completed / $total',
            completed: completed,
            total: total,
          );
        },
      );
      if (_cancelRequested) return _cancelledSyncResult();
      progressNotifier.value = const BusySyncProgress(
        isRunning: true,
        fraction: 0.99,
        message: 'Saving recent BUSY activity...',
      );
      await _recordActivity(activities);
      if (_cancelRequested) return _cancelledSyncResult();

      // Update sync timestamp
      final maxVchCode = rawVouchers.fold<int?>(_config.lastSyncVchCode, (
        highest,
        voucher,
      ) {
        final vchCode = int.tryParse(
          (voucher['vch_code'] ?? voucher['VchCode'] ?? '').toString(),
        );
        if (vchCode == null || (highest != null && vchCode <= highest)) {
          return highest;
        }
        return vchCode;
      });
      await saveConfig(
        _config.copyWith(
          lastSyncTime: DateTime.now(),
          lastSyncVchCode: maxVchCode,
        ),
      );

      final completedResult = BusySyncResult(
        success: true,
        message:
            'Sync complete. Read ${rawMasters.length} BUSY items and ${rawVouchers.length} voucher rows; applied ${itemsToUpsertById.length} item updates and ${logsToAdd.length} stock-history entries.',
        newItemsCount: syncResult.newItemsCount,
        pricesUpdatedCount: syncResult.pricesUpdatedCount,
        challansProcessed: syncResult.challansProcessed,
        invoicesProcessed: syncResult.invoicesProcessed,
        purchasesProcessed: syncResult.purchasesProcessed,
        salesReturnsProcessed: syncResult.salesReturnsProcessed,
        purchaseReturnsProcessed: syncResult.purchaseReturnsProcessed,
        stockJournalsProcessed: syncResult.stockJournalsProcessed,
        doubleDeductionsPrevented: syncResult.doubleDeductionsPrevented,
        syncTimestamp: syncResult.syncTimestamp,
      );
      lastSyncResultNotifier.value = completedResult;
      progressNotifier.value = const BusySyncProgress(
        fraction: 1,
        message: 'Sync complete. All item and voucher updates were saved.',
      );
      if (Platform.isWindows) {
        if (fullSync) {
          unawaited(PartyLedgerService().syncPartyDirectoryToCloud());
          unawaited(PartyLedgerService().syncAllPartyLedgersToCloud(forceAll: false));
        } else {
          // Precise targeted real-time sync:
          // ONLY sync the specific parties touched by new vouchers!
          // NEVER scan all 300+ modified parties from the last 30 days every tick.
          final partyNames = _extractAffectedPartyNames(logsToAdd, rawVouchers);
          if (partyNames.isNotEmpty) {
            debugPrint('Auto-Sync: Updating ${partyNames.length} affected parties in Cloud: $partyNames');
            unawaited(PartyLedgerService().syncPartyDirectoryToCloud());
            unawaited(PartyLedgerService().syncPartiesToCloud(partyNames: partyNames));
          }
        }
      }
      return completedResult;
    } catch (e) {
      if (_cancelRequested) return _cancelledSyncResult();
      final errRes = BusySyncResult(success: false, message: 'Sync error: $e');
      lastSyncResultNotifier.value = errRes;
      progressNotifier.value = BusySyncProgress(message: errRes.message);
      return errRes;
    } finally {
      _activeSyncProcess = null;
      _isSyncing = false;
      isSyncingNotifier.value = false;
      if (_cancelRequested) {
        progressNotifier.value = const BusySyncProgress(
          message: 'BUSY sync stopped. Some local/cloud records may already have been saved; run sync again to complete it.',
        );
      }
      if (!(_syncStopped?.isCompleted ?? true)) _syncStopped!.complete();
    }
  }

  BusySyncResult _cancelledSyncResult() {
    final result = BusySyncResult(
      success: false,
      message: 'BUSY sync was stopped. Previously saved local or cloud batches may remain; run sync again to complete it.',
    );
    lastSyncResultNotifier.value = result;
    return result;
  }

  static Map<String, dynamic> _busyItemActivityDetails(ItemModel item) => {
    'id': item.id,
    'name': item.name,
    'alias': item.alias,
    'group': item.group,
    'unit': item.unit,
    'stock': item.stock,
    'mrp': item.mrp,
    'salePrice': item.salePrice,
    'purchasePrice': item.purchasePrice,
    'lastSupplier': item.lastSupplier,
    'lastPurchaseRate': item.lastPurchaseRate,
    'lastPurchaseDate': item.lastPurchaseDate,
    'lastPurchaseInvoice': item.lastPurchaseInvoice,
  };

  /// Builds 100% read-only master items SELECT query with NOLOCK
  static String buildMasterQuery({bool includeCurrentStock = false}) {
    final currentStockSelect = includeCurrentStock
        ? 'ISNULL(m.D1, 0) + ISNULL(movement.net_change, 0) AS current_stock,'
        : '';
    final currentStockJoin = includeCurrentStock
        ? '''
LEFT JOIN (
    SELECT t2.MasterCode1,
        SUM(CASE
            WHEN t1.VchType = 8 THEN ISNULL(t2.D1, 0)
            WHEN t1.VchType IN (9, 4, 10) THEN -ABS(ISNULL(t2.D1, 0))
            WHEN t1.VchType IN (2, 3) THEN ABS(ISNULL(t2.D1, 0))
            WHEN t1.VchType IN (1, 11) AND challan_reference.VchCode IS NULL
                THEN -ABS(ISNULL(t2.D1, 0))
            ELSE 0
        END) AS net_change
    FROM Tran1 t1 WITH (NOLOCK)
    JOIN Tran2 t2 WITH (NOLOCK) ON t1.VchCode = t2.VchCode
    LEFT JOIN (
        SELECT VchCode, MasterCode1
        FROM Tran3 WITH (NOLOCK)
        WHERE Method = 2
        GROUP BY VchCode, MasterCode1
    ) challan_reference
        ON challan_reference.VchCode = t1.VchCode
        AND challan_reference.MasterCode1 = t2.MasterCode1
    WHERE t1.VchType IN (1, 2, 3, 4, 8, 9, 10, 11)
    GROUP BY t2.MasterCode1
) movement ON movement.MasterCode1 = m.Code
'''
        : '';
    return '''
SELECT 
    m.Code AS busy_code,
    m.Name AS item_name,
    ISNULL(m.Alias, '') AS alias,
    ISNULL(g.Name, 'General') AS parent_group,
    ISNULL(u.Name, 'PCS') AS unit,
    ISNULL(m.D1, 0) AS opening_stock,
    $currentStockSelect
    ISNULL(m.D4, 0) AS pur_price,
    ISNULL(m.D3, 0) AS sale_price,
    ISNULL(m.D2, 0) AS mrp,
    ISNULL(pur.last_pur_rate, 0) AS last_pur_rate,
    ISNULL(pur.last_supplier, '') AS last_supplier,
    ISNULL(pur.last_pur_date, '') AS last_pur_date,
    ISNULL(pur.last_pur_vch_no, '') AS last_pur_vch_no,
    CAST('' AS NVARCHAR(50)) AS hsn_code,
    CAST(0 AS BIT) AS hsn_code_available
FROM Master1 m WITH (NOLOCK)
LEFT JOIN Master1 g WITH (NOLOCK) ON m.ParentGrp = g.Code
LEFT JOIN Master1 u WITH (NOLOCK) ON m.CM1 = u.Code
OUTER APPLY (
    SELECT TOP 1 
        t2.D1 AS last_pur_rate,
        ISNULL(p.Name, '') AS last_supplier,
        CONVERT(VARCHAR(10), t1.Date, 105) AS last_pur_date,
        ISNULL(t1.VchNo, '') AS last_pur_vch_no
    FROM Tran2 t2 WITH (NOLOCK)
    JOIN Tran1 t1 WITH (NOLOCK) ON t1.VchCode = t2.VchCode
    LEFT JOIN Master1 p WITH (NOLOCK) ON t1.MasterCode1 = p.Code
    WHERE t2.MasterCode1 = m.Code AND t1.VchType = 2
    ORDER BY t1.Date DESC, t1.VchCode DESC
) pur
$currentStockJoin
WHERE m.MasterType = 6
'''
        .replaceAll('\n', ' ')
        .trim();
  }

  /// Builds 100% read-only transactions SELECT query with NOLOCK
  static String buildTranQuery(
    String lastSyncDateStr, {
    bool fullSync = false,
    int? lastSyncVchCode,
  }) {
    final dateCondition = fullSync
        ? ''
        : "(t1.Date >= DATEADD(day, -7, CAST(GETDATE() AS DATE))"
              "${lastSyncVchCode == null ? '' : ' OR t1.VchCode > $lastSyncVchCode'}"
              " OR t1.ModificationTime >= '$lastSyncDateStr') AND ";
    return '''
SELECT 
    t1.VchCode AS vch_code,
    t1.VchType AS vch_type,
    LTRIM(RTRIM(t1.VchNo)) AS vch_no,
    CONVERT(VARCHAR(19), t1.Date, 120) AS vch_date,
    ISNULL(p.Name, 'Counter Party') AS party_name,
    t2.MasterCode1 AS busy_item_code,
    i.Name AS item_name,
    ABS(ISNULL(t2.D1, 0)) AS qty,
    ISNULL(t2.D1, 0) AS signed_qty,
    ISNULL(t2.D2, 0) AS rate,
    CASE WHEN ABS(ISNULL(t2.Value3, 0)) > 0 THEN ABS(ISNULL(t2.Value3, 0)) ELSE ABS(ISNULL(t2.D3, 0)) END AS amount,
    1 AS affects_stock,
    ISNULL((
        SELECT TOP 1 LTRIM(RTRIM(t3.No)) 
        FROM Tran3 t3 WITH (NOLOCK) 
        WHERE t3.VchCode = t1.VchCode 
          AND t3.MasterCode1 = t2.MasterCode1 
          AND t3.Method = 2
    ), '') AS ref_challan_no
FROM Tran1 t1 WITH (NOLOCK)
JOIN Tran2 t2 WITH (NOLOCK) ON t1.VchCode = t2.VchCode AND t2.RecType IN (2, 7)
JOIN Master1 i WITH (NOLOCK) ON t2.MasterCode1 = i.Code AND i.MasterType = 6
LEFT JOIN Master1 p WITH (NOLOCK) ON t1.MasterCode1 = p.Code
WHERE $dateCondition t1.VchType IN (1, 2, 3, 4, 8, 9, 10, 11)
ORDER BY t1.Date, t1.VchCode, t2.MasterCode1
'''
        .replaceAll('\n', ' ')
        .trim();
  }

  /// Builds delta query using SQL Server Change Tracking for precise incremental sync
  /// Uses CHANGETABLE(CHANGES ...) to get only changed rows since last version
  static String buildTranQueryWithChangeTracking(
    String lastSyncDateStr, {
    bool fullSync = false,
    int? lastSyncVchCode,
    int? changeTrackingVersion,
  }) {
    // If no change tracking version or full sync requested, fall back to original query
    if (changeTrackingVersion == null || fullSync) {
      return buildTranQuery(
        lastSyncDateStr,
        fullSync: fullSync,
        lastSyncVchCode: lastSyncVchCode,
      );
    }

    // Use CHANGETABLE for Tran1 and Tran2 to get precise deltas
    // Join with Tran1/Tran2 to get full row data for changed VchCodes
    return '''
WITH changed_vouchers AS (
    SELECT DISTINCT CT.VchCode, CT.SYS_CHANGE_OPERATION, CT.SYS_CHANGE_VERSION
    FROM CHANGETABLE(CHANGES Tran1, $changeTrackingVersion) CT
    WHERE CT.SYS_CHANGE_OPERATION IN ('I', 'U', 'D')
    UNION
    SELECT DISTINCT CT.VchCode, CT.SYS_CHANGE_OPERATION, CT.SYS_CHANGE_VERSION
    FROM CHANGETABLE(CHANGES Tran2, $changeTrackingVersion) CT
    WHERE CT.SYS_CHANGE_OPERATION IN ('I', 'U', 'D')
)
SELECT
    t1.VchCode AS vch_code,
    t1.VchType AS vch_type,
    LTRIM(RTRIM(t1.VchNo)) AS vch_no,
    CONVERT(VARCHAR(19), t1.Date, 120) AS vch_date,
    ISNULL(p.Name, 'Counter Party') AS party_name,
    t2.MasterCode1 AS busy_item_code,
    i.Name AS item_name,
    ABS(ISNULL(t2.D1, 0)) AS qty,
    ISNULL(t2.D1, 0) AS signed_qty,
    ISNULL(t2.D2, 0) AS rate,
    CASE WHEN ABS(ISNULL(t2.Value3, 0)) > 0 THEN ABS(ISNULL(t2.Value3, 0)) ELSE ABS(ISNULL(t2.D3, 0)) END AS amount,
    1 AS affects_stock,
    ISNULL((
        SELECT TOP 1 LTRIM(RTRIM(t3.No))
        FROM Tran3 t3 WITH (NOLOCK)
        WHERE t3.VchCode = t1.VchCode
          AND t3.MasterCode1 = t2.MasterCode1
          AND t3.Method = 2
    ), '') AS ref_challan_no,
    cv.SYS_CHANGE_OPERATION AS change_operation,
    cv.SYS_CHANGE_VERSION AS change_version
FROM changed_vouchers cv
JOIN Tran1 t1 WITH (NOLOCK) ON t1.VchCode = cv.VchCode
JOIN Tran2 t2 WITH (NOLOCK) ON t1.VchCode = t2.VchCode AND t2.RecType IN (2, 7)
JOIN Master1 i WITH (NOLOCK) ON t2.MasterCode1 = i.Code AND i.MasterType = 6
LEFT JOIN Master1 p WITH (NOLOCK) ON t1.MasterCode1 = p.Code
WHERE t1.VchType IN (1, 2, 3, 4, 8, 9, 10, 11)
ORDER BY t1.Date, t1.VchCode, t2.MasterCode1
'''
        .replaceAll('\n', ' ')
        .trim();
  }

  /// Extracts unique party names from changed stock logs and raw vouchers
  /// Used to trigger targeted party ledger sync for only affected parties
  static Set<String> _extractAffectedPartyNames(
    List<StockLogModel> logs, [
    List<Map<String, dynamic>>? rawVouchers,
  ]) {
    final partyNames = <String>{};
    for (final log in logs) {
      final p = log.partyName.trim();
      if (p.isNotEmpty &&
          p != 'Counter Party' &&
          p.toLowerCase() != 'internal' &&
          p.toLowerCase() != 'adjustment') {
        partyNames.add(p);
      }
    }
    if (rawVouchers != null) {
      for (final v in rawVouchers) {
        final p = (v['party_name'] ?? v['PartyName'] ?? '').toString().trim();
        if (p.isNotEmpty &&
            p != 'Counter Party' &&
            p.toLowerCase() != 'internal' &&
            p.toLowerCase() != 'adjustment') {
          partyNames.add(p);
        }
      }
    }
    return partyNames;
  }
}
