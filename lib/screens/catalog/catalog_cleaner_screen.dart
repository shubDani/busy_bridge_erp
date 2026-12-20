import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../services/supabase_service.dart';
import '../../services/catalog_intelligence_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/utils.dart';

class CatalogCleanerScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;
  const CatalogCleanerScreen({super.key, this.onNavigate});

  @override
  State<CatalogCleanerScreen> createState() => _CatalogCleanerScreenState();
}

class _CatalogCleanerScreenState extends State<CatalogCleanerScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final SupabaseService _dbService = SupabaseService();

  // Tab 1 (Duplicates) filters
  final TextEditingController _dupSearchCtrl = TextEditingController();
  String _dupSelectedGroup = 'All Groups';
  String _dupConfidenceFilter = 'All'; // 'All', 'Exact', 'Split', 'High'

  // Tab 2 (Dead Stock) filters
  final TextEditingController _deadSearchCtrl = TextEditingController();
  int _deadIdleDays = 90;
  String _deadSelectedGroup = 'All Groups';

  // Memoization fields to prevent heavy duplicate scanning on every UI frame/keystroke
  int? _lastDupItemsLength;
  int? _lastDupItemsHash;
  int? _lastDismissedCount;
  List<DuplicateMatch>? _cachedMatches;
  CatalogCleanSummary? _cachedDupSummary;

  int? _lastDeadItemsLength;
  int? _lastDeadLogsLength;
  int? _lastDeadIdleDays;
  List<DeadStockItem>? _cachedDeadItems;
  DeadStockSummary? _cachedDeadSummary;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _dupSearchCtrl.dispose();
    _deadSearchCtrl.dispose();
    super.dispose();
  }

  /// Interactive Acceptance & Diff Sheet Modal
  /// Nothing changes until the user explicitly reviews the diff and accepts!
  void _showMergeConfirmation({
    required ItemModel primary,
    required ItemModel duplicate,
    required void Function(bool transferStock, bool addAsAlias, bool recordBusy)
    onAccepted,
  }) {
    final double addStock = UnitHelper.convert(
      qty: duplicate.stock,
      fromUnit: duplicate.unit,
      toUnit: primary.unit,
    ).convertedQty;
    final double combinedStock = primary.stock + addStock;

    bool transferStockChecked = true;
    bool addAliasChecked = true;
    bool recordBusyChecked = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDlgState) {
          final effectiveNewStock = transferStockChecked
              ? combinedStock
              : primary.stock;
          final transferText = transferStockChecked
              ? '+${UnitHelper.formatQty(addStock)} ${primary.unit}'
              : '0 (No stock transfer)';

          return AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.rule_rounded,
                    color: Color(0xFF1D4ED8),
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Review Changes Before Accept',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 17,
                        ),
                      ),
                      Text(
                        'Verification & Busy Accounting Diff',
                        style: TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Text(
                    'Awaiting Acceptance',
                    style: TextStyle(
                      color: Color(0xFF92400E),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: ResponsiveLayout.dialogWidth(ctx, maxWidth: 620),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Review the item details and list of changes below. No changes will be made until you click "Accept & Execute Change".',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppThemeService().secondaryTextColor,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // LIST OF CHANGES DIFF TABLE
                    Container(
                      decoration: BoxDecoration(
                        color: AppThemeService().cardBackgroundColor,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: AppThemeService().borderColor),
                      ),
                      child: Column(
                        children: [
                          Container(
                            color: AppThemeService().inputFillColor,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            child: const Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: Text(
                                    'Item / Property',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Current Value',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'After Accept',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Text(
                                    'Change Impact',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Divider(height: 1, color: Color(0xFFE2E8F0)),
                          _buildDiffRow(
                            'Master Item Name',
                            primary.name,
                            primary.name,
                            'Retained (Master)',
                            highlight: false,
                          ),
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          _buildDiffRow(
                            'Master Stock',
                            '${UnitHelper.formatQty(primary.stock)} ${primary.unit}',
                            '${UnitHelper.formatQty(effectiveNewStock)} ${primary.unit}',
                            transferText,
                            highlight: true,
                            positive: transferStockChecked && addStock > 0,
                          ),
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          _buildDiffRow(
                            'Search Alias',
                            primary.alias.isEmpty ? '(none)' : primary.alias,
                            addAliasChecked
                                ? (primary.alias.isEmpty
                                      ? duplicate.name
                                      : '${primary.alias}, ${duplicate.name}')
                                : (primary.alias.isEmpty
                                      ? '(none)'
                                      : primary.alias),
                            addAliasChecked
                                ? 'Added search alias'
                                : 'Unchanged',
                            highlight: addAliasChecked,
                          ),
                          const Divider(height: 1, color: Color(0xFFF1F5F9)),
                          _buildDiffRow(
                            'Duplicate Item',
                            '${duplicate.name} (${UnitHelper.formatQty(duplicate.stock)} ${duplicate.unit})',
                            'Retired / Merged',
                            'Removed from active catalog',
                            highlight: true,
                            negative: true,
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 14),

                    // BUSY ACCOUNTING ACTION NOTICE
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(
                                Icons.sync_alt_rounded,
                                size: 16,
                                color: Color(0xFFB45309),
                              ),
                              SizedBox(width: 6),
                              Text(
                                'Action Needed in Busy Accounting Software:',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12.5,
                                  color: Color(0xFF92400E),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '• In Busy, transfer ${UnitHelper.formatQty(addStock)} ${primary.unit} from "${duplicate.name}" into "${primary.name}".\n• Set stock of "${duplicate.name}" to 0 or mark inactive in Busy.\n• This entry will be saved into your "Busy Reconcile Checklist" tab.',
                            style: const TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF78350F),
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 12),

                    // TOGGLE OPTIONS
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: transferStockChecked,
                      onChanged: (v) =>
                          setDlgState(() => transferStockChecked = v ?? true),
                      title: Text(
                        'Transfer stock (+${UnitHelper.formatQty(addStock)} ${primary.unit}) to Master item',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: addAliasChecked,
                      onChanged: (v) =>
                          setDlgState(() => addAliasChecked = v ?? true),
                      title: const Text(
                        'Add duplicate name as search alias on Master item',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      value: recordBusyChecked,
                      onChanged: (v) =>
                          setDlgState(() => recordBusyChecked = v ?? true),
                      title: const Text(
                        'Record into Busy Reconciliation Checklist tab',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel (Do Nothing)'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: const Text(
                  'Accept & Execute Change',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                onPressed: () {
                  Navigator.pop(ctx);
                  onAccepted(
                    transferStockChecked,
                    addAliasChecked,
                    recordBusyChecked,
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildDiffRow(
    String label,
    String current,
    String after,
    String change, {
    bool highlight = false,
    bool positive = false,
    bool negative = false,
  }) {
    Color changeColor = const Color(0xFF475569);
    if (positive) changeColor = const Color(0xFF059669);
    if (negative) changeColor = const Color(0xFFDC2626);
    if (highlight && !positive && !negative) {
      changeColor = const Color(0xFF1D4ED8);
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Color(0xFF334155),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              current,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              after,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F172A),
              ),
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              change,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.bold,
                color: changeColor,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Batch Merge Preview with Individual Checkboxes
  void _showBatchMergePreview(List<DuplicateMatch> exactMatches) {
    if (exactMatches.isEmpty) return;

    final acceptedKeys = exactMatches.map((e) => e.pairKey).toSet();

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (dlgCtx, setDlgState) {
          final selectedMatches = exactMatches
              .where((m) => acceptedKeys.contains(m.pairKey))
              .toList();

          return AlertDialog(
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 20,
              vertical: 8,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            title: Row(
              children: [
                const Icon(Icons.flash_on_rounded, color: Color(0xFFD97706)),
                const SizedBox(width: 8),
                Text(
                  'Review & Accept (${selectedMatches.length}/${exactMatches.length} Selected)',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: ResponsiveLayout.dialogWidth(dlgCtx, maxWidth: 650),
              height: ResponsiveLayout.dialogHeight(dlgCtx, maxHeight: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Select which duplicate merges you accept. Accepted items will be consolidated in the catalog and added to the Busy Reconciliation Checklist so you can update Busy.',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF475569)),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed: () => setDlgState(
                          () => acceptedKeys.addAll(
                            exactMatches.map((e) => e.pairKey),
                          ),
                        ),
                        child: const Text('Select All'),
                      ),
                      TextButton(
                        onPressed: () =>
                            setDlgState(() => acceptedKeys.clear()),
                        child: const Text('Deselect All'),
                      ),
                      Text(
                        '${selectedMatches.length} items will be modified',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.separated(
                      itemCount: exactMatches.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (c, idx) {
                        final m = exactMatches[idx];
                        final isChecked = acceptedKeys.contains(m.pairKey);
                        return CheckboxListTile(
                          dense: true,
                          value: isChecked,
                          onChanged: (val) {
                            setDlgState(() {
                              if (val == true) {
                                acceptedKeys.add(m.pairKey);
                              } else {
                                acceptedKeys.remove(m.pairKey);
                              }
                            });
                          },
                          title: Text(
                            m.primary.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                            ),
                          ),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Duplicate to retire: "${m.duplicate.name}"',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  color: Color(0xFFDC2626),
                                ),
                              ),
                              Text(
                                'Stock transfer: ${UnitHelper.formatQty(m.primary.stock)} -> ${UnitHelper.formatQty(m.combinedStock)} (+${UnitHelper.formatQty(m.duplicate.stock)} ${m.primary.unit})',
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF059669),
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
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel (Do Nothing)'),
              ),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.check_circle_outline, size: 18),
                label: Text(
                  'Accept & Execute (${selectedMatches.length} Pairs)',
                ),
                onPressed: selectedMatches.isEmpty
                    ? null
                    : () async {
                        Navigator.pop(ctx);
                        final count = await _dbService
                            .batchMergeExactDuplicates(selectedMatches);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '✓ Accepted & Merged $count duplicate pairs! Busy entries recorded.',
                              ),
                              backgroundColor: const Color(0xFF059669),
                            ),
                          );
                        }
                      },
              ),
            ],
          );
        },
      ),
    );
  }

  void _copyDeadStockReport(
    List<DeadStockItem> items,
    DeadStockSummary summary,
  ) {
    if (items.isEmpty) return;

    final buffer = StringBuffer();
    buffer.writeln('========================================');
    buffer.writeln('BUSYBRIDGE ERP - DEAD STOCK REPORT');
    buffer.writeln('Idle Filter: $_deadIdleDays+ Days with Zero Dispatches');
    buffer.writeln('Total Non-Moving SKUs: ${summary.totalDeadSkus}');
    buffer.writeln(
      'Total Idle Units: ${UnitHelper.formatQty(summary.totalIdleUnits)}',
    );
    buffer.writeln(
      'Tied-Up Capital: ₹${summary.totalTiedUpCapital.toStringAsFixed(0)}',
    );
    buffer.writeln('Generated: ${DateTime.now().toLocal()}');
    buffer.writeln('========================================\n');

    for (int i = 0; i < items.length; i++) {
      final it = items[i];
      buffer.writeln('${i + 1}. ${it.item.name}');
      buffer.writeln(
        '   Stock: ${UnitHelper.formatQty(it.item.stock)} ${it.item.unit} | Group: ${it.item.group}',
      );
      buffer.writeln(
        '   Idle: ${it.idleDays} days | MRP: ₹${it.item.mrp} | Tied Capital: ₹${it.tiedUpValue.toStringAsFixed(0)}',
      );
      buffer.writeln('----------------------------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✓ Dead Stock Report copied to clipboard!'),
        backgroundColor: Color(0xFF1D4ED8),
      ),
    );
  }

  void _copyBusyReconcileSheet(List<BusyReconciliationEntry> entries) {
    final buffer = StringBuffer();
    buffer.writeln('========================================');
    buffer.writeln('BUSYBRIDGE ERP - BUSY RECONCILIATION SHEET');
    buffer.writeln('Total Items Merged: ${entries.length}');
    buffer.writeln(
      'Pending Busy Updates: ${entries.where((e) => !e.isReconciledInBusy).length}',
    );
    buffer.writeln('Generated: ${DateTime.now().toLocal()}');
    buffer.writeln('========================================\n');

    for (int i = 0; i < entries.length; i++) {
      final e = entries[i];
      final status = e.isReconciledInBusy
          ? '[DONE IN BUSY]'
          : '[PENDING IN BUSY]';
      buffer.writeln('${i + 1}. $status');
      buffer.writeln('   Master Item: ${e.masterItemName}');
      buffer.writeln('   Retired Item: ${e.retiredItemName}');
      buffer.writeln(
        '   Qty Transferred: +${UnitHelper.formatQty(e.transferredQty)} ${e.unit}',
      );
      buffer.writeln('   Action: ${e.busyActionNote}');
      buffer.writeln('----------------------------------------');
    }

    Clipboard.setData(ClipboardData(text: buffer.toString()));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('✓ Busy Reconciliation Sheet copied to clipboard!'),
        backgroundColor: Color(0xFF1D4ED8),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);

    return Scaffold(
      backgroundColor: AppThemeService().pageBackgroundColor,
      appBar: AppBar(
        leading: widget.onNavigate != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                tooltip: 'Back to Dashboard (Esc)',
                onPressed: () => widget.onNavigate!(0),
              )
            : null,
        title: Row(
          children: [
            const Icon(Icons.auto_fix_high_rounded, color: Color(0xFF1D4ED8)),
            const SizedBox(width: 8),
            Text(
              'Catalog Intelligence & Duplicate Cleaner',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppThemeService().primaryTextColor),
            ),
          ],
        ),
        backgroundColor: AppThemeService().headerBackgroundColor,
        elevation: 1,
        bottom: TabBar(
          controller: _tabController,
          labelColor: AppThemeService().tabIndicatorColor,
          unselectedLabelColor: AppThemeService().secondaryTextColor,
          indicatorColor: AppThemeService().tabIndicatorColor,
          indicatorWeight: 3,
          tabs: const [
            Tab(
              icon: Icon(Icons.merge_type_rounded),
              text: 'Duplicate Cleaner & Merger',
            ),
            Tab(icon: Icon(Icons.timer_outlined), text: 'Dead Stock Radar'),
            Tab(
              icon: Icon(Icons.checklist_rtl_rounded),
              text: 'Busy Reconcile Checklist',
            ),
          ],
        ),
      ),
      body: StreamBuilder<List<ItemModel>>(
        stream: _dbService.itemsStream,
        builder: (context, snapshot) {
          final items = snapshot.data ?? _dbService.currentItems;
          final allLogs = _dbService.allLogs;

          return TabBarView(
            controller: _tabController,
            children: [
              _buildDuplicatesTab(context, items, isMobile),
              _buildDeadStockTab(context, items, allLogs, isMobile),
              _buildBusyReconciliationTab(context, isMobile),
            ],
          );
        },
      ),
    );
  }

  // ==========================================
  // TAB 1: DUPLICATE CLEANER & MERGER
  // ==========================================
  Widget _buildDuplicatesTab(
    BuildContext context,
    List<ItemModel> items,
    bool isMobile,
  ) {
    if (_cachedMatches == null ||
        _lastDupItemsLength != items.length ||
        _lastDupItemsHash != items.hashCode ||
        _lastDismissedCount != _dbService.dismissedDuplicatePairs.length) {
      _lastDupItemsLength = items.length;
      _lastDupItemsHash = items.hashCode;
      _lastDismissedCount = _dbService.dismissedDuplicatePairs.length;
      _cachedMatches = CatalogIntelligenceService.findDuplicates(
        items,
        dismissedPairKeys: _dbService.dismissedDuplicatePairs,
      );
      _cachedDupSummary = CatalogIntelligenceService.summarize(_cachedMatches!);
    }
    final matches = _cachedMatches!;
    final summary = _cachedDupSummary!;

    // Apply Group and Confidence Filters
    var filtered = matches.where((m) {
      if (_dupSelectedGroup != 'All Groups') {
        final g = _dupSelectedGroup.toLowerCase();
        if (m.primary.group.toLowerCase() != g &&
            m.duplicate.group.toLowerCase() != g) {
          return false;
        }
      }
      if (_dupConfidenceFilter == 'Exact' &&
          m.level != DuplicateMatchLevel.exact) {
        return false;
      }
      if (_dupConfidenceFilter == 'Split' && !m.isSplitStock) return false;
      if (_dupConfidenceFilter == 'High' &&
          m.level == DuplicateMatchLevel.medium) {
        return false;
      }

      final query = _dupSearchCtrl.text.trim().toLowerCase();
      if (query.isNotEmpty) {
        final inPrimary = m.primary.name.toLowerCase().contains(query);
        final inDuplicate = m.duplicate.name.toLowerCase().contains(query);
        if (!inPrimary && !inDuplicate) return false;
      }

      return true;
    }).toList();

    final allGroups = {
      'All Groups',
      ...items.map((i) => i.group.trim()).where((g) => g.isNotEmpty),
    }.toList()..sort();
    final exactMatches = matches
        .where((m) => m.level == DuplicateMatchLevel.exact)
        .toList();

    return Padding(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPI Metric Cards
          _buildDuplicateKpiGrid(summary, isMobile),

          const SizedBox(height: 16),

          // Search, Filters & Bulk Action Bar
          _buildDuplicateActionBar(allGroups, exactMatches, isMobile),

          const SizedBox(height: 14),

          // List of Duplicate Matches
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.verified_rounded,
                          size: 64,
                          color: Colors.green.shade400,
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          'No Duplicates Found!',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _dupConfidenceFilter != 'All' ||
                                  _dupSearchCtrl.text.isNotEmpty
                              ? 'Try adjusting your filters or search query.'
                              : 'Your catalog of ${items.length} items is clean with zero flagged duplicates.',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  )
                : ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (ctx, idx) =>
                        _buildDuplicateCard(filtered[idx], isMobile),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildDuplicateKpiGrid(CatalogCleanSummary summary, bool isMobile) {
    final kpis = [
      _KpiInfo(
        title: 'Duplicates Found',
        count: '${summary.totalDuplicates}',
        subtitle: 'Potential duplicate pairs',
        color: const Color(0xFF7C3AED),
        icon: Icons.copy_rounded,
      ),
      _KpiInfo(
        title: '100% Exact Anagrams',
        count: '${summary.exactCount}',
        subtitle: 'Safe 1-click auto-merge',
        color: const Color(0xFF059669),
        icon: Icons.check_circle_rounded,
      ),
      _KpiInfo(
        title: 'Split Stock SKUs',
        count: '${summary.splitStockCount}',
        subtitle: 'Inventory fragmented in 2+ items',
        color: const Color(0xFFDC2626),
        icon: Icons.call_split_rounded,
      ),
      _KpiInfo(
        title: 'Total Split Units',
        count: UnitHelper.formatQty(summary.totalSplitStockUnits),
        subtitle: 'Units waiting consolidation',
        color: const Color(0xFFD97706),
        icon: Icons.inventory_2_rounded,
      ),
    ];

    if (isMobile) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: kpis.map((k) {
          return SizedBox(
            width: (MediaQuery.of(context).size.width - 32) / 2,
            child: _buildKpiCardItem(k),
          );
        }).toList(),
      );
    }

    return Row(
      children: kpis
          .map(
            (k) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _buildKpiCardItem(k),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildKpiCardItem(_KpiInfo k) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppThemeService().borderColor),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(k.icon, size: 16, color: k.color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  k.title,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppThemeService().secondaryTextColor,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            k.count,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
              color: k.color,
            ),
          ),
          Text(
            k.subtitle,
            style: const TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8)),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildDuplicateActionBar(
    List<String> groups,
    List<DuplicateMatch> exactMatches,
    bool isMobile,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppThemeService().borderColor),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _dupSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search duplicate items...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _dupSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () =>
                                setState(() => _dupSearchCtrl.clear()),
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: groups.contains(_dupSelectedGroup)
                      ? _dupSelectedGroup
                      : 'All Groups',
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  items: groups
                      .map(
                        (g) => DropdownMenuItem(
                          value: g,
                          child: Text(g, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _dupSelectedGroup = v ?? 'All Groups'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterChip(
                        'All',
                        _dupConfidenceFilter == 'All',
                        () => setState(() => _dupConfidenceFilter = 'All'),
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        '100% Exact',
                        _dupConfidenceFilter == 'Exact',
                        () => setState(() => _dupConfidenceFilter = 'Exact'),
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        'Split Stock Only',
                        _dupConfidenceFilter == 'Split',
                        () => setState(() => _dupConfidenceFilter = 'Split'),
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        'High Match (85%+)',
                        _dupConfidenceFilter == 'High',
                        () => setState(() => _dupConfidenceFilter = 'High'),
                      ),
                    ],
                  ),
                ),
              ),
              if (exactMatches.isNotEmpty) ...[
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    textStyle: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12,
                    ),
                  ),
                  icon: const Icon(Icons.flash_on, size: 16),
                  label: Text(
                    isMobile
                        ? 'Review Auto-Merge'
                        : 'Review & Merge Exact (${exactMatches.length})',
                  ),
                  onPressed: () => _showBatchMergePreview(exactMatches),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, bool isSelected, VoidCallback onTap) {
    return ChoiceChip(
      label: Text(label),
      selected: isSelected,
      onSelected: (_) => onTap(),
      labelStyle: TextStyle(
        fontSize: 11.5,
        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
        color: isSelected ? Colors.white : const Color(0xFF334155),
      ),
      selectedColor: const Color(0xFF1D4ED8),
      backgroundColor: const Color(0xFFF1F5F9),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      showCheckmark: false,
    );
  }

  Widget _buildDuplicateCard(DuplicateMatch match, bool isMobile) {
    final hasSplit = match.isSplitStock;

    Color badgeColor;
    if (match.level == DuplicateMatchLevel.exact) {
      badgeColor = const Color(0xFF059669); // Emerald
    } else if (match.level == DuplicateMatchLevel.high) {
      badgeColor = const Color(0xFF2563EB); // Blue
    } else {
      badgeColor = const Color(0xFFD97706); // Amber
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: hasSplit ? const Color(0xFFFCA5A5) : AppThemeService().borderColor,
          width: hasSplit ? 1.5 : 1.0,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header Badge Row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              color: hasSplit
                  ? const Color(0xFFFEF2F2)
                  : AppThemeService().inputFillColor,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(11),
              ),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: badgeColor.withAlpha(30),
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: badgeColor.withAlpha(100)),
                  ),
                  child: Text(
                    match.levelLabel,
                    style: TextStyle(
                      color: badgeColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 11,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    match.reason,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: Color(0xFF64748B),
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (hasSplit)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFDC2626),
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: const Text(
                      'SPLIT INVENTORY',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 10,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Dismiss match (mark distinct)',
                  icon: const Icon(
                    Icons.close,
                    size: 18,
                    color: Color(0xFF94A3B8),
                  ),
                  onPressed: () async {
                    await _dbService.dismissDuplicatePair(match.pairKey);
                    setState(() {});
                  },
                ),
              ],
            ),
          ),

          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              children: [
                // Item Comparison View
                if (isMobile)
                  Column(
                    children: [
                      _buildItemBox(
                        match.primary,
                        'ITEM A (Primary Candidate)',
                        isPrimary: true,
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Icon(
                          Icons.swap_vert_rounded,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                      _buildItemBox(
                        match.duplicate,
                        'ITEM B (Duplicate Candidate)',
                        isPrimary: false,
                      ),
                    ],
                  )
                else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _buildItemBox(
                          match.primary,
                          'ITEM A (Primary Candidate)',
                          isPrimary: true,
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 24,
                        ),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.compare_arrows_rounded,
                              color: Color(0xFF94A3B8),
                              size: 24,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Combined:\n${UnitHelper.formatQty(match.combinedStock)} ${match.primary.unit}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: _buildItemBox(
                          match.duplicate,
                          'ITEM B (Duplicate Candidate)',
                          isPrimary: false,
                        ),
                      ),
                    ],
                  ),

                const SizedBox(height: 12),
                const Divider(height: 1, color: Color(0xFFE2E8F0)),
                const SizedBox(height: 10),

                // Action Buttons Row
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: [
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: const Color(0xFF475569),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.link_rounded, size: 16),
                      label: const Text(
                        'Link Alias Only',
                        style: TextStyle(fontSize: 12),
                      ),
                      onPressed: () async {
                        await _dbService.linkItemAlias(
                          match.primary,
                          match.duplicate.name,
                        );
                        await _dbService.dismissDuplicatePair(match.pairKey);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                '✓ Linked "${match.duplicate.name}" as alias on "${match.primary.name}"',
                              ),
                              backgroundColor: const Color(0xFF1D4ED8),
                            ),
                          );
                        }
                      },
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1D4ED8),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                      label: Text(
                        'Review & Merge into A (Keep "${match.primary.name.length > 18 ? '${match.primary.name.substring(0, 16)}...' : match.primary.name}")',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () {
                        _showMergeConfirmation(
                          primary: match.primary,
                          duplicate: match.duplicate,
                          onAccepted: (transferStock, addAsAlias, recordBusy) async {
                            BusyReconciliationEntry? busyEntry;
                            if (recordBusy) {
                              busyEntry = BusyReconciliationEntry(
                                id: DateTime.now().microsecondsSinceEpoch
                                    .toString(),
                                masterItemName: match.primary.name,
                                masterItemId: match.primary.id,
                                retiredItemName: match.duplicate.name,
                                retiredItemId: match.duplicate.id,
                                transferredQty: transferStock
                                    ? match.duplicate.stock
                                    : 0.0,
                                unit: match.primary.unit,
                                busyActionNote:
                                    transferStock && match.duplicate.stock > 0
                                    ? 'In Busy: Transfer +${UnitHelper.formatQty(match.duplicate.stock)} ${match.primary.unit} from "${match.duplicate.name}" into "${match.primary.name}"'
                                    : 'In Busy: Set search alias and retire duplicate "${match.duplicate.name}" into "${match.primary.name}"',
                                timestamp: DateTime.now(),
                              );
                            }
                            await _dbService.mergeItems(
                              primary: match.primary,
                              duplicate: match.duplicate,
                              addAsAlias: addAsAlias,
                              transferStock: transferStock,
                              busyEntry: busyEntry,
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '✓ Accepted & Merged "${match.duplicate.name}" into "${match.primary.name}"! Busy entry recorded.',
                                  ),
                                  backgroundColor: const Color(0xFF059669),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                      label: Text(
                        'Review & Merge into B (Keep "${match.duplicate.name.length > 18 ? '${match.duplicate.name.substring(0, 16)}...' : match.duplicate.name}")',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () {
                        _showMergeConfirmation(
                          primary: match.duplicate,
                          duplicate: match.primary,
                          onAccepted: (transferStock, addAsAlias, recordBusy) async {
                            BusyReconciliationEntry? busyEntry;
                            if (recordBusy) {
                              busyEntry = BusyReconciliationEntry(
                                id: DateTime.now().microsecondsSinceEpoch
                                    .toString(),
                                masterItemName: match.duplicate.name,
                                masterItemId: match.duplicate.id,
                                retiredItemName: match.primary.name,
                                retiredItemId: match.primary.id,
                                transferredQty: transferStock
                                    ? match.primary.stock
                                    : 0.0,
                                unit: match.duplicate.unit,
                                busyActionNote:
                                    transferStock && match.primary.stock > 0
                                    ? 'In Busy: Transfer +${UnitHelper.formatQty(match.primary.stock)} ${match.duplicate.unit} from "${match.primary.name}" into "${match.duplicate.name}"'
                                    : 'In Busy: Set search alias and retire duplicate "${match.primary.name}" into "${match.duplicate.name}"',
                                timestamp: DateTime.now(),
                              );
                            }
                            await _dbService.mergeItems(
                              primary: match.duplicate,
                              duplicate: match.primary,
                              addAsAlias: addAsAlias,
                              transferStock: transferStock,
                              busyEntry: busyEntry,
                            );
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '✓ Accepted & Merged "${match.primary.name}" into "${match.duplicate.name}"! Busy entry recorded.',
                                  ),
                                  backgroundColor: const Color(0xFF059669),
                                ),
                              );
                            }
                          },
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemBox(
    ItemModel item,
    String header, {
    required bool isPrimary,
  }) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: isPrimary ? const Color(0xFFF8FAFC) : const Color(0xFFFAF5FF),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: isPrimary ? const Color(0xFFCBD5E1) : const Color(0xFFE9D5FF),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                header,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: isPrimary
                      ? const Color(0xFF1E3A8A)
                      : const Color(0xFF6B21A8),
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: item.stock > 0
                      ? const Color(0xFFDCFCE7)
                      : const Color(0xFFFEE2E2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${UnitHelper.formatQty(item.stock)} ${item.unit}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: item.stock > 0
                        ? const Color(0xFF166534)
                        : const Color(0xFF991B1B),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            item.name,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 13.5,
              color: Color(0xFF0F172A),
            ),
          ),
          if (item.alias.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Alias: ${item.alias}',
              style: const TextStyle(
                fontSize: 11.5,
                color: Color(0xFF64748B),
                fontStyle: FontStyle.italic,
              ),
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              Text(
                'Group: ${item.group.isNotEmpty ? item.group : "General"}',
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFF475569),
                ),
              ),
              if (item.mrp.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(
                  '• MRP: ₹${item.mrp}',
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 2: DEAD STOCK & IDLE CAPITAL RADAR
  // ==========================================
  Widget _buildDeadStockTab(
    BuildContext context,
    List<ItemModel> items,
    List<StockLogModel> logs,
    bool isMobile,
  ) {
    if (_cachedDeadItems == null ||
        _lastDeadItemsLength != items.length ||
        _lastDeadLogsLength != logs.length ||
        _lastDeadIdleDays != _deadIdleDays) {
      _lastDeadItemsLength = items.length;
      _lastDeadLogsLength = logs.length;
      _lastDeadIdleDays = _deadIdleDays;
      _cachedDeadItems = CatalogIntelligenceService.findDeadStock(
        items,
        logs,
        minIdleDays: _deadIdleDays,
      );
      _cachedDeadSummary = CatalogIntelligenceService.summarizeDeadStock(
        _cachedDeadItems!,
      );
    }
    final deadItems = _cachedDeadItems!;
    final summary = _cachedDeadSummary!;

    var filtered = deadItems.where((d) {
      if (_deadSelectedGroup != 'All Groups') {
        if (d.item.group.toLowerCase() != _deadSelectedGroup.toLowerCase()) {
          return false;
        }
      }
      final query = _deadSearchCtrl.text.trim().toLowerCase();
      if (query.isNotEmpty) {
        if (!d.item.name.toLowerCase().contains(query) &&
            !d.item.group.toLowerCase().contains(query)) {
          return false;
        }
      }
      return true;
    }).toList();

    final allGroups = {
      'All Groups',
      ...items.map((i) => i.group.trim()).where((g) => g.isNotEmpty),
    }.toList()..sort();

    return Padding(
      padding: EdgeInsets.all(isMobile ? 12 : 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // KPI Metric Overview
          _buildDeadStockKpiGrid(summary, isMobile),

          const SizedBox(height: 16),

          // Action & Filter Bar
          _buildDeadStockActionBar(allGroups, filtered, summary, isMobile),

          const SizedBox(height: 14),

          // Dead Stock Table / Cards
          Expanded(
            child: filtered.isEmpty
                ? const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 64,
                          color: Colors.green,
                        ),
                        SizedBox(height: 12),
                        Text(
                          'No Dead Stock in Selected Window!',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1E293B),
                          ),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'All items with positive inventory have recorded outflow/activity.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  )
                : isMobile
                ? ListView.builder(
                    itemCount: filtered.length,
                    itemBuilder: (ctx, idx) =>
                        _buildDeadStockMobileCard(filtered[idx]),
                  )
                : _buildDeadStockTable(filtered),
          ),
        ],
      ),
    );
  }

  Widget _buildDeadStockKpiGrid(DeadStockSummary summary, bool isMobile) {
    final kpis = [
      _KpiInfo(
        title: 'Non-Moving SKUs',
        count: '${summary.totalDeadSkus}',
        subtitle: '0 dispatches in $_deadIdleDays+ days',
        color: const Color(0xFFDC2626),
        icon: Icons.timer_off_rounded,
      ),
      _KpiInfo(
        title: 'Total Idle Units',
        count: UnitHelper.formatQty(summary.totalIdleUnits),
        subtitle: 'Sitting unsold in warehouse',
        color: const Color(0xFFD97706),
        icon: Icons.inventory_2_rounded,
      ),
      _KpiInfo(
        title: 'Tied-Up Capital',
        count: '₹${summary.totalTiedUpCapital.toStringAsFixed(0)}',
        subtitle: 'Estimated inventory value',
        color: const Color(0xFF2563EB),
        icon: Icons.currency_rupee_rounded,
      ),
    ];

    if (isMobile) {
      return Column(
        children: kpis
            .map(
              (k) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildKpiCardItem(k),
              ),
            )
            .toList(),
      );
    }

    return Row(
      children: kpis
          .map(
            (k) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _buildKpiCardItem(k),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildDeadStockActionBar(
    List<String> groups,
    List<DeadStockItem> filtered,
    DeadStockSummary summary,
    bool isMobile,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppThemeService().borderColor),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _deadSearchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    hintText: 'Search dead stock items...',
                    prefixIcon: const Icon(Icons.search, size: 20),
                    suffixIcon: _deadSearchCtrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () =>
                                setState(() => _deadSearchCtrl.clear()),
                          )
                        : null,
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<String>(
                  initialValue: groups.contains(_deadSelectedGroup)
                      ? _deadSelectedGroup
                      : 'All Groups',
                  isExpanded: true,
                  decoration: InputDecoration(
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  items: groups
                      .map(
                        (g) => DropdownMenuItem(
                          value: g,
                          child: Text(g, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) =>
                      setState(() => _deadSelectedGroup = v ?? 'All Groups'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _buildFilterChip(
                        '60+ Days Idle',
                        _deadIdleDays == 60,
                        () => setState(() => _deadIdleDays = 60),
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        '90+ Days Idle',
                        _deadIdleDays == 90,
                        () => setState(() => _deadIdleDays = 90),
                      ),
                      const SizedBox(width: 6),
                      _buildFilterChip(
                        '180+ Days Idle',
                        _deadIdleDays == 180,
                        () => setState(() => _deadIdleDays = 180),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF1D4ED8),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: Text(
                  isMobile ? 'Copy' : 'Copy Report (${filtered.length})',
                ),
                onPressed: () => _copyDeadStockReport(filtered, summary),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDeadStockTable(List<DeadStockItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppThemeService().borderColor),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: AppThemeService().inputFillColor,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(9)),
            ),
            child: const Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'Item Name',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Group',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Current Stock',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Idle Days',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'MRP / Unit',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    'Tied Capital',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE2E8F0)),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: Color(0xFFF1F5F9)),
              itemBuilder: (ctx, idx) {
                final d = items[idx];
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          d.item.name,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          d.item.group.isNotEmpty ? d.item.group : "General",
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${UnitHelper.formatQty(d.item.stock)} ${d.item.unit}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFFDC2626),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          '${d.idleDays} days',
                          style: const TextStyle(
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          d.item.mrp.isNotEmpty ? '₹${d.item.mrp}' : '-',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          d.tiedUpValue > 0
                              ? '₹${d.tiedUpValue.toStringAsFixed(0)}'
                              : '-',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF1D4ED8),
                          ),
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

  Widget _buildDeadStockMobileCard(DeadStockItem d) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppThemeService().borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  d.item.name,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  '${d.idleDays}d Idle',
                  style: const TextStyle(
                    color: Color(0xFFDC2626),
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Text(
                'Stock: ${UnitHelper.formatQty(d.item.stock)} ${d.item.unit}',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Color(0xFFDC2626),
                ),
              ),
              const Spacer(),
              if (d.tiedUpValue > 0)
                Text(
                  'Tied: ₹${d.tiedUpValue.toStringAsFixed(0)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1D4ED8),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Group: ${d.item.group.isNotEmpty ? d.item.group : "General"} | MRP: ₹${d.item.mrp}',
            style: const TextStyle(fontSize: 11.5, color: Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  // ==========================================
  // TAB 3: BUSY RECONCILIATION CHECKLIST
  // ==========================================
  Widget _buildBusyReconciliationTab(BuildContext context, bool isMobile) {
    return StreamBuilder<List<BusyReconciliationEntry>>(
      stream: _dbService.busyReconciliationsStream,
      initialData: _dbService.busyReconciliations,
      builder: (context, snapshot) {
        final entries = snapshot.data ?? [];
        final pendingCount = entries.where((e) => !e.isReconciledInBusy).length;
        final completedCount = entries
            .where((e) => e.isReconciledInBusy)
            .length;
        final totalTransferredUnits = entries.fold<double>(
          0.0,
          (sum, e) => sum + e.transferredQty,
        );

        return Padding(
          padding: EdgeInsets.all(isMobile ? 12 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Summary KPI Grid
              _buildBusyKpiGrid(
                pendingCount,
                completedCount,
                totalTransferredUnits,
                isMobile,
              ),

              const SizedBox(height: 16),

              // Action Bar
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'Items merged in ERP that require manual adjustment in Busy Accounting. Check off items once updated in Busy.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF1D4ED8),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        textStyle: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(
                        isMobile
                            ? 'Copy'
                            : 'Copy Busy Checklist (${entries.length})',
                      ),
                      onPressed: entries.isEmpty
                          ? null
                          : () => _copyBusyReconcileSheet(entries),
                    ),
                    if (completedCount > 0) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFDC2626),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          textStyle: const TextStyle(fontSize: 12),
                        ),
                        icon: const Icon(Icons.delete_outline, size: 16),
                        label: const Text('Clear Completed'),
                        onPressed: () async {
                          final pendingOnly = entries
                              .where((e) => !e.isReconciledInBusy)
                              .toList();
                          await _dbService.clearBusyReconciliations();
                          for (final p in pendingOnly) {
                            await _dbService.recordBusyReconciliation(p);
                          }
                          setState(() {});
                        },
                      ),
                    ],
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // List of Entries
              Expanded(
                child: entries.isEmpty
                    ? const Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 64,
                              color: Color(0xFF059669),
                            ),
                            SizedBox(height: 12),
                            Text(
                              'Busy Accounting is Fully Synchronized!',
                              style: TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF1E293B),
                              ),
                            ),
                            SizedBox(height: 4),
                            Text(
                              'When you accept item merges, instructions for Busy will appear here.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF64748B),
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (ctx, idx) =>
                            _buildBusyEntryCard(entries[idx]),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBusyKpiGrid(
    int pending,
    int completed,
    double totalUnits,
    bool isMobile,
  ) {
    final kpis = [
      _KpiInfo(
        title: 'Pending in Busy',
        count: '$pending',
        subtitle: 'Needs adjustment in Busy',
        color: const Color(0xFFD97706),
        icon: Icons.pending_actions_rounded,
      ),
      _KpiInfo(
        title: 'Updated in Busy',
        count: '$completed',
        subtitle: 'Reconciled & verified',
        color: const Color(0xFF059669),
        icon: Icons.task_alt_rounded,
      ),
      _KpiInfo(
        title: 'Stock Transferred',
        count: UnitHelper.formatQty(totalUnits),
        subtitle: 'Total units consolidated',
        color: const Color(0xFF2563EB),
        icon: Icons.inventory_2_rounded,
      ),
    ];

    if (isMobile) {
      return Column(
        children: kpis
            .map(
              (k) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _buildKpiCardItem(k),
              ),
            )
            .toList(),
      );
    }

    return Row(
      children: kpis
          .map(
            (k) => Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: _buildKpiCardItem(k),
              ),
            ),
          )
          .toList(),
    );
  }

  Widget _buildBusyEntryCard(BusyReconciliationEntry entry) {
    final isDone = entry.isReconciledInBusy;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: AppThemeService().cardBackgroundColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDone ? const Color(0xFFBBF7D0) : const Color(0xFFFED7AA),
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A000000),
            blurRadius: 4,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Checkbox(
              value: isDone,
              activeColor: const Color(0xFF059669),
              onChanged: (_) async {
                await _dbService.toggleReconciliationStatus(entry.id);
                setState(() {});
              },
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: isDone
                              ? const Color(0xFFDCFCE7)
                              : const Color(0xFFFEF3C7),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          isDone ? 'UPDATED IN BUSY' : 'PENDING BUSY UPDATE',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            color: isDone
                                ? const Color(0xFF166534)
                                : const Color(0xFF92400E),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Merged on: ${entry.timestamp.day}/${entry.timestamp.month}/${entry.timestamp.year} ${entry.timestamp.hour}:${entry.timestamp.minute.toString().padLeft(2, '0')}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Master (Kept): ${entry.masterItemName}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13.5,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    'Retired Duplicate: ${entry.retiredItemName}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: Color(0xFFDC2626),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFFE2E8F0)),
                    ),
                    child: Text(
                      entry.busyActionNote,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF334155),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Copy Busy Action',
              icon: const Icon(
                Icons.copy_rounded,
                size: 18,
                color: Color(0xFF64748B),
              ),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: entry.busyActionNote));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('✓ Busy instruction copied!'),
                    duration: Duration(seconds: 1),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiInfo {
  final String title;
  final String count;
  final String subtitle;
  final Color color;
  final IconData icon;

  _KpiInfo({
    required this.title,
    required this.count,
    required this.subtitle,
    required this.color,
    required this.icon,
  });
}
