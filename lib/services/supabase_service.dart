import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';
import '../utils/utils.dart';
import 'rate_limiter.dart';

List<ItemModel> _decodeItems(String contents) {
  final decoded = jsonDecode(contents) as List;
  final items = decoded
      .map<ItemModel>(
        (entry) => ItemModel.fromMap(
          Map<String, dynamic>.from(entry as Map),
          (entry['id'] ?? '').toString(),
        ),
      )
      .where((item) => item.name.trim().isNotEmpty && !item.id.startsWith('__'))
      .toList();
  items.sort((first, second) => first.name.compareTo(second.name));
  return items;
}

List<ItemModel> _decodeCloudItems(List<dynamic> rows) {
  final items = rows
      .map<ItemModel>((entry) {
        final map = Map<String, dynamic>.from(entry as Map);
        return ItemModel.fromMap(map, (map['id'] ?? '').toString());
      })
      .where((item) => item.name.trim().isNotEmpty && !item.id.startsWith('__'))
      .toList();
  items.sort((first, second) => first.name.compareTo(second.name));
  return items;
}

List<StockLogModel> _decodeStockLogs(String contents) {
  final decoded = jsonDecode(contents) as List;
  final logs = decoded.map<StockLogModel>((entry) {
    final map = Map<String, dynamic>.from(entry as Map);
    return StockLogModel.fromMap(map, (map['id'] ?? '').toString());
  }).toList();
  logs.sort((first, second) => second.timestamp.compareTo(first.timestamp));
  return logs;
}

String _encodeItems(List<ItemModel> items) =>
    jsonEncode(items.map((item) => item.toMap()).toList());

String _encodeStockLogs(List<StockLogModel> logs) =>
    jsonEncode(logs.map((log) => log.toMap()).toList());

class _CloudLogMergeInput {
  final List<StockLogModel> localLogs;
  final List<dynamic> cloudRows;

  const _CloudLogMergeInput(this.localLogs, this.cloudRows);
}

List<StockLogModel> _mergeCloudStockLogs(_CloudLogMergeInput input) {
  final logsById = <String, StockLogModel>{
    for (final log in input.localLogs) log.id: log,
  };
  for (final row in input.cloudRows) {
    final map = Map<String, dynamic>.from(row as Map);
    final log = StockLogModel.fromMap(map, (map['id'] ?? '').toString());
    logsById[log.id] = log;
  }

  final deletedLogIds = logsById.values
      .where((log) => log.isDeletedBusyLogMarker)
      .map(
        (marker) => marker.id.startsWith(StockLogModel.busyDeletionMarkerPrefix)
            ? marker.id.substring(StockLogModel.busyDeletionMarkerPrefix.length)
            : '',
      )
      .where((id) => id.isNotEmpty)
      .toSet();
  for (final id in deletedLogIds) {
    logsById.remove(id);
  }
  final logs = logsById.values.toList()
    ..sort((first, second) => second.timestamp.compareTo(first.timestamp));
  return logs;
}

class CloudSyncResult {
  final bool success;
  final int downloadedItems;
  final int downloadedLogs;
  final int uploadedItems;
  final String message;

  const CloudSyncResult({
    required this.success,
    required this.downloadedItems,
    required this.downloadedLogs,
    required this.uploadedItems,
    required this.message,
  });
}

class SupabaseService {
  static final SupabaseService _instance = SupabaseService._internal();
  static const Set<String> _optionalItemCloudColumns = {
    'alias',
    'group',
    'length',
    'codeType',
    'secret',
    'unit',
    'mrp',
    'format',
    'salePrice',
    'sale_price',
    'purchasePrice',
    'purchase_price',
    'pur_price',
    'lastSupplier',
    'lastPurchaseRate',
    'lastPurchaseDate',
    'lastPurchaseInvoice',
    'packaging_parent_id',
    'packagingParentId',
    'packaging_factor',
    'packagingFactor',
  };

  factory SupabaseService() => _instance;

  List<ItemModel> _items = [];
  List<StockLogModel> _logs = [];
  final _itemsController = StreamController<List<ItemModel>>.broadcast();
  final _logsController = StreamController<List<StockLogModel>>.broadcast();

  File? _dbFile;
  File? _logsFile;
  File? _dismissedFile;
  File? _busyReconFile;
  final Set<String> _dismissedDuplicatePairs = {};
  final List<BusyReconciliationEntry> _busyReconciliations = [];
  final _busyReconController =
      StreamController<List<BusyReconciliationEntry>>.broadcast();
  bool _initialized = false;
  bool _isWipingData = false;
  bool _isSyncing = false; // Lock to prevent concurrent sync processes
  int _logsRevision = 0;
  Completer<void>? _initCompleter;
  static const Set<String> _knownOptionalItemColumns = {
    'lastPurchaseDate',
    'lastPurchaseInvoice',
    'lastPurchaseRate',
    'lastSupplier',
    'packagingFactor',
    'packagingParentId',
    'packaging_factor',
    'packaging_parent_id',
    'pur_price',
    'purchasePrice',
    'purchase_price',
    'salePrice',
    'sale_price',
  };
  final Set<String> _unsupportedItemCloudColumns = Set<String>.from(_knownOptionalItemColumns);
  Future<CloudSyncResult>? _cloudSyncInFlight;
  final Map<String, ItemModel> _pendingRealtimeItems = {};
  final Set<String> _pendingRealtimeItemDeletes = {};
  final Map<String, StockLogModel> _pendingRealtimeLogs = {};
  final Set<String> _pendingRealtimeLogDeletes = {};
  Timer? _realtimeFlushTimer;
  bool _isFlushingRealtime = false;

  // Rate limiter for Supabase API calls (100 req/s)
  final RateLimiter _rateLimiter = RateLimiter.createSupabaseLimiter();

  // Supabase Cloud Realtime fields
  RealtimeChannel? _realtimeChannel;
  bool _cloudConnected = false;
  final _cloudSyncStatusController = StreamController<bool>.broadcast();

  Stream<bool> get cloudConnectedStream => _cloudSyncStatusController.stream;

  final _systemRecordStreamController =
      StreamController<Map<String, dynamic>>.broadcast();

  /// Stream of realtime system records (IDs starting with '__', e.g. party statements & directories)
  Stream<Map<String, dynamic>> get systemRecordStream =>
      _systemRecordStreamController.stream;
  bool get isCloudConnected => _cloudConnected;
  List<ItemModel> get allItems => List.unmodifiable(_items);
  List<StockLogModel> get allLogs => List.unmodifiable(_logs);
  int get logsRevision => _logsRevision;
  Set<String> get dismissedDuplicatePairs =>
      Set.unmodifiable(_dismissedDuplicatePairs);
  List<BusyReconciliationEntry> get busyReconciliations =>
      List.unmodifiable(_busyReconciliations);
  Stream<List<BusyReconciliationEntry>> get busyReconciliationsStream async* {
    await _ensureInitialized();
    yield _busyReconciliations;
    yield* _busyReconController.stream;
  }

  Stream<List<StockLogModel>> get logsStream async* {
    await _ensureInitialized();
    yield List.unmodifiable(_logs);
    yield* _logsController.stream;
  }

  SupabaseClient? get _supabase {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Public access to initialized SupabaseClient for cloud syncing & cache
  SupabaseClient? get client => _supabase;

  SupabaseService._internal() {
    _ensureInitialized();
  }

  /// Explicit initialization method to be awaited during app bootstrap
  Future<void> init() async {
    await _ensureInitialized();
  }

  /// Re-connects Supabase Realtime and performs an immediate sync (e.g. after Onboarding Step 1/2).
  Future<CloudSyncResult> reconnectCloud() async {
    await _ensureInitialized();
    try {
      await _realtimeChannel?.unsubscribe();
    } catch (_) {}
    _realtimeChannel = null;
    return _initSupabaseSync();
  }

  /// Clears in-memory items, logs & realtime subscriptions when switching accounts on a device.
  Future<void> clearInMemoryForAccountSwitch() async {
    await _ensureInitialized();
    try {
      await _realtimeChannel?.unsubscribe();
    } catch (_) {}
    _realtimeChannel = null;
    _cloudConnected = false;
    _cloudSyncStatusController.add(false);
    _items = [];
    _logs = [];
    _dismissedDuplicatePairs.clear();
    _busyReconciliations.clear();
    _pendingRealtimeItems.clear();
    _pendingRealtimeItemDeletes.clear();
    _pendingRealtimeLogs.clear();
    _pendingRealtimeLogDeletes.clear();
    _itemsController.add(const []);
    _logsController.add(const []);
    _busyReconController.add(const []);
  }

  /// Resolves the persistent writable file paths for the current platform (iOS, Android, Windows, etc.)
  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    if (_initCompleter != null) return _initCompleter!.future;

    _initCompleter = Completer<void>();
    try {
      final dir = await AppStorageHelper.getDataDirectory();
      _dbFile = File('${dir.path}${Platform.pathSeparator}local_inventory.json');
      _logsFile = File('${dir.path}${Platform.pathSeparator}local_logs.json');
      _dismissedFile = File('${dir.path}${Platform.pathSeparator}dismissed_duplicates.json');
      _busyReconFile = File('${dir.path}${Platform.pathSeparator}busy_reconciliations.json');

      // Step 1: Load local data instantly from disk (0.01s - zero delay for user)
      await _loadData();
      _initialized = true;
      _initCompleter!.complete();

      // Step 2: Initiate background Cloud sync and Realtime WebSocket listener
      unawaited(_initSupabaseSync());
    } catch (e, stack) {
      debugPrint("Storage init error: $e\n$stack");
      _initialized = true;
      _initCompleter!.complete();
    }
  }

  Future<void> _loadData() async {
    if (_dbFile != null && await _dbFile!.exists()) {
      try {
        final str = await _dbFile!.readAsString();
        if (str.trim().isNotEmpty) {
          _items = await compute(_decodeItems, str);
        }
      } catch (e) {
        debugPrint("Error loading inventory file: $e");
      }
    }
    if (_logsFile != null && await _logsFile!.exists()) {
      try {
        final logStr = await _logsFile!.readAsString();
        if (logStr.trim().isNotEmpty) {
          _logs = await compute(_decodeStockLogs, logStr);
        }
      } catch (e) {
        debugPrint("Error loading logs file: $e");
      }
    }
    _applyBusyLogDeletionMarkers();

    if (_dismissedFile != null && await _dismissedFile!.exists()) {
      try {
        final disStr = await _dismissedFile!.readAsString();
        if (disStr.trim().isNotEmpty) {
          final List decoded = jsonDecode(disStr);
          _dismissedDuplicatePairs.clear();
          _dismissedDuplicatePairs.addAll(decoded.map((e) => e.toString()));
        }
      } catch (e) {
        debugPrint("Error loading dismissed file: $e");
      }
    }

    if (_busyReconFile != null && await _busyReconFile!.exists()) {
      try {
        final recStr = await _busyReconFile!.readAsString();
        if (recStr.trim().isNotEmpty) {
          final List decoded = jsonDecode(recStr);
          _busyReconciliations.clear();
          _busyReconciliations.addAll(
            decoded.map<BusyReconciliationEntry>(
              (e) => BusyReconciliationEntry.fromMap(
                Map<String, dynamic>.from(e as Map),
              ),
            ),
          );
        }
      } catch (e) {
        debugPrint("Error loading busy reconciliations: $e");
      }
    }

    _itemsController.add(List.from(_items));
  }

  /// Initial Cloud Reconciliation & Realtime Setup
  Future<CloudSyncResult> _initSupabaseSync() async {
    if (_isSyncing) {
      debugPrint("Cloud sync already in progress. Skipping redundant initialization.");
      return const CloudSyncResult(
        success: false,
        downloadedItems: 0,
        downloadedLogs: 0,
        uploadedItems: 0,
        message: 'Sync already in progress.',
      );
    }

    final runningSync = _cloudSyncInFlight;
    if (runningSync != null) return runningSync;

    _isSyncing = true;
    late final Future<CloudSyncResult> sync;
    sync = _performSupabaseSync().whenComplete(() {
      _isSyncing = false;
      if (identical(_cloudSyncInFlight, sync)) _cloudSyncInFlight = null;
    });
    _cloudSyncInFlight = sync;
    return sync;
  }

  Future<CloudSyncResult> _performSupabaseSync() async {
    final client = _supabase;
    if (client == null) {
      _cloudConnected = false;
      _cloudSyncStatusController.add(false);
      return const CloudSyncResult(
        success: false,
        downloadedItems: 0,
        downloadedLogs: 0,
        uploadedItems: 0,
        message: 'Cloud is not initialized. Check the Supabase connection.',
      );
    }

    var downloadedItems = 0;
    var downloadedLogs = 0;
    var uploadedItems = 0;
    try {
      _setupRealtimeSubscription();

      // Fetch existing cloud items (paginated to support >1,000 items without truncation)
      final List<ItemModel> cloudItems = await _fetchAllCloudItems(client);
      downloadedItems = cloudItems.length;
      _cloudConnected = true;
      _cloudSyncStatusController.add(true);

      if (cloudItems.isNotEmpty) {
        // Cloud has records: merge cloud records with local cache
        final Map<String, ItemModel> cloudMap = {
          for (var it in cloudItems) it.id: it,
        };
        final Map<String, ItemModel> nameMap = {
          for (var it in cloudItems) it.name.trim().toLowerCase(): it,
        };

        final Map<String, ItemModel> merged = {};
        for (var localIt in _items) {
          final cloudMatch =
              cloudMap[localIt.id] ??
              nameMap[localIt.name.trim().toLowerCase()];
          if (cloudMatch != null) {
            // Retain cloud data, but protect local pricing and supplier memory
            // if cloud record has 0 or empty (e.g. if cloud schema lacks the column)
            merged[cloudMatch.id] = cloudMatch.copyWith(
              purchasePrice: cloudMatch.purchasePrice > 0
                  ? cloudMatch.purchasePrice
                  : localIt.purchasePrice,
              salePrice: cloudMatch.salePrice > 0
                  ? cloudMatch.salePrice
                  : localIt.salePrice,
              lastPurchaseRate: cloudMatch.lastPurchaseRate > 0
                  ? cloudMatch.lastPurchaseRate
                  : localIt.lastPurchaseRate,
              lastSupplier: cloudMatch.lastSupplier.isNotEmpty
                  ? cloudMatch.lastSupplier
                  : localIt.lastSupplier,
              lastPurchaseDate: cloudMatch.lastPurchaseDate.isNotEmpty
                  ? cloudMatch.lastPurchaseDate
                  : localIt.lastPurchaseDate,
              lastPurchaseInvoice: cloudMatch.lastPurchaseInvoice.isNotEmpty
                  ? cloudMatch.lastPurchaseInvoice
                  : localIt.lastPurchaseInvoice,
            );
          } else {
            merged[localIt.id] = localIt;
          }
        }
        for (var cloudIt in cloudItems) {
          if (!merged.containsKey(cloudIt.id)) {
            merged[cloudIt.id] = cloudIt;
          }
        }

        _items = merged.values.toList();
        _items.sort((a, b) => a.name.compareTo(b.name));
        await _saveToDiskLocalOnly();
        _itemsController.add(List.from(_items));
      } else if (cloudItems.isEmpty && _items.isNotEmpty) {
        // Initial cloud migration: Upload local inventory to Supabase automatically
        debugPrint(
          "Cloud database is empty. Uploading ${_items.length} local items to Supabase...",
        );
        await _bulkUploadItemsToSupabase(_items, throwOnError: true);
        uploadedItems = _items.length;
      }

      // Fetch all cloud history so forecasting can use BUSY sales back to 2022.
      final cloudLogsRaw = await _fetchAllCloudLogs(client);
      downloadedLogs = cloudLogsRaw.length;

      if (cloudLogsRaw.isNotEmpty) {
        _logs = await compute(
          _mergeCloudStockLogs,
          _CloudLogMergeInput(_logs, cloudLogsRaw),
        );
        await _saveLogsToDiskLocalOnly();
      }

      final message = cloudItems.isEmpty && uploadedItems == 0
          ? 'Cloud connection succeeded, but it returned no inventory items. If items should exist, check the Supabase project and SELECT access policies.'
          : 'Cloud sync complete: downloaded ${cloudItems.length} items and ${cloudLogsRaw.length} history entries'
                '${uploadedItems > 0 ? ', uploaded $uploadedItems local items' : ''}.';
      return CloudSyncResult(
        success: true,
        downloadedItems: cloudItems.length,
        downloadedLogs: cloudLogsRaw.length,
        uploadedItems: uploadedItems,
        message: message,
      );
    } catch (e) {
      debugPrint("Supabase background sync notice (offline mode active): $e");
      _cloudConnected = false;
      _cloudSyncStatusController.add(false);
      return CloudSyncResult(
        success: false,
        downloadedItems: downloadedItems,
        downloadedLogs: downloadedLogs,
        uploadedItems: uploadedItems,
        message: 'Cloud sync failed: $e',
      );
    }
  }

  /// Paginates through PostgREST to fetch all items beyond default 1000 limit
  Future<List<ItemModel>> _fetchAllCloudItems(SupabaseClient client) async {
    final List<dynamic> all = [];
    const int pageSize = 1000;
    int from = 0;
    while (true) {
      final List<dynamic> batch = await client
          .from('items')
          .select()
          .order('id')
          .range(from, from + pageSize - 1);
      if (batch.isEmpty) break;
      all.addAll(batch);
      if (batch.length < pageSize) break;
      from += pageSize;
    }
    return compute(_decodeCloudItems, all);
  }

  Future<List<dynamic>> _fetchAllCloudLogs(SupabaseClient client) async {
    final all = <dynamic>[];
    const pageSize = 1000;
    var from = 0;
    while (true) {
      final batch = await client
          .from('inventory_logs')
          .select()
          .order('id')
          .range(from, from + pageSize - 1);
      all.addAll(batch);
      if (batch.length < pageSize) break;
      from += pageSize;
    }
    return all;
  }

  /// Sets up real-time WebSocket listeners for multi-device instant sync
  void _setupRealtimeSubscription() {
    final client = _supabase;
    if (client == null) return;

    try {
      _realtimeChannel?.unsubscribe();
      _realtimeChannel = client.channel('public:busybridge_sync')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'items',
          callback: (payload) {
            _handleRealtimeItemChange(payload);
          },
        )
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: 'inventory_logs',
          callback: (payload) {
            _handleRealtimeLogChange(payload);
          },
        )
        ..subscribe((status, [error]) {
          final connected = status == RealtimeSubscribeStatus.subscribed;
          _cloudConnected = connected;
          _cloudSyncStatusController.add(connected);
          if (connected) {
            debugPrint(
              "🟢 Supabase Realtime WebSocket Active: Instant Multi-Device Sync Online",
            );
          } else if (status == RealtimeSubscribeStatus.timedOut ||
              status == RealtimeSubscribeStatus.closed) {
            // Auto-reconnect after 5 seconds on unexpected disconnect
            Future.delayed(const Duration(seconds: 5), () {
              if (!_cloudConnected) _setupRealtimeSubscription();
            });
          }
        });
    } catch (e) {
      debugPrint("Realtime setup notice: $e");
    }
  }

  void _handleRealtimeItemChange(PostgresChangePayload payload) {
    if (_isWipingData) return;
    try {
      final eventType = payload.eventType;
      if (eventType == PostgresChangeEvent.insert ||
          eventType == PostgresChangeEvent.update) {
        final newRecord = payload.newRecord;
        if (newRecord.isNotEmpty) {
          final id = (newRecord['id'] ?? '').toString();
          if (id.startsWith('__')) {
            _systemRecordStreamController.add(newRecord);
            return; // Ignore internal cache records for inventory catalog
          }
          final item = ItemModel.fromMap(
            newRecord,
            id,
          );
          _pendingRealtimeItemDeletes.remove(item.id);
          _pendingRealtimeItems[item.id] = item;
          _scheduleRealtimeFlush();
        }
      } else if (eventType == PostgresChangeEvent.delete) {
        final oldRecord = payload.oldRecord;
        final deletedId = (oldRecord['id'] ?? '').toString();
        if (deletedId.startsWith('__')) return; // Ignore internal cache records
        if (deletedId.isNotEmpty) {
          _pendingRealtimeItems.remove(deletedId);
          _pendingRealtimeItemDeletes.add(deletedId);
          _scheduleRealtimeFlush();
        }
      }
    } catch (e) {
      debugPrint("Error handling realtime item change: $e");
    }
  }

  void _handleRealtimeLogChange(PostgresChangePayload payload) {
    if (_isWipingData) return;
    try {
      if (payload.eventType == PostgresChangeEvent.insert ||
          payload.eventType == PostgresChangeEvent.update) {
        final newRecord = payload.newRecord;
        if (newRecord.isNotEmpty) {
          final log = StockLogModel.fromMap(
            newRecord,
            (newRecord['id'] ?? '').toString(),
          );
          _pendingRealtimeLogDeletes.remove(log.id);
          _pendingRealtimeLogs[log.id] = log;
          _scheduleRealtimeFlush();
        }
      } else if (payload.eventType == PostgresChangeEvent.delete) {
        final deletedId = (payload.oldRecord['id'] ?? '').toString();
        if (deletedId.isNotEmpty) {
          _pendingRealtimeLogs.remove(deletedId);
          _pendingRealtimeLogDeletes.add(deletedId);
          _scheduleRealtimeFlush();
        }
      }
    } catch (e) {
      debugPrint("Error handling realtime log change: $e");
    }
  }

  void _scheduleRealtimeFlush() {
    _realtimeFlushTimer?.cancel();
    _realtimeFlushTimer = Timer(
      const Duration(milliseconds: 250),
      _flushRealtimeChanges,
    );
  }

  Future<void> _flushRealtimeChanges() async {
    if (_isWipingData || _isFlushingRealtime) return;
    _realtimeFlushTimer = null;
    _isFlushingRealtime = true;
    final incomingItems = Map<String, ItemModel>.from(_pendingRealtimeItems);
    final deletedItemIds = Set<String>.from(_pendingRealtimeItemDeletes);
    final incomingLogs = Map<String, StockLogModel>.from(_pendingRealtimeLogs);
    final deletedLogIds = Set<String>.from(_pendingRealtimeLogDeletes);
    _pendingRealtimeItems.clear();
    _pendingRealtimeItemDeletes.clear();
    _pendingRealtimeLogs.clear();
    _pendingRealtimeLogDeletes.clear();

    try {
      var itemsChanged = false;
      if (incomingItems.isNotEmpty || deletedItemIds.isNotEmpty) {
        final indexById = <String, int>{
          for (var index = 0; index < _items.length; index++)
            _items[index].id: index,
        };
        final indexByName = <String, int>{
          for (var index = 0; index < _items.length; index++)
            _items[index].name.trim().toLowerCase(): index,
        };
        for (final id in deletedItemIds) {
          final index = indexById[id];
          if (index != null) {
            _items[index] = _items[index].copyWith(id: '');
            itemsChanged = true;
          }
        }
        for (final item in incomingItems.values) {
          var index = indexById[item.id];
          if (index == null && item.name.isNotEmpty) {
            index = indexByName[item.name.trim().toLowerCase()];
          }
          if (index == null) {
            indexById[item.id] = _items.length;
            indexByName[item.name.trim().toLowerCase()] = _items.length;
            _items.add(item);
            itemsChanged = true;
          } else if (!_sameCloudItem(_items[index], item)) {
            final existing = _items[index];
            indexById.remove(existing.id);
            indexByName.remove(existing.name.trim().toLowerCase());
            final mergedItem = item.copyWith(
              purchasePrice: item.purchasePrice > 0
                  ? item.purchasePrice
                  : existing.purchasePrice,
              salePrice:
                  item.salePrice > 0 ? item.salePrice : existing.salePrice,
              lastPurchaseRate: item.lastPurchaseRate > 0
                  ? item.lastPurchaseRate
                  : existing.lastPurchaseRate,
              lastSupplier: item.lastSupplier.isNotEmpty
                  ? item.lastSupplier
                  : existing.lastSupplier,
              lastPurchaseDate: item.lastPurchaseDate.isNotEmpty
                  ? item.lastPurchaseDate
                  : existing.lastPurchaseDate,
              lastPurchaseInvoice: item.lastPurchaseInvoice.isNotEmpty
                  ? item.lastPurchaseInvoice
                  : existing.lastPurchaseInvoice,
            );
            _items[index] = mergedItem;
            indexById[mergedItem.id] = index;
            indexByName[mergedItem.name.trim().toLowerCase()] = index;
            itemsChanged = true;
          }
        }
        if (itemsChanged) {
          _items.removeWhere((item) => item.id.isEmpty);
          await _saveToDiskLocalOnly();
        }
      }

      var logsChanged = false;
      if (incomingLogs.isNotEmpty || deletedLogIds.isNotEmpty) {
        final logsById = <String, StockLogModel>{
          for (final log in _logs) log.id: log,
        };
        for (final id in deletedLogIds) {
          logsChanged = logsById.remove(id) != null || logsChanged;
        }
        for (final entry in incomingLogs.entries) {
          final existing = logsById[entry.key];
          if (existing == null || !_sameCloudLog(existing, entry.value)) {
            logsById[entry.key] = entry.value;
            logsChanged = true;
          }
        }
        if (logsChanged) {
          _logs = logsById.values.toList();
          _applyBusyLogDeletionMarkers();
          _logs.sort(
            (first, second) => second.timestamp.compareTo(first.timestamp),
          );
          await _saveLogsToDiskLocalOnly();
        }
      }
    } catch (error, stackTrace) {
      debugPrint(
        'Error applying batched Supabase realtime changes: $error\n$stackTrace',
      );
    } finally {
      _isFlushingRealtime = false;
      if (_pendingRealtimeItems.isNotEmpty ||
          _pendingRealtimeItemDeletes.isNotEmpty ||
          _pendingRealtimeLogs.isNotEmpty ||
          _pendingRealtimeLogDeletes.isNotEmpty) {
        _scheduleRealtimeFlush();
      }
    }
  }

  bool _sameCloudItem(ItemModel first, ItemModel second) =>
      first.id == second.id &&
      first.name == second.name &&
      first.alias == second.alias &&
      first.group == second.group &&
      first.stock == second.stock &&
      first.length == second.length &&
      first.codeType == second.codeType &&
      first.secret == second.secret &&
      first.unit == second.unit &&
      first.mrp == second.mrp &&
      first.hsnCode == second.hsnCode &&
      first.format == second.format &&
      first.salePrice == second.salePrice &&
      first.purchasePrice == second.purchasePrice &&
      first.lastSupplier == second.lastSupplier &&
      first.lastPurchaseRate == second.lastPurchaseRate &&
      first.lastPurchaseDate == second.lastPurchaseDate &&
      first.lastPurchaseInvoice == second.lastPurchaseInvoice;

  bool _sameCloudLog(StockLogModel first, StockLogModel second) =>
      first.id == second.id &&
      first.itemId == second.itemId &&
      first.itemName == second.itemName &&
      first.action == second.action &&
      first.change == second.change &&
      first.balance == second.balance &&
      first.unit == second.unit &&
      first.timestamp == second.timestamp &&
      first.partyName == second.partyName &&
      first.voucherType == second.voucherType &&
      first.voucherNo == second.voucherNo &&
      first.refChallanNos == second.refChallanNos &&
      first.rate == second.rate &&
      first.affectsStock == second.affectsStock;

  /// Bulk upload helper for initial migration or Busy Excel import
  Future<void> _bulkUploadItemsToSupabase(
    List<ItemModel> items, {
    void Function(int done, int total)? onProgress,
    bool throwOnError = false,
    bool Function()? shouldCancel,
  }) async {
    final client = _supabase;
    if (client == null || items.isEmpty) return;

    const int chunkSize = 500;
    for (int i = 0; i < items.length; i += chunkSize) {
      if (shouldCancel?.call() ?? false) {
        throw StateError('BUSY sync stopped while uploading items.');
      }
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      final batch = items.sublist(i, end);
      try {
        await _upsertItemsCompatible(client, batch);
        onProgress?.call(end, items.length);
      } catch (e) {
        if (throwOnError) {
          throw StateError(
            'Cloud item upload failed at $end/${items.length}: $e',
          );
        }
        debugPrint("Supabase chunk upload error at $i: $e");
      }
    }
  }

  Future<void> _upsertItemsCompatible(
    SupabaseClient client,
    List<ItemModel> items,
  ) async {
    var payload = items.map(_itemCloudPayload).toList();
    while (true) {
      try {
        await _rateLimiter.withRateLimit(() => client
            .from('items')
            .upsert(payload)
            .timeout(const Duration(seconds: 30)));
        return;
      } on PostgrestException catch (error) {
        final missingColumn = _missingOptionalItemColumn(error);
        if (missingColumn == null ||
            !_unsupportedItemCloudColumns.add(missingColumn)) {
          rethrow;
        }

        debugPrint(
          "Supabase items schema lacks optional '$missingColumn'; "
          'retrying without it. Add the column to public.items to sync this field.',
        );
        payload = items.map(_itemCloudPayload).toList();
      }
    }
  }

  Map<String, dynamic> _itemCloudPayload(ItemModel item) {
    final payload = item.toSupabaseMap();
    for (final column in _unsupportedItemCloudColumns) {
      payload.remove(column);
    }
    return payload;
  }

  String? _missingOptionalItemColumn(PostgrestException error) {
    if (error.code != 'PGRST204' || !error.message.contains("'items'")) {
      return null;
    }
    final match = RegExp(
      r"Could not find the '([^']+)' column of 'items' in the schema cache",
    ).firstMatch(error.message);
    final column = match?.group(1);
    return _optionalItemCloudColumns.contains(column) ? column : null;
  }

  /// Reloads items and logs from persistent disk files and notifies all UI streams
  Future<void> reloadFromDisk() async {
    await _ensureInitialized();
    await _loadData();
    unawaited(_initSupabaseSync());
  }

  Future<void> _saveToDiskLocalOnly() async {
    await _ensureInitialized();
    _items.sort((a, b) => a.name.compareTo(b.name));
    if (_dbFile != null) {
      final jsonStr = _items.length > 1000
          ? await compute(_encodeItems, _items)
          : jsonEncode(_items.map((item) => item.toMap()).toList());
      await _dbFile!.writeAsString(jsonStr, flush: true);
    }
    _itemsController.add(List.from(_items));
  }

  Future<void> _saveLogsToDiskLocalOnly() async {
    await _ensureInitialized();
    if (_logsFile != null) {
      final jsonStr = _logs.length > 1000
          ? await compute(_encodeStockLogs, _logs)
          : jsonEncode(_logs.map((log) => log.toMap()).toList());
      await _logsFile!.writeAsString(jsonStr, flush: true);
    }
    _logsRevision++;
    _logsController.add(List.unmodifiable(_logs));
  }

  bool _applyBusyLogDeletionMarkers() {
    final deletedLogIds = _logs
        .where((log) => log.isDeletedBusyLogMarker)
        .map(
          (marker) =>
              marker.id.startsWith(StockLogModel.busyDeletionMarkerPrefix)
              ? marker.id.substring(
                  StockLogModel.busyDeletionMarkerPrefix.length,
                )
              : '',
        )
        .where((id) => id.isNotEmpty)
        .toSet();
    if (deletedLogIds.isNotEmpty) {
      final originalLength = _logs.length;
      _logs.removeWhere((log) => deletedLogIds.contains(log.id));
      return _logs.length != originalLength;
    }
    return false;
  }

  Future<void> _addLog(
    String itemId,
    String itemName,
    String action,
    double change,
    double balance, {
    String unit = 'PCS',
  }) async {
    final log = StockLogModel(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      itemId: itemId,
      itemName: itemName,
      action: action,
      change: change,
      balance: balance,
      unit: UnitHelper.normalize(unit),
      timestamp: DateTime.now(),
    );
    _logs.add(log);
    await _saveLogsToDiskLocalOnly();

    // Push log to Cloud asynchronously
    final client = _supabase;
    if (client != null) {
      try {
        await _rateLimiter.withRateLimit(() => client.from('inventory_logs').upsert(log.toSupabaseMap()));
      } catch (e) {
        debugPrint("Cloud log push notice: $e");
      }
    }
  }

  Stream<List<ItemModel>> get itemsStream async* {
    await _ensureInitialized();
    yield _items;
    yield* _itemsController.stream;
  }

  Stream<List<ItemModel>> streamAllItems() => itemsStream;

  /// Returns item logs: yields local logs immediately, then queries Supabase
  /// to ensure multi-device logs from phones/tablets are fully synchronized.
  Stream<List<StockLogModel>> getItemLogs(
    String itemId, {
    String? itemName,
  }) async* {
    await _ensureInitialized();
    final normalizedItemName = itemName?.trim().toLowerCase() ?? '';
    bool matchesItem(StockLogModel log, {bool includeNameMatch = false}) =>
        log.itemId == itemId ||
        (includeNameMatch &&
            normalizedItemName.isNotEmpty &&
            log.itemName.trim().toLowerCase() == normalizedItemName);

    // 1. Yield local logs immediately (0ms instant response)
    var includeNameMatch = false;
    var localLogs = _logs
        .where((log) => log.itemId == itemId && !log.isDeletedBusyLogMarker)
        .toList();
    if (localLogs.isEmpty && normalizedItemName.isNotEmpty) {
      localLogs = _logs
          .where(
            (log) =>
                log.itemName.trim().toLowerCase() == normalizedItemName &&
                !log.isDeletedBusyLogMarker,
          )
          .toList();
      includeNameMatch = localLogs.isNotEmpty;
    }
    localLogs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    yield localLogs;

    // 2. Fetch live from Supabase to guarantee audit trail completeness across all devices
    final client = _supabase;
    if (client == null) {
      throw StateError(
        'Cloud is not initialized; item history cannot be fetched.',
      );
    }
    try {
      var res = await client
          .from('inventory_logs')
          .select()
          .eq('item_id', itemId)
          .order('timestamp', ascending: false);
      if (res.isEmpty && normalizedItemName.isNotEmpty) {
        res = await client
            .from('inventory_logs')
            .select()
            .eq('item_name', itemName!.trim())
            .order('timestamp', ascending: false);
        includeNameMatch = res.isNotEmpty;
      }
      if (res.isNotEmpty) {
        bool addedAny = false;
        for (var row in res) {
          final map = Map<String, dynamic>.from(row as Map);
          final log = StockLogModel.fromMap(map, (map['id'] ?? '').toString());
          final idx = _logs.indexWhere((l) => l.id == log.id);
          if (idx == -1) {
            _logs.add(log);
            addedAny = true;
          } else if (!_sameCloudLog(_logs[idx], log)) {
            _logs[idx] = log;
            addedAny = true;
          }
        }
        final removedDeletedLogs = _applyBusyLogDeletionMarkers();
        if (addedAny || removedDeletedLogs) {
          _logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
          await _saveLogsToDiskLocalOnly();
        }
      }
      final updated = _logs
          .where(
            (log) =>
                matchesItem(log, includeNameMatch: includeNameMatch) &&
                !log.isDeletedBusyLogMarker,
          )
          .toList();
      updated.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      yield updated;
    } catch (error, stackTrace) {
      debugPrint('Live cloud logs fetch error: $error\n$stackTrace');
      yield* Stream<List<StockLogModel>>.error(error, stackTrace);
    }
    yield* _logsController.stream.map((_) {
      final updated =
          _logs
              .where(
                (log) =>
                    matchesItem(log, includeNameMatch: includeNameMatch) &&
                    !log.isDeletedBusyLogMarker,
              )
              .toList()
            ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
      return updated;
    });
  }

  /// Manually triggers a cloud pull to reconcile any pending changes
  Future<CloudSyncResult> syncWithCloud() async {
    await _ensureInitialized();
    if (_isSyncing) {
      return const CloudSyncResult(
        success: false,
        downloadedItems: 0,
        downloadedLogs: 0,
        uploadedItems: 0,
        message: 'Sync is already in progress. Please wait.',
      );
    }
    return _initSupabaseSync();
  }

  Future<void> saveItem(ItemModel item) async {
    await _ensureInitialized();
    ItemModel finalItem = item;
    if (item.id.isEmpty) {
      finalItem = item.copyWith(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
      );
      _items.add(finalItem);
      if (item.stock != 0) {
        await _addLog(
          finalItem.id,
          finalItem.name,
          'Manual Creation',
          item.stock,
          item.stock,
          unit: finalItem.unit,
        );
      }
    } else {
      final idx = _items.indexWhere((e) => e.id == item.id);
      if (idx != -1) {
        _items[idx] = item;
      } else {
        _items.add(item);
      }
    }
    await _saveToDiskLocalOnly();
    _itemsController.add(List.from(_items));

    // Sync to Cloud
    final client = _supabase;
    if (client != null) {
      try {
        await _upsertItemsCompatible(client, [finalItem]);
      } catch (e) {
        debugPrint("Cloud saveItem notice: $e");
      }
    }
  }

  Future<void> updateItemWithAudit(ItemModel oldItem, ItemModel newItem) async {
    await _ensureInitialized();
    final idx = _items.indexWhere((e) => e.id == newItem.id);
    if (idx != -1) _items[idx] = newItem;
    await _saveToDiskLocalOnly();

    final diff = newItem.stock - oldItem.stock;
    if (diff != 0) {
      await _addLog(
        newItem.id,
        newItem.name,
        'Manual Edit',
        diff,
        newItem.stock,
        unit: newItem.unit,
      );
    }

    // Sync to Cloud
    final client = _supabase;
    if (client != null) {
      try {
        await _upsertItemsCompatible(client, [newItem]);
      } catch (e) {
        debugPrint("Cloud updateItem notice: $e");
      }
    }
  }

  Future<void> applyBusySync(
    List<ItemModel> changedItems,
    List<StockLogModel> changedLogs, {
    void Function(String stage, int completed, int total)? onProgress,
    bool Function()? shouldCancel,
  }) async {
    await _ensureInitialized();
    if (changedItems.isEmpty && changedLogs.isEmpty) return;

    final itemsById = <String, ItemModel>{
      for (final item in changedItems) item.id: item,
    };
    final logsById = <String, StockLogModel>{
      for (final log in changedLogs) log.id: log,
    };
    final uniqueItems = itemsById.values.toList();
    final uniqueLogs = logsById.values.toList();

    final itemIndexes = <String, int>{
      for (var index = 0; index < _items.length; index++)
        _items[index].id: index,
    };
    for (final item in uniqueItems) {
      final index = itemIndexes[item.id];
      if (index == null) {
        itemIndexes[item.id] = _items.length;
        _items.add(item);
      } else {
        _items[index] = item;
      }
    }

    final logIndexes = <String, int>{
      for (var index = 0; index < _logs.length; index++) _logs[index].id: index,
    };
    for (final log in uniqueLogs) {
      final index = logIndexes[log.id];
      if (index == null) {
        logIndexes[log.id] = _logs.length;
        _logs.add(log);
      } else {
        _logs[index] = log;
      }
    }

    onProgress?.call('Saving items locally', 0, uniqueItems.length);
    if (uniqueItems.isNotEmpty) await _saveToDiskLocalOnly();
    onProgress?.call(
      'Saving items locally',
      uniqueItems.length,
      uniqueItems.length,
    );
    if (shouldCancel?.call() ?? false) {
      throw StateError('BUSY sync stopped after local item save.');
    }
    if (uniqueLogs.isNotEmpty) {
      _logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      onProgress?.call('Saving stock history locally', 0, uniqueLogs.length);
      await _saveLogsToDiskLocalOnly();
      onProgress?.call(
        'Saving stock history locally',
        uniqueLogs.length,
        uniqueLogs.length,
      );
    }

    final client = _supabase;
    if (client == null) {
      throw StateError(
        'BUSY changes were saved locally, but cloud is not initialized, so other devices will not receive them.',
      );
    }
    var uploadedItems = 0;
    var uploadedLogs = 0;
    final totalRecords = uniqueItems.length + uniqueLogs.length;
    onProgress?.call('Uploading inventory to cloud', 0, totalRecords);
    await _bulkUploadItemsToSupabase(
      uniqueItems,
      throwOnError: true,
      shouldCancel: shouldCancel,
      onProgress: (done, _) {
        uploadedItems = done;
        onProgress?.call(
          'Uploading inventory to cloud',
          uploadedItems + uploadedLogs,
          totalRecords,
        );
      },
    );
    await _bulkUploadLogsToSupabase(
      uniqueLogs,
      throwOnError: true,
      shouldCancel: shouldCancel,
      onProgress: (done, _) {
        uploadedLogs = done;
        onProgress?.call(
          'Uploading stock history to cloud',
          uploadedItems + uploadedLogs,
          totalRecords,
        );
      },
    );
  }

  Future<void> renameItem(
    ItemModel oldItem,
    String newName,
    String newAlias,
    String newGroup,
  ) async {
    await _ensureInitialized();
    final idx = _items.indexWhere((e) => e.id == oldItem.id);
    if (idx != -1) {
      final renamed = oldItem.copyWith(
        name: newName,
        alias: newAlias,
        group: newGroup,
      );
      _items[idx] = renamed;
      await _saveToDiskLocalOnly();
      await _addLog(
        oldItem.id,
        newName,
        "Item Renamed",
        0,
        oldItem.stock,
        unit: oldItem.unit,
      );

      final client = _supabase;
      if (client != null) {
        try {
          await _upsertItemsCompatible(client, [renamed]);
        } catch (e) {
          debugPrint("Cloud renameItem notice: $e");
        }
      }
    }
  }

  Future<void> deleteItem(String itemId) async {
    await _ensureInitialized();
    _items.removeWhere((e) => e.id == itemId);
    _logs.removeWhere((e) => e.itemId == itemId);
    await _saveToDiskLocalOnly();
    await _saveLogsToDiskLocalOnly();

    final client = _supabase;
    if (client != null) {
      try {
        await client.from('items').delete().eq('id', itemId);
        await client.from('inventory_logs').delete().eq('item_id', itemId);
      } catch (e) {
        debugPrint("Cloud deleteItem notice: $e");
      }
    }
  }

  Future<void> dismissDuplicatePair(String pairKey) async {
    await _ensureInitialized();
    _dismissedDuplicatePairs.add(pairKey);
    if (_dismissedFile != null) {
      try {
        await _dismissedFile!.writeAsString(
          jsonEncode(_dismissedDuplicatePairs.toList()),
        );
      } catch (e) {
        debugPrint("Error writing dismissed file: $e");
      }
    }
  }

  Future<void> clearDismissedDuplicates() async {
    await _ensureInitialized();
    _dismissedDuplicatePairs.clear();
    if (_dismissedFile != null && await _dismissedFile!.exists()) {
      try {
        await _dismissedFile!.delete();
      } catch (e) {
        debugPrint("Error deleting dismissed file: $e");
      }
    }
  }

  /// Merges duplicate item into primary item:
  /// - Transfers stock (with auto unit conversion)
  /// - Sets duplicate name as alias on primary item
  /// - Writes audit logs for both primary and duplicate
  /// - Removes duplicate from local database and Supabase cloud
  /// - Records Busy Reconciliation entry if provided
  Future<void> mergeItems({
    required ItemModel primary,
    required ItemModel duplicate,
    bool addAsAlias = true,
    bool transferStock = true,
    BusyReconciliationEntry? busyEntry,
  }) async {
    await _ensureInitialized();

    // 1. Calculate transferred stock
    double addStock = 0.0;
    if (transferStock && duplicate.stock > 0) {
      addStock = UnitHelper.convert(
        qty: duplicate.stock,
        fromUnit: duplicate.unit,
        toUnit: primary.unit,
      ).convertedQty;
    }
    final double finalPrimaryStock = primary.stock + addStock;

    // 2. Build updated alias
    String finalAlias = primary.alias.trim();
    if (addAsAlias) {
      final dupName = duplicate.name.trim();
      if (finalAlias.isEmpty) {
        finalAlias = dupName;
      } else if (!finalAlias.toLowerCase().contains(dupName.toLowerCase())) {
        finalAlias = '$finalAlias, $dupName';
      }
    }

    // 3. Create updated primary item
    final updatedPrimary = ItemModel(
      id: primary.id,
      name: primary.name,
      alias: finalAlias,
      group: primary.group,
      stock: finalPrimaryStock,
      length: primary.length,
      codeType: primary.codeType,
      secret: primary.secret,
      unit: primary.unit,
      mrp: primary.mrp.isNotEmpty ? primary.mrp : duplicate.mrp,
      hsnCode: primary.hsnCode.isNotEmpty ? primary.hsnCode : duplicate.hsnCode,
      format: primary.format,
      salePrice: primary.salePrice > 0
          ? primary.salePrice
          : duplicate.salePrice,
      purchasePrice: primary.purchasePrice > 0
          ? primary.purchasePrice
          : duplicate.purchasePrice,
      lastSupplier: primary.lastSupplier.isNotEmpty
          ? primary.lastSupplier
          : duplicate.lastSupplier,
      lastPurchaseRate: primary.lastPurchaseRate > 0
          ? primary.lastPurchaseRate
          : duplicate.lastPurchaseRate,
      lastPurchaseDate: primary.lastPurchaseDate.isNotEmpty
          ? primary.lastPurchaseDate
          : duplicate.lastPurchaseDate,
      lastPurchaseInvoice: primary.lastPurchaseInvoice.isNotEmpty
          ? primary.lastPurchaseInvoice
          : duplicate.lastPurchaseInvoice,
    );

    // 4. Update memory structures
    final pIdx = _items.indexWhere((e) => e.id == primary.id);
    if (pIdx != -1) {
      _items[pIdx] = updatedPrimary;
    }
    _items.removeWhere((e) => e.id == duplicate.id);

    // 5. Add audit logs
    if (addStock > 0) {
      await _addLog(
        primary.id,
        primary.name,
        'Stock In: Merged +${UnitHelper.formatQty(addStock)} ${primary.unit} from duplicate "${duplicate.name}"',
        addStock,
        finalPrimaryStock,
        unit: primary.unit,
      );
    } else if (addAsAlias) {
      await _addLog(
        primary.id,
        primary.name,
        'AI Alias Linked: "${duplicate.name}"',
        0,
        finalPrimaryStock,
        unit: primary.unit,
      );
    }

    await _addLog(
      duplicate.id,
      duplicate.name,
      'Merged & Retired into "${primary.name}"',
      -duplicate.stock,
      0,
      unit: duplicate.unit,
    );

    // 6. Save locally
    await _saveToDiskLocalOnly();
    await _saveLogsToDiskLocalOnly();

    // 7. Save Busy Reconciliation entry if provided
    if (busyEntry != null) {
      _busyReconciliations.insert(0, busyEntry);
      await _saveBusyReconToDisk();
    }

    // 8. Sync to Cloud Supabase
    final client = _supabase;
    if (client != null) {
      try {
        await _upsertItemsCompatible(client, [updatedPrimary]);
        await client.from('items').delete().eq('id', duplicate.id);
      } catch (e) {
        debugPrint("Cloud mergeItems notice: $e");
      }
    }

    _itemsController.add(List.from(_items));
  }

  Future<void> _saveBusyReconToDisk() async {
    if (_busyReconFile != null) {
      try {
        final jsonStr = jsonEncode(
          _busyReconciliations.map((e) => e.toMap()).toList(),
        );
        await _busyReconFile!.writeAsString(jsonStr, flush: true);
      } catch (e) {
        debugPrint("Error saving busy reconciliations: $e");
      }
    }
    _busyReconController.add(List.from(_busyReconciliations));
  }

  Future<void> recordBusyReconciliation(BusyReconciliationEntry entry) async {
    await _ensureInitialized();
    _busyReconciliations.insert(0, entry);
    await _saveBusyReconToDisk();
  }

  Future<void> toggleReconciliationStatus(String id) async {
    await _ensureInitialized();
    final idx = _busyReconciliations.indexWhere((e) => e.id == id);
    if (idx != -1) {
      final current = _busyReconciliations[idx];
      _busyReconciliations[idx] = current.copyWith(
        isReconciledInBusy: !current.isReconciledInBusy,
      );
      await _saveBusyReconToDisk();
    }
  }

  Future<void> clearBusyReconciliations() async {
    await _ensureInitialized();
    _busyReconciliations.clear();
    await _saveBusyReconToDisk();
  }

  /// Appends a new alias to an item without altering stock
  Future<void> linkItemAlias(ItemModel item, String newAlias) async {
    await _ensureInitialized();
    final current = item.alias.trim();
    final aliasToAdd = newAlias.trim();
    if (current.toLowerCase().contains(aliasToAdd.toLowerCase())) return;

    final finalAlias = current.isEmpty ? aliasToAdd : '$current, $aliasToAdd';
    final updated = ItemModel(
      id: item.id,
      name: item.name,
      alias: finalAlias,
      group: item.group,
      stock: item.stock,
      length: item.length,
      codeType: item.codeType,
      secret: item.secret,
      unit: item.unit,
      mrp: item.mrp,
      hsnCode: item.hsnCode,
      format: item.format,
    );

    final idx = _items.indexWhere((e) => e.id == item.id);
    if (idx != -1) {
      _items[idx] = updated;
    }
    await _addLog(
      item.id,
      item.name,
      'AI Alias Linked: "$aliasToAdd"',
      0,
      item.stock,
      unit: item.unit,
    );
    await _saveToDiskLocalOnly();

    final client = _supabase;
    if (client != null) {
      try {
        await _upsertItemsCompatible(client, [updated]);
      } catch (e) {
        debugPrint("Cloud linkItemAlias notice: $e");
      }
    }

    _itemsController.add(List.from(_items));
  }

  /// Safely batch merges exact token duplicates
  Future<int> batchMergeExactDuplicates(
    List<DuplicateMatch> exactMatches,
  ) async {
    int merged = 0;
    for (final match in exactMatches) {
      final hasPrimary = _items.any((e) => e.id == match.primary.id);
      final hasDuplicate = _items.any((e) => e.id == match.duplicate.id);
      if (hasPrimary && hasDuplicate) {
        final busyEntry = BusyReconciliationEntry(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          masterItemName: match.primary.name,
          masterItemId: match.primary.id,
          retiredItemName: match.duplicate.name,
          retiredItemId: match.duplicate.id,
          transferredQty: match.duplicate.stock,
          unit: match.primary.unit,
          busyActionNote:
              'In Busy: Transfer +${UnitHelper.formatQty(match.duplicate.stock)} ${match.primary.unit} from "${match.duplicate.name}" into "${match.primary.name}"',
          timestamp: DateTime.now(),
        );
        await mergeItems(
          primary: match.primary,
          duplicate: match.duplicate,
          addAsAlias: true,
          transferStock: true,
          busyEntry: busyEntry,
        );
        merged++;
      }
    }
    return merged;
  }

  Future<void> deleteAllItems({
    ValueNotifier<double>? progressNotifier,
    ValueNotifier<String>? messageNotifier,
    CancellationToken? cancelToken,
  }) async {
    await _ensureInitialized();
    _isWipingData = true;
    _realtimeFlushTimer?.cancel();
    _realtimeFlushTimer = null;
    _pendingRealtimeItems.clear();
    _pendingRealtimeItemDeletes.clear();
    _pendingRealtimeLogs.clear();
    _pendingRealtimeLogDeletes.clear();
    try {
      if (messageNotifier != null) {
        messageNotifier.value = "Wiping cloud inventory and history...";
      }
      final client = _supabase;
      if (client != null) {
        await client.from('items').delete().neq('id', '___NEVER_MATCH___');
        await client
            .from('inventory_logs')
            .delete()
            .neq('id', '___NEVER_MATCH___');
      }

      if (messageNotifier != null) {
        messageNotifier.value = "Clearing local inventory and sync history...";
      }
      _items.clear();
      _logs.clear();
      _dismissedDuplicatePairs.clear();
      _busyReconciliations.clear();
      await _saveToDiskLocalOnly();
      await _saveLogsToDiskLocalOnly();
      if (_dismissedFile != null) {
        await _dismissedFile!.writeAsString('[]', flush: true);
      }
      if (_busyReconFile != null) {
        await _busyReconFile!.writeAsString('[]', flush: true);
      }
      _busyReconController.add(const []);
      if (progressNotifier != null) progressNotifier.value = 1.0;
    } finally {
      _isWipingData = false;
    }
  }

  Future<void> processBatchStock(
    List<StockBatchItem> batchData,
    String mode,
  ) async {
    await _ensureInitialized();
    final List<ItemModel> changedItems = [];
    final List<StockLogModel> newLogs = [];

    for (var entry in batchData) {
      final item = entry.item;
      final rawQty = entry.quantity;
      final enteredUnit = entry.unit;
      final effectiveQty = entry.effectiveQty;
      final effectiveUnit = entry.effectiveUnit;

      double newStock = mode == 'add'
          ? (item.stock + effectiveQty)
          : (mode == 'remove' ? (item.stock - effectiveQty) : effectiveQty);

      final idx = _items.indexWhere((e) => e.id == item.id);
      if (idx != -1) {
        final updatedItem = ItemModel(
          id: item.id,
          name: item.name,
          alias: item.alias,
          group: item.group,
          stock: newStock,
          length: item.length,
          codeType: item.codeType,
          secret: item.secret,
          unit: effectiveUnit,
          mrp: item.mrp,
          hsnCode: item.hsnCode,
          format: item.format,
        );
        _items[idx] = updatedItem;
        changedItems.add(updatedItem);

        double change = newStock - item.stock;
        String action;
        if (entry.wasConverted) {
          if (mode == 'add') {
            action =
                'Stock In: ${UnitHelper.formatQty(rawQty)} $enteredUnit (Auto-converted: +${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          } else if (mode == 'remove') {
            action =
                'Stock Out: ${UnitHelper.formatQty(rawQty)} $enteredUnit (Auto-converted: -${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          } else {
            action =
                'Exact Count: ${UnitHelper.formatQty(rawQty)} $enteredUnit (= ${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          }
        } else {
          if (mode == 'add') {
            action =
                'Stock In (+${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          } else if (mode == 'remove') {
            action =
                'Stock Out (-${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          } else {
            action =
                'Exact Count (${UnitHelper.formatQty(effectiveQty)} $effectiveUnit)';
          }
        }

        final log = StockLogModel(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          itemId: item.id,
          itemName: item.name,
          action: action,
          change: change,
          balance: newStock,
          unit: effectiveUnit,
          timestamp: DateTime.now(),
        );
        _logs.add(log);
        newLogs.add(log);
      }
    }
    await _saveToDiskLocalOnly();
    await _saveLogsToDiskLocalOnly();

    // Push batch updates and logs to Cloud
    final client = _supabase;
    if (client != null && changedItems.isNotEmpty) {
      try {
        await _upsertItemsCompatible(client, changedItems);
        if (newLogs.isNotEmpty) {
          final logsBatch = newLogs.map((e) => e.toSupabaseMap()).toList();
          await _rateLimiter.withRateLimit(() => client.from('inventory_logs').upsert(logsBatch));
        }
      } catch (e) {
        debugPrint("Cloud processBatchStock notice: $e");
      }
    }
  }

  List<ItemModel> get currentItems => _items;
  List<ItemModel> get inventory => _items;
  List<StockLogModel> get stockLogs => allLogs;

  /// Updates stock for a specific item, saves to disk, syncs to cloud, and emits stream updates
  Future<bool> updateItemStock(String itemId, double newStock) async {
    await _ensureInitialized();
    final idx = _items.indexWhere((e) => e.id == itemId);
    if (idx == -1) return false;
    final oldItem = _items[idx];
    final updatedItem = oldItem.copyWith(stock: newStock);
    _items[idx] = updatedItem;
    await _saveToDiskLocalOnly();
    _itemsController.add(List.from(_items));

    final client = _supabase;
    if (client != null) {
      try {
        await _upsertItemsCompatible(client, [updatedItem]);
      } catch (e) {
        debugPrint("Cloud updateItemStock notice: $e");
      }
    }
    return true;
  }

  /// Appends an audit log entry, saves locally and pushes to Supabase cloud
  Future<void> logStockChange(StockLogModel log) async {
    await _ensureInitialized();
    final index = _logs.indexWhere((existing) => existing.id == log.id);
    if (index == -1) {
      _logs.add(log);
    } else {
      _logs[index] = log;
    }
    _logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    await _saveLogsToDiskLocalOnly();
    final client = _supabase;
    if (client != null) {
      try {
        await _rateLimiter.withRateLimit(() => client.from('inventory_logs').upsert(log.toSupabaseMap()));
      } catch (e) {
        debugPrint("Cloud logStockChange notice: $e");
      }
    }
  }

  Future<void> deleteStockLog(StockLogModel log) async {
    await _ensureInitialized();
    final logIndex = _logs.indexWhere((existing) => existing.id == log.id);
    if (logIndex == -1) {
      throw StateError('This history entry is no longer available.');
    }

    final itemIndex = _items.indexWhere((item) => item.id == log.itemId);
    if (itemIndex == -1) {
      throw StateError('The item for this history entry no longer exists.');
    }

    final item = _items[itemIndex];
    final stockChangeToReverse = log.affectsStock ? log.change : 0.0;
    final updatedItem = item.copyWith(stock: item.stock - stockChangeToReverse);
    _items[itemIndex] = updatedItem;

    final updatedLogs = <StockLogModel>[];
    for (var i = _logs.length - 1; i >= 0; i--) {
      final existing = _logs[i];
      if (existing.id == log.id) {
        _logs.removeAt(i);
      } else if (stockChangeToReverse != 0 &&
          existing.itemId == log.itemId &&
          existing.timestamp.isAfter(log.timestamp) &&
          !existing.isDeletedBusyLogMarker) {
        final adjusted = StockLogModel(
          id: existing.id,
          itemId: existing.itemId,
          itemName: existing.itemName,
          action: existing.action,
          change: existing.change,
          balance: existing.balance - stockChangeToReverse,
          unit: existing.unit,
          timestamp: existing.timestamp,
          partyName: existing.partyName,
          voucherType: existing.voucherType,
          voucherNo: existing.voucherNo,
          refChallanNos: existing.refChallanNos,
          rate: existing.rate,
          affectsStock: existing.affectsStock,
        );
        final existingIndex = _logs.indexWhere(
          (entry) => entry.id == existing.id,
        );
        _logs[existingIndex] = adjusted;
        updatedLogs.add(adjusted);
      }
    }

    StockLogModel? deletionMarker;
    if (log.id.startsWith('busy_')) {
      deletionMarker = StockLogModel(
        id: StockLogModel.busyDeletionMarkerId(log.id),
        itemId: log.itemId,
        itemName: log.itemName,
        action: StockLogModel.deletedBusyLogAction,
        change: 0,
        balance: updatedItem.stock,
        unit: log.unit,
        timestamp: DateTime.now(),
        affectsStock: false,
      );
      _logs.add(deletionMarker);
    }

    _logs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    await _saveToDiskLocalOnly();
    await _saveLogsToDiskLocalOnly();

    final client = _supabase;
    if (client != null) {
      try {
        if (deletionMarker != null) {
          final marker = deletionMarker;
          await _rateLimiter.withRateLimit(() => client
              .from('inventory_logs')
              .upsert(marker.toSupabaseMap()));
        }
        await client.from('inventory_logs').delete().eq('id', log.id);
        if (updatedLogs.isNotEmpty) {
          await _rateLimiter.withRateLimit(() => client
              .from('inventory_logs')
              .upsert(
                updatedLogs.map((entry) => entry.toSupabaseMap()).toList(),
              ));
        }
        await _upsertItemsCompatible(client, [updatedItem]);
      } catch (error) {
        debugPrint('Cloud history deletion sync failed: $error');
        throw StateError(
          'The history entry and stock were updated locally, but the cloud update failed: $error',
        );
      }
    }
  }

  Future<void> bulkSyncExcel(
    List<ItemModel> updatedItems,
    List<ItemModel> addedItems, {
    void Function(String msg, double progress)? onProgress,
  }) async {
    await _ensureInitialized();
    final List<StockLogModel> newLogs = [];

    // O(1) index map instead of O(N^2) linear searches
    final Map<String, int> itemIndexMap = {
      for (int i = 0; i < _items.length; i++) _items[i].id: i,
    };

    final now = DateTime.now();
    int counter = 0;

    for (var updated in updatedItems) {
      final idx = itemIndexMap[updated.id];
      if (idx != null) {
        double diff = updated.stock - _items[idx].stock;
        _items[idx] = updated;
        if (diff.abs() > 0.0001) {
          counter++;
          newLogs.add(
            StockLogModel(
              id: '${now.microsecondsSinceEpoch}_$counter',
              itemId: updated.id,
              itemName: updated.name,
              action: "Excel Sync",
              change: diff,
              balance: updated.stock,
              unit: updated.unit,
              timestamp: now,
            ),
          );
        }
      }
    }

    for (var added in addedItems) {
      _items.add(added);
      if (added.stock.abs() > 0.0001) {
        counter++;
        newLogs.add(
          StockLogModel(
            id: '${now.microsecondsSinceEpoch}_$counter',
            itemId: added.id,
            itemName: added.name,
            action: "Excel Import",
            change: added.stock,
            balance: added.stock,
            unit: added.unit,
            timestamp: now,
          ),
        );
      }
    }
    _logs.addAll(newLogs);

    // Yield to the event loop so the UI loader and Windows message pump don't freeze
    await Future.delayed(const Duration(milliseconds: 20));

    // Save locally first
    await _saveToDiskLocalOnly();
    await _saveLogsToDiskLocalOnly();
    _itemsController.add(List.from(_items));

    // Stream uploads to Supabase in chunks
    final client = _supabase;
    if (client != null) {
      final allToUpload = [...updatedItems, ...addedItems];
      if (allToUpload.isNotEmpty) {
        onProgress?.call(
          "Syncing ${allToUpload.length} items to Cloud...",
          0.05,
        );
        await _bulkUploadItemsToSupabase(
          allToUpload,
          onProgress: (done, total) {
            onProgress?.call(
              "Syncing to Cloud ($done / $total)...",
              done / total,
            );
          },
        );
      }
      if (newLogs.isNotEmpty) {
        await _bulkUploadLogsToSupabase(newLogs);
      }
    }
  }

  Future<void> _bulkUploadLogsToSupabase(
    List<StockLogModel> logs, {
    bool throwOnError = false,
    bool Function()? shouldCancel,
    void Function(int done, int total)? onProgress,
  }) async {
    final client = _supabase;
    if (client == null || logs.isEmpty) return;
    const int chunkSize = 500;
    for (int i = 0; i < logs.length; i += chunkSize) {
      if (shouldCancel?.call() ?? false) {
        throw StateError('BUSY sync stopped while uploading stock history.');
      }
      final end = (i + chunkSize < logs.length) ? i + chunkSize : logs.length;
      final batch = logs.sublist(i, end).map((e) => e.toSupabaseMap()).toList();
      try {
        await _rateLimiter.withRateLimit(() => client
            .from('inventory_logs')
            .upsert(batch)
            .timeout(const Duration(seconds: 30)));
        onProgress?.call(end, logs.length);
      } catch (e) {
        if (throwOnError) {
          throw StateError(
            'Cloud stock history upload failed at $end/${logs.length}: $e',
          );
        }
        debugPrint("Supabase logs chunk upload notice at $i: $e");
      }
    }
  }
}

/// Backwards-compatible alias for SupabaseService
typedef FirestoreService = SupabaseService;
