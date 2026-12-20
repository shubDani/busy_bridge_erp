import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../models/models.dart';
import '../../services/supabase_service.dart';
import '../../services/auth_security_service.dart';
import '../../utils/utils.dart';

class _KioskItem {
  final ItemModel item;
  double qty;
  String unit; // PCS, KG, GRAMS, FEET, MTR, SET
  final TextEditingController controller;

  _KioskItem({
    required this.item,
    this.qty = 1.0,
    String? unit,
  })  : unit = UnitHelper.normalize(unit ?? item.unit),
        controller = TextEditingController(text: UnitHelper.formatQty(qty));

  bool get isConverted =>
      UnitHelper.canConvert(unit, item.unit) &&
      UnitHelper.normalize(unit) != UnitHelper.normalize(item.unit);

  UnitConversionResult get conversionResult =>
      UnitHelper.convert(qty: qty, fromUnit: unit, toUnit: item.unit);

  void updateQty(double newQty) {
    qty = newQty < 0 ? 0 : newQty;
    controller.text = UnitHelper.formatQty(qty);
  }

  void dispose() {
    controller.dispose();
  }
}

class KioskScannerScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;
  const KioskScannerScreen({super.key, this.onNavigate});
  @override
  State<KioskScannerScreen> createState() => _KioskScannerScreenState();
}

class _KioskScannerScreenState extends State<KioskScannerScreen> {
  final FocusNode _scannerNode = FocusNode();
  final TextEditingController _scanCtrl = TextEditingController();
  final SupabaseService _dbService = SupabaseService();
  final Map<String, _KioskItem> _queue = {};
  List<ItemModel> _itemsCache = [];
  String _banner = 'Terminal Ready. Scan or Type an item...';
  Color _bannerColor = const Color(0xFF0F172A);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scannerNode.requestFocus());
  }

  @override
  void dispose() {
    for (final item in _queue.values) {
      item.dispose();
    }
    _scannerNode.dispose();
    _scanCtrl.dispose();
    super.dispose();
  }

  ItemModel? _resolveItem(String raw) {
    final query = raw.trim();
    if (query.isEmpty) return null;

    // 1. Direct ID exact match (from 1D barcode scan)
    for (final item in _itemsCache) {
      if (item.id == query) return item;
    }

    // 2. Direct Alias exact match (case-insensitive SKU)
    for (final item in _itemsCache) {
      if (item.alias.isNotEmpty && item.alias.toLowerCase() == query.toLowerCase()) {
        return item;
      }
    }

    // 3. Direct Name exact match (case-insensitive)
    for (final item in _itemsCache) {
      if (item.name.toLowerCase() == query.toLowerCase()) {
        return item;
      }
    }

    // 4. Composite QR code format: "NAME | CODE"
    if (query.contains('|')) {
      final namePart = query.split('|').first.trim();
      if (namePart.isNotEmpty) {
        for (final item in _itemsCache) {
          if (item.name.toLowerCase() == namePart.toLowerCase()) {
            return item;
          }
        }
        final byNameMatches = SearchHelper.filter(_itemsCache, namePart);
        if (byNameMatches.isNotEmpty) return byNameMatches.first;
      }
    }

    // 5. General Search (tokens match on name, alias, group, id, code)
    final matches = SearchHelper.filter(_itemsCache, query);
    if (matches.isNotEmpty) return matches.first;

    return null;
  }

  void _handleCode(String raw) {
    if (raw.trim().isEmpty) return;
    final match = _resolveItem(raw);
    if (match != null) {
      setState(() {
        if (_queue.containsKey(match.id)) {
          final entry = _queue[match.id]!;
          entry.updateQty(entry.qty + 1.0);
          _banner = "Scanned: '${match.name}' (${UnitHelper.formatQty(entry.qty)} ${entry.unit})";
        } else {
          final newEntry = _KioskItem(
            item: match,
            qty: 1.0,
            unit: match.unit,
          );
          _queue[match.id] = newEntry;
          _banner = "Scanned: '${match.name}' (1 ${newEntry.unit})";
        }
        _bannerColor = const Color(0xFF2563EB);
      });
    } else {
      setState(() {
        _banner = "Unrecognized Barcode: '$raw'";
        _bannerColor = Colors.red;
      });
    }
    _scanCtrl.clear();
    _scannerNode.requestFocus();
  }

  void _removeQueueItem(String itemId) {
    setState(() {
      final entry = _queue.remove(itemId);
      entry?.dispose();
    });
  }

  void _clearQueue() {
    setState(() {
      for (final item in _queue.values) {
        item.dispose();
      }
      _queue.clear();
    });
  }

  String _getQueueUnitSummary() {
    final Map<String, double> unitTotals = {};
    final List<String> conversionNotes = [];
    for (final entry in _queue.values) {
      if (entry.qty > 0) {
        unitTotals[entry.unit] = (unitTotals[entry.unit] ?? 0.0) + entry.qty;
        if (entry.isConverted) {
          conversionNotes.add(
            '${UnitHelper.formatQty(entry.qty)} ${entry.unit} ➔ ${UnitHelper.formatQty(entry.conversionResult.convertedQty)} ${entry.conversionResult.targetUnit}',
          );
        }
      }
    }
    if (unitTotals.isEmpty) return '0 items';
    final baseSummary = unitTotals.entries
        .map((e) => '${UnitHelper.formatQty(e.value)} ${e.key}')
        .join(', ');
    if (conversionNotes.isNotEmpty) {
      return '$baseSummary (Converted: ${conversionNotes.join('; ')})';
    }
    return baseSummary;
  }

  void _runBatchAction(String mode) async {
    final validEntries = _queue.values.where((e) => e.qty > 0).toList();
    if (validEntries.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter valid quantities (> 0) to process.')),
      );
      return;
    }

    final summary = _getQueueUnitSummary();

    // 1. Staff (View-Only) cannot modify stock
    if (AuthSecurityService().isStaff) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('🔒 Stock modifications are disabled for Staff (view-only mode). Switch to Warehouse Staff or Admin mode.'),
        ),
      );
      return;
    }

    // 2. Warehouse Staff requires Admin PIN approval
    if (!AuthSecurityService().isAdmin) {
      final modeName = mode == 'add'
          ? 'Stock In (+)'
          : (mode == 'remove' ? 'Stock Out (-)' : 'Exact Overwrite');
      final authorized = await AuthSecurityService().requestAdminApproval(
        context,
        actionTitle: 'Authorize $modeName',
        actionReason: 'Warehouse staff is executing $modeName for: $summary',
      );
      if (!authorized) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('⚠️ Stock change cancelled: Admin authorization was not provided.'),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
    }

    final batchList = validEntries
        .map((e) => StockBatchItem(item: e.item, quantity: e.qty, unit: e.unit))
        .toList();

    AppOverlay.showLoader(context, "Processing Batch Scan Queue ($summary)...");
    await _dbService.processBatchStock(batchList, mode);

    if (mounted) {
      AppOverlay.hideLoader(context);
      setState(() {
        if (mode == 'add') {
          _banner = '✅ Stock In Complete: Added $summary';
          _bannerColor = Colors.green;
        } else if (mode == 'remove') {
          _banner = '✅ Stock Out Complete: Dispatched $summary';
          _bannerColor = const Color(0xFFDC2626);
        } else {
          _banner = '✅ Overwrite Complete: Set exact count to $summary';
          _bannerColor = Colors.purple;
        }
        _clearQueue();
      });
      _scannerNode.requestFocus();
    }
  }

  void _openCameraScanner() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.black,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) {
        bool detected = false;
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.75,
          child: Column(
            children: [
              AppBar(
                backgroundColor: Colors.black,
                foregroundColor: Colors.white,
                title: const Text('Point at Barcode or QR Code'),
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(ctx),
                ),
              ),
              Expanded(
                child: ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
                  child: MobileScanner(
                    onDetect: (capture) {
                      if (detected) return;
                      final List<Barcode> barcodes = capture.barcodes;
                      for (final barcode in barcodes) {
                        final val = barcode.rawValue;
                        if (val != null && val.trim().isNotEmpty) {
                          detected = true;
                          Navigator.pop(ctx);
                          _handleCode(val.trim());
                          break;
                        }
                      }
                    },
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.all(16),
                color: Colors.black,
                child: const Text(
                  'Align the barcode inside the camera frame',
                  style: TextStyle(color: Colors.white70, fontSize: 13),
                  textAlign: TextAlign.center,
                ),
              )
            ],
          ),
        );
      },
    );
  }

  Widget _buildQuickAddButton(String label, double addAmount, _KioskItem entry) {
    return InkWell(
      onTap: () {
        setState(() {
          entry.updateQty(entry.qty + addAmount);
        });
      },
      borderRadius: BorderRadius.circular(4),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        margin: const EdgeInsets.symmetric(horizontal: 2),
        decoration: BoxDecoration(
          color: const Color(0xFFF1F5F9),
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: const Color(0xFFCBD5E1)),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF334155)),
        ),
      ),
    );
  }

  Widget _buildUnitDropdown(_KioskItem entry, {bool isDense = true}) {
    final options = {...UnitHelper.standardUnits, entry.item.unit, entry.unit}.toList();
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF94A3B8)),
      ),
      child: DropdownButton<String>(
        value: entry.unit,
        underline: const SizedBox.shrink(),
        isDense: isDense,
        items: options.map((u) {
          return DropdownMenuItem(
            value: u,
            child: Text(
              u,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF1E293B)),
            ),
          );
        }).toList(),
        onChanged: (newUnit) {
          if (newUnit != null) {
            setState(() {
              entry.unit = newUnit;
            });
          }
        },
      ),
    );
  }

  Widget _buildSummaryBadges() {
    final Map<String, double> unitTotals = {};
    for (final entry in _queue.values) {
      if (entry.qty > 0) {
        unitTotals[entry.unit] = (unitTotals[entry.unit] ?? 0.0) + entry.qty;
      }
    }
    if (unitTotals.isEmpty) return const SizedBox.shrink();

    final hasConversions = _queue.values.any((e) => e.qty > 0 && e.isConverted);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF0F172A),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                '${_queue.length} ${_queue.length == 1 ? "Item" : "Items"} in Queue:',
                style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(width: 8),
            ...unitTotals.entries.map((e) {
              Color bg;
              switch (e.key) {
                case 'KG':
                  bg = Colors.amber[800]!;
                  break;
                case 'GRAMS':
                  bg = Colors.orange[700]!;
                  break;
                case 'FEET':
                  bg = const Color(0xFF0D9488);
                  break;
                case 'MTR':
                  bg = const Color(0xFF6366F1);
                  break;
                case 'SET':
                  bg = const Color(0xFF8B5CF6);
                  break;
                case 'PCS':
                default:
                  bg = const Color(0xFF2563EB);
                  break;
              }
              return Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${UnitHelper.formatQty(e.value)} ${e.key}',
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              );
            }),
            if (hasConversions) ...[
              Container(
                margin: const EdgeInsets.only(left: 4),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: const Color(0xFFF59E0B),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.sync_alt, size: 13, color: Colors.white),
                    SizedBox(width: 4),
                    Text(
                      'Auto Unit Conversion Active',
                      style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentWidth = constraints.maxWidth;
        final isMobile = ResponsiveLayout.isMobile(context) || contentWidth < 650;
        final useCardList = isMobile || contentWidth < 780;
        final double btnPadding = isMobile ? 12.0 : 18.0;
        final double primaryBtnFontSize = isMobile ? 14.0 : 18.0;
        final double secondaryBtnFontSize = isMobile ? 12.0 : 14.0;

        return StreamBuilder<List<ItemModel>>(
          stream: _dbService.itemsStream,
          builder: (context, snapshot) {
            _itemsCache = snapshot.data ?? [];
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
                    AppBrandLogo.emblem(size: isMobile ? 26 : 30),
                    const SizedBox(width: 10),
                    Text(
                      contentWidth < 780 ? 'Kiosk Scanner' : 'Fast Kiosk Scanner (Intake / Dispatch)',
                      style: TextStyle(fontSize: (contentWidth < 780) ? 17 : 19, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
            actions: [
              ValueListenableBuilder<UserRole>(
                valueListenable: AuthSecurityService().roleNotifier,
                builder: (context, role, _) {
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      onTap: () => AuthSecurityService().showRoleSwitcherDialog(context),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: role.color.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: role.color.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(role.icon, size: 14, color: role.color),
                            const SizedBox(width: 5),
                            Text(
                              role.shortName,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: role.color,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
              IconButton(
                icon: const Icon(Icons.camera_alt, color: Color(0xFF2563EB)),
                tooltip: 'Scan using Camera',
                onPressed: _openCameraScanner,
              ),
              const SizedBox(width: 8),
            ],
          ),
          body: Padding(
            padding: EdgeInsets.all(isMobile ? 10.0 : 18.0),
            child: Column(
              children: [
                // BANNER
                Text(
                  _banner,
                  style: TextStyle(
                    fontSize: isMobile ? 15 : 18,
                    fontWeight: FontWeight.bold,
                    color: _bannerColor,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),

                // SMART SEARCH DROPDOWN + CAMERA BUTTON
                Row(
                  children: [
                    Expanded(
                      child: SmartSearchDropdown(
                        allItems: _itemsCache,
                        controller: _scanCtrl,
                        focusNode: _scannerNode,
                        hintText: isMobile
                            ? 'Scan barcode or type name...'
                            : 'Laser Scan Barcode or Type Name to Search...',
                        icon: Icons.qr_code_scanner,
                        onSelected: (item) {
                          _handleCode(item.name);
                        },
                        onSubmitted: _handleCode,
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(backgroundColor: const Color(0xFF2563EB)),
                      icon: const Icon(Icons.camera_alt, color: Colors.white),
                      tooltip: 'Use Camera',
                      onPressed: _openCameraScanner,
                    ),
                  ],
                ),

                const SizedBox(height: 10),

                // SCANNED QUEUE
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(color: const Color(0xFFCBD5E1)),
                      borderRadius: BorderRadius.circular(6),
                      color: Colors.white,
                    ),
                    child: _queue.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.qr_code_2, size: 50, color: Colors.grey[400]),
                                const SizedBox(height: 8),
                                const Text(
                                  'Queue empty. Scan barcode or search items to begin intake/dispatch.',
                                  style: TextStyle(color: Colors.grey),
                                ),
                              ],
                            ),
                          )
                        : useCardList
                            // Mobile & Compact clean card-like list
                            ? ListView.separated(
                                itemCount: _queue.length,
                                separatorBuilder: (_, _) => const Divider(height: 1, color: Color(0xFFE2E8F0)),
                                itemBuilder: (ctx, index) {
                                  final entry = _queue.values.elementAt(index);
                                  return Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Text(
                                                entry.item.name,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                            ),
                                            IconButton(
                                              visualDensity: VisualDensity.compact,
                                              padding: EdgeInsets.zero,
                                              constraints: const BoxConstraints(),
                                              icon: const Icon(Icons.close, color: Colors.red, size: 20),
                                              tooltip: 'Remove',
                                              onPressed: () => _removeQueueItem(entry.item.id),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Group: ${entry.item.group.isNotEmpty ? entry.item.group : "General"} | DB Stock: ${UnitHelper.formatQty(entry.item.stock)} ${UnitHelper.normalize(entry.item.unit)}',
                                          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                                        ),
                                        if (entry.isConverted) ...[
                                          const SizedBox(height: 4),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFFEF3C7),
                                              borderRadius: BorderRadius.circular(4),
                                              border: Border.all(color: const Color(0xFFF59E0B)),
                                            ),
                                            child: Text(
                                              '⇄ Auto-converts: ${entry.conversionResult.explanation}',
                                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                                            ),
                                          ),
                                        ],
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            _buildUnitDropdown(entry, isDense: true),
                                            const SizedBox(width: 8),
                                            IconButton(
                                              visualDensity: VisualDensity.compact,
                                              icon: const Icon(Icons.remove_circle_outline, size: 22, color: Color(0xFF64748B)),
                                              onPressed: () {
                                                setState(() {
                                                  if (entry.qty > 1) {
                                                    entry.updateQty(entry.qty - 1);
                                                  } else {
                                                    _removeQueueItem(entry.item.id);
                                                  }
                                                });
                                              },
                                            ),
                                            SizedBox(
                                              width: 60,
                                              child: TextField(
                                                controller: entry.controller,
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                                                decoration: const InputDecoration(
                                                  isDense: true,
                                                  contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                                                  border: OutlineInputBorder(),
                                                ),
                                                onChanged: (v) {
                                                  entry.qty = UnitHelper.parseQty(v, fallback: 0.0);
                                                  setState(() {});
                                                },
                                              ),
                                            ),
                                            IconButton(
                                              visualDensity: VisualDensity.compact,
                                              icon: const Icon(Icons.add_circle_outline, size: 22, color: Color(0xFF2563EB)),
                                              onPressed: () {
                                                setState(() {
                                                  entry.updateQty(entry.qty + 1);
                                                });
                                              },
                                            ),
                                            const SizedBox(width: 4),
                                            _buildQuickAddButton('+5', 5, entry),
                                            _buildQuickAddButton('+10', 10, entry),
                                          ],
                                        ),
                                      ],
                                    ),
                                  );
                                },
                              )
                            // Desktop/Tablet table view
                            : SingleChildScrollView(
                                scrollDirection: Axis.vertical,
                                child: SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: DataTable(
                                    columnSpacing: 16,
                                    columns: const [
                                      DataColumn(label: Text('Scanned Item Identity')),
                                      DataColumn(label: Text('Intake/Dispatch Unit')),
                                      DataColumn(label: Text('Quantity & Fast Intake Controls')),
                                    ],
                                    rows: _queue.values.map((entry) => DataRow(cells: [
                                      DataCell(
                                        Padding(
                                          padding: const EdgeInsets.symmetric(vertical: 4),
                                          child: Column(
                                            mainAxisAlignment: MainAxisAlignment.center,
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.item.name,
                                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                'Group: ${entry.item.group.isNotEmpty ? entry.item.group : "General"} | DB Stock: ${UnitHelper.formatQty(entry.item.stock)} ${UnitHelper.normalize(entry.item.unit)}',
                                                style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                                              ),
                                              if (entry.isConverted) ...[
                                                const SizedBox(height: 4),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFFEF3C7),
                                                    borderRadius: BorderRadius.circular(5),
                                                    border: Border.all(color: const Color(0xFFF59E0B)),
                                                  ),
                                                  child: Row(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      const Icon(Icons.sync_alt_rounded, size: 13, color: Color(0xFFB45309)),
                                                      const SizedBox(width: 4),
                                                      Text(
                                                        'Auto-converts: ${entry.conversionResult.explanation} for DB',
                                                        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF92400E)),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ),
                                      DataCell(
                                        _buildUnitDropdown(entry, isDense: false),
                                      ),
                                      DataCell(
                                        Row(
                                          children: [
                                            IconButton(
                                              icon: const Icon(Icons.remove_circle_outline, color: Color(0xFF64748B), size: 22),
                                              tooltip: 'Decrease 1',
                                              onPressed: () {
                                                setState(() {
                                                  if (entry.qty > 1) {
                                                    entry.updateQty(entry.qty - 1);
                                                  } else {
                                                    _removeQueueItem(entry.item.id);
                                                  }
                                                });
                                              },
                                            ),
                                            SizedBox(
                                              width: 72,
                                              child: TextField(
                                                controller: entry.controller,
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*'))],
                                                textAlign: TextAlign.center,
                                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                                                decoration: InputDecoration(
                                                  isDense: true,
                                                  contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                                ),
                                                onChanged: (val) {
                                                  entry.qty = UnitHelper.parseQty(val, fallback: 0.0);
                                                  setState(() {});
                                                },
                                              ),
                                            ),
                                            IconButton(
                                              icon: const Icon(Icons.add_circle_outline, color: Color(0xFF2563EB), size: 22),
                                              tooltip: 'Increase 1',
                                              onPressed: () {
                                                setState(() {
                                                  entry.updateQty(entry.qty + 1);
                                                });
                                              },
                                            ),
                                            const SizedBox(width: 6),
                                            _buildQuickAddButton('+5', 5, entry),
                                            _buildQuickAddButton('+10', 10, entry),
                                            _buildQuickAddButton('+50', 50, entry),
                                            _buildQuickAddButton('+100', 100, entry),
                                            const SizedBox(width: 8),
                                            IconButton(
                                              icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                                              tooltip: 'Remove',
                                              onPressed: () => _removeQueueItem(entry.item.id),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ])).toList(),
                                  ),
                                ),
                              ),
                  ),
                ),

                const SizedBox(height: 8),

                // SUMMARY BADGES (PCS, KG, GRAMS, FEET, MTR, SET)
                if (_queue.isNotEmpty) _buildSummaryBadges(),

                // PRIMARY ACTION BUTTONS
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: btnPadding, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _queue.isEmpty ? null : () => _runBatchAction('add'),
                        child: Text(
                          isMobile ? '📥 IN (+)' : '📥 STOCK IN ALL (+)',
                          style: TextStyle(fontSize: primaryBtnFontSize, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: btnPadding, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _queue.isEmpty ? null : () => _runBatchAction('remove'),
                        child: Text(
                          isMobile ? '📤 OUT (-)' : '📤 STOCK OUT ALL (-)',
                          style: TextStyle(fontSize: primaryBtnFontSize, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 8),

                // SECONDARY ACTION BUTTONS
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.purple,
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: isMobile ? 10 : 14, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _queue.isEmpty ? null : () => _runBatchAction('overwrite'),
                        child: Text(
                          isMobile ? '🔄 OVERWRITE' : '🔄 EXACT COUNT OVERWRITE',
                          style: TextStyle(fontSize: secondaryBtnFontSize),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.grey[700],
                          foregroundColor: Colors.white,
                          padding: EdgeInsets.symmetric(vertical: isMobile ? 10 : 14, horizontal: 8),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                        ),
                        onPressed: _queue.isEmpty ? null : _clearQueue,
                        child: Text(
                          isMobile ? '🗑️ CLEAR' : '🗑️ CLEAR PENDING SCANS',
                          style: TextStyle(fontSize: secondaryBtnFontSize),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
      },
    );
  }
}