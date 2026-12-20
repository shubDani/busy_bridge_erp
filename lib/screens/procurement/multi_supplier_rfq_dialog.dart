import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/models.dart';
import '../../services/stock_intelligence_service.dart';
import '../../services/supplier_directory_service.dart';
import '../../services/supabase_service.dart';
import '../../utils/utils.dart';

class MultiSupplierRfqDialog extends StatefulWidget {
  final List<StockRequirementItem> selectedItems;

  const MultiSupplierRfqDialog({super.key, required this.selectedItems});

  @override
  State<MultiSupplierRfqDialog> createState() => _MultiSupplierRfqDialogState();
}

class _MultiSupplierRfqDialogState extends State<MultiSupplierRfqDialog> {
  final SupplierDirectoryService _dirService = SupplierDirectoryService();
  final Set<String> _selectedSupplierIds = {};
  final Set<String> _sentSupplierIds = {};

  late List<StockRequirementItem> _rfqItems;
  late TextEditingController _customNoteCtrl;
  final TextEditingController _searchCtrl = TextEditingController();

  bool _showAddForm = false;
  final TextEditingController _newNameCtrl = TextEditingController();
  final TextEditingController _newPhoneCtrl = TextEditingController();
  final TextEditingController _newCompanyCtrl = TextEditingController();
  final TextEditingController _newCategoryCtrl = TextEditingController(
    text: 'General Hardware',
  );

  bool _isSendingAll = false;
  bool _sendRate = false; // false = Send Material (Enquiry), true = Send with Rate (PO)

  @override
  void initState() {
    super.initState();
    _rfqItems = List<StockRequirementItem>.from(widget.selectedItems);
    _customNoteCtrl = TextEditingController(
      text:
          'Dear Sir/Madam,\n'
          'Please provide your lowest competitive rate, available discount, and delivery lead time for the following items.\n'
          'Kindly share your quotation at the earliest.',
    );

    // Default select first 2 suppliers if directory is loaded
    final existing = _dirService.allSuppliers;
    if (existing.isNotEmpty) {
      _selectedSupplierIds.addAll(existing.take(2).map((s) => s.id));
    }
  }

  @override
  void dispose() {
    _customNoteCtrl.dispose();
    _searchCtrl.dispose();
    _newNameCtrl.dispose();
    _newPhoneCtrl.dispose();
    _newCompanyCtrl.dispose();
    _newCategoryCtrl.dispose();
    super.dispose();
  }

  Future<void> _addNewSupplier() async {
    final name = _newNameCtrl.text.trim();
    final phone = _newPhoneCtrl.text.trim();
    if (name.isEmpty || phone.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please enter supplier name and WhatsApp phone number!',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final newSupplier = await _dirService.rememberSupplier(
      name: name,
      phone: phone,
      companyName: _newCompanyCtrl.text.trim(),
      category: _newCategoryCtrl.text.trim().isNotEmpty
          ? _newCategoryCtrl.text.trim()
          : 'General Hardware',
    );

    setState(() {
      _selectedSupplierIds.add(newSupplier.id);
      _showAddForm = false;
      _newNameCtrl.clear();
      _newPhoneCtrl.clear();
      _newCompanyCtrl.clear();
      _newCategoryCtrl.text = 'General Hardware';
    });

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Saved "${newSupplier.name}" to AI Contact Book!'),
          backgroundColor: const Color(0xFF059669),
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  Future<void> _sendWhatsAppToSupplier(SupplierModel supplier) async {
    if (_rfqItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please add at least one item to the RFQ!'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final message = StockIntelligenceService.buildWhatsAppMessage(
      _rfqItems,
      supplierName: supplier.name,
      customNote: _customNoteCtrl.text.trim(),
      sendRate: _sendRate,
    );

    final cleanPhone = supplier.cleanPhone;
    final urlString =
        'https://wa.me/$cleanPhone?text=${Uri.encodeComponent(message)}';
    final uri = Uri.parse(urlString);

    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (launched) {
        setState(() {
          _sentSupplierIds.add(supplier.id);
        });
        // Update lastUsedAt in persistent storage
        await _dirService.rememberSupplier(
          name: supplier.name,
          phone: supplier.phone,
          companyName: supplier.companyName,
          category: supplier.category,
          notes: supplier.notes,
        );
      } else {
        // Fallback: Copy to clipboard
        await Clipboard.setData(ClipboardData(text: message));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Could not launch WhatsApp directly. Requisition copied to clipboard for ${supplier.name}!',
              ),
              backgroundColor: const Color(0xFFD97706),
            ),
          );
        }
      }
    } catch (e) {
      // Fallback
      await Clipboard.setData(ClipboardData(text: message));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Copied RFQ message to clipboard for ${supplier.name}',
            ),
            backgroundColor: const Color(0xFF059669),
          ),
        );
      }
    }
  }

  Future<void> _sendToAllSelectedSuppliers(
    List<SupplierModel> suppliers,
  ) async {
    if (_rfqItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please add at least one item to the RFQ before sending!',
          ),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    if (_selectedSupplierIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one supplier to send!'),
        ),
      );
      return;
    }

    setState(() => _isSendingAll = true);

    final toSend = suppliers
        .where((s) => _selectedSupplierIds.contains(s.id))
        .toList();
    int count = 0;

    for (final supplier in toSend) {
      await _sendWhatsAppToSupplier(supplier);
      count++;
      // Brief pause between launches so the OS / browser can register each tab cleanly
      await Future.delayed(const Duration(milliseconds: 600));
    }

    if (mounted) {
      setState(() => _isSendingAll = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('✓ Opened WhatsApp RFQ for $count supplier(s)!'),
          backgroundColor: const Color(0xFF059669),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Future<void> _previewPdf() async {
    if (_rfqItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No items in RFQ to preview! Please add items first.'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    AppOverlay.showLoader(
      context,
      _sendRate ? 'Rendering PO PDF Preview...' : 'Rendering RFQ PDF Preview...',
    );
    try {
      final pdfBytes = await StockIntelligenceService.generatePdfRequisition(
        _rfqItems,
        customNote: _customNoteCtrl.text.trim(),
        sendRate: _sendRate,
      );
      if (mounted) AppOverlay.hideLoader(context);
      if (mounted) {
        final docTitle = _sendRate
            ? 'Purchase Order (PO) Preview'
            : 'Purchase Requisition / Material Enquiry Preview';
        final fileName = _sendRate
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
            .showSnackBar(SnackBar(content: Text('PDF preview error: $e')));
      }
    }
  }

  void _copyMessageToClipboard() {
    if (_rfqItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No items in RFQ to copy!'),
          backgroundColor: Color(0xFFDC2626),
        ),
      );
      return;
    }

    final message = StockIntelligenceService.buildWhatsAppMessage(
      _rfqItems,
      customNote: _customNoteCtrl.text.trim(),
      sendRate: _sendRate,
    );
    Clipboard.setData(ClipboardData(text: message));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _sendRate
              ? '✓ Purchase Order (with rates) copied to clipboard!'
              : '✓ Material Enquiry (without rates) copied to clipboard!',
        ),
        backgroundColor: const Color(0xFF059669),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  void _showAddItemDialog(BuildContext parentContext) {
    final allCatalog = SupabaseService().allItems;
    showDialog(
      context: parentContext,
      builder: (dialogCtx) {
        String searchQuery = '';
        ItemModel? selectedItem;
        final qtyCtrl = TextEditingController(text: '10');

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
                    'Add Item to RFQ',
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
                                      'Stock: ${UnitHelper.formatQty(it.stock)} ${it.unit}',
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
                                labelText: 'Quantity',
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
                  label: const Text('Add to RFQ'),
                  onPressed: selectedItem == null
                      ? null
                      : () {
                          final qty =
                              double.tryParse(qtyCtrl.text.trim()) ?? 1.0;
                          if (qty <= 0) return;
                          final existingIdx = _rfqItems.indexWhere(
                            (r) => r.item.id == selectedItem!.id,
                          );
                          setState(() {
                            if (existingIdx >= 0) {
                              final ex = _rfqItems[existingIdx];
                              _rfqItems[existingIdx] = ex.copyWith(
                                recommendedReorder: ex.recommendedReorder + qty,
                              );
                            } else {
                              _rfqItems.add(
                                StockRequirementItem.manual(
                                  item: selectedItem!,
                                  reorderQty: qty,
                                ),
                              );
                            }
                          });
                          Navigator.pop(dialogCtx);
                          ScaffoldMessenger.of(parentContext).showSnackBar(
                            SnackBar(
                              content: Text(
                                '✓ Added "${selectedItem!.name}" ($qty ${selectedItem!.unit}) to RFQ',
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
  }

  void _editItemQuantity(int index) {
    final item = _rfqItems[index];
    final qtyCtrl = TextEditingController(
      text: UnitHelper.formatQty(item.recommendedReorder),
    );

    showDialog(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        title: const Row(
          children: [
            Icon(Icons.edit_note_rounded, color: Color(0xFF2563EB), size: 22),
            SizedBox(width: 8),
            Text(
              'Edit RFQ Quantity',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              item.item.name,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: Color(0xFF0F172A),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Current stock: ${UnitHelper.formatQty(item.item.stock)} ${UnitHelper.normalize(item.item.unit)}',
              style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: qtyCtrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Required Quantity to Order',
                suffixText: UnitHelper.normalize(item.item.unit),
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final newQty = double.tryParse(qtyCtrl.text.trim());
              if (newQty != null && newQty > 0) {
                setState(() {
                  _rfqItems[index] = item.copyWith(recommendedReorder: newQty);
                });
                Navigator.pop(dialogCtx);
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.white,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860, maxHeight: 740),
        child: StreamBuilder<List<SupplierModel>>(
          stream: _dirService.suppliersStream,
          initialData: _dirService.allSuppliers,
          builder: (context, snapshot) {
            final allSuppliers = snapshot.data ?? [];
            final query = _searchCtrl.text.trim().toLowerCase();
            final filteredSuppliers = query.isEmpty
                ? allSuppliers
                : allSuppliers.where((s) {
                    return s.name.toLowerCase().contains(query) ||
                        s.companyName.toLowerCase().contains(query) ||
                        s.phone.contains(query) ||
                        s.category.toLowerCase().contains(query);
                  }).toList();

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ==========================================
                // 1. DIALOG HEADER (Dark Slate Brand Theme)
                // ==========================================
                _buildHeader(context),

                // ==========================================
                // 2. MAIN SCROLLABLE CONTENT
                // ==========================================
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Selected SKUs Summary Ribbon
                        _buildItemsSummaryRibbon(),

                        const SizedBox(height: 14),

                        // Send Mode Selector: Send Material (Enquiry) vs Send with Rate (PO)
                        _buildSendModeSelector(),

                        const SizedBox(height: 18),

                        // Supplier Selection & Contact Book
                        _buildSuppliersSection(filteredSuppliers, allSuppliers),

                        const SizedBox(height: 18),

                        // Custom Rate Request Note
                        _buildCustomNoteSection(),

                        const SizedBox(height: 14),

                        // WhatsApp Message Preview Accordion
                        _buildMessagePreviewTile(),
                      ],
                    ),
                  ),
                ),

                // ==========================================
                // 3. DIALOG FOOTER & ACTIONS
                // ==========================================
                _buildFooter(context, allSuppliers),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [
            Color(0xFF0F172A), // Slate 900
            Color(0xFF1E293B), // Slate 800
            Color(0xFF065F46), // Emerald 800
          ],
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.send_rounded,
              color: Color(0xFF34D399),
              size: 22,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Multi-Supplier RFQ & WhatsApp PO Dispatch',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Inquire competitive quotes across multiple vendors for ${_rfqItems.length} selected items',
                  style: const TextStyle(
                    color: Color(0xFFCBD5E1),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close_rounded, color: Colors.white70),
            tooltip: 'Close Dialog',
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildSendModeSelector() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _sendRate ? const Color(0xFFEFF6FF) : const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: _sendRate ? const Color(0xFF93C5FD) : const Color(0xFF86EFAC),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _sendRate ? Icons.price_check_rounded : Icons.inventory_2_outlined,
                size: 18,
                color: _sendRate ? const Color(0xFF1D4ED8) : const Color(0xFF15803D),
              ),
              const SizedBox(width: 8),
              Text(
                'Document Mode: ${_sendRate ? "Purchase Order (Send with Rate)" : "Material Enquiry (Send Material)"}',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                  color: _sendRate ? const Color(0xFF1E3A8A) : const Color(0xFF14532D),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _sendRate = false),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: !_sendRate ? const Color(0xFF15803D) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: !_sendRate ? const Color(0xFF15803D) : const Color(0xFFCBD5E1),
                      ),
                      boxShadow: !_sendRate
                          ? [
                              BoxShadow(
                                color: const Color(0xFF15803D).withValues(alpha: 0.2),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              )
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.inventory_2_outlined,
                          size: 16,
                          color: !_sendRate ? Colors.white : const Color(0xFF475569),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '📦 Send Material (Enquiry)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: !_sendRate ? Colors.white : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => setState(() => _sendRate = true),
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: _sendRate ? const Color(0xFF1D4ED8) : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: _sendRate ? const Color(0xFF1D4ED8) : const Color(0xFFCBD5E1),
                      ),
                      boxShadow: _sendRate
                          ? [
                              BoxShadow(
                                color: const Color(0xFF1D4ED8).withValues(alpha: 0.2),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              )
                            ]
                          : null,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.price_check_rounded,
                          size: 16,
                          color: _sendRate ? Colors.white : const Color(0xFF475569),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '💰 Send with Rate (PO)',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                            color: _sendRate ? Colors.white : const Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            _sendRate
                ? '• Official PO with purchase rates (₹) and total order value. Current warehouse stock is hidden.'
                : '• Items and quantities only — quotes requested from supplier without showing purchase rate. Current stock is hidden.',
            style: TextStyle(
              fontSize: 11,
              color: _sendRate ? const Color(0xFF1E40AF) : const Color(0xFF166534),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsSummaryRibbon() {
    final totalUnits = _rfqItems.fold<double>(
      0.0,
      (s, i) => s + i.recommendedReorder,
    );
    final groupsCount = _rfqItems
        .map((i) => i.item.group.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .length;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFFE2E8F0)),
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
                    const Icon(
                      Icons.checklist_rounded,
                      size: 18,
                      color: Color(0xFF2563EB),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Items in RFQ (${_rfqItems.length} SKUs • ${UnitHelper.formatQty(totalUnits)} units • $groupsCount groups)',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Color(0xFF1E293B),
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: const Color(0xFF2563EB),
                  side: const BorderSide(color: Color(0xFF93C5FD)),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                icon: const Icon(Icons.add_circle_outline, size: 15),
                label: const Text(
                  'Add Item',
                  style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                ),
                onPressed: () => _showAddItemDialog(context),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (_rfqItems.isEmpty)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 20),
              alignment: Alignment.center,
              child: Column(
                children: [
                  const Icon(
                    Icons.playlist_remove_rounded,
                    size: 36,
                    color: Color(0xFF94A3B8),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'No items in this RFQ',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  const SizedBox(height: 4),
                  TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Items from Inventory Catalog'),
                    onPressed: () => _showAddItemDialog(context),
                  ),
                ],
              ),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 140),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _rfqItems.length,
                separatorBuilder: (_, _) =>
                    const Divider(height: 1, color: Color(0xFFF1F5F9)),
                itemBuilder: (ctx, i) {
                  final it = _rfqItems[i];
                  final unit = UnitHelper.normalize(it.item.unit);
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Text(
                          '${i + 1}. ',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.item.name,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                ),
                              ),
                              if (it.item.group.isNotEmpty ||
                                  it.item.alias.isNotEmpty)
                                Text(
                                  [
                                    if (it.item.group.isNotEmpty) it.item.group,
                                    if (it.item.alias.isNotEmpty)
                                      'Alias: ${it.item.alias}',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 10.5,
                                    color: Color(0xFF94A3B8),
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Tap to change quantity',
                          child: InkWell(
                            onTap: () => _editItemQuantity(i),
                            borderRadius: BorderRadius.circular(6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFEFF6FF),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: const Color(0xFFBFDBFE),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Req: ${UnitHelper.formatQty(it.recommendedReorder)} $unit',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: Color(0xFF1D4ED8),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  const Icon(
                                    Icons.edit,
                                    size: 11,
                                    color: Color(0xFF1D4ED8),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(
                            Icons.remove_circle_outline,
                            size: 18,
                            color: Color(0xFFEF4444),
                          ),
                          tooltip: 'Remove from RFQ',
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.all(4),
                          constraints: const BoxConstraints(),
                          onPressed: () {
                            setState(() {
                              _rfqItems.removeAt(i);
                            });
                          },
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

  Widget _buildSuppliersSection(
    List<SupplierModel> filtered,
    List<SupplierModel> all,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.contacts_rounded,
                  size: 18,
                  color: Color(0xFF059669),
                ),
                const SizedBox(width: 6),
                const Text(
                  '1. Select Suppliers to Inquire (AI Contact Book)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: Text(
                    '${_selectedSupplierIds.length} Selected',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF047857),
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                TextButton.icon(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    foregroundColor: const Color(0xFF059669),
                  ),
                  icon: Icon(
                    _showAddForm
                        ? Icons.remove_circle_outline
                        : Icons.person_add_alt_1_rounded,
                    size: 16,
                  ),
                  label: Text(_showAddForm ? 'Hide Form' : '+ New Supplier'),
                  onPressed: () => setState(() => _showAddForm = !_showAddForm),
                ),
                const SizedBox(width: 6),
                if (all.isNotEmpty)
                  TextButton(
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: () {
                      setState(() {
                        if (_selectedSupplierIds.length == all.length) {
                          _selectedSupplierIds.clear();
                        } else {
                          _selectedSupplierIds.addAll(all.map((s) => s.id));
                        }
                      });
                    },
                    child: Text(
                      _selectedSupplierIds.length == all.length
                          ? 'Clear All'
                          : 'Select All',
                    ),
                  ),
              ],
            ),
          ],
        ),

        // Inline Add Supplier Form
        if (_showAddForm) ...[
          const SizedBox(height: 8),
          _buildAddSupplierCard(),
        ],

        const SizedBox(height: 8),

        // Search Bar for Suppliers
        TextField(
          controller: _searchCtrl,
          decoration: InputDecoration(
            hintText: 'Search supplier by name, company, category, or phone...',
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _searchCtrl.text.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear, size: 16),
                    onPressed: () => setState(() => _searchCtrl.clear()),
                  )
                : null,
            isDense: true,
            filled: true,
            fillColor: const Color(0xFFF8FAFC),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 10,
              vertical: 8,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFCBD5E1)),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),

        const SizedBox(height: 8),

        // Supplier Cards List
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: const Color(0xFFF8FAFC),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: Center(
              child: Text(
                'No suppliers found matching "${_searchCtrl.text}". Use "+ New Supplier" above to add.',
                style: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
              ),
            ),
          )
        else
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: filtered.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (ctx, i) {
                final s = filtered[i];
                final isSelected = _selectedSupplierIds.contains(s.id);
                final isSent = _sentSupplierIds.contains(s.id);

                return InkWell(
                  onTap: () {
                    setState(() {
                      if (isSelected) {
                        _selectedSupplierIds.remove(s.id);
                      } else {
                        _selectedSupplierIds.add(s.id);
                      }
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFF0FDF4)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF10B981)
                            : const Color(0xFFE2E8F0),
                        width: isSelected ? 1.5 : 1,
                      ),
                    ),
                    child: Row(
                      children: [
                        Checkbox(
                          value: isSelected,
                          activeColor: const Color(0xFF059669),
                          onChanged: (val) {
                            setState(() {
                              if (val == true) {
                                _selectedSupplierIds.add(s.id);
                              } else {
                                _selectedSupplierIds.remove(s.id);
                              }
                            });
                          },
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    s.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  if (s.companyName.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      '(${s.companyName})',
                                      style: const TextStyle(
                                        color: Color(0xFF64748B),
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 2),
                              Row(
                                children: [
                                  Text(
                                    s.cleanPhone,
                                    style: const TextStyle(
                                      color: Color(0xFF0284C7),
                                      fontWeight: FontWeight.w600,
                                      fontSize: 11.5,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      s.category,
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Color(0xFF475569),
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Individual WhatsApp Send button
                        ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isSent
                                ? const Color(0xFFE2E8F0)
                                : const Color(0xFF059669),
                            foregroundColor: isSent
                                ? const Color(0xFF334155)
                                : Colors.white,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            visualDensity: VisualDensity.compact,
                            elevation: isSent ? 0 : 1,
                          ),
                          icon: Icon(
                            isSent
                                ? Icons.check_circle_rounded
                                : Icons.send_rounded,
                            size: 14,
                            color: isSent
                                ? const Color(0xFF059669)
                                : Colors.white,
                          ),
                          label: Text(
                            isSent ? 'Sent ✓' : 'Send WA',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: isSent
                                  ? const Color(0xFF059669)
                                  : Colors.white,
                            ),
                          ),
                          onPressed: () => _sendWhatsAppToSupplier(s),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildAddSupplierCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF86EFAC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, size: 16, color: Color(0xFF059669)),
              SizedBox(width: 6),
              Text(
                'Add Supplier & AI Remembers for Future RFQs',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 12.5,
                  color: Color(0xFF065F46),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _newNameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Contact / Person Name *',
                    hintText: 'e.g. Ramesh Patel',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _newPhoneCtrl,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'WhatsApp Phone (+91...) *',
                    hintText: 'e.g. 9800012345',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _newCompanyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Company / Firm (Optional)',
                    hintText: 'e.g. National Hardware Corp',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _newCategoryCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Category / Supplies',
                    hintText: 'e.g. Valves, Pipes, Bearings',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                ),
                icon: const Icon(Icons.save_rounded, size: 16),
                label: const Text(
                  'Save & Select',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12),
                ),
                onPressed: _addNewSupplier,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildCustomNoteSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.rate_review_rounded, size: 18, color: Color(0xFFD97706)),
            SizedBox(width: 6),
            Text(
              '2. Custom Rate Request Message & Negotiation Terms',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 14,
                color: Color(0xFF0F172A),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextField(
          controller: _customNoteCtrl,
          maxLines: 3,
          decoration: InputDecoration(
            hintText: 'Type custom message to suppliers (e.g. best rate, payment terms, delivery by Friday)...',
            isDense: true,
            filled: true,
            fillColor: const Color(0xFFFFFBEB),
            contentPadding: const EdgeInsets.all(10),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFFDE68A)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: Color(0xFFFDE68A)),
            ),
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    );
  }

  Widget _buildMessagePreviewTile() {
    final previewMsg = StockIntelligenceService.buildWhatsAppMessage(
      _rfqItems,
      supplierName: '[Supplier Name]',
      customNote: _customNoteCtrl.text.trim(),
      sendRate: _sendRate,
    );

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        title: const Row(
          children: [
            Icon(Icons.visibility_outlined, size: 16, color: Color(0xFF64748B)),
            SizedBox(width: 6),
            Text(
              'Preview Generated WhatsApp Message',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Color(0xFF475569),
              ),
            ),
          ],
        ),
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: const Color(0xFFCBD5E1)),
              ),
              child: SelectableText(
                previewMsg,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.4,
                  color: Color(0xFF1E293B),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context, List<SupplierModel> allSuppliers) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FAFC),
        border: Border(top: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.copy_rounded, size: 16),
                label: const Text(
                  'Copy Message',
                  style: TextStyle(fontSize: 12),
                ),
                onPressed: _copyMessageToClipboard,
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 8,
                  ),
                ),
                icon: const Icon(Icons.picture_as_pdf_rounded, size: 16),
                label: const Text(
                  'Preview PDF',
                  style: TextStyle(fontSize: 12),
                ),
                onPressed: _previewPdf,
              ),
            ],
          ),
          Row(
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Close'),
              ),
              const SizedBox(width: 8),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF059669),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  elevation: 2,
                ),
                icon: _isSendingAll
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 16),
                label: Text(
                  _selectedSupplierIds.isEmpty
                      ? 'Select Suppliers to Send'
                      : 'Send to All (${_selectedSupplierIds.length} Suppliers)',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                onPressed: _isSendingAll
                    ? null
                    : () => _sendToAllSelectedSuppliers(allSuppliers),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
