import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:intl/intl.dart';

import '../../models/models.dart';
import '../../services/gemini_config.dart';
import '../../services/supabase_service.dart';
import '../../services/vendor_invoice_service.dart';
import '../../services/app_settings_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/responsive_layout.dart';

class VendorInvoiceScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;

  const VendorInvoiceScreen({super.key, this.onNavigate});

  @override
  State<VendorInvoiceScreen> createState() => _VendorInvoiceScreenState();
}

class _VendorInvoiceScreenState extends State<VendorInvoiceScreen> {
  VendorInvoice? _currentInvoice;
  bool _isAnalyzing = false;
  bool _isDragging = false;
  String _geminiApiKey = '';

  @override
  void initState() {
    super.initState();
    _loadApiKey();
  }

  Future<void> _loadApiKey() async {
    final key = await GeminiConfig.getApiKey();
    if (mounted) setState(() => _geminiApiKey = key);
  }

  void _showApiKeyDialog() {
    GeminiConfig.showConfigDialog(context, onSaved: _loadApiKey);
  }

  void _loadSampleInvoice() {
    final catalog = SupabaseService().inventory;
    const sampleText = '''
M/S National Bearing & Hardware Corp.
Invoice No: NB/2026/894
Date: 14/10/2026

6205 BEARING "NBC" PCS 50 145.00 7250
1/2" FCS BALL VALVE GM MAKE S/E 20 185.00 3700
1" * 15" Steam Rubber Hose 10 220.00 2200
8 * 12 MS CSK Allekney Bolt 200 4.50 900
6" MS PIPE C CLASS TATA 15 1450.00 21750
''';

    final parsed = VendorInvoiceService.parseInvoiceText(sampleText, catalog);
    setState(() => _currentInvoice = parsed);
  }

  Future<void> _pickInvoiceFile() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'pdf', 'txt', 'csv'],
    );

    if (picked != null) {
      final bytes = await picked.readAsBytes();
      final filePath = picked.path ?? '';
      final name = filePath.isNotEmpty
          ? filePath.split(Platform.isWindows ? '\\' : '/').last
          : 'invoice_doc';
      await _processFile(name, bytes, picked.path);
    }
  }

  Future<void> _processFile(
    String fileName,
    List<int>? bytes,
    String? path,
  ) async {
    final catalog = SupabaseService().inventory;
    setState(() => _isAnalyzing = true);

    try {
      final lower = fileName.toLowerCase();
      if (lower.endsWith('.txt') || lower.endsWith('.csv')) {
        String text = '';
        if (bytes != null) {
          text = String.fromCharCodes(bytes);
        } else if (path != null) {
          text = await File(path).readAsString();
        }
        final parsed = VendorInvoiceService.parseInvoiceText(text, catalog);
        if (mounted) setState(() => _currentInvoice = parsed);
      } else if (lower.endsWith('.jpg') ||
          lower.endsWith('.jpeg') ||
          lower.endsWith('.png')) {
        // If Gemini API Key is available, use Gemini Vision OCR
        if (_geminiApiKey.isNotEmpty) {
          List<int>? fileBytes = bytes;
          if (fileBytes == null && path != null) {
            fileBytes = await File(path).readAsBytes();
          }
          if (fileBytes != null) {
            final mime = lower.endsWith('.png') ? 'image/png' : 'image/jpeg';
            final parsed = await VendorInvoiceService.parseInvoiceWithGemini(
              imageBytes: fileBytes,
              mimeType: mime,
              apiKey: _geminiApiKey,
              catalogItems: catalog,
            );
            if (parsed != null && mounted) {
              setState(() => _currentInvoice = parsed);
              return;
            }
          }
        }

        // Fallback prompt if Gemini Key is not set
        if (mounted) {
          _showGeminiKeyRequiredDialog();
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to process file: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isAnalyzing = false);
    }
  }

  void _showGeminiKeyRequiredDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(
              Icons.photo_camera_back_rounded,
              color: Color(0xFF2563EB),
              size: 22,
            ),
            SizedBox(width: 8),
            Text(
              'Camera & Image OCR',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'To extract text directly from paper invoice photos or scanned images, please set your Google Gemini API key.',
              style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
            ),
            SizedBox(height: 12),
            Text(
              'Alternatively, you can tap "Paste Invoice Text" to paste lines copied from WhatsApp, Excel, or Busy Accounting!',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2563EB),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () {
              Navigator.pop(ctx);
              _showPasteTextDialog();
            },
            child: const Text('Paste Text / Excel'),
          ),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.key, size: 16),
            label: const Text('Setup Gemini Key'),
            onPressed: () {
              Navigator.pop(ctx);
              _showApiKeyDialog();
            },
          ),
        ],
      ),
    );
  }

  void _showPasteTextDialog() {
    final textController = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'Paste Invoice / Challan Lines',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: ResponsiveLayout.dialogWidth(ctx, maxWidth: 500),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Paste rows from WhatsApp, Excel, or Busy invoice (e.g. "Item Description  Qty  Rate"):',
                style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: textController,
                maxLines: 8,
                decoration: InputDecoration(
                  hintText: '6205 BEARING "NBC" PCS 50 145\n1/2" FCS BALL VALVE GM 20 185\n...',
                  hintStyle: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF94A3B8),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2563EB),
              foregroundColor: Colors.white,
            ),
            onPressed: () {
              final text = textController.text.trim();
              Navigator.pop(ctx);
              if (text.isNotEmpty) {
                final catalog = SupabaseService().inventory;
                final parsed = VendorInvoiceService.parseInvoiceText(
                  text,
                  catalog,
                );
                setState(() => _currentInvoice = parsed);
              }
            },
            child: const Text('Parse & Match'),
          ),
        ],
      ),
    );
  }

  void _showItemPicker(InvoiceLineItem line) {
    final catalog = SupabaseService().inventory;
    final searchCtrl = TextEditingController();
    bool rememberAlias = line.rememberAliasForFuture;

    List<ItemModel> filterCatalog(String q) {
      if (q.trim().isEmpty) return catalog.take(25).toList();
      final terms = q
          .toLowerCase()
          .trim()
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .toList();
      return catalog
          .where((it) {
            final name = it.name.toLowerCase();
            final alias = it.alias.toLowerCase();
            final group = it.group.toLowerCase();
            return terms.every(
              (t) => name.contains(t) || alias.contains(t) || group.contains(t),
            );
          })
          .take(30)
          .toList();
    }

    List<ItemModel> searchResults = filterCatalog('');

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          return AlertDialog(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
            contentPadding: const EdgeInsets.symmetric(horizontal: 20),
            actionsPadding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
            title: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF2563EB).withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.link_rounded,
                    color: Color(0xFF2563EB),
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Change / Map Catalog Item',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Bill: "${line.rawDescription}"',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                          fontStyle: FontStyle.italic,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            content: SizedBox(
              width: ResponsiveLayout.dialogWidth(ctx, maxWidth: 580),
              height: ResponsiveLayout.dialogHeight(ctx, maxHeight: 480),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 10),
                  // Search Bar
                  TextField(
                    controller: searchCtrl,
                    decoration: InputDecoration(
                      hintText: 'Search by item name, dimensions, or alias...',
                      prefixIcon: const Icon(
                        Icons.search,
                        size: 20,
                        color: Color(0xFF64748B),
                      ),
                      suffixIcon: searchCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear, size: 18),
                              onPressed: () {
                                searchCtrl.clear();
                                setDialogState(
                                  () => searchResults = filterCatalog(''),
                                );
                              },
                            )
                          : null,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                    ),
                    onChanged: (val) {
                      setDialogState(() {
                        searchResults = filterCatalog(val);
                      });
                    },
                  ),
                  const SizedBox(height: 12),

                  // AI Suggestions strip if search is empty
                  if (searchCtrl.text.isEmpty &&
                      line.topSuggestions.isNotEmpty) ...[
                    Row(
                      children: [
                        const Icon(
                          Icons.auto_awesome,
                          size: 15,
                          color: Color(0xFFD97706),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'AI RECOMMENDED MATCHES (${line.topSuggestions.length})',
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFFD97706),
                            letterSpacing: 0.8,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Container(
                      constraints: const BoxConstraints(maxHeight: 140),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFFBEB),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFDE68A)),
                      ),
                      child: ListView.builder(
                        shrinkWrap: true,
                        itemCount: line.topSuggestions.length,
                        itemBuilder: (ctx, sIdx) {
                          final sug = line.topSuggestions[sIdx];
                          final isCurrent = line.matchedItem?.id == sug.item.id;
                          return ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 2,
                            ),
                            title: Text(
                              sug.item.name,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.w600,
                                color: isCurrent
                                    ? const Color(0xFFB45309)
                                    : const Color(0xFF0F172A),
                              ),
                            ),
                            subtitle: Text(
                              '${sug.reason} • Stock: ${sug.item.stock.toInt()} ${sug.item.unit}',
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF78350F),
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFF59E0B)
                                    .withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '${(sug.confidence * 100).toInt()}%',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFFB45309),
                                ),
                              ),
                            ),
                            onTap: () {
                              setState(() {
                                line.matchedItem = sug.item;
                                line.matchStatus = sug.status;
                                line.matchConfidence = sug.confidence;
                                line.matchReason = sug.reason;
                                line.isAccepted = true;
                                line.rememberAliasForFuture = rememberAlias;
                              });
                              Navigator.pop(ctx);
                            },
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Full Database Results Header
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        searchCtrl.text.isEmpty
                            ? 'ALL CATALOG ITEMS'
                            : 'SEARCH RESULTS (${searchResults.length})',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF64748B),
                          letterSpacing: 0.8,
                        ),
                      ),
                      Text(
                        '${catalog.length} items in master database',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),

                  // Results List
                  Expanded(
                    child: searchResults.isEmpty
                        ? const Center(
                            child: Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'No catalog items match your search.',
                                style: TextStyle(color: Color(0xFF94A3B8)),
                              ),
                            ),
                          )
                        : ListView.separated(
                            itemCount: searchResults.length,
                            separatorBuilder: (context, index) =>
                                const Divider(height: 1),
                            itemBuilder: (ctx, idx) {
                              final item = searchResults[idx];
                              final isSelected =
                                  line.matchedItem?.id == item.id;
                              return ListTile(
                                dense: true,
                                tileColor: isSelected
                                    ? const Color(0xFFEFF6FF)
                                    : null,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 2,
                                ),
                                leading: Container(
                                  padding: const EdgeInsets.all(6),
                                  decoration: BoxDecoration(
                                    color: isSelected
                                        ? const Color(0xFF2563EB)
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Icon(
                                    Icons.inventory_2_outlined,
                                    size: 16,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFF64748B),
                                  ),
                                ),
                                title: Text(
                                  item.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: isSelected
                                        ? FontWeight.bold
                                        : FontWeight.w600,
                                    color: isSelected
                                        ? const Color(0xFF1D4ED8)
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                                subtitle: Text(
                                  '${item.group} • Stock: ${item.stock.toInt()} ${item.unit}${item.alias.isNotEmpty ? ' • Alias: ${item.alias}' : ''}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: isSelected
                                    ? const Icon(
                                        Icons.check_circle,
                                        color: Color(0xFF2563EB),
                                        size: 20,
                                      )
                                    : const Icon(
                                        Icons.arrow_forward_ios_rounded,
                                        size: 12,
                                        color: Color(0xFF94A3B8),
                                      ),
                                onTap: () {
                                  setState(() {
                                    line.matchedItem = item;
                                    line.matchStatus =
                                        InvoiceMatchStatus.manual;
                                    line.matchConfidence = 1.0;
                                    line.matchReason =
                                        'User selected: "${item.name}"';
                                    line.isAccepted = true;
                                    line.rememberAliasForFuture = rememberAlias;
                                  });
                                  Navigator.pop(ctx);
                                },
                              );
                            },
                          ),
                  ),
                  const SizedBox(height: 8),

                  // Remember alias checkbox
                  Row(
                    children: [
                      Checkbox(
                        value: rememberAlias,
                        activeColor: const Color(0xFF2563EB),
                        onChanged: (val) {
                          setDialogState(() => rememberAlias = val ?? true);
                        },
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: () => setDialogState(
                            () => rememberAlias = !rememberAlias,
                          ),
                          child: const Text(
                            'Remember this mapping (sync vendor description as alias for future bills)',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Color(0xFF334155),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showConfirmIntakeDialog() {
    if (_currentInvoice == null) return;
    final invoice = _currentInvoice!;
    final acceptedItems = invoice.items
        .where((i) => i.isAccepted && i.matchedItem != null)
        .toList();

    if (acceptedItems.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Please select at least 1 matched item to accept intake.',
          ),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    final currencyFmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(6),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(
                Icons.check_circle_outline_rounded,
                color: Color(0xFF10B981),
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Confirm Goods Inward Intake',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        content: SizedBox(
          width: ResponsiveLayout.dialogWidth(ctx, maxWidth: 520),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'You are accepting ${acceptedItems.length} items from Bill "${invoice.invoiceNumber}" (${invoice.vendorName}):',
                style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
              ),
              const SizedBox(height: 12),
              Container(
                constraints: const BoxConstraints(maxHeight: 220),
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: acceptedItems.length,
                  separatorBuilder: (_, index) => const Divider(height: 1),
                  itemBuilder: (context, idx) {
                    final item = acceptedItems[idx];
                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.matchedItem!.name,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  'Inward: +${item.quantity.toInt()} ${item.unit} @ ₹${item.rate}',
                                  style: const TextStyle(
                                    fontSize: 11,
                                    color: Color(0xFF64748B),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                '${item.stockBefore.toInt()} → ${item.stockAfter.toInt()}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF16A34A),
                                ),
                              ),
                              Text(
                                currencyFmt.format(item.amount),
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFF6FF),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Row(
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: Color(0xFF2563EB),
                    ),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'This will update stock in inventory and automatically record entries in your Busy Reconciliation Checklist.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Color(0xFF1D4ED8),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF10B981),
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              final supabaseService = SupabaseService();
              final posted =
                  await VendorInvoiceService.acceptAndPostGoodsInward(
                    invoice: invoice,
                    supabaseService: supabaseService,
                  );

              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      'Successfully posted $posted items to inventory & Busy checklist!',
                    ),
                    backgroundColor: const Color(0xFF10B981),
                  ),
                );
                setState(() => _currentInvoice = null);
              }
            },
            child: const Text('Confirm & Accept Intake'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);
    final currencyFmt = NumberFormat.currency(
      locale: 'en_IN',
      symbol: '₹',
      decimalDigits: 0,
    );

    return Scaffold(
      backgroundColor: AppThemeService().pageBackgroundColor,
      appBar: AppBar(
        backgroundColor: AppThemeService().headerBackgroundColor,
        elevation: 1,
        leading: widget.onNavigate != null
            ? IconButton(
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: Color(0xFF0F172A),
                ),
                tooltip: 'Back to Dashboard (Esc)',
                onPressed: () => widget.onNavigate!(0),
              )
            : null,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: const Color(0xFF10B981).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(
                Icons.receipt_long_rounded,
                color: Color(0xFF059669),
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isMobile ? 'Vendor Intake' : 'Vendor Bill & Challan Intake',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (!isMobile)
                    const Text(
                      'Scan purchase invoices, auto-match SKUs, and post stock',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: Color(0xFF64748B)),
                    ),
                ],
              ),
            ),
          ],
        ),
        actions: isMobile
            ? [
                PopupMenuButton<String>(
                  tooltip: 'Vendor intake tools',
                  onSelected: (value) {
                    if (value == 'api_key') _showApiKeyDialog();
                    if (value == 'sample') _loadSampleInvoice();
                    if (value == 'reconcile' && widget.onNavigate != null) {
                      widget.onNavigate!(4);
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'api_key',
                      child: Text(
                        _geminiApiKey.isNotEmpty
                            ? 'Change Gemini API key'
                            : 'Configure Gemini API key',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'sample',
                      child: Text('Try sample invoice'),
                    ),
                    if (widget.onNavigate != null)
                      const PopupMenuItem(
                        value: 'reconcile',
                        child: Text('BUSY reconcile checklist'),
                      ),
                  ],
                ),
                const SizedBox(width: 4),
              ]
            : [
                IconButton(
                  tooltip: _geminiApiKey.isNotEmpty
                      ? 'Gemini AI OCR Configured (Click to change)'
                      : 'Configure Gemini API Key',
                  icon: Icon(
                    Icons.key_rounded,
                    color: _geminiApiKey.isNotEmpty
                        ? const Color(0xFF10B981)
                        : const Color(0xFF64748B),
                    size: 20,
                  ),
                  onPressed: _showApiKeyDialog,
                ),
                IconButton(
                  tooltip: 'Try Sample Invoice',
                  icon: const Icon(
                    Icons.science_outlined,
                    color: Color(0xFF2563EB),
                    size: 20,
                  ),
                  onPressed: _loadSampleInvoice,
                ),
                IconButton(
                  tooltip: 'Busy Reconcile Checklist',
                  icon: const Icon(
                    Icons.playlist_add_check_circle_outlined,
                    color: Color(0xFF64748B),
                    size: 20,
                  ),
                  onPressed: () {
                    if (widget.onNavigate != null) {
                      widget.onNavigate!(4); // AI Hub (includes Catalog Cleaner & Reconcile tools)
                    }
                  },
                ),
                const SizedBox(width: 8),
              ],
      ),
      body: AnimatedBuilder(
        animation: Listenable.merge([
          AppSettingsService().aiEnabledNotifier,
          AppSettingsService().aiBillScannerEnabledNotifier,
        ]),
        builder: (context, _) {
          if (!AppSettingsService().isAiBillScannerEnabled) {
            return _buildAiDisabledView(isMobile);
          }
          if (_isAnalyzing) {
            return const Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(strokeWidth: 3),
                  SizedBox(height: 14),
                  Text(
                    'Reading bill lines & matching against 11,919 catalog items...',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ],
              ),
            );
          }
          return _currentInvoice == null
              ? _buildEmptyUploadView(isMobile)
              : _buildInvoiceReviewView(isMobile, currencyFmt);
        },
      ),
    );
  }

  Widget _buildAiDisabledView(bool isMobile) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 480),
          padding: const EdgeInsets.all(28),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFFE2E8F0)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981).withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.bolt_rounded, color: Color(0xFF10B981), size: 34),
              ),
              const SizedBox(height: 18),
              const Text(
                'AI Bill Scanner Paused',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFF0F172A),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'OCR invoice ingestion and automatic SKU matching are turned OFF for this device in Settings to save battery and memory.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  color: Color(0xFF64748B),
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 22),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => widget.onNavigate?.call(6),
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('Open Settings'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: () async {
                      await AppSettingsService().setAiBillScannerEnabled(true);
                    },
                    icon: const Icon(Icons.bolt_rounded, size: 16),
                    label: const Text('Enable on this Device'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF10B981),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      elevation: 0,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyUploadView(bool isMobile) {
    return DropTarget(
      onDragEntered: (_) => setState(() => _isDragging = true),
      onDragExited: (_) => setState(() => _isDragging = false),
      onDragDone: (details) async {
        setState(() => _isDragging = false);
        if (details.files.isNotEmpty) {
          final file = details.files.first;
          await _processFile(file.name, null, file.path);
        }
      },
      child: Center(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(isMobile ? 16 : 32),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 650),
            padding: EdgeInsets.all(isMobile ? 24 : 40),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _isDragging
                    ? const Color(0xFF2563EB)
                    : const Color(0xFFE2E8F0),
                width: _isDragging ? 2.5 : 1.5,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 20,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFFEFF6FF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.cloud_upload_outlined,
                    size: 48,
                    color: Color(0xFF2563EB),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Upload Vendor Bill or Delivery Challan',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                const Text(
                  'Drag and drop invoice image, PDF, or text file here, or choose an option below:',
                  style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2563EB),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(Icons.file_open_outlined, size: 18),
                      label: const Text(
                        'Browse File',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: _pickInvoiceFile,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFCBD5E1)),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.content_paste_rounded,
                        size: 18,
                        color: Color(0xFF334155),
                      ),
                      label: const Text(
                        'Paste Text / Excel',
                        style: TextStyle(
                          color: Color(0xFF334155),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: _showPasteTextDialog,
                    ),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF9333EA)),
                        backgroundColor: const Color(0xFFFAF5FF),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 14,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      icon: const Icon(
                        Icons.science_outlined,
                        size: 18,
                        color: Color(0xFF9333EA),
                      ),
                      label: const Text(
                        'Load Demo Bill',
                        style: TextStyle(
                          color: Color(0xFF9333EA),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: _loadSampleInvoice,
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

  Widget _buildInvoiceReviewView(bool isMobile, NumberFormat currencyFmt) {
    final invoice = _currentInvoice!;

    return Column(
      children: [
        // 1. INVOICE HEADER BAR
        Container(
          color: Colors.white,
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 12 : 24,
            vertical: 12,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      invoice.vendorName,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Bill #${invoice.invoiceNumber} • Date: ${DateFormat('dd MMM yyyy').format(invoice.invoiceDate)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    currencyFmt.format(invoice.totalAmount),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w900,
                      color: Color(0xFF2563EB),
                    ),
                  ),
                  Text(
                    '${invoice.items.length} items (${invoice.acceptedCount} accepted)',
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF64748B),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'Discard Bill',
                icon: const Icon(Icons.close_rounded, color: Color(0xFF94A3B8)),
                onPressed: () => setState(() => _currentInvoice = null),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: Color(0xFFE2E8F0)),

        // 2. INTAKE ITEMS LIST
        Expanded(
          child: ListView.builder(
            padding: EdgeInsets.all(isMobile ? 12 : 20),
            itemCount: invoice.items.length,
            itemBuilder: (context, idx) {
              final line = invoice.items[idx];
              return _buildLineItemCard(line, idx + 1, isMobile, currencyFmt);
            },
          ),
        ),

        // 3. BOTTOM ACCEPTANCE BAR
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: isMobile ? 16 : 24,
            vertical: 14,
          ),
          decoration: BoxDecoration(
            color: Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.05),
                offset: const Offset(0, -3),
                blurRadius: 10,
              ),
            ],
          ),
          child: SafeArea(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Total Inward: ${invoice.totalAcceptedUnits.toInt()} Units',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'Ready to post to Master Inventory & Busy Reconciliation',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF10B981),
                    foregroundColor: Colors.white,
                    padding: EdgeInsets.symmetric(
                      horizontal: isMobile ? 16 : 24,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                  label: const Text(
                    'Accept & Post Goods Inward',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  onPressed: _showConfirmIntakeDialog,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLineItemCard(
    InvoiceLineItem line,
    int itemIndex,
    bool isMobile,
    NumberFormat currencyFmt,
  ) {
    Color statusColor;
    String statusLabel;

    switch (line.matchStatus) {
      case InvoiceMatchStatus.high:
        statusColor = const Color(0xFF10B981);
        statusLabel = 'HIGH MATCH';
        break;
      case InvoiceMatchStatus.medium:
        statusColor = const Color(0xFFF59E0B);
        statusLabel = 'MEDIUM';
        break;
      case InvoiceMatchStatus.manual:
        statusColor = const Color(0xFF2563EB);
        statusLabel = 'MANUAL LINK';
        break;
      case InvoiceMatchStatus.unmatched:
        statusColor = const Color(0xFFEF4444);
        statusLabel = 'UNMATCHED';
        break;
    }

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: line.isAccepted
              ? const Color(0xFFCBD5E1)
              : const Color(0xFFF1F5F9),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Checkbox(
                  value: line.isAccepted,
                  activeColor: const Color(0xFF10B981),
                  onChanged: line.matchedItem == null
                      ? null
                      : (val) {
                          setState(() => line.isAccepted = val ?? true);
                        },
                ),
                Text(
                  '#$itemIndex',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    line.rawDescription,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    statusLabel,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),

            // Matched Item Block
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.link_rounded,
                    size: 18,
                    color: Color(0xFF2563EB),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: line.matchedItem != null
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                line.matchedItem!.name,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              Text(
                                '${line.matchedItem!.group} • ${line.matchReason}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          )
                        : const Text(
                            'No catalog match found. Tap "Link Item" to select from database.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFFEF4444),
                            ),
                          ),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      side: const BorderSide(color: Color(0xFF93C5FD)),
                      backgroundColor: const Color(0xFFEFF6FF),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    icon: const Icon(
                      Icons.edit_note_rounded,
                      size: 16,
                      color: Color(0xFF2563EB),
                    ),
                    label: Text(
                      line.matchedItem != null ? 'Change' : 'Select Item',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF1D4ED8),
                      ),
                    ),
                    onPressed: () => _showItemPicker(line),
                  ),
                ],
              ),
            ),
            if (line.topSuggestions.length > 1) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Switch Candidate:',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF64748B),
                    ),
                  ),
                  for (final sug
                      in line.topSuggestions
                          .where((s) => s.item.id != line.matchedItem?.id)
                          .take(2))
                    InkWell(
                      onTap: () {
                        setState(() {
                          line.matchedItem = sug.item;
                          line.matchStatus = sug.status;
                          line.matchConfidence = sug.confidence;
                          line.matchReason = sug.reason;
                          line.isAccepted = true;
                        });
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEFF6FF),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: const Color(0xFFBFDBFE)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              sug.item.name,
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF1D4ED8),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              '${(sug.confidence * 100).toInt()}%',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Color(0xFF3B82F6),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),

            // Inward metrics & Before / After stock diff
            Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _buildMetricPill(
                        'Inward Qty',
                        '+${line.quantity.toInt()} ${line.unit}',
                        const Color(0xFF2563EB),
                      ),
                      const SizedBox(width: 8),
                      if (line.matchedItem != null)
                        _buildMetricPill(
                          'Stock Diff',
                          '${line.stockBefore.toInt()} → ${line.stockAfter.toInt()}',
                          const Color(0xFF10B981),
                        ),
                    ],
                  ),
                ),
                Text(
                  '${line.quantity.toInt()} × ₹${line.rate.toStringAsFixed(1)} = ${currencyFmt.format(line.amount)}',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF334155),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricPill(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            '$label: ',
            style: TextStyle(
              fontSize: 11,
              color: color,
              fontWeight: FontWeight.w500,
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 11.5,
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
