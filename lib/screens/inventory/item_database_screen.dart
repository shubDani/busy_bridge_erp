import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:desktop_drop/desktop_drop.dart';

import '../../models/models.dart';
import '../../services/busy_sql_sync_service.dart';
import '../../services/supabase_service.dart';
import '../../services/excel_service.dart';
import '../../services/backup_service.dart';
import '../../services/auth_security_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/utils.dart';
import 'busy_sql_sync_dialog.dart';
import 'edit_item_dialog.dart';
import 'history_dialog.dart';
import 'packaging_links_dialog.dart';
import '../catalog/catalog_cleaner_screen.dart';

class ItemDatabaseScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;
  const ItemDatabaseScreen({super.key, this.onNavigate});

  @override
  State<ItemDatabaseScreen> createState() => _ItemDatabaseScreenState();
}

class _ItemDatabaseScreenState extends State<ItemDatabaseScreen> {
  final SupabaseService _dbService = SupabaseService();
  final BusySqlSyncService _busySyncService = BusySqlSyncService();
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchNode = FocusNode();

  String _selectedGroup = 'All Groups';
  String _stockFilter = 'all'; // 'all', 'in_stock', 'low_stock', 'out_of_stock'
  String _sortBy = 'name_asc'; // 'name_asc', 'name_desc', 'stock_desc', 'stock_asc', 'group_asc'
  int _pageSize = 100; // 50, 100, 250, 500, -1 (All)
  int _currentPage = 1;
  bool _isDragging = false;
  bool _showMobileKpis = false; // Collapsible on mobile to maximize list screen real estate
  Timer? _searchDebounceTimer;

  final ScrollController _tableScrollController = ScrollController();
  final ScrollController _mobileScrollController = ScrollController();

  // Memoization caches for lightning-fast performance across 12k SKUs
  int? _lastItemsLength;
  int? _lastItemsHash;
  int? _lastFilteredItemsHash;
  int _cachedHealthyInStock = 0;
  int _cachedLowStock = 0;
  int _cachedOutOfStock = 0;
  int _cachedDeficitStock = 0;
  int _cachedBoxLinked = 0;
  Set<String> _cachedParentBoxIds = {};
  Map<String, ItemModel> _cachedItemMap = {};
  Set<String>? _cachedGroups;
  List<DropdownMenuItem<String>>? _cachedGroupDropdownItems;

  String? _lastSearchQuery;
  String? _lastGroupFilter;
  String? _lastStockFilter;
  String? _lastSortBy;
  List<ItemModel>? _cachedFilteredItems;
  Stream<List<ItemModel>>? _itemsStream;
  Stream<List<ItemModel>> get _effectiveItemsStream =>
      _itemsStream ??= _dbService.itemsStream;

  @override
  void initState() {
    super.initState();
    _itemsStream = _dbService.itemsStream;
    AppThemeService().modeNotifier.addListener(_onThemeChanged);
  }

  void _onThemeChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AppThemeService().modeNotifier.removeListener(_onThemeChanged);
    _searchCtrl.dispose();
    _searchNode.dispose();
    _searchDebounceTimer?.cancel();
    _tableScrollController.dispose();
    _mobileScrollController.dispose();
    super.dispose();
  }

  void _openBusySync() {
    showDialog(context: context, builder: (_) => const BusySqlSyncDialog());
  }

  void _openAddItem() {
    showDialog(
      context: context,
      builder: (_) =>
          EditItemDialog(existingGroups: _cachedGroups?.toList() ?? []),
    );
  }

  void _openCleaner() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CatalogCleanerScreen()),
    );
  }

  void _openPackaging({int initialTabIndex = 0, ItemModel? focusChild}) {
    showDialog(
      context: context,
      builder: (_) => PackagingLinksDialog(
        initialTabIndex: initialTabIndex,
        focusChildItem: focusChild,
      ),
    );
  }

  void _onSearchOrFilterChanged() {
    _searchDebounceTimer?.cancel();
    _searchDebounceTimer = Timer(const Duration(milliseconds: 180), () {
      if (!mounted) return;
      _cachedFilteredItems = null;
      setState(() {
        _currentPage = 1;
      });
    });
  }

  void _applySearchImmediately() {
    _searchDebounceTimer?.cancel();
    _cachedFilteredItems = null;
    setState(() {
      _currentPage = 1;
    });
  }

  Future<void> _syncCloudNow() async {
    AppOverlay.showLoader(context, 'Syncing with Supabase...');
    try {
      final result = await _dbService.syncWithCloud();
      if (!mounted) return;
      AppOverlay.hideLoader(context);
      final hasNoInventory =
          result.success &&
          result.downloadedItems == 0 &&
          result.uploadedItems == 0;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor: !result.success
              ? Colors.red.shade700
              : hasNoInventory
              ? Colors.orange.shade800
              : Colors.green.shade700,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      AppOverlay.hideLoader(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cloud sync failed: $error'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _editPurchasePrice(ItemModel item) async {
    if (!AuthSecurityService().canViewPrices) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('🔒 Purchase price viewing and editing is restricted to Admin.')),
      );
      return;
    }
    final currentPrice = item.effectivePurchasePrice;
    final controller = TextEditingController(
      text: currentPrice > 0
          ? currentPrice.toStringAsFixed(
              currentPrice % 1 == 0 ? 0 : 2,
            )
          : '',
    );
    final formKey = GlobalKey<FormState>();
    final value = await showDialog<double>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Update purchase price'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
            ],
            decoration: const InputDecoration(
              labelText: 'Purchase price (landed)',
              prefixText: '₹ ',
            ),
            validator: (input) {
              final price = double.tryParse(input?.trim() ?? '');
              if (price == null || price < 0) {
                return 'Enter a valid price.';
              }
              return null;
            },
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!formKey.currentState!.validate()) return;
              Navigator.pop(dialogContext, double.parse(controller.text));
            },
            child: const Text('Save price'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;

    try {
      await _dbService.updateItemWithAudit(
        item,
        item.copyWith(purchasePrice: value),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Purchase price updated.')));
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not update purchase price: $error')),
      );
    }
  }

  void _confirmDeleteAll(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            SizedBox(width: 8),
            Text(
              'Confirm Deletion',
              style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Text(
          'Are you sure you want to permanently delete ALL inventory records? This action cannot be undone.',
          style: TextStyle(fontSize: 15),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('No, Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final previousConfig = _busySyncService.config;
              if (_busySyncService.isSyncing) {
                final shouldStop = await showDialog<bool>(
                  context: context,
                  barrierDismissible: false,
                  builder: (dialogContext) => AlertDialog(
                    title: const Text('BUSY sync is running'),
                    content: ValueListenableBuilder<BusySyncProgress>(
                      valueListenable: _busySyncService.progressNotifier,
                      builder: (context, progress, _) => Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LinearProgressIndicator(
                            value: progress.fraction > 0
                                ? progress.fraction
                                : null,
                          ),
                          const SizedBox(height: 12),
                          Text(progress.message),
                          if (progress.total > 0)
                            Text(
                              '${progress.completed} / ${progress.total} records',
                            ),
                          const SizedBox(height: 8),
                          const Text(
                            'Stop this sync and continue wiping, or let it finish and cancel the wipe?',
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext, false),
                        child: const Text('Keep syncing'),
                      ),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.red,
                        ),
                        onPressed: () => Navigator.pop(dialogContext, true),
                        child: const Text('Stop sync and wipe'),
                      ),
                    ],
                  ),
                );
                if (shouldStop != true || !context.mounted) return;
                try {
                  await _busySyncService.stopSync();
                  await _busySyncService.waitForSyncToStop();
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Could not stop BUSY sync: $error'),
                      ),
                    );
                  }
                  return;
                }
              }

              try {
                await _busySyncService.prepareForDataWipe();
              } catch (error) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Could not start data wipe: $error'),
                    ),
                  );
                }
                return;
              }

              if (!context.mounted) return;
              final cancelToken = CancellationToken();
              final msg = ValueNotifier<String>("Preparing to delete...");
              final prog = ValueNotifier<double>(0.0);
              var wipeCompleted = false;
              AppOverlay.showProgressDialog(
                context,
                msg,
                prog,
                cancelToken: cancelToken,
              );

              try {
                await _dbService.deleteAllItems(
                  progressNotifier: prog,
                  messageNotifier: msg,
                  cancelToken: cancelToken,
                );
                await _busySyncService.resetAfterDataWipe();
                wipeCompleted = true;
              } catch (e) {
                debugPrint('Delete Error: $e');
                if (previousConfig.isAutoSyncEnabled) {
                  await _busySyncService.saveConfig(previousConfig);
                }
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Could not completely wipe app data: $e'),
                      backgroundColor: Colors.red,
                    ),
                  );
                }
              } finally {
                if (context.mounted) AppOverlay.hideLoader(context);
              }

              if (wipeCompleted && context.mounted) {
                await _askToSyncAfterWipe(
                  context,
                  restoreAutoSync: previousConfig.isAutoSyncEnabled,
                );
              }
            },
            child: const Text('Yes, Delete Everything'),
          ),
        ],
      ),
    );
  }

  Future<void> _askToSyncAfterWipe(
    BuildContext context, {
    required bool restoreAutoSync,
  }) async {
    final shouldSync = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('App data wiped'),
        content: const Text(
          'All app inventory, stock history, and BUSY sync activity have been removed. Would you like to import the complete current item catalog and voucher history from BUSY now? This fresh sync will use BUSY data and will not modify BUSY.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text("Don't sync"),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Yes, sync all BUSY data'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    if (shouldSync != true) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'App data wiped. BUSY sync is off, so the app will remain empty.',
          ),
        ),
      );
      return;
    }

    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => ValueListenableBuilder<BusySyncProgress>(
          valueListenable: _busySyncService.progressNotifier,
          builder: (context, progress, _) => AlertDialog(
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LinearProgressIndicator(
                  value: progress.fraction > 0 ? progress.fraction : null,
                ),
                const SizedBox(height: 16),
                Text(progress.message),
                if (progress.total > 0)
                  Text('${progress.completed} / ${progress.total} records'),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () async {
                  try {
                    await _busySyncService.stopSync();
                  } catch (error) {
                    if (dialogContext.mounted) {
                      ScaffoldMessenger.of(
                        dialogContext,
                      ).showSnackBar(SnackBar(content: Text(error.toString())));
                    }
                  }
                },
                child: const Text('Stop sync'),
              ),
            ],
          ),
        ),
      ),
    );

    final result = await _busySyncService.runLiveSync(fullSync: true);
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    if (result.success && restoreAutoSync) {
      await _busySyncService.saveConfig(
        _busySyncService.config.copyWith(isAutoSyncEnabled: true),
      );
      if (!context.mounted) return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.success
              ? 'Fresh BUSY sync complete: ${result.message}'
              : 'App data remains wiped because BUSY sync failed: ${result.message}',
        ),
        backgroundColor: result.success ? Colors.green : Colors.red,
        duration: const Duration(seconds: 8),
      ),
    );
  }

  Future<void> _confirmAndDeleteItem(ItemModel item) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        title: const Row(
          children: [
            Icon(
              Icons.warning_amber_rounded,
              color: Color(0xFFDC2626),
              size: 26,
            ),
            SizedBox(width: 8),
            Text(
              'Confirm Deletion',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Do you wish to delete "${item.name}"?',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              'Current stock: ${UnitHelper.formatQty(item.stock)} ${UnitHelper.normalize(item.unit)}. This item will be removed from the master database.',
              style: const TextStyle(fontSize: 13, color: Color(0xFF64748B)),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text(
              'Cancel',
              style: TextStyle(
                color: Color(0xFF64748B),
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFDC2626),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );

    if (confirm == true && mounted) {
      AppOverlay.showLoader(context, "Deleting item...");
      await _dbService.deleteItem(item.id);
      if (mounted) {
        AppOverlay.hideLoader(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Deleted "${item.name}"'),
            backgroundColor: const Color(0xFF334155),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  void _copyToClipboard(String text, String label) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Copied $label to clipboard: "$text"'),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.keyF, control: true): () {
          _searchNode.requestFocus();
          _searchCtrl.selection = TextSelection(
            baseOffset: 0,
            extentOffset: _searchCtrl.text.length,
          );
        },
        const SingleActivator(LogicalKeyboardKey.slash): () {
          if (!_searchNode.hasFocus) {
            _searchNode.requestFocus();
          }
        },
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): _openAddItem,
        const SingleActivator(LogicalKeyboardKey.keyP, control: true): () => _openPackaging(),
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _syncCloudNow,
        const SingleActivator(LogicalKeyboardKey.f5): _syncCloudNow,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_searchCtrl.text.isNotEmpty) {
            _searchCtrl.clear();
            _applySearchImmediately();
          }
          _searchNode.unfocus();
        },
      },
      child: Focus(
        autofocus: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final contentWidth = constraints.maxWidth;
            final isMobile = ResponsiveLayout.isMobile(context);
            final isCompact = contentWidth < 1350;

            return DropTarget(
          onDragEntered: (_) => setState(() => _isDragging = true),
          onDragExited: (_) => setState(() => _isDragging = false),
          onDragDone: (details) async {
            setState(() => _isDragging = false);
            final file = details.files.first;
            if (file.name.endsWith('.xlsx') ||
                file.name.endsWith('.xls') ||
                file.name.endsWith('.csv')) {
              final bytes = await file.readAsBytes();
              if (context.mounted) {
                ExcelService.importBusyExcel(
                  context: context,
                  dbService: _dbService,
                  droppedBytes: bytes,
                );
              }
            }
          },
          child: StreamBuilder<List<ItemModel>>(
            stream: _effectiveItemsStream,
            builder: (context, snapshot) {
              if (!snapshot.hasData) {
                return const Scaffold(
                  backgroundColor: Color(0xFFF1F5F9),
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Color(0xFF2563EB)),
                        SizedBox(height: 16),
                        Text(
                          'Connecting to Master Database...',
                          style: TextStyle(
                            color: Color(0xFF475569),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final allItems = snapshot.data!;
              final itemsHash = allItems.hashCode;

              // Cache catalog-wide counts until the item snapshot changes.
              if (_cachedGroups == null ||
                  _lastItemsLength != allItems.length ||
                  _lastItemsHash != itemsHash) {
                _lastItemsLength = allItems.length;
                _lastItemsHash = itemsHash;

                final groupCounts = <String, int>{};
                final parentBoxIds = <String>{};
                final itemMap = <String, ItemModel>{};
                _cachedHealthyInStock = 0;
                _cachedLowStock = 0;
                _cachedOutOfStock = 0;
                _cachedDeficitStock = 0;

                for (final item in allItems) {
                  itemMap[item.id] = item;
                  final g = item.group.trim();
                  if (g.isNotEmpty) {
                    groupCounts[g] = (groupCounts[g] ?? 0) + 1;
                  }
                  if (item.packagingParentId != null &&
                      item.packagingParentId!.isNotEmpty) {
                    parentBoxIds.add(item.packagingParentId!);
                  }
                  if (item.stock > 10) {
                    _cachedHealthyInStock++;
                  } else if (item.stock > 0) {
                    _cachedLowStock++;
                  } else if (item.stock == 0) {
                    _cachedOutOfStock++;
                  } else {
                    _cachedDeficitStock++;
                  }
                }
                _cachedParentBoxIds = parentBoxIds;
                _cachedItemMap = itemMap;

                int boxLinkedCount = 0;
                for (final item in allItems) {
                  if (item.isPackagingChild || parentBoxIds.contains(item.id)) {
                    boxLinkedCount++;
                  }
                }
                _cachedBoxLinked = boxLinkedCount;

                _cachedGroups = {
                  'All Groups',
                  ...groupCounts.keys.toList()..sort(),
                };
                _cachedGroupDropdownItems = _cachedGroups!.map((g) {
                  final count = g == 'All Groups'
                      ? allItems.length
                      : (groupCounts[g] ?? 0);
                  return DropdownMenuItem<String>(
                    value: g,
                    child: Text(
                      '$g ($count)',
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                }).toList();
              }

              final groupDropdownItems = _cachedGroupDropdownItems!;

              // Compute filtered and sorted items with lightning fast memoization
              final currentQuery = _searchCtrl.text.trim();
              if (_cachedFilteredItems == null ||
                  _lastSearchQuery != currentQuery ||
                  _lastGroupFilter != _selectedGroup ||
                  _lastStockFilter != _stockFilter ||
                  _lastSortBy != _sortBy ||
                  _lastFilteredItemsHash != itemsHash) {
                _lastSearchQuery = currentQuery;
                _lastGroupFilter = _selectedGroup;
                _lastStockFilter = _stockFilter;
                _lastSortBy = _sortBy;
                _lastFilteredItemsHash = itemsHash;

                List<ItemModel> res = allItems
                    .where((i) => i.name.trim().isNotEmpty)
                    .toList();

                // 1. Group filter (Fast pre-filter narrows candidate set)
                if (_selectedGroup != 'All Groups') {
                  res = res.where((i) => i.group == _selectedGroup).toList();
                }

                // 2. Stock status filter (Fast pre-filter)
                if (_stockFilter == 'in_stock') {
                  res = res.where((i) => i.stock > 10).toList();
                } else if (_stockFilter == 'low_stock') {
                  res = res.where((i) => i.stock > 0 && i.stock <= 10).toList();
                } else if (_stockFilter == 'out_of_stock') {
                  res = res.where((i) => i.stock == 0).toList();
                } else if (_stockFilter == 'deficit') {
                  res = res.where((i) => i.stock < 0).toList();
                } else if (_stockFilter == 'box_linked') {
                  res = res
                      .where(
                        (i) =>
                            i.isPackagingChild ||
                            _cachedParentBoxIds.contains(i.id),
                      )
                      .toList();
                }

                // 3. Search filter: when search query is typed, show matching items
                if (currentQuery.isNotEmpty) {
                  res = SearchHelper.filter(res, currentQuery);
                }

                // 4. Sorting (Zero-allocation using cached lowercased keys)
                if (_sortBy == 'name_asc') {
                  res.sort((a, b) => a.nameLower.compareTo(b.nameLower));
                } else if (_sortBy == 'name_desc') {
                  res.sort((a, b) => b.nameLower.compareTo(a.nameLower));
                } else if (_sortBy == 'stock_desc') {
                  res.sort((a, b) => b.stock.compareTo(a.stock));
                } else if (_sortBy == 'stock_asc') {
                  res.sort((a, b) => a.stock.compareTo(b.stock));
                } else if (_sortBy == 'group_asc') {
                  res.sort((a, b) => a.groupLower.compareTo(b.groupLower));
                }

                _cachedFilteredItems = res;
              }

              final filtered = _cachedFilteredItems!;

              // Pagination calculations
              final totalFiltered = filtered.length;
              final effectivePageSize = _pageSize <= 0
                  ? (totalFiltered > 0 ? totalFiltered : 1)
                  : _pageSize;
              final totalPages = (totalFiltered / effectivePageSize)
                  .ceil()
                  .clamp(1, 999999);
              if (_currentPage > totalPages) _currentPage = totalPages;

              final startIndex = (_currentPage - 1) * effectivePageSize;
              final endIndex = (startIndex + effectivePageSize).clamp(
                0,
                totalFiltered,
              );
              final pageItems = (_pageSize <= 0)
                  ? filtered
                  : (startIndex < totalFiltered
                        ? filtered.sublist(startIndex, endIndex)
                        : <ItemModel>[]);

              return Stack(
                children: [
                  Scaffold(
                    backgroundColor: const Color(0xFFF1F5F9),
                    body: SafeArea(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ==========================================
                          // 1. REFORMED INDUSTRIAL HEADER & ACTION BAR
                          // ==========================================
                          _buildIndustrialHeader(
                            context: context,
                            isMobile: isMobile,
                            isCompact: isCompact,
                            allItems: allItems,
                          ),

                          // ==========================================
                          // 2. INDUSTRIAL KPI COUNTER SUMMARY CARDS
                          // ==========================================
                          if (!isMobile || _showMobileKpis)
                            _buildKpiMetricsRow(
                              totalCount: allItems.length,
                              inStockCount: _cachedHealthyInStock,
                              lowStockCount: _cachedLowStock,
                              outOfStockCount: _cachedOutOfStock,
                              deficitCount: _cachedDeficitStock,
                              boxLinkedCount: _cachedBoxLinked,
                              isMobile: isMobile,
                            ),

                          // ==========================================
                          // 3. INDUSTRIAL SEARCH & FILTER TOOLBAR
                          // ==========================================
                          _buildSearchAndFilterToolbar(
                            context: context,
                            isMobile: isMobile,
                            isCompact: isCompact,
                            groupDropdownItems: groupDropdownItems,
                            totalMatches: filtered.length,
                            totalDatabase: allItems.length,
                          ),

                          // ==========================================
                          // 4. MASTER DATABASE ITEM LIST (AT BOTTOM)
                          // ==========================================
                          Expanded(
                            child: isMobile
                                ? _buildMobileCardsList(
                                    pageItems: pageItems,
                                    totalMatches: filtered.length,
                                    currentQuery: currentQuery,
                                  )
                                : _buildDesktopDataTable(
                                    pageItems: pageItems,
                                    startIndex: startIndex,
                                    totalMatches: filtered.length,
                                    currentQuery: currentQuery,
                                    groupsList: _cachedGroups?.toList() ?? [],
                                  ),
                          ),

                          // ==========================================
                          // 5. INDUSTRIAL PAGINATION TOOLBAR
                          // ==========================================
                          _buildPaginationToolbar(
                            context: context,
                            isMobile: isMobile,
                            startIndex: totalFiltered == 0 ? 0 : startIndex + 1,
                            endIndex: endIndex,
                            totalFiltered: totalFiltered,
                            totalPages: totalPages,
                          ),
                        ],
                      ),
                    ),
                  ),

                  // Drag and Drop Overlay
                  if (_isDragging)
                    Container(
                      color: const Color(0xFF1D4ED8).withValues(alpha: 0.85),
                      child: const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.file_upload_outlined,
                              size: 72,
                              color: Colors.white,
                            ),
                            SizedBox(height: 16),
                            Text(
                              'Drop Excel Spreadsheet Here',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            SizedBox(height: 8),
                            Text(
                              'Auto-detects Item Master, Stock Status, Tally, or custom formats with AI mapping',
                              style: TextStyle(
                                fontSize: 14,
                                color: Color(0xFFDBEAFE),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        );
      },
    ),
  ),
);
  }

  // ==========================================
  // WIDGET HELPERS: INDUSTRIAL HEADER
  // ==========================================
  Widget _buildIndustrialHeader({
    required BuildContext context,
    required bool isMobile,
    required bool isCompact,
    required List<ItemModel> allItems,
  }) {
    Widget toolButton({
      required String label,
      required IconData icon,
      required Color color,
      required VoidCallback onPressed,
      bool filled = false,
    }) {
      final shape = RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
      );
      if (filled) {
        return ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: color,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            shape: shape,
          ),
          icon: Icon(icon, size: 16),
          label: Text(
            label,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
          ),
          onPressed: onPressed,
        );
      }
      return OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.25)),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          shape: shape,
        ),
        icon: Icon(icon, size: 16),
        label: Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
        ),
        onPressed: onPressed,
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 20,
        vertical: isMobile ? 8 : 12,
      ),
      decoration: BoxDecoration(
        color: AppThemeService().headerBackgroundColor,
        border: Border(bottom: BorderSide(color: AppThemeService().borderColor, width: 1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (widget.onNavigate != null) ...[
                IconButton(
                  icon: Icon(
                    Icons.arrow_back_rounded,
                    color: AppThemeService().primaryTextColor,
                    size: 20,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                  tooltip: 'Back to Dashboard',
                  onPressed: () => widget.onNavigate!(0),
                ),
                const SizedBox(width: 4),
              ],
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  color: AppThemeService().tabSelectedColor,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.inventory_2_rounded,
                  color: AppThemeService().tabSelectedTextColor,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            isMobile || isCompact
                                ? 'Master DB'
                                : 'Master Inventory Database',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: isMobile ? 15 : 18,
                              fontWeight: FontWeight.w800,
                              color: AppThemeService().primaryTextColor,
                              letterSpacing: -0.3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        StreamBuilder<bool>(
                          stream: _dbService.cloudConnectedStream,
                          initialData: _dbService.isCloudConnected,
                          builder: (ctx, snapshot) {
                            final isCloud = snapshot.data ?? false;
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: isCloud
                                    ? const Color(0xFFECFDF5)
                                    : const Color(0xFFFFFBEB),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isCloud
                                      ? const Color(0xFFA7F3D0)
                                      : const Color(0xFFFDE68A),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.circle,
                                    size: 6,
                                    color: isCloud
                                        ? const Color(0xFF059669)
                                        : const Color(0xFFD97706),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isCloud ? 'Cloud' : 'Local',
                                    style: TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.bold,
                                      color: isCloud
                                          ? const Color(0xFF065F46)
                                          : const Color(0xFF92400E),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    if (!isMobile && !isCompact)
                      const Text(
                        'Full master ledger • Instant search • Universal Excel sync • Desktop & iPhone mirrored',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                  ],
                ),
              ),
              if (isMobile) ...[
                IconButton(
                  icon: Icon(
                    _showMobileKpis
                        ? Icons.bar_chart_rounded
                        : Icons.bar_chart_outlined,
                    color: _showMobileKpis
                        ? const Color(0xFF2563EB)
                        : const Color(0xFF64748B),
                    size: 20,
                  ),
                  tooltip: _showMobileKpis ? 'Hide KPIs' : 'Show KPIs',
                  onPressed: () => setState(() => _showMobileKpis = !_showMobileKpis),
                ),
                IconButton(
                  icon: const Icon(
                    Icons.sync_rounded,
                    color: Color(0xFF2563EB),
                    size: 20,
                  ),
                  tooltip: 'Sync Cloud',
                  onPressed: _syncCloudNow,
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, color: Color(0xFF475569), size: 20),
                  onSelected: (val) {
                    if (val == 'busy_sql') _openBusySync();
                    if (val == 'packaging') _openPackaging();
                    if (val == 'export') {
                      ExcelService.exportAndDownload(context, allItems);
                    }
                    if (val == 'import') {
                      ExcelService.importBusyExcel(
                        context: context,
                        dbService: _dbService,
                      );
                    }
                    if (val == 'add_item') _openAddItem();
                    if (val == 'backup') BackupService.createBackup(context);
                    if (val == 'restore') BackupService.restoreBackup(context);
                    if (val == 'cleaner') _openCleaner();
                    if (val == 'delete_all') _confirmDeleteAll(context);
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(
                      value: 'busy_sql',
                      child: Text('BUSY SQL Live Sync'),
                    ),
                    PopupMenuItem(
                      value: 'packaging',
                      child: Text('Packaging & Box Rebalance'),
                    ),
                    PopupMenuItem(
                      value: 'export',
                      child: Text('Export to Excel (.xlsx)'),
                    ),
                    PopupMenuItem(value: 'import', child: Text('Import Excel')),
                    PopupMenuItem(value: 'add_item', child: Text('Add Item')),
                    PopupMenuItem(
                      value: 'cleaner',
                      child: Text('AI Catalog Cleaner'),
                    ),
                    PopupMenuItem(
                      value: 'backup',
                      child: Text('Backup Database (.json)'),
                    ),
                    PopupMenuItem(
                      value: 'restore',
                      child: Text('Restore from Backup'),
                    ),
                    PopupMenuItem(
                      value: 'delete_all',
                      child: Text('Delete ALL Records'),
                    ),
                  ],
                ),
              ],
            ],
          ),
          if (!isMobile) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                toolButton(
                  label: 'BUSY SQL Sync',
                  icon: Icons.sync_alt_rounded,
                  color: const Color(0xFF7C3AED),
                  onPressed: _openBusySync,
                ),
                toolButton(
                  label: 'Packaging Rebalance',
                  icon: Icons.inventory_2_outlined,
                  color: const Color(0xFF0D9488),
                  onPressed: () => _openPackaging(),
                ),
                toolButton(
                  label: 'Sync Cloud',
                  icon: Icons.sync_rounded,
                  color: const Color(0xFF2563EB),
                  onPressed: _syncCloudNow,
                ),
                toolButton(
                  label: 'Export Excel',
                  icon: Icons.file_download_outlined,
                  color: const Color(0xFF059669),
                  onPressed: () =>
                      ExcelService.exportAndDownload(context, allItems),
                ),
                toolButton(
                  label: 'Import Excel',
                  icon: Icons.file_upload_outlined,
                  color: const Color(0xFF0F172A),
                  onPressed: () => ExcelService.importBusyExcel(
                    context: context,
                    dbService: _dbService,
                  ),
                  filled: true,
                ),
                toolButton(
                  label: 'Add Item',
                  icon: Icons.add,
                  color: const Color(0xFF2563EB),
                  onPressed: _openAddItem,
                  filled: true,
                ),
                toolButton(
                  label: 'Catalog Cleaner',
                  icon: Icons.auto_fix_high_rounded,
                  color: const Color(0xFF7C3AED),
                  onPressed: _openCleaner,
                ),
                toolButton(
                  label: 'Backup',
                  icon: Icons.save_alt,
                  color: const Color(0xFF059669),
                  onPressed: () => BackupService.createBackup(context),
                ),
                toolButton(
                  label: 'Restore',
                  icon: Icons.restore,
                  color: const Color(0xFF2563EB),
                  onPressed: () => BackupService.restoreBackup(context),
                ),
                toolButton(
                  label: 'Delete All',
                  icon: Icons.delete_forever,
                  color: const Color(0xFFDC2626),
                  onPressed: () => _confirmDeleteAll(context),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: 6-KPI INDUSTRIAL SUMMARY ROW
  // ==========================================
  Widget _buildKpiMetricsRow({
    required int totalCount,
    required int inStockCount,
    required int lowStockCount,
    required int outOfStockCount,
    required int deficitCount,
    required int boxLinkedCount,
    required bool isMobile,
  }) {
    final isDark = AppThemeService().isDark;
    final kpis = [
      _KpiData(
        title: 'Total Catalog',
        count: totalCount,
        icon: Icons.layers_rounded,
        color: AppThemeService().primaryTextColor,
        bg: isDark ? AppThemeService().inputFillColor : const Color(0xFFF1F5F9),
        border: isDark ? AppThemeService().borderColor : const Color(0xFFCBD5E1),
        filterValue: 'all',
      ),
      _KpiData(
        title: 'Active In-Stock',
        count: inStockCount,
        icon: Icons.check_circle_rounded,
        color: const Color(0xFF10B981),
        bg: isDark ? const Color(0xFF10B981).withValues(alpha: 0.14) : const Color(0xFFECFDF5),
        border: isDark ? const Color(0xFF10B981).withValues(alpha: 0.3) : const Color(0xFFA7F3D0),
        filterValue: 'in_stock',
      ),
      _KpiData(
        title: 'Needs Reorder',
        count: lowStockCount,
        icon: Icons.warning_amber_rounded,
        color: const Color(0xFFF59E0B),
        bg: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.14) : const Color(0xFFFFFBEB),
        border: isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.3) : const Color(0xFFFDE68A),
        filterValue: 'low_stock',
      ),
      _KpiData(
        title: 'Zero Stock (Out)',
        count: outOfStockCount,
        icon: Icons.cancel_outlined,
        color: AppThemeService().secondaryTextColor,
        bg: isDark ? AppThemeService().inputFillColor : const Color(0xFFF8FAFC),
        border: isDark ? AppThemeService().borderColor : const Color(0xFFCBD5E1),
        filterValue: 'out_of_stock',
      ),
      _KpiData(
        title: 'Deficit Stock (< 0)',
        count: deficitCount,
        icon: Icons.error_outline_rounded,
        color: const Color(0xFFEF4444),
        bg: isDark ? const Color(0xFFEF4444).withValues(alpha: 0.14) : const Color(0xFFFEF2F2),
        border: isDark ? const Color(0xFFEF4444).withValues(alpha: 0.3) : const Color(0xFFFECACA),
        filterValue: 'deficit',
        badgeText: deficitCount > 0 ? 'NEEDS REBALANCE' : null,
      ),
      _KpiData(
        title: 'Box-Linked SKUs',
        count: boxLinkedCount,
        icon: Icons.inventory_2_rounded,
        color: const Color(0xFF14B8A6),
        bg: isDark ? const Color(0xFF14B8A6).withValues(alpha: 0.14) : const Color(0xFFF0FDFA),
        border: isDark ? const Color(0xFF14B8A6).withValues(alpha: 0.3) : const Color(0xFF99F6E4),
        filterValue: 'box_linked',
      ),
    ];

    if (isMobile) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: _buildCompactMobileKpi(kpis[0])),
                const SizedBox(width: 6),
                Expanded(child: _buildCompactMobileKpi(kpis[1])),
                const SizedBox(width: 6),
                Expanded(child: _buildCompactMobileKpi(kpis[2])),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Expanded(child: _buildCompactMobileKpi(kpis[3])),
                const SizedBox(width: 6),
                Expanded(child: _buildCompactMobileKpi(kpis[4])),
                const SizedBox(width: 6),
                Expanded(child: _buildCompactMobileKpi(kpis[5])),
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 1300;
          if (isWide) {
            return Row(
              children: kpis
                  .map(
                    (k) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: _buildKpiCard(k),
                      ),
                    ),
                  )
                  .toList(),
            );
          }
          // Wrap in 2 rows on narrower desktop displays
          return Column(
            children: [
              Row(
                children: kpis
                    .take(3)
                    .map(
                      (k) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _buildKpiCard(k),
                        ),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 8),
              Row(
                children: kpis
                    .skip(3)
                    .map(
                      (k) => Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: _buildKpiCard(k),
                        ),
                      ),
                    )
                    .toList(),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildCompactMobileKpi(_KpiData data) {
    final isSelected = _stockFilter == data.filterValue;
    return InkWell(
      onTap: () {
        setState(() {
          _stockFilter = isSelected && data.filterValue != 'all'
              ? 'all'
              : data.filterValue;
          _currentPage = 1;
        });
      },
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? data.color.withValues(alpha: 0.22)
              : (AppThemeService().isDark ? AppThemeService().cardBackgroundColor : data.bg),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? data.color : AppThemeService().borderColor,
            width: isSelected ? 1.5 : 0.8,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${data.count}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: data.color,
              ),
              maxLines: 1,
            ),
            Text(
              data.title.split(' ').first,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w600,
                color: AppThemeService().secondaryTextColor,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiCard(_KpiData data, {bool compact = false}) {
    final isSelected = _stockFilter == data.filterValue;

    return InkWell(
      onTap: () {
        setState(() {
          _stockFilter = isSelected && data.filterValue != 'all'
              ? 'all'
              : data.filterValue;
          _currentPage = 1;
        });
      },
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(
          horizontal: compact ? 10 : 12,
          vertical: compact ? 8 : 10,
        ),
        decoration: BoxDecoration(
          color: isSelected
              ? (AppThemeService().isDark ? data.color.withValues(alpha: 0.22) : data.bg)
              : AppThemeService().cardBackgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? data.color : AppThemeService().borderColor,
            width: isSelected ? 1.5 : 0.8,
          ),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: data.color.withValues(alpha: 0.14),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ]
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.2 : 0.02),
                    blurRadius: 6,
                    offset: const Offset(0, 1),
                  ),
                ],
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: data.bg,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: data.border, width: 0.8),
              ),
              child: Icon(
                data.icon,
                size: compact ? 16 : 18,
                color: data.color,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          data.title,
                          style: TextStyle(
                            fontSize: compact ? 10 : 11,
                            fontWeight: FontWeight.w600,
                            color: AppThemeService().secondaryTextColor,
                            letterSpacing: -0.2,
                          ),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (data.badgeText != null) ...[
                        const SizedBox(width: 4),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFF3B30),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            data.badgeText!,
                            style: const TextStyle(
                              fontSize: 7.5,
                              fontWeight: FontWeight.w700,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${data.count}',
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: compact ? 15 : 18,
                      fontWeight: FontWeight.w700,
                      color: data.color,
                      letterSpacing: -0.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: SEARCH & FILTERS BAR
  // ==========================================
  Widget _buildSearchAndFilterToolbar({
    required BuildContext context,
    required bool isMobile,
    required bool isCompact,
    required List<DropdownMenuItem<String>> groupDropdownItems,
    required int totalMatches,
    required int totalDatabase,
  }) {
    final hasActiveSearch = _searchCtrl.text.isNotEmpty;
    final hasActiveGroup = _selectedGroup != 'All Groups';
    final hasActiveStock = _stockFilter != 'all';
    final hasActiveFilter = hasActiveSearch || hasActiveGroup || hasActiveStock;

    Widget quickPill(
      String label,
      String filterVal, {
      Color? activeColor,
      int? badgeCount,
    }) {
      final isSelected = _stockFilter == filterVal;
      final pillColor = activeColor ?? AppThemeService().tabSelectedColor;
      return InkWell(
        onTap: () {
          setState(() {
            _stockFilter = isSelected && filterVal != 'all' ? 'all' : filterVal;
            _currentPage = 1;
          });
        },
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
          decoration: BoxDecoration(
            color: isSelected ? pillColor : AppThemeService().inputFillColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: isSelected ? pillColor : AppThemeService().borderColor,
              width: 0.8,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? AppThemeService().tabSelectedTextColor : AppThemeService().primaryTextColor,
                  letterSpacing: -0.2,
                ),
              ),
              if (badgeCount != null && badgeCount > 0) ...[
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 5,
                    vertical: 0.5,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : const Color(0xFFFF3B30),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '$badgeCount',
                    style: TextStyle(
                      fontSize: 9.5,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w700,
                      color: isSelected ? pillColor : Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Container(
      margin: EdgeInsets.fromLTRB(
        isMobile ? 12 : 16,
        isMobile ? 4 : 6,
        isMobile ? 12 : 16,
        isMobile ? 4 : 8,
      ),
      padding: EdgeInsets.all(isMobile ? 8 : 12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppThemeService().borderColor, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.25 : 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              // Search Input Field
              Expanded(
                flex: 4,
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchNode,
                  style: TextStyle(
                    fontSize: isMobile ? 12.5 : 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppThemeService().primaryTextColor,
                  ),
                  decoration: InputDecoration(
                    hintText: isMobile
                        ? 'Search Item Name, Alias, Group...'
                        : 'Search items by Name, Alias / Part No, Group, or Barcode... (Ctrl+F or /)',
                    hintStyle: const TextStyle(
                      color: Color(0xFF8E8E93),
                      fontSize: 12.5,
                      fontWeight: FontWeight.normal,
                    ),
                    prefixIcon: const Icon(
                      Icons.search_rounded,
                      size: 19,
                      color: Color(0xFF007AFF),
                    ),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchCtrl.text.isNotEmpty)
                          IconButton(
                            icon: const Icon(
                              Icons.cancel,
                              size: 17,
                              color: Color(0xFF8E8E93),
                            ),
                            tooltip: 'Clear Search (Esc)',
                            onPressed: () {
                              _searchCtrl.clear();
                              _applySearchImmediately();
                            },
                          )
                        else if (!isMobile)
                          Padding(
                            padding: const EdgeInsets.only(right: 10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppThemeService().inputFillColor,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: AppThemeService().borderColor, width: 0.8),
                              ),
                              child: Text(
                                'Ctrl+F',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: AppThemeService().secondaryTextColor,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    isDense: true,
                    filled: true,
                    fillColor: AppThemeService().inputFillColor,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(
                        color: AppThemeService().tabIndicatorColor,
                        width: 1.2,
                      ),
                    ),
                  ),
                  onChanged: (_) => _onSearchOrFilterChanged(),
                ),
              ),

              if (!isMobile) ...[
                const SizedBox(width: 8),
                // Group Filter Dropdown
                SizedBox(
                  width: 210,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Parent Group',
                      labelStyle: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppThemeService().secondaryTextColor,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: AppThemeService().inputFillColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value:
                            (_cachedGroups != null &&
                                _cachedGroups!.contains(_selectedGroup))
                            ? _selectedGroup
                            : 'All Groups',
                        isExpanded: true,
                        isDense: true,
                        items: groupDropdownItems,
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _selectedGroup = val;
                              _currentPage = 1;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                // Sort selector
                SizedBox(
                  width: 175,
                  child: InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Sort Order',
                      labelStyle: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: AppThemeService().secondaryTextColor,
                      ),
                      isDense: true,
                      filled: true,
                      fillColor: AppThemeService().inputFillColor,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                        borderSide: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                      ),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _sortBy,
                        isExpanded: true,
                        isDense: true,
                        items: const [
                          DropdownMenuItem(
                            value: 'name_asc',
                            child: Text(
                              'Name (A → Z)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'name_desc',
                            child: Text(
                              'Name (Z → A)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'stock_desc',
                            child: Text(
                              'Stock (High → Low)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'stock_asc',
                            child: Text(
                              'Stock (Low → High)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          DropdownMenuItem(
                            value: 'group_asc',
                            child: Text(
                              'Group (A → Z)',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() {
                              _sortBy = val;
                              _currentPage = 1;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ),
              ],

              if (hasActiveFilter) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Reset All Filters (Esc)',
                  icon: const Icon(
                    Icons.filter_alt_off_rounded,
                    color: Color(0xFFDC2626),
                    size: 20,
                  ),
                  onPressed: () {
                    _searchDebounceTimer?.cancel();
                    setState(() {
                      _searchCtrl.clear();
                      _selectedGroup = 'All Groups';
                      _stockFilter = 'all';
                      _sortBy = 'name_asc';
                      _currentPage = 1;
                    });
                  },
                ),
              ],
            ],
          ),

          // Quick Filter Pills Row
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                quickPill('All Catalog', 'all'),
                const SizedBox(width: 6),
                quickPill(
                  'In-Stock (> 10)',
                  'in_stock',
                  activeColor: const Color(0xFF059669),
                ),
                const SizedBox(width: 6),
                quickPill(
                  'Low Stock (1-10)',
                  'low_stock',
                  activeColor: const Color(0xFFD97706),
                ),
                const SizedBox(width: 6),
                quickPill(
                  'Zero Stock (0)',
                  'out_of_stock',
                  activeColor: const Color(0xFF64748B),
                ),
                const SizedBox(width: 6),
                quickPill(
                  '⚠️ Deficit (< 0)',
                  'deficit',
                  activeColor: const Color(0xFFDC2626),
                  badgeCount: _cachedDeficitStock,
                ),
                const SizedBox(width: 6),
                quickPill(
                  '📦 Box-Linked',
                  'box_linked',
                  activeColor: const Color(0xFF0D9488),
                  badgeCount: _cachedBoxLinked,
                ),
              ],
            ),
          ),

          // Active filter indicator pills
          if (hasActiveFilter) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                const Icon(
                  Icons.filter_list_rounded,
                  size: 14,
                  color: Color(0xFF0F172A),
                ),
                const SizedBox(width: 6),
                Text(
                  'Showing $totalMatches of $totalDatabase items',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                if (hasActiveSearch) ...[
                  const SizedBox(width: 6),
                  InputChip(
                    label: Text(
                      'Search: "${_searchCtrl.text}"',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    deleteIconColor: const Color(0xFFDC2626),
                    onDeleted: () {
                      _searchCtrl.clear();
                      _applySearchImmediately();
                    },
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
                if (hasActiveGroup) ...[
                  const SizedBox(width: 6),
                  InputChip(
                    label: Text(
                      'Group: $_selectedGroup',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    deleteIconColor: const Color(0xFFDC2626),
                    onDeleted: () {
                      setState(() {
                        _selectedGroup = 'All Groups';
                        _currentPage = 1;
                      });
                    },
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
                if (hasActiveStock) ...[
                  const SizedBox(width: 6),
                  InputChip(
                    label: Text(
                      'Status: ${_stockFilter.replaceAll('_', ' ').toUpperCase()}',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    deleteIconColor: const Color(0xFFDC2626),
                    onDeleted: () {
                      setState(() {
                        _stockFilter = 'all';
                        _currentPage = 1;
                      });
                    },
                    visualDensity: VisualDensity.compact,
                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                ],
                const Spacer(),
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () {
                    _searchDebounceTimer?.cancel();
                    setState(() {
                      _searchCtrl.clear();
                      _selectedGroup = 'All Groups';
                      _stockFilter = 'all';
                      _currentPage = 1;
                    });
                  },
                  child: const Text(
                    'Clear Filters',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: DESKTOP INDUSTRIAL DATA TABLE
  // ==========================================
  Widget _buildDesktopDataTable({
    required List<ItemModel> pageItems,
    required int startIndex,
    required int totalMatches,
    required String currentQuery,
    required List<String> groupsList,
  }) {
    if (pageItems.isEmpty) {
      return _buildEmptyState(currentQuery);
    }

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppThemeService().borderColor, width: 0.8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: AppThemeService().isDark ? 0.3 : 0.03),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          // Table Column Headers Row (macOS clean table header)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: AppThemeService().inputFillColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(14)),
              border: Border(bottom: BorderSide(color: AppThemeService().borderColor, width: 0.8)),
            ),
            child: Row(
              children: [
                const SizedBox(
                  width: 44,
                  child: Text(
                    '#',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w600,
                      fontSize: 11.5,
                      letterSpacing: 0.2,
                    ),
                  ),
                ),
                const Expanded(
                  flex: 4,
                  child: Text(
                    'ITEM NAME & PACKAGING LINK',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  flex: 1,
                  child: Text(
                    'ALIAS / PART NO',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'PARENT GROUP',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'PRICING (SALE / PUR / MRP)',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(
                  flex: 3,
                  child: Text(
                    'CURRENT STOCK',
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                const SizedBox(
                  width: 140,
                  child: Text(
                    'ACTIONS',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Color(0xFF8E8E93),
                      fontWeight: FontWeight.w700,
                      fontSize: 11,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Virtualized List of Items
          Expanded(
            child: ListView.builder(
              controller: _tableScrollController,
              addAutomaticKeepAlives: false,
              addRepaintBoundaries: false,
              itemCount: pageItems.length,
              itemBuilder: (ctx, idx) {
                final item = pageItems[idx];
                final rowNumber = startIndex + idx + 1;
                final isEven = idx % 2 == 0;

                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isEven
                        ? AppThemeService().cardBackgroundColor
                        : AppThemeService().pageBackgroundColor,
                    border: Border(
                      bottom: BorderSide(color: AppThemeService().borderColor, width: 0.8),
                    ),
                  ),
                  child: Row(
                    children: [
                      // Row Number
                      SizedBox(
                        width: 44,
                        child: Text(
                          '$rowNumber',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppThemeService().secondaryTextColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),

                      // Item Name & Description
                      Expanded(
                        flex: 4,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Tooltip(
                                    message:
                                        'Click to copy name: "${item.name}"',
                                    child: InkWell(
                                      onTap: () => _copyToClipboard(
                                        item.name,
                                        'Item Name',
                                      ),
                                      child: Text(
                                        item.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                          color: AppThemeService().primaryTextColor,
                                          letterSpacing: -0.2,
                                        ),
                                      ),
                                    ),
                                  ),
                                  if (item.isPackagingChild) ...[
                                    const SizedBox(height: 3),
                                    InkWell(
                                      onTap: () => _openPackaging(
                                        initialTabIndex: 0,
                                        focusChild: item,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFF0FDFA),
                                          borderRadius: BorderRadius.circular(4),
                                          border: Border.all(
                                            color: const Color(0xFF99F6E4),
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(
                                              Icons.inventory_2_outlined,
                                              size: 11,
                                              color: Color(0xFF0D9488),
                                            ),
                                            const SizedBox(width: 4),
                                            Flexible(
                                              child: Text(
                                                '1 BOX = ${item.packagingFactor % 1 == 0 ? item.packagingFactor.toInt() : item.packagingFactor} ${UnitHelper.normalize(item.unit)} (${_cachedItemMap[item.packagingParentId]?.name ?? 'Parent Box'})',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: const TextStyle(
                                                  fontSize: 10,
                                                  fontWeight: FontWeight.bold,
                                                  color: Color(0xFF0D9488),
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ] else if (_cachedParentBoxIds.contains(item.id)) ...[
                                    const SizedBox(height: 3),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFFFFBEB),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFFFDE68A),
                                        ),
                                      ),
                                      child: const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            Icons.all_inbox_rounded,
                                            size: 11,
                                            color: Color(0xFFD97706),
                                          ),
                                          SizedBox(width: 4),
                                          Text(
                                            'PARENT MASTER BOX',
                                            style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFFB45309),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                  if (item.hsnCode.isNotEmpty ||
                                      item.lastSupplier.isNotEmpty)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 3),
                                      child: Text(
                                        [
                                          if (item.hsnCode.isNotEmpty)
                                            'HSN: ${item.hsnCode}',
                                          if (item.lastSupplier.isNotEmpty)
                                            'Supplier: ${item.lastSupplier}',
                                        ].join(' • '),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xFF64748B),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Alias / Item Code
                      Expanded(
                        flex: 1,
                        child: item.alias.isNotEmpty
                            ? Tooltip(
                                message: 'Click to copy alias: "${item.alias}"',
                                child: InkWell(
                                  onTap: () =>
                                      _copyToClipboard(item.alias, 'Alias'),
                                  child: Align(
                                    alignment: Alignment.centerLeft,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFFF1F5F9),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: const Color(0xFFCBD5E1),
                                        ),
                                      ),
                                      child: Text(
                                        item.alias,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          fontFamily: 'monospace',
                                          fontWeight: FontWeight.w700,
                                          color: Color(0xFF475569),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : const Text(
                                '-',
                                style: TextStyle(color: Color(0xFF94A3B8)),
                              ),
                      ),
                      const SizedBox(width: 10),

                      // Parent Group
                      Expanded(
                        flex: 2,
                        child: item.group.isNotEmpty
                            ? Align(
                                alignment: Alignment.centerLeft,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFFEFF6FF),
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(
                                      color: const Color(0xFFBFDBFE),
                                    ),
                                  ),
                                  child: Text(
                                    item.group,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                ),
                              )
                            : const Text(
                                '-',
                                style: TextStyle(color: Color(0xFF94A3B8)),
                              ),
                      ),
                      const SizedBox(width: 10),

                      // Pricing: Sale Price, Pur Price (Landed / Last Bill), MRP
                      Expanded(
                        flex: 2,
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 2,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (item.salePrice > 0)
                              _buildPriceBadge(
                                'Sale: ₹${item.salePrice % 1 == 0 ? item.salePrice.toInt() : item.salePrice.toStringAsFixed(2)}',
                                const Color(0xFF059669),
                                const Color(0xFFECFDF5),
                              ),
                            _buildPriceBadge(
                              item.effectivePurchasePrice > 0
                                  ? 'Pur: ₹${item.effectivePurchasePrice % 1 == 0 ? item.effectivePurchasePrice.toInt() : item.effectivePurchasePrice.toStringAsFixed(2)}'
                                  : 'Pur: -',
                              item.effectivePurchasePrice > 0
                                  ? const Color(0xFF2563EB)
                                  : const Color(0xFF64748B),
                              item.effectivePurchasePrice > 0
                                  ? const Color(0xFFEFF6FF)
                                  : const Color(0xFFF1F5F9),
                              tooltip: item.effectivePurchasePrice > 0
                                  ? (item.purchasePrice > 0
                                      ? 'Purchase (Landed): ₹${item.purchasePrice.toStringAsFixed(2)} (Click to edit)'
                                      : 'Last Purchase: ₹${item.lastPurchaseRate.toStringAsFixed(2)}${item.lastSupplier.isNotEmpty ? ' from ${item.lastSupplier}' : ''} (Click to edit)')
                                  : 'No purchase price recorded. Click to enter.',
                              onTap: () => _editPurchasePrice(item),
                            ),
                            if (item.mrp.isNotEmpty)
                              _buildPriceBadge(
                                'MRP: ₹${item.mrp}',
                                const Color(0xFFD97706),
                                const Color(0xFFFFFBEB),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Current Stock & Unit Badge
                      Expanded(
                        flex: 3,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: _buildStockBadge(item),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),

                      // Actions
                      SizedBox(
                        width: 140,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            IconButton(
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              icon: const Icon(
                                Icons.history_rounded,
                                color: Color(0xFF7C3AED),
                                size: 18,
                              ),
                              tooltip: 'Audit Ledger History',
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) => HistoryDialog(
                                  itemId: item.id,
                                  itemName: item.name,
                                  item: item,
                                ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              icon: const Icon(
                                Icons.inventory_2_outlined,
                                color: Color(0xFF0D9488),
                                size: 18,
                              ),
                              tooltip: item.isPackagingChild
                                  ? 'Packaging & Box Rebalance (Linked to Box)'
                                  : 'Link to Box / Packaging Rebalance',
                              onPressed: () => _openPackaging(
                                initialTabIndex: item.isPackagingChild ? 0 : 1,
                                focusChild: item,
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              icon: const Icon(
                                Icons.edit_outlined,
                                color: Color(0xFF2563EB),
                                size: 18,
                              ),
                              tooltip: 'Edit Item',
                              onPressed: () async {
                                if (!AuthSecurityService().isAdmin) {
                                  final ok = await AuthSecurityService().requestAdminApproval(
                                    context,
                                    actionTitle: 'Edit Master Item',
                                    actionReason: 'Authorizing edits for item master: ${item.name}',
                                  );
                                  if (!ok) return;
                                }
                                if (!mounted) return;
                                showDialog(
                                  context: context,
                                  builder: (_) => EditItemDialog(
                                    item: item,
                                    existingGroups: groupsList,
                                  ),
                                );
                              },
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              padding: const EdgeInsets.all(4),
                              constraints: const BoxConstraints(),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                color: Color(0xFFDC2626),
                                size: 18,
                              ),
                              tooltip: 'Delete Item',
                              onPressed: () async {
                                if (!AuthSecurityService().isAdmin) {
                                  final ok = await AuthSecurityService().requestAdminApproval(
                                    context,
                                    actionTitle: 'Delete Master Item',
                                    actionReason: 'Authorizing deletion of ${item.name} from item master',
                                  );
                                  if (!ok) return;
                                }
                                if (!mounted) return;
                                _confirmAndDeleteItem(item);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: MOBILE CARDS LIST
  // ==========================================
  Widget _buildMobileCardsList({
    required List<ItemModel> pageItems,
    required int totalMatches,
    required String currentQuery,
  }) {
    if (pageItems.isEmpty) {
      return _buildEmptyState(currentQuery);
    }

    return RefreshIndicator(
      onRefresh: () async {
        await _dbService.syncWithCloud();
      },
      child: ListView.builder(
        controller: _mobileScrollController,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
        addAutomaticKeepAlives: false,
        addRepaintBoundaries: false,
        itemCount: pageItems.length,
        itemBuilder: (ctx, idx) {
          final item = pageItems[idx];
          return Card(
            key: ValueKey(item.id),
            margin: const EdgeInsets.symmetric(vertical: 4),
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: AppThemeService().borderColor, width: 0.8),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          item.name.trim().isNotEmpty
                              ? item.name
                              : (item.alias.isNotEmpty
                                  ? item.alias
                                  : 'Item #${item.id}'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            fontSize: 14,
                            color: AppThemeService().primaryTextColor,
                            letterSpacing: -0.2,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _buildStockBadge(item),
                        ),
                      ),
                    ],
                  ),
                  if (item.isPackagingChild) ...[
                    const SizedBox(height: 4),
                    InkWell(
                      onTap: () => _openPackaging(
                        initialTabIndex: 0,
                        focusChild: item,
                      ),
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0FDFA),
                          borderRadius: BorderRadius.circular(4),
                          border: Border.all(color: const Color(0xFF99F6E4)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.inventory_2_outlined,
                              size: 12,
                              color: Color(0xFF0D9488),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '1 BOX = ${item.packagingFactor % 1 == 0 ? item.packagingFactor.toInt() : item.packagingFactor} ${UnitHelper.normalize(item.unit)}',
                              style: const TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF0D9488),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (item.alias.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF1F5F9),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFCBD5E1)),
                          ),
                          child: Text(
                            'Alias: ${item.alias}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontFamily: 'monospace',
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF334155),
                            ),
                          ),
                        ),
                      if (item.group.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFEFF6FF),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFBFDBFE)),
                          ),
                          child: Text(
                            item.group,
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF1D4ED8),
                            ),
                          ),
                        ),
                      if (item.hsnCode.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFFFFBEB),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFFDE68A)),
                          ),
                          child: Text(
                            'HSN: ${item.hsnCode}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ),
                      if (item.lastSupplier.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0FDF4),
                            borderRadius: BorderRadius.circular(4),
                            border: Border.all(color: const Color(0xFFBBF7D0)),
                          ),
                          child: Text(
                            'Last supplier: ${item.lastSupplier}',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF166534),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (item.salePrice > 0)
                        _buildPriceBadge(
                          'Sale: ₹${item.salePrice % 1 == 0 ? item.salePrice.toInt() : item.salePrice.toStringAsFixed(2)}',
                          const Color(0xFF059669),
                          const Color(0xFFECFDF5),
                        ),
                      _buildPriceBadge(
                        item.effectivePurchasePrice > 0
                            ? 'Pur: ₹${item.effectivePurchasePrice % 1 == 0 ? item.effectivePurchasePrice.toInt() : item.effectivePurchasePrice.toStringAsFixed(2)}'
                            : 'Pur: -',
                        item.effectivePurchasePrice > 0
                            ? const Color(0xFF2563EB)
                            : const Color(0xFF64748B),
                        item.effectivePurchasePrice > 0
                            ? const Color(0xFFEFF6FF)
                            : const Color(0xFFF1F5F9),
                        tooltip: item.effectivePurchasePrice > 0
                            ? (item.purchasePrice > 0
                                ? 'Purchase (Landed): ₹${item.purchasePrice.toStringAsFixed(2)} (Click to edit)'
                                : 'Last Purchase: ₹${item.lastPurchaseRate.toStringAsFixed(2)}${item.lastSupplier.isNotEmpty ? ' from ${item.lastSupplier}' : ''} (Click to edit)')
                            : 'No purchase price recorded. Click to enter.',
                        onTap: () => _editPurchasePrice(item),
                      ),
                      if (item.mrp.isNotEmpty)
                        _buildPriceBadge(
                          'MRP: ₹${item.mrp}',
                          const Color(0xFFD97706),
                          const Color(0xFFFFFBEB),
                        ),
                    ],
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        icon: const Icon(
                          Icons.history_rounded,
                          size: 16,
                          color: Color(0xFF7C3AED),
                        ),
                        label: const Text(
                          'History',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF7C3AED),
                          ),
                        ),
                        onPressed: () => showDialog(
                          context: context,
                          builder: (_) => HistoryDialog(
                            itemId: item.id,
                            itemName: item.name,
                            item: item,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(
                          Icons.inventory_2_outlined,
                          size: 16,
                          color: Color(0xFF0D9488),
                        ),
                        label: const Text(
                          'Packaging',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF0D9488),
                          ),
                        ),
                        onPressed: () => _openPackaging(
                          initialTabIndex: item.isPackagingChild ? 0 : 1,
                          focusChild: item,
                        ),
                      ),
                      TextButton.icon(
                        icon: const Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: Color(0xFF2563EB),
                        ),
                        label: const Text(
                          'Edit',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFF2563EB),
                          ),
                        ),
                        onPressed: () async {
                          if (!AuthSecurityService().isAdmin) {
                            final ok = await AuthSecurityService().requestAdminApproval(
                              context,
                              actionTitle: 'Edit Master Item',
                              actionReason: 'Authorizing edits for item master: ${item.name}',
                            );
                            if (!ok) return;
                          }
                          if (!mounted) return;
                          showDialog(
                            context: context,
                            builder: (_) => EditItemDialog(
                              item: item,
                              existingGroups: _cachedGroups?.toList() ?? [],
                            ),
                          );
                        },
                      ),
                      TextButton.icon(
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          size: 16,
                          color: Color(0xFFDC2626),
                        ),
                        label: const Text(
                          'Delete',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                        onPressed: () async {
                          if (!AuthSecurityService().isAdmin) {
                            final ok = await AuthSecurityService().requestAdminApproval(
                              context,
                              actionTitle: 'Delete Master Item',
                              actionReason: 'Authorizing deletion of ${item.name} from item master',
                            );
                            if (!ok) return;
                          }
                          if (!mounted) return;
                          _confirmAndDeleteItem(item);
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: PRICE & STOCK BADGES
  // ==========================================
  Widget _buildPriceBadge(
    String text,
    Color textColor,
    Color bgColor, {
    String? tooltip,
    VoidCallback? onTap,
  }) {
    if (!AuthSecurityService().canViewPrices) {
      return const SizedBox.shrink();
    }
    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: textColor.withValues(alpha: 0.25)),
      ),
      child: Tooltip(
        message: tooltip ?? (onTap == null ? text : 'Click to edit purchase price'),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  text,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 3),
                  Icon(Icons.edit_outlined, size: 10, color: textColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildStockBadge(ItemModel item) {
    final normUnit = UnitHelper.normalize(item.unit);
    final formattedQty = UnitHelper.formatQty(item.stock);

    if (item.stock < 0) {
      return Tooltip(
        message:
            'Deficit Stock ($formattedQty $normUnit): Click to unpack master boxes & rebalance',
        child: InkWell(
          onTap: () => _openPackaging(initialTabIndex: 0, focusChild: item),
          borderRadius: BorderRadius.circular(6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: const Color(0xFFF87171), width: 1.2),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFFDC2626),
                  ),
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    '$formattedQty $normUnit',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w900,
                      fontSize: 11,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDC2626),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.bolt_rounded, size: 10, color: Colors.white),
                      SizedBox(width: 1),
                      Text(
                        'DEFICIT',
                        style: TextStyle(
                          fontSize: 8.5,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } else if (item.stock == 0) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF94A3B8),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '0 $normUnit (OUT)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  fontSize: 11,
                  color: Color(0xFF64748B),
                ),
              ),
            ),
          ],
        ),
      );
    } else if (item.stock <= 10) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFFFFBEB),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFFDE68A)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFFD97706),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '$formattedQty $normUnit (LOW)',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                  fontSize: 11,
                  color: Color(0xFFB45309),
                ),
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xFFECFDF5),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFFA7F3D0)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 7,
              height: 7,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                color: Color(0xFF059669),
              ),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                '$formattedQty $normUnit',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w800,
                  fontSize: 11.5,
                  color: Color(0xFF065F46),
                ),
              ),
            ),
          ],
        ),
      );
    }
  }

  // ==========================================
  // WIDGET HELPERS: PAGINATION TOOLBAR
  // ==========================================
  Widget _buildPaginationToolbar({
    required BuildContext context,
    required bool isMobile,
    required int startIndex,
    required int endIndex,
    required int totalFiltered,
    required int totalPages,
  }) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 20,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppThemeService().headerBackgroundColor,
        border: Border(top: BorderSide(color: AppThemeService().borderColor)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Range indicator
          Flexible(
            child: Text(
              totalFiltered > 0
                  ? 'Showing $startIndex – $endIndex of $totalFiltered items'
                  : '0 items found',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: AppThemeService().secondaryTextColor,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ),

          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isMobile) ...[
                Text(
                  'Rows per page:',
                  style: TextStyle(fontSize: 12, color: AppThemeService().secondaryTextColor),
                ),
                const SizedBox(width: 6),
                DropdownButton<int>(
                  value: _pageSize,
                  isDense: true,
                  underline: const SizedBox(),
                  items: const [
                    DropdownMenuItem(
                      value: 50,
                      child: Text(
                        '50',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 100,
                      child: Text(
                        '100',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 250,
                      child: Text(
                        '250',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DropdownMenuItem(
                      value: 500,
                      child: Text(
                        '500',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    DropdownMenuItem(
                      value: -1,
                      child: Text(
                        'All',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (val) {
                    if (val != null) {
                      setState(() {
                        _pageSize = val;
                        _currentPage = 1;
                      });
                    }
                  },
                ),
                const SizedBox(width: 16),
              ],

              // Navigation controls
              IconButton(
                icon: const Icon(Icons.first_page_rounded, size: 18),
                tooltip: 'First Page',
                onPressed: _currentPage > 1
                    ? () => setState(() => _currentPage = 1)
                    : null,
              ),
              IconButton(
                icon: const Icon(Icons.chevron_left_rounded, size: 18),
                tooltip: 'Previous Page',
                onPressed: _currentPage > 1
                    ? () => setState(() => _currentPage--)
                    : null,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  'Page $_currentPage of $totalPages',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1E293B),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.chevron_right_rounded, size: 18),
                tooltip: 'Next Page',
                onPressed: _currentPage < totalPages
                    ? () => setState(() => _currentPage++)
                    : null,
              ),
              IconButton(
                icon: const Icon(Icons.last_page_rounded, size: 18),
                tooltip: 'Last Page',
                onPressed: _currentPage < totalPages
                    ? () => setState(() => _currentPage = totalPages)
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // WIDGET HELPERS: EMPTY SEARCH STATE
  // ==========================================
  Widget _buildEmptyState(String query) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32.0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.search_off_rounded,
                size: 48,
                color: Color(0xFF64748B),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              query.isNotEmpty
                  ? 'No items found matching "$query"'
                  : 'No items match current filters',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: Color(0xFF1E293B),
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            const Text(
              'Check your search spelling, switch group filter, or click below to view the entire master database.',
              style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('Reset & Show All Items'),
                  onPressed: () {
                    _searchDebounceTimer?.cancel();
                    setState(() {
                      _searchCtrl.clear();
                      _selectedGroup = 'All Groups';
                      _stockFilter = 'all';
                      _currentPage = 1;
                    });
                  },
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Add As New Item'),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => EditItemDialog(
                      existingGroups: _cachedGroups?.toList() ?? [],
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiData {
  final String title;
  final int count;
  final IconData icon;
  final Color color;
  final Color bg;
  final Color border;
  final String filterValue;
  final String? badgeText;

  const _KpiData({
    required this.title,
    required this.count,
    required this.icon,
    required this.color,
    required this.bg,
    required this.border,
    required this.filterValue,
    this.badgeText,
  });
}
