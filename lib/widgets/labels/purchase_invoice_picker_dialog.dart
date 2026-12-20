import 'dart:async';
import 'package:flutter/material.dart';
import '../../services/purchase_invoice_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/utils.dart';
import 'purchase_item_customizer_dialog.dart';

/// Dialog allowing the user to search purchase invoices by Invoice No or Party Name,
/// filter by supplier to show all bills of that supplier, and multi-select invoices
/// across single or multiple suppliers to import items into Label Maker.
class PurchaseInvoicePickerDialog extends StatefulWidget {
  final String? initialSupplierFilter;
  const PurchaseInvoicePickerDialog({super.key, this.initialSupplierFilter});

  @override
  State<PurchaseInvoicePickerDialog> createState() => _PurchaseInvoicePickerDialogState();
}

class _PurchaseInvoicePickerDialogState extends State<PurchaseInvoicePickerDialog> {
  final TextEditingController _searchCtrl = TextEditingController();
  final PurchaseInvoiceService _service = PurchaseInvoiceService();

  List<PurchaseInvoiceHeader> _invoices = [];
  final Set<String> _selectedKeys = {};
  String? _supplierFilter;
  bool _isLoading = true;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    if (widget.initialSupplierFilter != null && widget.initialSupplierFilter!.isNotEmpty) {
      _supplierFilter = widget.initialSupplierFilter;
      _searchCtrl.text = widget.initialSupplierFilter!;
      _loadInvoices(query: widget.initialSupplierFilter!);
    } else {
      _loadInvoices();
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadInvoices({String query = ''}) async {
    setState(() => _isLoading = true);
    try {
      final results = await _service.searchPurchaseInvoices(query: query);
      if (mounted) {
        setState(() {
          _invoices = results;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      _loadInvoices(query: val);
    });
  }

  void _toggleInvoice(PurchaseInvoiceHeader inv) {
    setState(() {
      if (_selectedKeys.contains(inv.uniqueKey)) {
        _selectedKeys.remove(inv.uniqueKey);
      } else {
        _selectedKeys.add(inv.uniqueKey);
      }
    });
  }

  List<PurchaseInvoiceHeader> get _displayedInvoices {
    if (_supplierFilter == null || _supplierFilter!.isEmpty || _supplierFilter == 'All Suppliers') {
      return _invoices;
    }
    return _invoices
        .where((inv) => inv.partyName.toLowerCase() == _supplierFilter!.toLowerCase())
        .toList();
  }

  List<String> get _availableSuppliers {
    final set = _invoices.map((e) => e.partyName).where((s) => s.isNotEmpty).toSet().toList();
    set.sort();
    return set;
  }

  void _selectAll() {
    final displayed = _displayedInvoices;
    setState(() {
      final allDisplayedSelected = displayed.every((e) => _selectedKeys.contains(e.uniqueKey));
      if (allDisplayedSelected) {
        for (final inv in displayed) {
          _selectedKeys.remove(inv.uniqueKey);
        }
      } else {
        for (final inv in displayed) {
          _selectedKeys.add(inv.uniqueKey);
        }
      }
    });
  }

  void _filterByParty(String partyName) {
    setState(() {
      _supplierFilter = partyName;
      _searchCtrl.text = partyName;
    });
    _loadInvoices(query: partyName);
  }

  Future<void> _proceedToCustomizer() async {
    if (_selectedKeys.isEmpty) return;

    final selectedHeaders = _invoices
        .where((inv) => _selectedKeys.contains(inv.uniqueKey))
        .toList();

    // Show loading indicator while fetching items
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => const Center(
        child: CircularProgressIndicator(),
      ),
    );

    List<PurchaseInvoiceItem> items = [];
    try {
      items = await _service.getInvoiceItems(selectedHeaders);
    } catch (e) {
      debugPrint('Failed to extract invoice items: $e');
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop(); // pop loading spinner
      }
    }

    if (!mounted) return;

    if (items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No line items found in the selected invoice(s).'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    // Open item customizer dialog
    final customizedItems = await showDialog<List<PurchaseInvoiceItem>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => PurchaseItemCustomizerDialog(
        invoices: selectedHeaders,
        initialItems: items,
      ),
    );

    if (customizedItems != null && mounted) {
      Navigator.of(context).pop(customizedItems);
    }
  }

  String _formatFyBadge(String dbName) {
    final match = RegExp(r'db1(\d{4})').firstMatch(dbName);
    if (match != null) {
      final y = int.tryParse(match.group(1) ?? '') ?? 0;
      if (y >= 2000) {
        final shortY = y % 100;
        final nextShort = (shortY + 1) % 100;
        return '$shortY-$nextShort';
      }
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeService();
    final width = ResponsiveLayout.dialogWidth(context, maxWidth: 760);
    final displayed = _displayedInvoices;
    final suppliers = _availableSuppliers;

    return AlertDialog(
      backgroundColor: theme.cardBackgroundColor,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.borderColor, width: 0.8),
      ),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20),
      actionsPadding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFF007AFF).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.receipt_long_rounded,
              color: Color(0xFF007AFF),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Import from Purchase Invoices',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: theme.primaryTextColor,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Search by bill number or party name to see all bills and select items',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w400,
                    color: theme.secondaryTextColor,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: Icon(Icons.close_rounded, color: theme.secondaryTextColor),
            splashRadius: 18,
          ),
        ],
      ),
      content: SizedBox(
        width: width,
        height: 520,
        child: Column(
          children: [
            const SizedBox(height: 4),
            // Search field
            TextField(
              controller: _searchCtrl,
              onChanged: _onSearchChanged,
              style: TextStyle(fontSize: 13, color: theme.primaryTextColor),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: theme.inputFillColor,
                prefixIcon: Icon(Icons.search, size: 20, color: theme.secondaryTextColor),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          _supplierFilter = null;
                          _loadInvoices();
                        },
                      )
                    : null,
                hintText: 'Type Party Name (e.g. ACME TRADERS) or Bill #...',
                hintStyle: TextStyle(fontSize: 12, color: theme.secondaryTextColor),
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: theme.borderColor),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: theme.borderColor),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: const BorderSide(color: Color(0xFF007AFF), width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 8),

            // Supplier Quick Filter Bar
            if (suppliers.isNotEmpty) ...[
              SizedBox(
                height: 32,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: FilterChip(
                        selected: _supplierFilter == null || _supplierFilter == 'All Suppliers',
                        label: Text('All Suppliers (${_invoices.length})', style: const TextStyle(fontSize: 11)),
                        onSelected: (_) {
                          setState(() => _supplierFilter = null);
                        },
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                      ),
                    ),
                    ...suppliers.take(8).map((pName) {
                      final isSelected = _supplierFilter?.toLowerCase() == pName.toLowerCase();
                      final count = _invoices.where((i) => i.partyName.toLowerCase() == pName.toLowerCase()).length;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          selected: isSelected,
                          label: Text('$pName ($count)', style: const TextStyle(fontSize: 11)),
                          onSelected: (_) => _filterByParty(pName),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            // Active Party Filter Banner (if selected)
            if (_supplierFilter != null && _supplierFilter != 'All Suppliers') ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: const Color(0xFF007AFF).withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.business_rounded, size: 15, color: Color(0xFF007AFF)),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Showing all ${displayed.length} bills from: $_supplierFilter',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF007AFF),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    InkWell(
                      onTap: () {
                        setState(() => _supplierFilter = null);
                        _searchCtrl.clear();
                        _loadInvoices();
                      },
                      child: const Text('Clear', style: TextStyle(fontSize: 11.5, color: Colors.blue, fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
            ],

            // Toolbar with selection count & Select All toggle
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: displayed.isNotEmpty ? _selectAll : null,
                  icon: Icon(
                    displayed.isNotEmpty && displayed.every((e) => _selectedKeys.contains(e.uniqueKey))
                        ? Icons.check_box_rounded
                        : Icons.check_box_outline_blank_rounded,
                    size: 18,
                    color: const Color(0xFF007AFF),
                  ),
                  label: Text(
                    displayed.isNotEmpty && displayed.every((e) => _selectedKeys.contains(e.uniqueKey))
                        ? 'Deselect All'
                        : 'Select All (${displayed.length})',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF007AFF),
                    ),
                  ),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  ),
                ),
                Text(
                  '${_selectedKeys.length} invoice${_selectedKeys.length == 1 ? '' : 's'} selected',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: theme.secondaryTextColor,
                  ),
                ),
              ],
            ),
            const Divider(height: 1, thickness: 0.8),

            // Invoices list
            Expanded(
              child: _isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : displayed.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.search_off_rounded,
                                  size: 40, color: theme.secondaryTextColor),
                              const SizedBox(height: 8),
                              Text(
                                'No purchase invoices found',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: theme.secondaryTextColor,
                                ),
                              ),
                            ],
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          itemCount: displayed.length,
                          separatorBuilder: (ctx, i) => Divider(
                            height: 1,
                            thickness: 0.5,
                            color: theme.borderColor.withValues(alpha: 0.5),
                          ),
                          itemBuilder: (ctx, idx) {
                            final inv = displayed[idx];
                            final isChecked = _selectedKeys.contains(inv.uniqueKey);
                            final fy = _formatFyBadge(inv.dbName);

                            return InkWell(
                              onTap: () => _toggleInvoice(inv),
                              borderRadius: BorderRadius.circular(8),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 9,
                                ),
                                child: Row(
                                  children: [
                                    Checkbox(
                                      value: isChecked,
                                      onChanged: (_) => _toggleInvoice(inv),
                                      activeColor: const Color(0xFF007AFF),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              Text(
                                                inv.vchNo,
                                                style: TextStyle(
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13.5,
                                                  color: theme.primaryTextColor,
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding: const EdgeInsets.symmetric(
                                                  horizontal: 6,
                                                  vertical: 1.5,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: const Color(0xFF34C759).withValues(alpha: 0.12),
                                                  borderRadius: BorderRadius.circular(4),
                                                ),
                                                child: Text(
                                                  '${inv.date.day.toString().padLeft(2, '0')}/${inv.date.month.toString().padLeft(2, '0')}/${inv.date.year}',
                                                  style: const TextStyle(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w600,
                                                    color: Color(0xFF34C759),
                                                  ),
                                                ),
                                              ),
                                              if (fy.isNotEmpty) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(
                                                    horizontal: 5,
                                                    vertical: 1.5,
                                                  ),
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFF8E8E93).withValues(alpha: 0.15),
                                                    borderRadius: BorderRadius.circular(4),
                                                  ),
                                                  child: Text(
                                                    'FY $fy',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight: FontWeight.w600,
                                                      color: theme.secondaryTextColor,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Row(
                                            children: [
                                              Expanded(
                                                child: Text(
                                                  inv.partyName,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: theme.secondaryTextColor,
                                                  ),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              InkWell(
                                                onTap: () => _filterByParty(inv.partyName),
                                                child: Padding(
                                                  padding: const EdgeInsets.symmetric(horizontal: 4),
                                                  child: Text(
                                                    'Show all bills',
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: Colors.blue.shade700,
                                                      fontWeight: FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Column(
                                      crossAxisAlignment: CrossAxisAlignment.end,
                                      children: [
                                        Text(
                                          '₹${inv.totalAmount.toStringAsFixed(0)}',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 13.5,
                                            color: theme.primaryTextColor,
                                          ),
                                        ),
                                        Text(
                                          'Vch #${inv.vchCode}',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: theme.secondaryTextColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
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
          onPressed: () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: TextStyle(color: theme.secondaryTextColor, fontWeight: FontWeight.w600),
          ),
        ),
        ElevatedButton.icon(
          onPressed: _selectedKeys.isNotEmpty ? _proceedToCustomizer : null,
          icon: const Icon(Icons.arrow_forward_rounded, size: 17),
          label: Text(
            _selectedKeys.isEmpty
                ? 'Select Invoices'
                : 'Review Items (${_selectedKeys.length})',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF007AFF),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );
  }
}
