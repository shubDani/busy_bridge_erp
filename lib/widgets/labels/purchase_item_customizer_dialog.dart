import 'package:flutter/material.dart';
import '../../services/purchase_invoice_service.dart';
import '../../services/app_settings_service.dart';
import '../../services/app_theme_service.dart';
import '../../utils/utils.dart';
import 'secret_code_config_dialog.dart';

/// Modal dialog for reviewing and customizing items imported from purchase invoices.
/// Follows user requirements:
/// 1. Default sticker quantity is 1 sticker per item (editable).
/// 2. Purchase price is NEVER printed on stickers.
/// 3. Secret code is entered/added by the user themselves (with optional batch fill).
/// 4. Code type (QR Code vs Barcode) selectable per item or in bulk.
class PurchaseItemCustomizerDialog extends StatefulWidget {
  final List<PurchaseInvoiceHeader> invoices;
  final List<PurchaseInvoiceItem> initialItems;

  const PurchaseItemCustomizerDialog({
    super.key,
    required this.invoices,
    required this.initialItems,
  });

  @override
  State<PurchaseItemCustomizerDialog> createState() => _PurchaseItemCustomizerDialogState();
}

class _PurchaseItemCustomizerDialogState extends State<PurchaseItemCustomizerDialog> {
  late List<PurchaseInvoiceItem> _items;
  final Map<int, TextEditingController> _secretControllers = {};
  final Map<int, TextEditingController> _qtyControllers = {};

  @override
  void initState() {
    super.initState();
    _items = widget.initialItems;
    for (int i = 0; i < _items.length; i++) {
      _secretControllers[i] = TextEditingController(text: _items[i].secretCode);
      _qtyControllers[i] = TextEditingController(text: _items[i].stickerQty.toString());
    }
  }

  @override
  void dispose() {
    for (final c in _secretControllers.values) {
      c.dispose();
    }
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toggleSelectAll(bool select) {
    setState(() {
      for (final it in _items) {
        it.isSelected = select;
      }
    });
  }

  void _setAllCodeType(String codeType) {
    setState(() {
      for (final it in _items) {
        it.codeType = codeType;
      }
    });
  }

  void _resetAllQtyToOne() {
    setState(() {
      for (int i = 0; i < _items.length; i++) {
        _items[i].stickerQty = 1;
        _qtyControllers[i]?.text = '1';
      }
    });
  }

  Future<void> _autoFillRandomOrCustomCodes() async {
    final settings = AppSettingsService();
    await settings.init();
    if (!mounted) return;
    final res = await showDialog<SecretCodeConfigResult>(
      context: context,
      builder: (ctx) => SecretCodeConfigDialog(initialConfig: settings.defaultSecretCodeConfig),
    );
    if (res == null || !mounted) return;
    if (res.saveAsDefault) {
      await settings.setSecretCodeConfig(res.config);
    }
    setState(() {
      for (int i = 0; i < _items.length; i++) {
        if (_items[i].isSelected) {
          final code = res.config.generate();
          _items[i].secretCode = code;
          _secretControllers[i]?.text = code;
        }
      }
    });
  }

  Future<void> _batchSetSecretCode() async {
    final batchCtrl = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Batch Secret Code', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Enter a secret code to apply to all currently selected items:',
              style: TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: batchCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                hintText: 'e.g. AA, PRM, BHT',
                border: OutlineInputBorder(),
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(batchCtrl.text.trim()),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF007AFF),
              foregroundColor: Colors.white,
            ),
            child: const Text('Apply to Selected'),
          ),
        ],
      ),
    );

    if (result != null && mounted) {
      setState(() {
        for (int i = 0; i < _items.length; i++) {
          if (_items[i].isSelected) {
            _items[i].secretCode = result;
            _secretControllers[i]?.text = result;
          }
        }
      });
    }
  }

  void _confirmAndAdd() {
    // Sync current controller texts to model
    for (int i = 0; i < _items.length; i++) {
      _items[i].secretCode = _secretControllers[i]?.text.trim() ?? '';
      final parsedQty = int.tryParse(_qtyControllers[i]?.text.trim() ?? '') ?? 1;
      _items[i].stickerQty = parsedQty > 0 ? parsedQty : 1;
    }

    final selected = _items.where((i) => i.isSelected).toList();
    if (selected.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select at least one item to add.'),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    Navigator.of(context).pop(selected);
  }

  int get _selectedCount => _items.where((i) => i.isSelected).length;

  int get _totalStickersCount {
    int total = 0;
    for (int i = 0; i < _items.length; i++) {
      if (_items[i].isSelected) {
        final q = int.tryParse(_qtyControllers[i]?.text.trim() ?? '') ?? _items[i].stickerQty;
        total += (q > 0 ? q : 1);
      }
    }
    return total;
  }

  @override
  Widget build(BuildContext context) {
    final theme = AppThemeService();
    final width = ResponsiveLayout.dialogWidth(context, maxWidth: 880);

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
              color: const Color(0xFF34C759).withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.format_list_bulleted_add,
              color: Color(0xFF34C759),
              size: 22,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Configure Items for Labels',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: theme.primaryTextColor,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '1 sticker per item default • Secret codes entered by you • No purchase prices printed',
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Bulk action bar
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _toggleSelectAll(_selectedCount != _items.length),
                    icon: Icon(
                      _selectedCount == _items.length
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 16,
                    ),
                    label: Text(
                      _selectedCount == _items.length ? 'Deselect All' : 'Select All',
                      style: const TextStyle(fontSize: 12),
                    ),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      side: BorderSide(color: theme.borderColor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _setAllCodeType('QR Code'),
                    icon: const Icon(Icons.qr_code_2_rounded, size: 16),
                    label: const Text('All QR', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      side: BorderSide(color: theme.borderColor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => _setAllCodeType('Barcode'),
                    icon: const Icon(Icons.view_week_rounded, size: 16),
                    label: const Text('All Barcode', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      side: BorderSide(color: theme.borderColor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: _resetAllQtyToOne,
                    icon: const Icon(Icons.pin_rounded, size: 16),
                    label: const Text('Reset Qty to 1', style: TextStyle(fontSize: 12)),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      side: BorderSide(color: theme.borderColor),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _batchSetSecretCode,
                    icon: const Icon(Icons.vpn_key_outlined, size: 16),
                    label: const Text('Batch Secret Code', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF007AFF).withValues(alpha: 0.12),
                      foregroundColor: const Color(0xFF007AFF),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton.icon(
                    onPressed: _autoFillRandomOrCustomCodes,
                    icon: const Icon(Icons.casino_rounded, size: 16),
                    label: const Text('Random / Rule Auto-Fill', style: TextStyle(fontSize: 12)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0284C7).withValues(alpha: 0.12),
                      foregroundColor: const Color(0xFF0284C7),
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Invoices summary pill badge
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: theme.inputFillColor,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: theme.borderColor, width: 0.8),
              ),
              child: Row(
                children: [
                  Icon(Icons.inventory_2_outlined, size: 16, color: theme.secondaryTextColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'From ${widget.invoices.length} bill${widget.invoices.length == 1 ? '' : 's'}: '
                      '${widget.invoices.map((inv) => inv.vchNo).join(', ')}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: theme.secondaryTextColor,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '$_selectedCount of ${_items.length} items chosen',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF007AFF),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            // Item cards list
            Expanded(
              child: ListView.separated(
                itemCount: _items.length,
                separatorBuilder: (ctx, i) => const SizedBox(height: 8),
                itemBuilder: (ctx, idx) {
                  final it = _items[idx];
                  final isChecked = it.isSelected;
                  final secCtrl = _secretControllers[idx];
                  final qtyCtrl = _qtyControllers[idx];

                  return Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: isChecked ? theme.cardBackgroundColor : theme.inputFillColor.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isChecked
                            ? const Color(0xFF007AFF).withValues(alpha: 0.4)
                            : theme.borderColor.withValues(alpha: 0.6),
                        width: isChecked ? 1.2 : 0.8,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Row 1: Checkbox, Name, and Bill info
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Checkbox(
                              value: isChecked,
                              onChanged: (val) {
                                setState(() {
                                  it.isSelected = val ?? false;
                                });
                              },
                              activeColor: const Color(0xFF007AFF),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    it.itemName,
                                    style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13,
                                      color: isChecked
                                          ? theme.primaryTextColor
                                          : theme.secondaryTextColor,
                                    ),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Bill: ${it.vchNo} • ${it.partyName} • Invoiced: ${it.invoiceQty.toStringAsFixed(it.invoiceQty % 1 == 0 ? 0 : 2)} ${it.unit}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: theme.secondaryTextColor,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),

                        // Row 2: Sticker Qty, Code Type, and Secret Code Input
                        Padding(
                          padding: const EdgeInsets.only(left: 42),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              // Sticker Quantity
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Sticker Qty:',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.secondaryTextColor,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: 68,
                                    height: 32,
                                    child: TextField(
                                      controller: qtyCtrl,
                                      keyboardType: TextInputType.number,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.primaryTextColor,
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        contentPadding: const EdgeInsets.symmetric(vertical: 6),
                                        fillColor: theme.inputFillColor,
                                        filled: true,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(6),
                                          borderSide: BorderSide(color: theme.borderColor),
                                        ),
                                      ),
                                      onChanged: (val) {
                                        final q = int.tryParse(val.trim());
                                        if (q != null && q > 0) {
                                          it.stickerQty = q;
                                          setState(() {}); // refresh total count
                                        }
                                      },
                                    ),
                                  ),
                                ],
                              ),

                              // Code Type (QR vs Barcode)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Code Type:',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.secondaryTextColor,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    height: 32,
                                    padding: const EdgeInsets.symmetric(horizontal: 8),
                                    decoration: BoxDecoration(
                                      color: theme.inputFillColor,
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(color: theme.borderColor),
                                    ),
                                    child: DropdownButtonHideUnderline(
                                      child: DropdownButton<String>(
                                        value: it.codeType,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: theme.primaryTextColor,
                                        ),
                                        items: const [
                                          DropdownMenuItem(
                                            value: 'QR Code',
                                            child: Row(
                                              children: [
                                                Icon(Icons.qr_code_2, size: 15, color: Color(0xFF007AFF)),
                                                SizedBox(width: 4),
                                                Text('QR Code'),
                                              ],
                                            ),
                                          ),
                                          DropdownMenuItem(
                                            value: 'Barcode',
                                            child: Row(
                                              children: [
                                                Icon(Icons.view_week, size: 15, color: Color(0xFF34C759)),
                                                SizedBox(width: 4),
                                                Text('Barcode'),
                                              ],
                                            ),
                                          ),
                                        ],
                                        onChanged: (newType) {
                                          if (newType != null) {
                                            setState(() => it.codeType = newType);
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                ],
                              ),

                              // Secret Code Input (User Enters Themselves)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Secret Code:',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: theme.secondaryTextColor,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    width: 130,
                                    height: 32,
                                    child: TextField(
                                      controller: secCtrl,
                                      textCapitalization: TextCapitalization.characters,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                        color: theme.primaryTextColor,
                                        letterSpacing: 0.5,
                                      ),
                                      decoration: InputDecoration(
                                        isDense: true,
                                        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                                        hintText: 'User code...',
                                        hintStyle: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w400,
                                          color: theme.secondaryTextColor.withValues(alpha: 0.7),
                                        ),
                                        fillColor: theme.inputFillColor,
                                        filled: true,
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(6),
                                          borderSide: BorderSide(color: theme.borderColor),
                                        ),
                                      ),
                                      onChanged: (val) {
                                        it.secretCode = val.trim();
                                      },
                                    ),
                                  ),
                                ],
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
          onPressed: _selectedCount > 0 ? _confirmAndAdd : null,
          icon: const Icon(Icons.add_shopping_cart_rounded, size: 17),
          label: Text(
            _selectedCount == 0
                ? 'Select Items'
                : 'Add to Sheet ($_totalStickersCount stickers)',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF007AFF),
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      ],
    );
  }
}
