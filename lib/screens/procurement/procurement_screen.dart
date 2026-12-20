import 'package:flutter/material.dart';
import 'package:printing/printing.dart';

import '../../models/models.dart';
import '../../services/supabase_service.dart';
import '../../services/stock_intelligence_service.dart';
import '../../utils/utils.dart';
import 'multi_supplier_rfq_dialog.dart';

class ProcurementScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;
  const ProcurementScreen({super.key, this.onNavigate});

  @override
  State<ProcurementScreen> createState() => _ProcurementScreenState();
}

class _ProcurementScreenState extends State<ProcurementScreen> {
  final SupabaseService _dbService = SupabaseService();
  final TextEditingController _searchCtrl = TextEditingController();
  String _selectedGroup = 'All Groups';
  StockRiskLevel? _selectedRiskFilter; // null means all at-risk items

  // Selected item IDs for multi-item PO / RFQ
  final Set<String> _selectedItemIds = {};
  final List<StockRequirementItem> _customItems = [];

  // Memoized intelligence summary to prevent UI freezes on 11,900+ item catalogs
  int? _lastItemsLength;
  int? _lastLogsLength;
  int? _lastLogsRevision;
  StockRequirementSummary? _cachedSummary;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openMultiSupplierRfq(List<StockRequirementItem> candidateItems) {
    List<StockRequirementItem> targetItems;
    if (_selectedItemIds.isNotEmpty) {
      targetItems = candidateItems
          .where((i) => _selectedItemIds.contains(i.item.id))
          .toList();
    } else {
      // If none explicitly checked, take displayed items up to 50
      targetItems = candidateItems.take(50).toList();
    }

    if (targetItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No reorder items available to quote!'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => MultiSupplierRfqDialog(selectedItems: targetItems),
    );
  }

  Future<void> _previewPdf(List<StockRequirementItem> candidateItems) async {
    List<StockRequirementItem> targetItems;
    if (_selectedItemIds.isNotEmpty) {
      targetItems = candidateItems
          .where((i) => _selectedItemIds.contains(i.item.id))
          .toList();
    } else {
      targetItems = candidateItems.take(100).toList();
    }

    if (targetItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No reorder items to preview! Please select or add items first.',
          ),
        ),
      );
      return;
    }

    // Prompt user to choose between Send Material (Enquiry) and Send with Rate (PO)
    final bool? sendRate = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.picture_as_pdf_rounded, color: Color(0xFF1E3A8A)),
            SizedBox(width: 8),
            Text('Select PDF Format', style: TextStyle(fontSize: 16)),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Choose how you want to export this requisition document. Note: Warehouse stock is completely hidden in both options.',
              style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 14),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFBBF7D0)),
              ),
              tileColor: const Color(0xFFF0FDF4),
              leading: const Icon(
                Icons.inventory_2_outlined,
                color: Color(0xFF15803D),
              ),
              title: const Text(
                '📦 Send Material (Enquiry)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              subtitle: const Text(
                'Items and quantities only (rates hidden for vendor quote)',
                style: TextStyle(fontSize: 11),
              ),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
            const SizedBox(height: 10),
            ListTile(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
                side: const BorderSide(color: Color(0xFFBFDBFE)),
              ),
              tileColor: const Color(0xFFEFF6FF),
              leading: const Icon(
                Icons.price_check_rounded,
                color: Color(0xFF1D4ED8),
              ),
              title: const Text(
                '💰 Send with Rate (PO)',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              subtitle: const Text(
                'Official PO with purchase rates and estimated order total',
                style: TextStyle(fontSize: 11),
              ),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(null),
            child: const Text('Cancel'),
          ),
        ],
      ),
    );

    if (sendRate == null || !mounted) return;

    AppOverlay.showLoader(
      context,
      sendRate
          ? 'Generating Purchase Order PDF...'
          : 'Generating Material Enquiry PDF...',
    );
    try {
      final pdfBytes = await StockIntelligenceService.generatePdfRequisition(
        targetItems,
        sendRate: sendRate,
      );
      if (mounted) AppOverlay.hideLoader(context);
      if (mounted) {
        final docTitle = sendRate
            ? 'Purchase Order (PO) PDF Preview'
            : 'Purchase Requisition / Material Enquiry Preview';
        final fileName = sendRate
            ? 'Purchase_Order_${DateTime.now().millisecondsSinceEpoch}.pdf'
            : 'Material_Enquiry_${DateTime.now().millisecondsSinceEpoch}.pdf';
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => Scaffold(
              appBar: AppBar(
                title: Text(docTitle),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.share_rounded),
                    tooltip: 'Share Document',
                    onPressed: () async {
                      await Printing.sharePdf(
                        bytes: pdfBytes,
                        filename: fileName,
                      );
                    },
                  ),
                ],
              ),
              body: PdfPreview(
                build: (format) async => pdfBytes,
                useActions: true,
                canChangePageFormat: false,
                canChangeOrientation: false,
                pdfFileName: fileName,
              ),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        AppOverlay.hideLoader(context);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('PDF generation error: $e')));
      }
    }
  }

  Future<void> _showAddCatalogItemDialog(BuildContext parentContext) async {
    final allCatalog = _dbService.allItems;
    final qtyCtrl = TextEditingController(text: '10');

    try {
      await showDialog(
        context: parentContext,
        builder: (dialogCtx) {
          String searchQuery = '';
          ItemModel? selectedItem;

          return StatefulBuilder(
            builder: (ctx, setDialogState) {
            final filtered = searchQuery.isEmpty
                ? allCatalog.take(30).toList()
                : SearchHelper.filter(allCatalog, searchQuery, limit: 30);

            return AlertDialog(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              title: const Row(
                children: [
                  Icon(
                    Icons.add_shopping_cart_rounded,
                    color: Color(0xFF2563EB),
                    size: 22,
                  ),
                  SizedBox(width: 8),
                  Text(
                    'Add Item to Reorder List',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                ],
              ),
              content: SizedBox(
                width: MediaQuery.sizeOf(ctx).width < 560
                    ? MediaQuery.sizeOf(ctx).width * 0.88
                    : 520,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextField(
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Search catalog by name, alias, group...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      onChanged: (val) => setDialogState(() {
                        searchQuery = val;
                      }),
                    ),
                    const SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 220),
                      child: filtered.isEmpty
                          ? const Center(
                              child: Padding(
                                padding: EdgeInsets.all(16),
                                child: Text(
                                  'No catalog items match search.',
                                  style: TextStyle(color: Color(0xFF94A3B8)),
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              itemCount: filtered.length,
                              itemBuilder: (c, idx) {
                                final it = filtered[idx];
                                final isChosen = selectedItem?.id == it.id;
                                return ListTile(
                                  dense: true,
                                  selected: isChosen,
                                  selectedTileColor: const Color(0xFFEFF6FF),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  title: Text(
                                    it.name,
                                    style: TextStyle(
                                      fontWeight: isChosen
                                          ? FontWeight.bold
                                          : FontWeight.w600,
                                      color: isChosen
                                          ? const Color(0xFF1D4ED8)
                                          : const Color(0xFF0F172A),
                                      fontSize: 13,
                                    ),
                                  ),
                                  subtitle: Text(
                                    [
                                      if (it.group.isNotEmpty) it.group,
                                      'Current Stock: ${UnitHelper.formatQty(it.stock)} ${it.unit}',
                                    ].join(' • '),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                                  trailing: isChosen
                                      ? const Icon(
                                          Icons.check_circle_rounded,
                                          color: Color(0xFF2563EB),
                                          size: 20,
                                        )
                                      : null,
                                  onTap: () => setDialogState(() {
                                    selectedItem = it;
                                  }),
                                );
                              },
                            ),
                    ),
                    if (selectedItem != null) ...[
                      const Divider(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Selected: ${selectedItem!.name}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 12,
                                    color: Color(0xFF1E293B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Current Stock: ${UnitHelper.formatQty(selectedItem!.stock)} ${selectedItem!.unit}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 130,
                            child: TextField(
                              controller: qtyCtrl,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              decoration: InputDecoration(
                                labelText: 'Order Qty',
                                suffixText: UnitHelper.normalize(
                                  selectedItem!.unit,
                                ),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                border: const OutlineInputBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(dialogCtx),
                  child: const Text('Cancel'),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                  ),
                  icon: const Icon(Icons.add, size: 16),
                  label: const Text('Add to Reorder'),
                  onPressed: selectedItem == null
                      ? null
                      : () {
                          final qty =
                              double.tryParse(qtyCtrl.text.trim()) ?? 10.0;
                          if (qty <= 0) return;
                          setState(() {
                            final existingIdx = _customItems.indexWhere(
                              (r) => r.item.id == selectedItem!.id,
                            );
                            if (existingIdx >= 0) {
                              final ex = _customItems[existingIdx];
                              _customItems[existingIdx] = ex.copyWith(
                                recommendedReorder: ex.recommendedReorder + qty,
                              );
                            } else {
                              _customItems.add(
                                StockRequirementItem.manual(
                                  item: selectedItem!,
                                  reorderQty: qty,
                                ),
                              );
                            }
                            _selectedItemIds.add(selectedItem!.id);
                          });
                          Navigator.pop(dialogCtx);
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                '✓ Added "${selectedItem!.name}" ($qty ${selectedItem!.unit}) to Reorder List',
                              ),
                              backgroundColor: const Color(0xFF059669),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                        },
                ),
              ],
            );
          },
        );
      },
    );
    } finally {
      qtyCtrl.dispose();
    }
  }

  void _toggleSelectItem(String id) {
    setState(() {
      if (_selectedItemIds.contains(id)) {
        _selectedItemIds.remove(id);
      } else {
        _selectedItemIds.add(id);
      }
    });
  }

  void _selectAllFiltered(List<StockRequirementItem> items) {
    setState(() {
      // Safety cap: up to 100 items at once
      final takeItems = items.take(100).map((i) => i.item.id);
      _selectedItemIds.addAll(takeItems);
    });
    if (items.length > 100 && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selected first 100 items (safety limit for single RFQ batch).',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _selectCriticalOnly(List<StockRequirementItem> items) {
    setState(() {
      _selectedItemIds.clear();
      final critical = items
          .where(
            (i) =>
                i.riskLevel == StockRiskLevel.critical ||
                i.riskLevel == StockRiskLevel.outOfStock,
          )
          .take(100)
          .map((i) => i.item.id);
      _selectedItemIds.addAll(critical);
    });
  }

  void _clearSelection() {
    setState(() {
      _selectedItemIds.clear();
    });
  }

  Future<void> _showQuickStockInDialog(StockRequirementItem reqItem) async {
    final qtyCtrl = TextEditingController(
      text: UnitHelper.formatQty(reqItem.recommendedReorder),
    );
    try {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
        title: Row(
          children: [
            const Icon(Icons.add_circle, color: Color(0xFF059669)),
            const SizedBox(width: 8),
            const Text(
              'Quick Stock Intake',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              reqItem.item.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 4),
            Text(
              'Current Stock: ${UnitHelper.formatQty(reqItem.currentStock)} ${reqItem.item.unit}',
              style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: qtyCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Received Quantity (+)',
                suffixText: reqItem.item.unit,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF059669),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final addQty = UnitHelper.parseQty(qtyCtrl.text, fallback: 0.0);
              if (addQty <= 0) return;
              Navigator.pop(ctx);
              await _dbService.processBatchStock([
                StockBatchItem(
                  item: reqItem.item,
                  quantity: addQty,
                  unit: reqItem.item.unit,
                ),
              ], 'add');
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '✓ Added +${UnitHelper.formatQty(addQty)} ${reqItem.item.unit} to "${reqItem.item.name}"',
                    ),
                    backgroundColor: const Color(0xFF059669),
                  ),
                );
              }
            },
            child: const Text('Confirm Stock In'),
          ),
        ],
      ),
    );
    } finally {
      qtyCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<StockLogModel>>(
      stream: _dbService.logsStream,
      builder: (context, logsSnapshot) => LayoutBuilder(
        builder: (context, constraints) {
          final contentWidth = constraints.maxWidth;
          final isMobile =
              ResponsiveLayout.isMobile(context) || contentWidth < 650;
          final useCardLayout = isMobile || contentWidth < 740;

          return StreamBuilder<List<ItemModel>>(
            stream: _dbService.itemsStream,
            builder: (context, snapshot) {
              final allItems = snapshot.data ?? [];
              final logs = logsSnapshot.data ?? _dbService.allLogs;

              // Memoized analysis: O(N+L) computed once when items or logs change
              if (_cachedSummary == null ||
                  _lastItemsLength != allItems.length ||
                  _lastLogsLength != logs.length ||
                  _lastLogsRevision != _dbService.logsRevision) {
                _lastItemsLength = allItems.length;
                _lastLogsLength = logs.length;
                _lastLogsRevision = _dbService.logsRevision;
                _cachedSummary = StockIntelligenceService.analyze(
                  items: allItems,
                  logs: logs,
                  defaultSafetyThreshold: 10.0,
                );
              }
              final summary = _cachedSummary!;

              final groups = {
                'All Groups',
                ...allItems.map((e) => e.group).where((g) => g.isNotEmpty),
              };

              // Filter requirement items fast (includes ad-hoc manual items)
              final combinedRequirements = [
                ..._customItems,
                ...summary.requirementItems.where(
                  (i) => !_customItems.any((c) => c.item.id == i.item.id),
                ),
              ];
              var displayed = combinedRequirements;
              if (_selectedRiskFilter != null) {
                displayed = displayed
                    .where((i) => i.riskLevel == _selectedRiskFilter)
                    .toList();
              }
              if (_selectedGroup != 'All Groups') {
                displayed = displayed
                    .where((i) => i.item.group == _selectedGroup)
                    .toList();
              }
              if (_searchCtrl.text.trim().isNotEmpty) {
                final query = _searchCtrl.text.trim().toLowerCase();
                displayed = displayed.where((i) {
                  return i.item.name.toLowerCase().contains(query) ||
                      i.item.alias.toLowerCase().contains(query) ||
                      i.item.group.toLowerCase().contains(query);
                }).toList();
              }

              final selectedCount = _selectedItemIds.length;

              return Scaffold(
                appBar: AppBar(
                  leading: widget.onNavigate != null
                      ? IconButton(
                          icon: const Icon(Icons.arrow_back_rounded),
                          tooltip: 'Back to Dashboard (Esc)',
                          onPressed: () => widget.onNavigate!(0),
                        )
                      : null,
                  title: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AppBrandLogo.emblem(size: isMobile ? 26 : 28),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          contentWidth < 700
                              ? 'AI Reorder'
                              : 'AI Stock Reorder & Procurement',
                          overflow: TextOverflow.ellipsis,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: (isMobile || contentWidth < 700)
                                ? 17
                                : 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  actions: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 8 : 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 16),
                      label: Text(
                        selectedCount > 0
                            ? 'Send RFQ ($selectedCount)'
                            : (isMobile ? 'RFQ' : 'Multi-Supplier RFQ'),
                      ),
                      onPressed: () => _openMultiSupplierRfq(displayed),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 8 : 12,
                          vertical: 8,
                        ),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                      label: Text(isMobile ? 'Preview' : 'Preview PDF'),
                      onPressed: () => _previewPdf(displayed),
                    ),
                    const SizedBox(width: 12),
                  ],
                ),
                body: Padding(
                  padding: EdgeInsets.all(isMobile ? 10.0 : 16.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ==========================================
                      // 1. KPI SUMMARY TILES
                      // ==========================================
                      _buildKpiBanner(summary, isMobile),

                      const SizedBox(height: 12),

                      // ==========================================
                      // 2. SEARCH & FILTER TOOLBAR
                      // ==========================================
                      _buildFilterToolbar(
                        groups.toList(),
                        isMobile,
                        displayed.length,
                      ),

                      const SizedBox(height: 10),

                      // ==========================================
                      // 2B. ITEM SELECTION & BATCH ACTIONS RIBBON
                      // ==========================================
                      _buildSelectionRibbon(displayed, isMobile),

                      const SizedBox(height: 10),

                      // ==========================================
                      // 3. MAIN REQUIREMENTS LIST / TABLE
                      // ==========================================
                      Expanded(
                        child: displayed.isEmpty
                            ? Center(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    const Icon(
                                      Icons.check_circle_outline,
                                      size: 56,
                                      color: Color(0xFF10B981),
                                    ),
                                    const SizedBox(height: 10),
                                    const Text(
                                      'No Stock Requirements!',
                                      style: TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0F172A),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      'All items currently meet safety stock thresholds.',
                                      style: TextStyle(
                                        color: Colors.blueGrey[400],
                                      ),
                                    ),
                                  ],
                                ),
                              )
                            : useCardLayout
                            ? _buildCardList(displayed)
                            : _buildTableView(displayed),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget _buildKpiBanner(StockRequirementSummary summary, bool isMobile) {
    final kpis = [
      _KpiData(
        title: 'OUT OF STOCK',
        count: summary.outOfStockCount,
        color: const Color(0xFFDC2626),
        icon: Icons.cancel_rounded,
        filter: StockRiskLevel.outOfStock,
      ),
      _KpiData(
        title: 'CRITICAL (<7d)',
        count: summary.criticalCount,
        color: const Color(0xFFEA580C),
        icon: Icons.warning_amber_rounded,
        filter: StockRiskLevel.critical,
      ),
      _KpiData(
        title: 'LOW STOCK',
        count: summary.lowStockCount,
        color: const Color(0xFFD97706),
        icon: Icons.trending_down_rounded,
        filter: StockRiskLevel.low,
      ),
      _KpiData(
        title: 'TOTAL REORDER',
        count: summary.totalAtRiskCount,
        color: const Color(0xFF2563EB),
        icon: Icons.shopping_cart_checkout_rounded,
        filter: null,
      ),
    ];

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final double cardWidth =
            (constraints.maxWidth - (isMobile ? 18 : 36)) / (isMobile ? 2 : 4);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              margin: const EdgeInsets.only(bottom: 8),
              decoration: BoxDecoration(
                color: const Color(0xFFEFF6FF),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFFBFDBFE)),
              ),
              child: const Text(
                'Reorder estimates use recent dispatches plus BUSY sales history since 1 Apr 2022 when available. Historical entries inform demand only; they do not change current stock.',
                style: TextStyle(fontSize: 11, color: Color(0xFF1E40AF)),
              ),
            ),
            Wrap(
              spacing: isMobile ? 6 : 12,
              runSpacing: isMobile ? 6 : 12,
              children: kpis.map((kpi) {
                final isSelected = _selectedRiskFilter == kpi.filter;
                return SizedBox(
                  width: cardWidth,
                  child: Material(
                    color: isSelected
                        ? kpi.color.withValues(alpha: 0.12)
                        : Colors.white,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      onTap: () {
                        setState(() {
                          if (_selectedRiskFilter == kpi.filter) {
                            _selectedRiskFilter = null; // Toggle off
                          } else {
                            _selectedRiskFilter = kpi.filter;
                          }
                        });
                      },
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isMobile ? 10 : 14,
                          vertical: isMobile ? 10 : 12,
                        ),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? kpi.color
                                : const Color(0xFFE2E8F0),
                            width: isSelected ? 2 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              kpi.icon,
                              color: kpi.color,
                              size: isMobile ? 20 : 24,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    kpi.title,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isMobile ? 9.5 : 11,
                                      fontWeight: FontWeight.bold,
                                      color: const Color(0xFF64748B),
                                    ),
                                  ),
                                  Text(
                                    kpi.count.toString(),
                                    style: TextStyle(
                                      fontSize: isMobile ? 16 : 20,
                                      fontWeight: FontWeight.w900,
                                      color: kpi.color,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        );
      },
    );
  }

  Widget _buildFilterToolbar(
    List<String> groups,
    bool isMobile,
    int matchCount,
  ) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: Color(0xFFE2E8F0)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Expanded(
              flex: 3,
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  hintText: 'Search items needing reorder...',
                  prefixIcon: const Icon(Icons.search, size: 20),
                  suffixIcon: _searchCtrl.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _searchCtrl.clear()),
                        )
                      : null,
                  isDense: true,
                  border: InputBorder.none,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: isMobile ? 130 : 180,
              child: DropdownButtonFormField<String>(
                isExpanded: true,
                initialValue: groups.contains(_selectedGroup)
                    ? _selectedGroup
                    : 'All Groups',
                items: groups
                    .map(
                      (g) => DropdownMenuItem(
                        value: g,
                        child: Text(g, overflow: TextOverflow.ellipsis),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setState(() => _selectedGroup = v!),
                decoration: const InputDecoration(
                  labelText: 'Group',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            if (!isMobile) ...[
              const SizedBox(width: 12),
              Text(
                'Showing $matchCount matches',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12,
                  color: Color(0xFF64748B),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSelectionRibbon(
    List<StockRequirementItem> displayed,
    bool isMobile,
  ) {
    final selectedCount = _selectedItemIds.length;
    final allFilteredSelected =
        displayed.isNotEmpty &&
        displayed.every((i) => _selectedItemIds.contains(i.item.id));

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: selectedCount > 0
            ? const Color(0xFFECFDF5)
            : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: selectedCount > 0
              ? const Color(0xFFA7F3D0)
              : const Color(0xFFE2E8F0),
        ),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        alignment: WrapAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Checkbox(
                value: allFilteredSelected,
                tristate: selectedCount > 0 && !allFilteredSelected,
                activeColor: const Color(0xFF059669),
                onChanged: (val) {
                  if (allFilteredSelected) {
                    _clearSelection();
                  } else {
                    _selectAllFiltered(displayed);
                  }
                },
              ),
              Text(
                selectedCount > 0
                    ? '$selectedCount item(s) selected'
                    : 'Select items to quote:',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                  color: selectedCount > 0
                      ? const Color(0xFF065F46)
                      : const Color(0xFF475569),
                ),
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              ActionChip(
                visualDensity: VisualDensity.compact,
                backgroundColor: const Color(0xFFEFF6FF),
                avatar: const Icon(
                  Icons.add_circle_outline,
                  size: 14,
                  color: Color(0xFF2563EB),
                ),
                label: const Text(
                  'Add Item',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF2563EB),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: () => _showAddCatalogItemDialog(context),
              ),
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.warning_amber_rounded,
                  size: 14,
                  color: Color(0xFFEA580C),
                ),
                label: const Text(
                  'Critical Only',
                  style: TextStyle(fontSize: 11),
                ),
                onPressed: () => _selectCriticalOnly(displayed),
              ),
              ActionChip(
                visualDensity: VisualDensity.compact,
                avatar: const Icon(
                  Icons.checklist_rounded,
                  size: 14,
                  color: Color(0xFF2563EB),
                ),
                label: const Text(
                  'Select Top 20',
                  style: TextStyle(fontSize: 11),
                ),
                onPressed: () {
                  setState(() {
                    _selectedItemIds.clear();
                    _selectedItemIds.addAll(
                      displayed.take(20).map((i) => i.item.id),
                    );
                  });
                },
              ),
              if (selectedCount > 0)
                ActionChip(
                  visualDensity: VisualDensity.compact,
                  backgroundColor: const Color(0xFFFEE2E2),
                  avatar: const Icon(
                    Icons.clear,
                    size: 14,
                    color: Color(0xFFDC2626),
                  ),
                  label: const Text(
                    'Clear',
                    style: TextStyle(fontSize: 11, color: Color(0xFFDC2626)),
                  ),
                  onPressed: _clearSelection,
                ),
              if (selectedCount > 0)
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF059669),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  icon: const Icon(Icons.send_rounded, size: 13),
                  label: Text(
                    'RFQ to Multiple Suppliers ($selectedCount)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  onPressed: () => _openMultiSupplierRfq(displayed),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTableView(List<StockRequirementItem> items) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFCBD5E1)),
      ),
      child: Column(
        children: [
          Container(
            color: const Color(0xFFF1F5F9),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 40,
                  child: Checkbox(
                    value:
                        items.isNotEmpty &&
                        items.every(
                          (i) => _selectedItemIds.contains(i.item.id),
                        ),
                    tristate:
                        _selectedItemIds.isNotEmpty &&
                        !items.every(
                          (i) => _selectedItemIds.contains(i.item.id),
                        ),
                    activeColor: const Color(0xFF059669),
                    onChanged: (val) {
                      if (_selectedItemIds.isNotEmpty &&
                          items.every(
                            (i) => _selectedItemIds.contains(i.item.id),
                          )) {
                        _clearSelection();
                      } else {
                        _selectAllFiltered(items);
                      }
                    },
                  ),
                ),
                const Expanded(
                  flex: 3,
                  child: Text(
                    'Item Name',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'Group',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'Current Stock',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'Burn Velocity',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const Expanded(
                  flex: 2,
                  child: Text(
                    'Suggested Reorder',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(width: 8),
                const SizedBox(
                  width: 110,
                  child: Text(
                    'Actions',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, color: Color(0xFFE2E8F0)),
              itemBuilder: (ctx, idx) {
                final it = items[idx];
                final unit = UnitHelper.normalize(it.item.unit);
                final isSelected = _selectedItemIds.contains(it.item.id);

                return Material(
                  color: isSelected
                      ? const Color(0xFFF0FDF4)
                      : Colors.transparent,
                  child: InkWell(
                    onTap: () => _toggleSelectItem(it.item.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 7,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 40,
                            child: Checkbox(
                              value: isSelected,
                              activeColor: const Color(0xFF059669),
                              onChanged: (_) => _toggleSelectItem(it.item.id),
                            ),
                          ),
                          Expanded(
                            flex: 3,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  it.item.name,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                if (it.item.alias.isNotEmpty)
                                  Text(
                                    'Alias: ${it.item.alias}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      color: Color(0xFF64748B),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: Text(
                              it.item.group.isNotEmpty ? it.item.group : '-',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: Row(
                              children: [
                                Text(
                                  '${UnitHelper.formatQty(it.currentStock)} $unit',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color:
                                        it.riskLevel ==
                                            StockRiskLevel.outOfStock
                                        ? const Color(0xFFDC2626)
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                _buildRiskBadge(it),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: Tooltip(
                              message:
                                  'Historical BUSY demand since 1 Apr 2022: ${UnitHelper.formatQty(it.historicalDemandSince2022)} $unit across ${it.historicalDemandYears} years.',
                              child: Text(
                                it.dailyVelocity > 0
                                    ? '🔥 ${it.dailyVelocity.toStringAsFixed(1)} $unit/day\nHistory: ${UnitHelper.formatQty(it.historicalDemandSince2022)}'
                                    : 'No 30d dispatches\nHistory: ${UnitHelper.formatQty(it.historicalDemandSince2022)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: it.dailyVelocity > 0
                                      ? const Color(0xFFEA580C)
                                      : const Color(0xFF64748B),
                                  fontWeight: it.dailyVelocity > 0
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 2,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '+${UnitHelper.formatQty(it.recommendedReorder)} $unit',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w900,
                                  color: Color(0xFF2563EB),
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 110,
                            child: ElevatedButton.icon(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF059669),
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 6,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.add, size: 14),
                              label: const Text(
                                'Stock In',
                                style: TextStyle(fontSize: 11),
                              ),
                              onPressed: () => _showQuickStockInDialog(it),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCardList(List<StockRequirementItem> items) {
    return ListView.builder(
      itemCount: items.length,
      itemBuilder: (ctx, idx) {
        final it = items[idx];
        final unit = UnitHelper.normalize(it.item.unit);
        final isSelected = _selectedItemIds.contains(it.item.id);

        return Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          elevation: isSelected ? 2 : 1,
          color: isSelected ? const Color(0xFFF0FDF4) : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(
              color: isSelected
                  ? const Color(0xFF10B981)
                  : const Color(0xFFE2E8F0),
              width: isSelected ? 1.5 : 1,
            ),
          ),
          child: InkWell(
            onTap: () => _toggleSelectItem(it.item.id),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Checkbox(
                            value: isSelected,
                            activeColor: const Color(0xFF059669),
                            onChanged: (_) => _toggleSelectItem(it.item.id),
                          ),
                          const SizedBox(width: 4),
                        ],
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              it.item.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14.5,
                              ),
                            ),
                            if (it.item.alias.isNotEmpty)
                              Text(
                                'Alias: ${it.item.alias}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                          ],
                        ),
                      ),
                      _buildRiskBadge(it),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      if (it.item.group.isNotEmpty) ...[
                        Text(
                          it.item.group,
                          style: const TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                        const Text(
                          ' • ',
                          style: TextStyle(color: Color(0xFF94A3B8)),
                        ),
                      ],
                      Text(
                        'Current: ${UnitHelper.formatQty(it.currentStock)} $unit',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: it.riskLevel == StockRiskLevel.outOfStock
                              ? const Color(0xFFDC2626)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            it.dailyVelocity > 0
                                ? '🔥 Burn: ${it.dailyVelocity.toStringAsFixed(1)} $unit/day'
                                : 'Suggested Order:',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFEA580C),
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (it.historicalDemandSince2022 > 0)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                'BUSY demand since 1 Apr 2022: ${UnitHelper.formatQty(it.historicalDemandSince2022)} $unit across ${it.historicalDemandYears} years',
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Order: +${UnitHelper.formatQty(it.recommendedReorder)} $unit',
                          style: const TextStyle(
                            fontWeight: FontWeight.w900,
                            color: Color(0xFF2563EB),
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Align(
                    alignment: Alignment.centerRight,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF059669),
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                      ),
                      icon: const Icon(Icons.add, size: 16),
                      label: const Text('Quick Stock Intake (+)'),
                      onPressed: () => _showQuickStockInDialog(it),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRiskBadge(StockRequirementItem it) {
    Color bg;
    Color fg;
    switch (it.riskLevel) {
      case StockRiskLevel.outOfStock:
        bg = const Color(0xFFFEE2E2);
        fg = const Color(0xFFDC2626);
        break;
      case StockRiskLevel.critical:
        bg = const Color(0xFFFFEDD5);
        fg = const Color(0xFFEA580C);
        break;
      case StockRiskLevel.low:
        bg = const Color(0xFFFEF3C7);
        fg = const Color(0xFFD97706);
        break;
      case StockRiskLevel.healthy:
        bg = const Color(0xFFD1FAE5);
        fg = const Color(0xFF059669);
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        it.riskLabel,
        style: TextStyle(color: fg, fontSize: 10, fontWeight: FontWeight.w900),
      ),
    );
  }
}

class _KpiData {
  final String title;
  final int count;
  final Color color;
  final IconData icon;
  final StockRiskLevel? filter;

  _KpiData({
    required this.title,
    required this.count,
    required this.color,
    required this.icon,
    required this.filter,
  });
}
