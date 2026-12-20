import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../services/packaging_stock_service.dart';
import '../../services/supabase_service.dart';
import '../../services/app_theme_service.dart';

class _ComponentRow {
  ItemModel? item;
  final TextEditingController factorCtrl;

  _ComponentRow(this.factorCtrl);
}

class PackagingLinksDialog extends StatefulWidget {
  final int initialTabIndex;
  final ItemModel? focusChildItem;

  const PackagingLinksDialog({
    super.key,
    this.initialTabIndex = 0,
    this.focusChildItem,
  });

  @override
  State<PackagingLinksDialog> createState() => _PackagingLinksDialogState();
}

class _PackagingLinksDialogState extends State<PackagingLinksDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  final PackagingStockService _packagingService = PackagingStockService();
  final SupabaseService _supabaseService = SupabaseService();

  List<ItemModel> _items = [];
  List<PackagingRebalanceProposal> _proposals = [];
  List<PackagingLinkSuggestion> _suggestions = [];
  List<PackagingSetGroup> _setGroups = [];

  bool _isLoading = true;
  bool _isRebalancing = false;
  bool _isDetecting = false;
  String? _statusBanner;
  bool _bannerIsSuccess = true;

  // Manual conversion form state
  PackagingSetGroup? _selectedSetGroupForManual;
  bool _manualUnpack = true; // true = Unpack/Disassemble, false = Assemble/Pack
  final TextEditingController _manualQtyController = TextEditingController(text: '1');

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
    _loadData();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _manualQtyController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    await _packagingService.ensureInitialized();
    final allItems = _supabaseService.currentItems;
    final proposals = PackagingStockService.calculateRebalanceProposals(
      items: allItems,
      includeNonNegative: true,
    );
    final setGroups = _packagingService.getSetGroups(allItems);

    setState(() {
      _items = allItems;
      _proposals = proposals;
      _setGroups = setGroups;
      _isLoading = false;

      // Select initial set group for manual conversion if focus item provided or first available
      if (_setGroups.isNotEmpty) {
        if (widget.focusChildItem != null) {
          final match = _setGroups.where(
            (g) =>
                g.components.any((c) => c.item.id == widget.focusChildItem!.id) ||
                g.parent.id == widget.focusChildItem!.id,
          ).firstOrNull;
          _selectedSetGroupForManual = match ?? _setGroups.first;
        } else if (_selectedSetGroupForManual == null ||
            !_setGroups.any((g) => g.parent.id == _selectedSetGroupForManual!.parent.id)) {
          _selectedSetGroupForManual = _setGroups.first;
        }
      } else {
        _selectedSetGroupForManual = null;
      }
    });
  }

  void _runAutoDetection() {
    setState(() {
      _isDetecting = true;
      _statusBanner = null;
    });

    try {
      final detected = PackagingStockService.detectPackagingLinks(_items);
      setState(() {
        _suggestions = detected;
        _isDetecting = false;
        _statusBanner = detected.isEmpty
            ? 'No new unlinked packaging patterns detected in catalog.'
            : 'Auto-detected ${detected.length} potential Box ↔ Piece packaging link(s)! You can link them or ignore.';
        _bannerIsSuccess = detected.isNotEmpty;
      });
    } catch (e) {
      setState(() {
        _isDetecting = false;
        _statusBanner = 'Auto-detection error: $e';
        _bannerIsSuccess = false;
      });
    }
  }

  Future<void> _applySingleRebalance(PackagingRebalanceProposal proposal) async {
    setState(() => _isRebalancing = true);
    final res = await _packagingService.executeRebalanceProposal(proposal);
    setState(() {
      _isRebalancing = false;
      _statusBanner = res.message;
      _bannerIsSuccess = res.success;
    });
    await _loadData();
  }

  Future<void> _applyBatchRebalance() async {
    final executable = _proposals.where((p) => p.canExecute).toList();
    if (executable.isEmpty) {
      setState(() {
        _statusBanner = 'No executable rebalance proposals found.';
        _bannerIsSuccess = false;
      });
      return;
    }

    setState(() => _isRebalancing = true);
    final res = await _packagingService.executeBatchRebalance(executable);
    setState(() {
      _isRebalancing = false;
      _statusBanner = res.message;
      _bannerIsSuccess = res.success;
    });
    await _loadData();
  }

  Future<void> _executeManualConversion() async {
    final group = _selectedSetGroupForManual;
    if (group == null || group.components.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select a valid Set / Box with linked components.')),
      );
      return;
    }

    final qty = double.tryParse(_manualQtyController.text.trim()) ?? 0.0;
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a valid positive quantity.')),
      );
      return;
    }

    final isAssembly = !_manualUnpack;
    final proposal = PackagingStockService.calculateMultiItemConversion(
      parent: group.parent,
      components: group.components,
      quantity: qty,
      isAssembly: isAssembly,
    );

    if (!proposal.hasSufficientStock) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('⚠️ Insufficient Stock Warning'),
          content: Text(
            '${proposal.message}\n\n'
            'Executing this conversion will cause one or more items to have negative stock.\n\n'
            'Do you want to proceed anyway?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade800),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Proceed Anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _isRebalancing = true);
    final res = await _packagingService.executeMultiItemConversion(proposal);
    setState(() {
      _isRebalancing = false;
      _statusBanner = res.message;
      _bannerIsSuccess = res.success;
    });
    await _loadData();
  }

  Future<void> _acceptSuggestion(PackagingLinkSuggestion s) async {
    final ok = await _packagingService.linkPackaging(
      childId: s.childItem.id,
      parentId: s.parentItem.id,
      factor: s.factor,
    );
    if (ok) {
      setState(() {
        _suggestions.removeWhere((e) => e.pairKey == s.pairKey);
        _statusBanner =
            'Linked "${s.childItem.name}" to "${s.parentItem.name}" (1 BOX = ${s.factor.toStringAsFixed(0)} ${s.childItem.unit}). Stock was NOT modified.';
        _bannerIsSuccess = true;
      });
      await _loadData();
    }
  }

  Future<void> _acceptAllSuggestions() async {
    if (_suggestions.isEmpty) return;
    setState(() => _isRebalancing = true);
    final count = await _packagingService.batchAcceptSuggestions(_suggestions);
    setState(() {
      _suggestions.clear();
      _isRebalancing = false;
      _statusBanner = 'Successfully linked $count packaging relationship(s)! Stock was NOT modified.';
      _bannerIsSuccess = true;
    });
    await _loadData();
  }

  Future<void> _delinkComponent(ItemModel parent, ItemModel child) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delink Component Item'),
        content: Text(
          'Are you sure you want to delink:\n\n'
          'Component: ${child.name}\n'
          'From Set/Box: ${parent.name}?\n\n'
          '⚠️ Note: Stock quantities will NOT be changed.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delink'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _packagingService.unlinkPackaging(
        parentId: parent.id,
        childId: child.id,
      );
      setState(() {
        _statusBanner = 'Delinked "${child.name}" from "${parent.name}". Stock was untouched.';
        _bannerIsSuccess = true;
      });
      await _loadData();
    }
  }

  Future<void> _delinkEntireSet(ItemModel parent) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delink Entire Set'),
        content: Text(
          'Are you sure you want to remove ALL component links for:\n\n'
          '${parent.name}?\n\n'
          '⚠️ Note: All item stock balances will remain completely intact.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delink Entire Set'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await _packagingService.unlinkEntireSet(parent.id);
      setState(() {
        _statusBanner = 'Delinked all components from "${parent.name}". Stock was untouched.';
        _bannerIsSuccess = true;
      });
      await _loadData();
    }
  }

  Future<void> _quickConvertGroup(PackagingSetGroup group, bool isAssembly, double qty) async {
    final proposal = PackagingStockService.calculateMultiItemConversion(
      parent: group.parent,
      components: group.components,
      quantity: qty,
      isAssembly: isAssembly,
    );

    if (!proposal.hasSufficientStock) {
      final actionWord = isAssembly ? 'pack' : 'open';
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('⚠️ Insufficient Stock Warning'),
          content: Text(
            '${proposal.message}\n\n'
            'Executing this conversion will cause one or more items to have negative stock.\n\n'
            'Do you still want to $actionWord ${qty.toStringAsFixed(0)} ${group.parent.unit}?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber.shade800),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Proceed Anyway'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() => _isRebalancing = true);
    final res = await _packagingService.executeMultiItemConversion(proposal);
    setState(() {
      _isRebalancing = false;
      _statusBanner = res.message;
      _bannerIsSuccess = res.success;
    });
    await _loadData();
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;
    final isMobile = screenWidth < 650;
    final dialogWidth = isMobile ? (screenWidth * 0.96) : (screenWidth * 0.90).clamp(650.0, 1150.0);
    final dialogHeight = isMobile ? (screenHeight * 0.92) : 720.0;

    return Dialog(
      insetPadding: EdgeInsets.symmetric(horizontal: isMobile ? 8 : 24, vertical: isMobile ? 12 : 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Container(
        width: dialogWidth,
        height: dialogHeight,
        padding: EdgeInsets.all(isMobile ? 12 : 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: EdgeInsets.all(isMobile ? 8 : 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.inventory_2_outlined,
                    color: const Color(0xFF2563EB),
                    size: isMobile ? 22 : 26,
                  ),
                ),
                SizedBox(width: isMobile ? 10 : 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Packaging, Sets & Box Rebalancing',
                        style: TextStyle(
                          fontSize: isMobile ? 15 : 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Manage composite sets, multi-item kits, box-to-piece conversions, and explicit rebalancing',
                        style: TextStyle(
                          fontSize: isMobile ? 11 : 12,
                          color: Colors.grey.shade600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                  tooltip: 'Close',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Tab Bar
            TabBar(
              controller: _tabController,
              isScrollable: isMobile,
              tabAlignment: isMobile ? TabAlignment.start : TabAlignment.fill,
              labelColor: AppThemeService().tabIndicatorColor,
              unselectedLabelColor: AppThemeService().secondaryTextColor,
              indicatorColor: AppThemeService().tabIndicatorColor,
              tabs: [
                Tab(
                  icon: const Icon(Icons.hub_outlined, size: 18),
                  text: isMobile ? 'Links (${_setGroups.length})' : '🔗 Box & Item Links (${_setGroups.length})',
                ),
                Tab(
                  icon: const Icon(Icons.build_circle_outlined, size: 18),
                  text: isMobile ? 'Open / Pack' : '⚡ Open / Pack Box (${_setGroups.length} sets)',
                ),
                Tab(
                  icon: const Icon(Icons.sync_alt, size: 18),
                  text: isMobile ? 'Rebalance (${_proposals.where((p) => p.childDeficit > 0).length})' : '⚖️ Deficit Rebalance (${_proposals.where((p) => p.childDeficit > 0).length})',
                ),
              ],
            ),

            // Status Banner if present
            if (_statusBanner != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: _bannerIsSuccess ? Colors.green.shade50 : Colors.amber.shade50,
                  border: Border.all(
                    color: _bannerIsSuccess ? Colors.green.shade300 : Colors.amber.shade400,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(
                      _bannerIsSuccess ? Icons.check_circle : Icons.info_outline,
                      color: _bannerIsSuccess ? Colors.green.shade700 : Colors.amber.shade800,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _statusBanner!,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: _bannerIsSuccess ? Colors.green.shade900 : Colors.amber.shade900,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: () => setState(() => _statusBanner = null),
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                  ],
                ),
              ),
            ],

            // Content Body
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      controller: _tabController,
                      children: [
                        _buildPackagingRulesTab(),
                        _buildManualConvertTab(),
                        _buildRebalanceTab(),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: END-OF-DAY REBALANCE
  // ---------------------------------------------------------------------------
  Widget _buildRebalanceTab() {
    final deficitProposals = _proposals.where((p) => p.childDeficit > 0).toList();
    final executableCount = deficitProposals.where((p) => p.canExecute).length;

    return Column(
      children: [
        const SizedBox(height: 12),
        Card(
          elevation: 0,
          color: Colors.blue.shade50.withValues(alpha: 0.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(color: Colors.blue.shade100),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isNarrow = constraints.maxWidth < 600;
                final infoColumn = Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.auto_graph, color: Color(0xFF2563EB), size: 18),
                        const SizedBox(width: 8),
                        Text(
                          '${deficitProposals.length} item(s) in deficit / negative stock',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      executableCount > 0
                          ? '$executableCount item(s) have available parent box/set stock ready to rebalance.'
                          : 'No pending box conversions available.',
                      style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                  ],
                );

                final actionButtons = Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      ),
                      onPressed: _isRebalancing || executableCount == 0 ? null : _applyBatchRebalance,
                      icon: _isRebalancing
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                              ),
                            )
                          : const Icon(Icons.bolt, size: 18),
                      label: Text('Rebalance All ($executableCount ready)'),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      icon: const Icon(Icons.refresh),
                      onPressed: _loadData,
                      tooltip: 'Refresh proposals',
                    ),
                  ],
                );

                if (isNarrow) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      infoColumn,
                      const SizedBox(height: 10),
                      actionButtons,
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(child: infoColumn),
                    actionButtons,
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: deficitProposals.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.check_circle_outline, size: 56, color: Colors.green.shade400),
                      const SizedBox(height: 12),
                      const Text(
                        'All linked packaging items are fully balanced!',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'No negative stock detected among linked Box ↔ Piece items.',
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: deficitProposals.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final p = deficitProposals[index];
                    return _buildProposalCard(p);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildProposalCard(PackagingRebalanceProposal p) {
    Color statusColor;
    String statusText;
    switch (p.status) {
      case PackagingRebalanceStatus.ready:
        statusColor = Colors.green;
        statusText = 'Ready to Rebalance';
        break;
      case PackagingRebalanceStatus.partialStockAvailable:
        statusColor = Colors.orange;
        statusText = 'Partial Stock (${p.boxesToConsume.toStringAsFixed(0)} boxes available)';
        break;
      case PackagingRebalanceStatus.insufficientStock:
        statusColor = Colors.red;
        statusText = 'Parent Stock Insufficient (${p.parentCurrentStock.toStringAsFixed(0)})';
        break;
      case PackagingRebalanceStatus.balanced:
        statusColor = Colors.grey;
        statusText = 'Balanced';
        break;
    }

    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade200),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.blue.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'CHILD / UNIT',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF2563EB),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              p.childItem.name,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.red.shade50,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Deficit: ${p.childCurrentStock.toStringAsFixed(0)} ${p.childItem.unit}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: Colors.red.shade700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.purple.shade50,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: const Text(
                              'PARENT / BOX',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.purple,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              p.parentItem.name,
                              style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.blueGrey.shade50,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              'Stock: ${p.parentCurrentStock.toStringAsFixed(0)} ${p.parentItem.unit}',
                              style: TextStyle(
                                fontSize: 12,
                                color: Colors.blueGrey.shade800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(height: 16),
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          statusText,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: statusColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (p.canExecute)
                        Flexible(
                          child: Text(
                            'Consume ${p.boxesToConsume.toStringAsFixed(0)} BOX ➔ Generate +${p.unitsToGenerate.toStringAsFixed(0)} ${p.childItem.unit} (New Stock: ${p.childProjectedStock.toStringAsFixed(0)})',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey.shade700,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: p.canExecute ? const Color(0xFF2563EB) : Colors.grey.shade300,
                    foregroundColor: p.canExecute ? Colors.white : Colors.grey.shade600,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  ),
                  onPressed: p.canExecute && !_isRebalancing ? () => _applySingleRebalance(p) : null,
                  child: const Text('Apply Rebalance'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 2: PHYSICAL ASSEMBLY / UNPACK (MULTI-COMPONENT SET SUPPORT)
  // ---------------------------------------------------------------------------
  Widget _buildManualConvertTab() {
    if (_setGroups.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.hub_outlined, size: 56, color: Colors.grey.shade400),
            const SizedBox(height: 12),
            const Text(
              'No linked packaging or composite sets found.',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              'Go to the "Packaging & Set Links" tab to create your first Set or Box link.',
              style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: () => _tabController.animateTo(2),
              icon: const Icon(Icons.add),
              label: const Text('Create New Link / Set'),
            ),
          ],
        ),
      );
    }

    final currentGroup = _selectedSetGroupForManual ?? _setGroups.first;
    final parent = currentGroup.parent;
    final qty = double.tryParse(_manualQtyController.text.trim()) ?? 0.0;
    final isAssembly = !_manualUnpack;

    final proposal = PackagingStockService.calculateMultiItemConversion(
      parent: parent,
      components: currentGroup.components,
      quantity: qty > 0 ? qty : 1.0,
      isAssembly: isAssembly,
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Physical Assembly & Set Conversion',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Assemble component parts into sets/boxes, or unpack master sets back into loose items.',
                    style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () => _showAddLinkModal(targetParent: parent),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Component to this Set'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Select Set / Box Dropdown
          DropdownButtonFormField<PackagingSetGroup>(
            isExpanded: true,
            initialValue: currentGroup,
            decoration: const InputDecoration(
              labelText: 'Select Set or Box to Convert',
              border: OutlineInputBorder(),
              prefixIcon: Icon(Icons.inventory_2_outlined),
            ),
            items: _setGroups.map((group) {
              final isMulti = group.isMultiComponent;
              final tag = isMulti ? '[SET: ${group.componentCount} parts]' : '[BOX: 1:1]';
              return DropdownMenuItem(
                value: group,
                child: Text(
                  '$tag ${group.parent.name} (Stock: ${group.parent.stock.toStringAsFixed(0)} ${group.parent.unit})',
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: (val) {
              if (val == null) return;
              setState(() => _selectedSetGroupForManual = val);
            },
          ),
          const SizedBox(height: 16),

          // Parent Set Overview Card
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF0F172A).withValues(alpha: 0.03),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.grey.shade300),
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.purple.shade50,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.workspaces_outlined, color: Colors.purple, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.purple.shade100,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              currentGroup.isMultiComponent ? 'COMPOSITE SET / ASSEMBLY' : 'BULK BOX',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: Colors.purple.shade900,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              parent.name,
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Current Stock: ${parent.stock.toStringAsFixed(0)} ${parent.unit}  |  Components: ${currentGroup.componentCount} item(s)',
                        style: TextStyle(fontSize: 12, color: Colors.grey.shade700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Conversion Direction Toggle
          SegmentedButton<bool>(
            segments: [
              ButtonSegment<bool>(
                value: false,
                icon: const Icon(Icons.archive_outlined),
                label: Text('🛠️ Assemble Parts ➔ +${qty > 0 ? qty.toStringAsFixed(0) : "1"} Set'),
              ),
              ButtonSegment<bool>(
                value: true,
                icon: const Icon(Icons.unarchive_outlined),
                label: Text('📦 Unpack Set ➔ +Components'),
              ),
            ],
            selected: {_manualUnpack},
            onSelectionChanged: (set) => setState(() => _manualUnpack = set.first),
          ),
          const SizedBox(height: 16),

          // Quantity Input
          Row(
            children: [
              SizedBox(
                width: 220,
                child: TextFormField(
                  controller: _manualQtyController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                  decoration: InputDecoration(
                    labelText: _manualUnpack ? 'Number of Sets to Unpack' : 'Number of Sets to Assemble',
                    border: const OutlineInputBorder(),
                    suffixText: parent.unit,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  proposal.message,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                    color: proposal.hasSufficientStock ? Colors.grey.shade800 : Colors.red.shade700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Components Impact Table / List
          const Text(
            'Component Items & Real-Time Stock Impact:',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),

          Container(
            decoration: BoxDecoration(
              border: Border.all(color: Colors.grey.shade200),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: proposal.componentImpacts.length,
              separatorBuilder: (ctx, i) => const Divider(height: 1),
              itemBuilder: (ctx, i) {
                final impact = proposal.componentImpacts[i];
                final changeColor = impact.quantityChange > 0 ? Colors.green.shade700 : Colors.blue.shade700;
                final changeSign = impact.quantityChange > 0 ? '+' : '';

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              impact.item.name,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'Requires: ${impact.factor.toStringAsFixed(0)} ${impact.item.unit} per 1 ${parent.unit}',
                              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppThemeService().inputFillColor,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'Stock: ${impact.currentStock.toStringAsFixed(0)} ${impact.item.unit}',
                          style: TextStyle(fontSize: 12, color: AppThemeService().primaryTextColor),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: impact.isSufficient ? changeColor.withValues(alpha: 0.1) : Colors.red.shade50,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '$changeSign${impact.quantityChange.toStringAsFixed(0)} ➔ New: ${impact.projectedStock.toStringAsFixed(0)}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: impact.isSufficient ? changeColor : Colors.red.shade700,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 20),

          // Execute Button
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            ),
            onPressed: _isRebalancing || qty <= 0 ? null : _executeManualConversion,
            icon: _isRebalancing
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                  )
                : const Icon(Icons.swap_horiz),
            label: Text(
              _manualUnpack
                  ? 'Confirm Unpack ${qty.toStringAsFixed(0)} ${parent.unit}'
                  : 'Confirm Assemble ${qty.toStringAsFixed(0)} ${parent.unit}',
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // TAB 1: PACKAGING & SET RULES (BOX & ITEM LINKING)
  // ---------------------------------------------------------------------------
  Widget _buildPackagingRulesTab() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        // Helpful Guide Banner
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFFEFF6FF),
            border: Border.all(color: const Color(0xFFBFDBFE)),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Row(
            children: [
              Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF2563EB), size: 20),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  '💡 Quick Guide: Link a Box/Set with its component items (e.g. 1 Box = 8 Packets). When selling loose items, you can unpack a box with 1 click to balance inventory. Linking items does NOT change stock automatically (Safe Linking).',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF1E40AF),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Toolbar
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  ),
                  onPressed: () => _showAddLinkModal(),
                  icon: const Icon(Icons.link, size: 18),
                  label: const Text('+ Link Box with Components'),
                ),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  ),
                  onPressed: _isDetecting ? null : _runAutoDetection,
                  icon: _isDetecting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(Colors.blue),
                          ),
                        )
                      : const Icon(Icons.auto_awesome, size: 18),
                  label: const Text('Auto-Detect Links'),
                ),
              ],
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: const Color(0xFFF1F5F9),
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: Text(
                '${_setGroups.length} Active Linked Box(es) / Sets',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Color(0xFF334155)),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Auto-detection suggestions subpanel if available
        if (_suggestions.isNotEmpty) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.indigo.shade50.withValues(alpha: 0.6),
              border: Border.all(color: Colors.indigo.shade200),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.auto_awesome, color: Colors.indigo, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      'Auto-Detected Suggestions (${_suggestions.length}) - Review & Link',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                    ),
                    const Spacer(),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.indigo,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      ),
                      onPressed: _acceptAllSuggestions,
                      child: const Text('Accept All (Safe Link)'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 130,
                  child: ListView.separated(
                    itemCount: _suggestions.length,
                    separatorBuilder: (context, index) => const Divider(height: 8),
                    itemBuilder: (context, index) {
                      final s = _suggestions[index];
                      return Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Main Box: ${s.parentItem.name}',
                                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Inside: ${s.childItem.name}  ➔  1 BOX = ${s.factor.toStringAsFixed(0)} ${s.childItem.unit}',
                                  style: TextStyle(fontSize: 12, color: Colors.indigo.shade900),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          TextButton(
                            onPressed: () => _acceptSuggestion(s),
                            child: const Text('Link Only'),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],

        // Active Sets & Packaging Rules List
        Expanded(
          child: _setGroups.isEmpty
              ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.hub_outlined, size: 56, color: Colors.grey.shade400),
                      const SizedBox(height: 12),
                      const Text(
                        'No packaging links or sets defined yet.',
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Click "+ Link Box with Components" above to link a box with its component items.',
                        style: TextStyle(color: Colors.grey.shade600, fontSize: 13),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: _setGroups.length,
                  separatorBuilder: (context, index) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final group = _setGroups[index];
                    return _buildSetGroupCard(group);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildSetGroupCard(PackagingSetGroup group) {
    final parent = group.parent;
    final isMulti = group.isMultiComponent;

    return Card(
      elevation: 0.5,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: Colors.grey.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < 650;

            final actionsList = [
              // Quick Convert Actions: Open 1 Box / Pack 1 Box
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD97706),
                  side: const BorderSide(color: Color(0xFFFDE68A)),
                  backgroundColor: const Color(0xFFFFFBEB),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _quickConvertGroup(group, false, 1.0),
                icon: const Icon(Icons.lock_open_rounded, size: 14),
                label: Text(
                  'Unpack 1 ${parent.unit}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF059669),
                  side: const BorderSide(color: Color(0xFFA7F3D0)),
                  backgroundColor: const Color(0xFFECFDF5),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: () => _quickConvertGroup(group, true, 1.0),
                icon: const Icon(Icons.archive_outlined, size: 14),
                label: Text(
                  'Pack 1 ${parent.unit}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
              // Actions: Add Component, Delink Entire Set
              TextButton.icon(
                onPressed: () => _showAddLinkModal(targetParent: parent),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('+ Item', style: TextStyle(fontSize: 11.5)),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  visualDensity: VisualDensity.compact,
                ),
              ),
              IconButton(
                icon: const Icon(Icons.link_off_rounded, color: Colors.red, size: 18),
                tooltip: 'Delink Entire Set (Stock will NOT change)',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
                onPressed: () => _delinkEntireSet(parent),
              ),
            ];

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Set Header Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(7),
                      decoration: BoxDecoration(
                        color: isMulti ? Colors.purple.shade50 : Colors.blue.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(
                        isMulti ? Icons.workspaces_outlined : Icons.inventory_2_outlined,
                        color: isMulti ? Colors.purple : const Color(0xFF2563EB),
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: isMulti ? Colors.purple.shade50 : Colors.blue.shade50,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  isMulti ? 'SET / KIT' : 'BOX',
                                  style: TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.bold,
                                    color: isMulti ? Colors.purple : const Color(0xFF2563EB),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  parent.name,
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Stock: ${parent.stock.toStringAsFixed(0)} ${parent.unit}  |  ${group.componentCount} Linked Item(s)',
                            style: TextStyle(fontSize: 11.5, color: Colors.grey.shade600),
                          ),
                        ],
                      ),
                    ),
                    if (!isNarrow) ...[
                      const SizedBox(width: 8),
                      ...actionsList.map((w) => Padding(padding: const EdgeInsets.only(left: 6), child: w)),
                    ],
                  ],
                ),
                if (isNarrow) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: actionsList,
                  ),
                ],
            const Divider(height: 16),

            // Components List
            Column(
              children: group.components.map((comp) {
                final child = comp.item;
                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppThemeService().inputFillColor,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: AppThemeService().borderColor),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.subdirectory_arrow_right, size: 16, color: Colors.grey),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              child.name,
                              style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(
                              'Stock: ${child.stock.toStringAsFixed(0)} ${child.unit}${child.stock < 0 ? ' ⚠️ (Deficit)' : ''}',
                              style: TextStyle(
                                fontSize: 11,
                                color: child.stock < 0 ? Colors.red : Colors.grey.shade600,
                                fontWeight: child.stock < 0 ? FontWeight.bold : FontWeight.normal,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Text(
                          '1 ${parent.unit} = ${comp.factor.toStringAsFixed(0)} ${child.unit}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        icon: const Icon(Icons.link_off, color: Colors.red, size: 18),
                        tooltip: 'Delink this component (Stock will NOT change)',
                        onPressed: () => _delinkComponent(parent, child),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        );
      },
    ),
  ),
);
}

  // ---------------------------------------------------------------------------
  // EXPLICIT LINK MODAL (INTUITIVE BILINGUAL BOX & ITEMS LINKING)
  // ---------------------------------------------------------------------------
  void _showAddLinkModal({ItemModel? targetParent}) {
    ItemModel? selectedParent = targetParent;
    final List<_ComponentRow> componentRows = [
      _ComponentRow(TextEditingController(text: '8')),
    ];

    // stockMode: 'link_only', 'open_box', 'pack_box'
    String stockMode = 'link_only';
    final TextEditingController adjustQtyCtrl = TextEditingController(text: '1');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final modalWidth = MediaQuery.of(context).size.width;
          final isNarrowModal = modalWidth < 620;
          final parentUnit = selectedParent?.unit ?? 'BOX';
          final qtyToAdjust = double.tryParse(adjustQtyCtrl.text.trim()) ?? 1.0;

          return AlertDialog(
            insetPadding: EdgeInsets.symmetric(horizontal: isNarrowModal ? 8 : 24, vertical: 16),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.hub_outlined, color: Color(0xFF2563EB), size: 22),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    targetParent == null
                        ? 'Link Box with Component Items'
                        : 'Add Components to "${targetParent.name}"',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: isNarrowModal ? 14.5 : 16),
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: isNarrowModal ? (modalWidth * 0.95) : 600,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Subtitle Note
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFEFF6FF),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBFDBFE)),
                      ),
                      child: const Row(
                        children: [
                          Icon(Icons.lightbulb_outline_rounded, color: Color(0xFF2563EB), size: 18),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '💡 Quick Guide: Select 1 Parent Box item and specify the component items inside (e.g. 1 Box = 8 Packets). Saving a link keeps current inventory untouched.',
                              style: TextStyle(fontSize: 12, color: Color(0xFF1E40AF), fontWeight: FontWeight.w500),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Parent Item Autocomplete
                    if (targetParent == null) ...[
                      const Text(
                        '1. Select Parent Box or Set Item',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Example: WELDING ROD "MANGLAM" NO 10 (8pkt) BOX',
                        style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
                      ),
                      const SizedBox(height: 6),
                      Autocomplete<ItemModel>(
                        displayStringForOption: (item) => '${item.name} (${item.unit})',
                        optionsBuilder: (tv) => _items.where(
                          (it) => it.name.toLowerCase().contains(tv.text.toLowerCase()),
                        ).take(15),
                        onSelected: (item) => setModalState(() => selectedParent = item),
                        fieldViewBuilder: (c, ctrl, fn, _) => TextFormField(
                          controller: ctrl,
                          focusNode: fn,
                          decoration: InputDecoration(
                            hintText: 'Search Parent Box item (e.g. BOX, SET)...',
                            border: const OutlineInputBorder(),
                            prefixIcon: const Icon(Icons.inventory_2_outlined, color: Color(0xFF2563EB)),
                            isDense: true,
                            suffixIcon: selectedParent != null
                                ? Container(
                                    margin: const EdgeInsets.all(6),
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFECFDF5),
                                      borderRadius: BorderRadius.circular(4),
                                      border: Border.all(color: const Color(0xFFA7F3D0)),
                                    ),
                                    child: Text(
                                      'Stock: ${selectedParent!.stock.toStringAsFixed(0)} ${selectedParent!.unit}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF059669)),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],

                    // Component Items Header
                    Row(
                      children: [
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '2. Component Items Inside',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                            ),
                            SizedBox(height: 2),
                            Text(
                              'Example: WELDING ROD "MANGLAM" NO 10 (Pkt)',
                              style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                            ),
                          ],
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            setModalState(() {
                              componentRows.add(_ComponentRow(TextEditingController(text: '1')));
                            });
                          },
                          icon: const Icon(Icons.add_circle_outline, size: 16),
                          label: Text(isNarrowModal ? '+ Add' : '+ Add Another Component'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),

                    // Dynamic Component Rows
                    ...List.generate(componentRows.length, (idx) {
                      final row = componentRows[idx];
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF8FAFC),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFE2E8F0)),
                        ),
                        child: isNarrowModal
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Autocomplete<ItemModel>(
                                          displayStringForOption: (it) => '${it.name} (${it.unit})',
                                          optionsBuilder: (tv) => _items.where(
                                            (it) =>
                                                it.id != selectedParent?.id &&
                                                it.name.toLowerCase().contains(tv.text.toLowerCase()),
                                          ).take(15),
                                          onSelected: (it) => setModalState(() {
                                            row.item = it;
                                          }),
                                          fieldViewBuilder: (c, ctrl, fn, _) => TextFormField(
                                            controller: ctrl,
                                            focusNode: fn,
                                            decoration: InputDecoration(
                                              labelText: componentRows.length > 1
                                                  ? 'Component Item ${idx + 1}'
                                                  : 'Component Item',
                                              hintText: 'Search component item (Pkt/Pcs)...',
                                              border: const OutlineInputBorder(),
                                              isDense: true,
                                              prefixIcon: const Icon(Icons.subdirectory_arrow_right, size: 18),
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (componentRows.length > 1) ...[
                                        const SizedBox(width: 6),
                                        IconButton(
                                          icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                                          padding: EdgeInsets.zero,
                                          constraints: const BoxConstraints(),
                                          onPressed: () {
                                            setModalState(() {
                                              componentRows.removeAt(idx);
                                            });
                                          },
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  TextFormField(
                                    controller: row.factorCtrl,
                                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                    decoration: InputDecoration(
                                      labelText: 'Units per $parentUnit',
                                      hintText: 'e.g. 8',
                                      border: const OutlineInputBorder(),
                                      isDense: true,
                                    ),
                                    onChanged: (_) => setModalState(() {}),
                                  ),
                                ],
                              )
                            : Row(
                                children: [
                                  Expanded(
                                    flex: 5,
                                    child: Autocomplete<ItemModel>(
                                      displayStringForOption: (it) => '${it.name} (${it.unit})',
                                      optionsBuilder: (tv) => _items.where(
                                        (it) =>
                                            it.id != selectedParent?.id &&
                                            it.name.toLowerCase().contains(tv.text.toLowerCase()),
                                      ).take(15),
                                      onSelected: (it) => setModalState(() {
                                        row.item = it;
                                      }),
                                      fieldViewBuilder: (c, ctrl, fn, _) => TextFormField(
                                        controller: ctrl,
                                        focusNode: fn,
                                        decoration: InputDecoration(
                                          labelText: componentRows.length > 1
                                              ? 'Component Item ${idx + 1}'
                                              : 'Component Item',
                                          hintText: 'Search component item (Pkt/Pcs)...',
                                          border: const OutlineInputBorder(),
                                          isDense: true,
                                          prefixIcon: const Icon(Icons.subdirectory_arrow_right, size: 18),
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  SizedBox(
                                    width: 130,
                                    child: TextFormField(
                                      controller: row.factorCtrl,
                                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                      decoration: InputDecoration(
                                        labelText: 'Units per $parentUnit',
                                        hintText: 'e.g. 8',
                                        border: const OutlineInputBorder(),
                                        isDense: true,
                                      ),
                                      onChanged: (_) => setModalState(() {}),
                                    ),
                                  ),
                                  if (componentRows.length > 1) ...[
                                    const SizedBox(width: 6),
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, color: Colors.red, size: 20),
                                      onPressed: () {
                                        setModalState(() {
                                          componentRows.removeAt(idx);
                                        });
                                      },
                                    ),
                                  ],
                                ],
                              ),
                      );
                    }),
                    const SizedBox(height: 10),

                    // Live Formula Preview Card
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0FDF4),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFBBF7D0)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.sync_alt_rounded, color: Color(0xFF16A34A), size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Link Formula:',
                                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF15803D)),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  selectedParent != null && componentRows.any((r) => r.item != null)
                                      ? '1 ${selectedParent!.unit} (${selectedParent!.name}) = ${componentRows.where((r) => r.item != null).map((r) => '${r.factorCtrl.text.trim()} ${r.item!.unit} (${r.item!.name})').join(' + ')}'
                                      : '1 $parentUnit = [Component Quantity]',
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold, color: Color(0xFF166534)),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // Stock Action choice
                    const Text(
                      '3. Stock Conversion on Save',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF0F172A)),
                    ),
                    const SizedBox(height: 6),

                    // Option 1: Just Link (Safe, default)
                    InkWell(
                      onTap: () => setModalState(() => stockMode = 'link_only'),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: stockMode == 'link_only' ? const Color(0xFFEFF6FF) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: stockMode == 'link_only' ? const Color(0xFF2563EB) : const Color(0xFFE2E8F0),
                            width: stockMode == 'link_only' ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              stockMode == 'link_only' ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: stockMode == 'link_only' ? const Color(0xFF2563EB) : const Color(0xFF94A3B8),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '🔒 Save Link Only (Recommended)',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                  ),
                                  Text(
                                    'Do not change physical stock now. Only create and remember the relationship.',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Option 2: Open Box Now
                    InkWell(
                      onTap: () => setModalState(() => stockMode = 'open_box'),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: stockMode == 'open_box' ? const Color(0xFFFFFBEB) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: stockMode == 'open_box' ? const Color(0xFFD97706) : const Color(0xFFE2E8F0),
                            width: stockMode == 'open_box' ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              stockMode == 'open_box' ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: stockMode == 'open_box' ? const Color(0xFFD97706) : const Color(0xFF94A3B8),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '⚡ Unpack Box Now (Deduct Box ➔ Add Loose Stock)',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                  ),
                                  Text(
                                    'Reduce parent box stock and increment loose component quantities.',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Option 3: Pack Box Now
                    InkWell(
                      onTap: () => setModalState(() => stockMode = 'pack_box'),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: stockMode == 'pack_box' ? const Color(0xFFECFDF5) : Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: stockMode == 'pack_box' ? const Color(0xFF059669) : const Color(0xFFE2E8F0),
                            width: stockMode == 'pack_box' ? 1.5 : 1,
                          ),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              stockMode == 'pack_box' ? Icons.radio_button_checked : Icons.radio_button_off,
                              color: stockMode == 'pack_box' ? const Color(0xFF059669) : const Color(0xFF94A3B8),
                              size: 18,
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '📦 Pack Box Now (Deduct Loose Items ➔ Make Box)',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5),
                                  ),
                                  Text(
                                    'Reduce loose component quantities and increment parent box stock.',
                                    style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Quantity input when open_box or pack_box is selected
                    if (stockMode != 'link_only') ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF1F5F9),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: const Color(0xFFCBD5E1)),
                        ),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 140,
                              child: TextFormField(
                                controller: adjustQtyCtrl,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                decoration: InputDecoration(
                                  labelText: 'Quantity ($parentUnit)',
                                  border: const OutlineInputBorder(),
                                  isDense: true,
                                ),
                                onChanged: (_) => setModalState(() {}),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                stockMode == 'open_box'
                                    ? '-$qtyToAdjust $parentUnit will be unpacked into component stock.'
                                    : '+$qtyToAdjust $parentUnit will be assembled from components.',
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: stockMode == 'link_only'
                      ? const Color(0xFF2563EB)
                      : stockMode == 'open_box'
                          ? Colors.amber.shade800
                          : const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: () async {
                  if (selectedParent == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please select a Parent / Box item.')),
                    );
                    return;
                  }

                  final validComponents = <(ItemModel, double)>[];
                  for (final row in componentRows) {
                    final item = row.item;
                    final factor = double.tryParse(row.factorCtrl.text.trim()) ?? 0.0;
                    if (item != null && factor > 0) {
                      validComponents.add((item, factor));
                    }
                  }

                  if (validComponents.isEmpty) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Please select at least 1 valid component item and quantity.')),
                    );
                    return;
                  }

                  Navigator.pop(ctx);
                  setState(() => _isRebalancing = true);

                  final adjustStockNow = stockMode != 'link_only';
                  final isAssembly = stockMode == 'pack_box';

                  final res = await _packagingService.linkComponentsWithOptionalAdjustment(
                    parent: selectedParent!,
                    components: validComponents,
                    adjustStockNow: adjustStockNow,
                    isAssembly: isAssembly,
                    quantityToAdjust: qtyToAdjust,
                  );

                  setState(() {
                    _isRebalancing = false;
                    if (res != null) {
                      _statusBanner = res.message;
                      _bannerIsSuccess = res.success;
                    } else {
                      _statusBanner =
                          'Successfully linked ${validComponents.length} item(s) to "${selectedParent!.name}". Stock was untouched.';
                      _bannerIsSuccess = true;
                    }
                  });

                  await _loadData();
                },
                child: Text(
                  stockMode == 'link_only'
                      ? '💾 Save Link Only'
                      : stockMode == 'open_box'
                          ? '⚡ Save & Unpack Box'
                          : '📦 Save & Pack Box',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

