import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:printing/printing.dart';
import 'package:barcode_widget/barcode_widget.dart' as bw;
import '../../models/models.dart';
import '../../services/supabase_service.dart';
import '../../services/label_pdf_service.dart';
import '../../services/party_bill_pdf_service.dart';
import '../../services/app_theme_service.dart';
import '../../services/purchase_invoice_service.dart';
import '../../widgets/labels/purchase_invoice_picker_dialog.dart';
import '../../utils/utils.dart';

class LabelMakerScreen extends StatefulWidget {
  final void Function(int tabIndex)? onNavigate;
  const LabelMakerScreen({super.key, this.onNavigate});
  @override
  State<LabelMakerScreen> createState() => _LabelMakerScreenState();
}

class _LabelMakerScreenState extends State<LabelMakerScreen> {
  final SupabaseService _dbService = SupabaseService();
  final List<ItemModel> _labelItems = [];

  final _name = TextEditingController();
  final _len = TextEditingController();
  final _sec = TextEditingController();
  final _mrp = TextEditingController();
  final _qty = TextEditingController(text: '1');
  final _tm = TextEditingController(text: '15.15');
  final _lm = TextEditingController(text: '7.25');
  
  final FocusNode _nameFocus = FocusNode();

  String _type = 'AA', _unit = 'PCS', _format = 'QR', _hint = '';
  final Set<String> _codeTypes = {'AA', 'MD'};
  ItemModel? _activeItem;
  ItemModel? _selectedSourceItem;
  
  // ==============================================================
  // THE NEW STATE: Remembers exactly which physical slots are dead
  // ==============================================================
  final Set<int> _skippedSlots = {};

  @override
  void dispose() {
    _nameFocus.dispose();
    _name.dispose(); _len.dispose(); _sec.dispose(); 
    _mrp.dispose(); _qty.dispose(); _tm.dispose(); _lm.dispose();
    super.dispose();
  }

  void _promptAddCodeType(BuildContext context, Function(String) onAdded) {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('➕ Add New Code Type', style: TextStyle(fontWeight: FontWeight.bold)),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_\-]')),
          ],
          decoration: const InputDecoration(
            labelText: 'Code Type Name',
            hintText: 'e.g. AA, BB, CC',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
            onPressed: () {
              final val = ctrl.text.trim().toUpperCase();
              if (val.isNotEmpty) {
                Navigator.pop(ctx);
                setState(() {
                  _codeTypes.add(val);
                });
                onAdded(val);
              }
            },
            child: const Text('Add Type'),
          ),
        ],
      ),
    );
  }

  Widget _buildCodeTypeDropdown({
    required BuildContext context,
    required String selectedValue,
    required Function(String) onChanged,
    bool isDense = false,
  }) {
    final types = {..._codeTypes, selectedValue}.toList()..sort();
    return DropdownButtonFormField<String>(
      key: ValueKey(selectedValue),
      isExpanded: true,
      initialValue: selectedValue,
      items: [
        ...types.map((t) => DropdownMenuItem(value: t, child: Text(t))),
        const DropdownMenuItem(
          value: '__ADD_NEW__',
          child: Text('➕ Add New...', style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.bold)),
        ),
      ],
      onChanged: (v) {
        if (v == null) return;
        if (v == '__ADD_NEW__') {
          _promptAddCodeType(context, (newType) {
            onChanged(newType);
          });
        } else {
          onChanged(v);
        }
      },
      decoration: InputDecoration(labelText: 'Type', isDense: isDense),
    );
  }

  void _updateLivePreview() {
    if (_name.text.isNotEmpty || _activeItem != null) {
      final id = _selectedSourceItem != null && _selectedSourceItem!.name.trim() == _name.text.trim()
          ? _selectedSourceItem!.id
          : (_activeItem?.id.isNotEmpty == true ? _activeItem!.id : '17918008772828972');
      setState(() {
        _activeItem = ItemModel(
          id: id, 
          name: _name.text.isEmpty ? 'Sample Item' : _name.text, 
          length: _len.text, 
          codeType: _type, 
          secret: _sec.text, 
          unit: _unit, 
          mrp: _mrp.text, 
          format: _format,
        );
      });
    }
  }

  void _add() {
    if (_name.text.isEmpty || _sec.text.isEmpty) return;
    setState(() {
      final id = _selectedSourceItem != null && _selectedSourceItem!.name.trim() == _name.text.trim()
          ? _selectedSourceItem!.id
          : DateTime.now().microsecondsSinceEpoch.toString();
      final alias = _selectedSourceItem?.alias ?? '';
      final group = _selectedSourceItem?.group ?? '';

      final newItem = ItemModel(
        id: id, 
        name: _name.text, 
        alias: alias,
        group: group,
        length: _len.text, 
        codeType: _type, 
        secret: _sec.text, 
        unit: _unit, 
        mrp: _mrp.text, 
        format: _format, 
        stock: UnitHelper.parseQty(_qty.text, fallback: 1.0),
      );
      _labelItems.add(newItem);
      _activeItem = newItem; 
      _selectedSourceItem = null;
      _name.clear(); _len.clear(); _sec.clear(); _mrp.clear(); 
      _qty.text = '1'; _hint = '';
    });
  }

  void _editLabelItem(int index) {
    final item = _labelItems[index];
    final eName = TextEditingController(text: item.name);
    final eLen = TextEditingController(text: item.length);
    final eSec = TextEditingController(text: item.secret);
    final eMrp = TextEditingController(text: item.mrp);
    final eQty = TextEditingController(text: UnitHelper.formatQty(item.stock));
    String eType = item.codeType;
    String eUnit = UnitHelper.normalize(item.unit);
    String eFormat = item.format;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('✏️ Quick Edit Label', style: TextStyle(fontWeight: FontWeight.bold)),
          content: SizedBox(
            width: ResponsiveLayout.dialogWidth(context, maxWidth: 460),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: eName, decoration: const InputDecoration(labelText: 'Item Name')),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: eLen, decoration: const InputDecoration(labelText: 'Length'))),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(eType),
                          isExpanded: true,
                          initialValue: eType,
                          items: [
                            ...({..._codeTypes, eType}.toList()..sort()).map((t) => DropdownMenuItem(value: t, child: Text(t))),
                            const DropdownMenuItem(
                              value: '__ADD_NEW__',
                              child: Text('➕ Add New...', style: TextStyle(color: Color(0xFF2563EB), fontWeight: FontWeight.bold)),
                            ),
                          ],
                          onChanged: (v) {
                            if (v == null) return;
                            if (v == '__ADD_NEW__') {
                              _promptAddCodeType(context, (newType) {
                                setDialogState(() => eType = newType);
                              });
                            } else {
                              setDialogState(() => eType = v);
                            }
                          },
                          decoration: const InputDecoration(labelText: 'Type'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: eSec,
                          keyboardType: TextInputType.number,
                          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                          decoration: const InputDecoration(labelText: 'Secret Code'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: eUnit,
                          items: {...UnitHelper.standardUnits, eUnit}.map((u) => DropdownMenuItem(value: u, child: Text(u, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (v) => setDialogState(() => eUnit = v!),
                          decoration: const InputDecoration(labelText: 'Unit'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: eMrp, decoration: const InputDecoration(labelText: 'MRP'))),
                      const SizedBox(width: 8),
                      Expanded(child: DropdownButtonFormField<String>(initialValue: eFormat, items: ['QR', 'BARCODE'].map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(), onChanged: (v) => setDialogState(() => eFormat = v!))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: eQty, decoration: const InputDecoration(labelText: 'Qty'))),
                    ],
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.blue, foregroundColor: Colors.white),
              onPressed: () {
                setState(() {
                  _labelItems[index] = ItemModel(
                    id: item.id, name: eName.text, length: eLen.text, codeType: eType,
                    secret: eSec.text, unit: eUnit, mrp: eMrp.text, format: eFormat,
                    stock: UnitHelper.parseQty(eQty.text, fallback: 1.0), group: item.group, alias: item.alias,
                  );
                  if (_activeItem == item) _activeItem = _labelItems[index];
                });
                Navigator.pop(ctx);
              },
              child: const Text('Save Changes'),
            ),
          ],
        ),
      ),
    );
  }

  // ==============================================================
  // THE NEW UI: The Visual Grid Layout Editor
  // ==============================================================
  void _openLayoutEditor() {
    int totalItems = _labelItems.fold<int>(0, (sum, i) => sum + i.stock.toInt());
    if (totalItems == 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please add items to the sheet first!'), backgroundColor: Colors.orange));
      return;
    }

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            // Recalculate where items will fall based on current skips
            List<int> usedSlots = [];
            int currentSlot = 0;
            int itemsPlaced = 0;
            
            while (itemsPlaced < totalItems) {
              if (!_skippedSlots.contains(currentSlot)) {
                usedSlots.add(currentSlot);
                itemsPlaced++;
              }
              currentSlot++;
            }
            
            // Calculate how many pages we need to show
            int totalPages = ((currentSlot == 0 ? 0 : currentSlot - 1) ~/ 21) + 1;
            totalPages += 1; // Always show one extra empty page so they can skip future slots

            return AlertDialog(
              title: const Text('🎛️ Visual Sticker Sheet Editor', style: TextStyle(fontWeight: FontWeight.bold)),
              content: SizedBox(
                width: ResponsiveLayout.dialogWidth(context, maxWidth: 650),
                height: ResponsiveLayout.dialogHeight(context, maxHeight: 680),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Click on any physical slot below to mark it as "Missing/Used". Your labels will automatically flow around the dead slots!'),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ListView.builder(
                        itemCount: totalPages,
                        itemBuilder: (c, pIndex) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 24.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Paper Sheet ${pIndex + 1}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.blue)),
                                const SizedBox(height: 8),
                                Container(
                                  decoration: BoxDecoration(color: Colors.grey[200], border: Border.all(color: Colors.grey)),
                                  padding: const EdgeInsets.all(8),
                                  child: GridView.builder(
                                    shrinkWrap: true,
                                    physics: const NeverScrollableScrollPhysics(),
                                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                      crossAxisCount: 3, 
                                      childAspectRatio: 63.5 / 38.1,
                                      crossAxisSpacing: 4,
                                      mainAxisSpacing: 4
                                    ),
                                    itemCount: 21,
                                    itemBuilder: (c, slotIndex) {
                                      int absoluteSlot = (pIndex * 21) + slotIndex;
                                      bool isSkipped = _skippedSlots.contains(absoluteSlot);
                                      bool isUsed = usedSlots.contains(absoluteSlot);
                                      
                                      return InkWell(
                                        onTap: () {
                                          setDialogState(() {
                                            if (isSkipped) {
                                              _skippedSlots.remove(absoluteSlot);
                                            } else {
                                              _skippedSlots.add(absoluteSlot);
                                            }
                                          });
                                          // Update the parent screen so the dashboard numbers update
                                          setState(() {}); 
                                        },
                                        child: AnimatedContainer(
                                          duration: const Duration(milliseconds: 200),
                                          decoration: BoxDecoration(
                                            color: isSkipped ? Colors.red[100] : (isUsed ? Colors.blue[100] : Colors.white),
                                            border: Border.all(color: isSkipped ? Colors.red : (isUsed ? Colors.blue : Colors.grey)),
                                            borderRadius: BorderRadius.circular(4)
                                          ),
                                          child: Center(
                                            child: isSkipped 
                                              ? const Icon(Icons.close, color: Colors.red, size: 28)
                                              : (isUsed 
                                                  ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.print, color: Colors.blue, size: 18), Text('Print', style: TextStyle(color: Colors.blue, fontWeight: FontWeight.bold, fontSize: 11))])
                                                  : const Text('Empty', style: TextStyle(color: Colors.grey, fontSize: 11))),
                                          ),
                                        ),
                                      );
                                    }
                                  ),
                                )
                              ]
                            ),
                          );
                        }
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
                  onPressed: () {
                    setDialogState(() => _skippedSlots.clear());
                    setState(() {});
                  },
                  child: const Text('Reset All Skips'),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ],
            );
          }
        );
      }
    );
  }

  void _openPdfPreview() async {
    AppOverlay.showLoader(context, "Rendering Labels... (Please Wait)");
    
    try {
      final queue = _labelItems.map((e) => MapEntry(e, e.stock.toInt())).toList();
      final bytes = await LabelPdfService.generateSt21Sheet(
        queue: queue,
        skippedSlots: _skippedSlots,
        topMarginMm: double.tryParse(_tm.text) ?? 15.15,
        leftMarginMm: double.tryParse(_lm.text) ?? 7.25,
      );
      
      if (mounted) AppOverlay.hideLoader(context);
      
      if (mounted) {
        Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Full Label Sheet Preview')),
          body: PdfPreview(
            build: (format) async => bytes,
            useActions: true,
            canChangePageFormat: false,
          ),
        )));
      }
    } catch (e) {
      if (mounted) AppOverlay.hideLoader(context);
      debugPrint("PDF Generation Error: $e");
    }
  }

  Future<void> _directPrint() async {
    if (_labelItems.isEmpty) return;
    AppOverlay.showLoader(context, "Rendering & Sending to Printer...");
    try {
      final bytes = await LabelPdfService.generateSt21Sheet(
        queue: _labelItems.map((e) => MapEntry(e, e.stock.toInt())).toList(), 
        skippedSlots: _skippedSlots,
        topMarginMm: double.tryParse(_tm.text) ?? 15.15, 
        leftMarginMm: double.tryParse(_lm.text) ?? 7.25,
      );
      if (!mounted) return;
      AppOverlay.hideLoader(context);
      await LabelPdfService.printDirect(bytes);
    } catch (e) {
      if (mounted) AppOverlay.hideLoader(context);
      debugPrint("Print Error: $e");
    }
  }

  Future<void> _importFromPurchaseInvoice() async {
    final List<PurchaseInvoiceItem>? result = await showDialog<List<PurchaseInvoiceItem>>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => const PurchaseInvoicePickerDialog(),
    );

    if (result == null || result.isEmpty) return;

    setState(() {
      for (final it in result) {
        final codeType = it.codeType;
        final format = codeType == 'Barcode' ? 'BARCODE' : 'QR';

        _labelItems.add(
          ItemModel(
            id: it.itemCode.isNotEmpty ? it.itemCode : DateTime.now().microsecondsSinceEpoch.toString(),
            name: it.itemName,
            alias: it.itemAlias,
            group: '',
            length: '',
            codeType: codeType,
            secret: it.secretCode, // User enters code directly
            unit: it.unit,
            mrp: '', // Purchase price is strictly confidential and NEVER printed!
            format: format,
            stock: it.stickerQty.toDouble(), // Default 1 sticker per item
          ),
        );
      }
      _activeItem = _labelItems.last;
    });

    if (mounted) {
      final totalStickers = result.fold<int>(0, (sum, i) => sum + i.stickerQty);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '✅ Added ${result.length} item(s) ($totalStickers sticker${totalStickers == 1 ? '' : 's'}) from purchase invoice!',
          ),
          backgroundColor: const Color(0xFF34C759),
          duration: const Duration(seconds: 4),
        ),
      );
    }
  }

  Widget _buildPreviewBox() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Live Selected Preview (ST-21 Size)', style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 63.5 / 38.1,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(color: Colors.grey, style: BorderStyle.solid, width: 2),
              borderRadius: BorderRadius.circular(8),
            ),
            child: _activeItem == null
                ? const Center(child: Text('Type or click a row to preview', style: TextStyle(color: Colors.grey)))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        PartyBillPdfService.defaultCompanyName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 9.5, color: Color(0xFF334155), letterSpacing: 0.2),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _activeItem!.name.isEmpty ? 'Sample Item Name' : _activeItem!.name.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      const SizedBox(height: 3),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(_activeItem!.length.isNotEmpty ? 'Len: ${_activeItem!.length} | ${_activeItem!.unit}' : 'Unit: ${_activeItem!.unit}', style: const TextStyle(fontSize: 10)),
                          if (_activeItem!.mrp.isNotEmpty)
                            Text(
                              'MRP: Rs. ${_activeItem!.mrp.replaceAll('₹', '').replaceAll(RegExp(r'^Rs\.?\s*', caseSensitive: false), '').trim()}',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
                            ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _activeItem!.secret.isNotEmpty ? '${_activeItem!.codeType}-${_activeItem!.secret}' : _activeItem!.codeType, 
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)
                      ),
                      const Spacer(),
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.only(top: 4),
                          child: _activeItem!.format == 'QR'
                              ? Center(
                                  child: bw.BarcodeWidget(
                                    barcode: bw.Barcode.qrCode(),
                                    data: '${_activeItem!.name} | ${_activeItem!.codeType}-${_activeItem!.secret}',
                                    width: 54,
                                    height: 54,
                                  ),
                                )
                              : Center(
                                  child: bw.BarcodeWidget(
                                    barcode: bw.Barcode.code128(),
                                    data: _activeItem!.name.trim().isNotEmpty ? _activeItem!.name.trim() : 'Sample Item Name',
                                    drawText: true,
                                    style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
                                    height: 42,
                                  ),
                                ),
                        ),
                      )
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildFormCard(List<ItemModel> allItems, bool isMobile) {
    return Card(
      child: Padding(
        padding: EdgeInsets.all(isMobile ? 10.0 : 12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SmartSearchDropdown(
              allItems: allItems,
              controller: _name,
              focusNode: _nameFocus,
              hintText: 'Type item name or alias to pull info...',
              icon: Icons.search,
              onSelected: (item) {
                setState(() {
                  _selectedSourceItem = item;
                  _name.text = item.name;
                  _type = item.codeType;
                  _sec.text = item.secret;
                  _mrp.text = item.mrp;
                  _len.text = item.length;
                  _format = item.format;
                  _unit = UnitHelper.normalize(item.unit);
                  _hint = '✓ Loaded from Database: ${item.name}';
                });
                _updateLivePreview();
              },
              onChanged: (val) {
                if (val.isEmpty) {
                  setState(() {
                    _selectedSourceItem = null;
                    _hint = '';
                  });
                } else {
                  setState(() {
                    if (_selectedSourceItem != null && _selectedSourceItem!.name.trim() != val.trim()) {
                      _selectedSourceItem = null;
                    }
                    _hint = 'New Item (Not in DB)';
                  });
                }
                _updateLivePreview();
              },
            ),
            if (_hint.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4.0),
                child: Text(_hint, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: _hint.startsWith('✓') ? Colors.green : Colors.orange)),
              ),
            const SizedBox(height: 10),

            // Form Fields Responsive Grid
            if (isMobile) ...[
              Row(
                children: [
                  Expanded(child: TextField(controller: _len, decoration: const InputDecoration(labelText: 'Length', isDense: true), onChanged: (_) => _updateLivePreview())),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildCodeTypeDropdown(
                      context: context,
                      selectedValue: _type,
                      isDense: true,
                      onChanged: (v) {
                        setState(() => _type = v);
                        _updateLivePreview();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _sec,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Secret Code', isDense: true),
                      onChanged: (_) => _updateLivePreview(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('unit_m_$_unit'),
                      isExpanded: true,
                      initialValue: UnitHelper.normalize(_unit),
                      items: {...UnitHelper.standardUnits, UnitHelper.normalize(_unit)}.map((u) => DropdownMenuItem(value: u, child: Text(u, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _unit = v);
                          _updateLivePreview();
                        }
                      },
                      decoration: const InputDecoration(labelText: 'Unit', isDense: true),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(child: TextField(controller: _mrp, decoration: const InputDecoration(labelText: 'MRP (Rs.)', isDense: true), onChanged: (_) => _updateLivePreview())),
                  const SizedBox(width: 8),
                  Expanded(child: DropdownButtonFormField<String>(isExpanded: true, initialValue: _format, items: ['QR', 'BARCODE'].map((f) => DropdownMenuItem(value: f, child: Text(f))).toList(), onChanged: (v) { setState(() => _format = v!); _updateLivePreview(); }, decoration: const InputDecoration(labelText: 'Format', isDense: true))),
                  const SizedBox(width: 8),
                  SizedBox(width: 60, child: TextField(controller: _qty, decoration: const InputDecoration(labelText: 'Qty', isDense: true))),
                ],
              ),
            ] else ...[
              Row(
                children: [
                  Expanded(child: TextField(controller: _len, decoration: const InputDecoration(labelText: 'Length'), onChanged: (_) => _updateLivePreview())),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _buildCodeTypeDropdown(
                      context: context,
                      selectedValue: _type,
                      isDense: false,
                      onChanged: (v) {
                        setState(() => _type = v);
                        _updateLivePreview();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _sec,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: const InputDecoration(labelText: 'Secret Code'),
                      onChanged: (_) => _updateLivePreview(),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('unit_d_$_unit'),
                      isExpanded: true,
                      initialValue: UnitHelper.normalize(_unit),
                      items: {...UnitHelper.standardUnits, UnitHelper.normalize(_unit)}.map((u) => DropdownMenuItem<String>(value: u, child: Text(u, overflow: TextOverflow.ellipsis))).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _unit = v);
                          _updateLivePreview();
                        }
                      },
                      decoration: const InputDecoration(labelText: 'Unit'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: _mrp, decoration: const InputDecoration(labelText: 'MRP'), onChanged: (_) => _updateLivePreview())),
                  const SizedBox(width: 8),
                  Expanded(child: DropdownButtonFormField<String>(isExpanded: true, initialValue: _format, items: ['QR', 'BARCODE'].map((f) => DropdownMenuItem<String>(value: f, child: Text(f))).toList(), onChanged: (v) { setState(() => _format = v!); _updateLivePreview(); }, decoration: const InputDecoration(labelText: 'Format'))),
                  const SizedBox(width: 8),
                  SizedBox(width: 70, child: TextField(controller: _qty, decoration: const InputDecoration(labelText: 'Qty'))),
                ],
              ),
            ],
            const SizedBox(height: 12),

            Wrap(
              spacing: 8.0,
              runSpacing: 8.0,
              alignment: WrapAlignment.spaceBetween,
              children: [
                Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue,
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(horizontal: isMobile ? 16 : 24, vertical: isMobile ? 10 : 14),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add to Sheet'),
                      onPressed: _add,
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0284C7),
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 18, vertical: isMobile ? 10 : 14),
                      ),
                      icon: const Icon(Icons.receipt_long_rounded, size: 18),
                      label: Text(isMobile ? 'From Purchase' : '📥 Add from Purchase Invoice'),
                      onPressed: _importFromPurchaseInvoice,
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8.0,
                  runSpacing: 8.0,
                  children: [
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber[700],
                        foregroundColor: Colors.white,
                        padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 16, vertical: isMobile ? 10 : 14),
                      ),
                      icon: const Icon(Icons.view_comfy_alt, size: 18),
                      label: Text(isMobile ? '🎛️ Configure Sheet' : '🎛️ Configure Sheet Layout (Skips)'),
                      onPressed: _openLayoutEditor,
                    ),
                    SizedBox(width: 55, child: TextField(controller: _tm, decoration: const InputDecoration(labelText: 'Top M', isDense: true))),
                    SizedBox(width: 55, child: TextField(controller: _lm, decoration: const InputDecoration(labelText: 'Left M', isDense: true))),
                  ],
                )
              ],
            )
          ],
        ),
      ),
    );
  }

  Widget _buildQueueTable() {
    return Container(
      decoration: BoxDecoration(border: Border.all(color: const Color(0xFFCBD5E1)), borderRadius: BorderRadius.circular(6), color: Colors.white),
      child: SingleChildScrollView(
        scrollDirection: Axis.vertical,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: DataTable(
            showCheckboxColumn: false,
            columns: const [
              DataColumn(label: Text('Item')),
              DataColumn(label: Text('Len')),
              DataColumn(label: Text('Code')),
              DataColumn(label: Text('Unit')),
              DataColumn(label: Text('MRP')),
              DataColumn(label: Text('Qty')),
              DataColumn(label: Text('Action')),
            ],
            rows: _labelItems.asMap().entries.map((e) => DataRow(
              onSelectChanged: (selected) {
                if (selected != null && selected) setState(() => _activeItem = e.value);
              },
              cells: [
                DataCell(Text(e.value.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                DataCell(Text(e.value.length)),
                DataCell(Text('${e.value.codeType}-${e.value.secret}')),
                DataCell(Text(UnitHelper.normalize(e.value.unit))),
                DataCell(Text(e.value.mrp)),
                DataCell(Text(UnitHelper.formatQty(e.value.stock), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                DataCell(Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.edit, color: Colors.blue, size: 18),
                      onPressed: () => _editLabelItem(e.key),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete, color: Colors.red, size: 18),
                      onPressed: () {
                        setState(() {
                          if (_activeItem == _labelItems[e.key]) _activeItem = null;
                          _labelItems.removeAt(e.key);
                        });
                      },
                    ),
                  ],
                )),
              ],
            )).toList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isMobile = ResponsiveLayout.isMobile(context);
    int total = _labelItems.fold<int>(0, (sum, i) => sum + i.stock.toInt());
    
    return StreamBuilder<List<ItemModel>>(
      stream: _dbService.itemsStream,
      builder: (context, snapshot) {
        final allItems = snapshot.data ?? [];
        for (final it in allItems) {
          if (it.codeType.trim().isNotEmpty) {
            _codeTypes.add(it.codeType.trim());
          }
        }
        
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
                  isMobile ? 'Label Maker' : 'Label Maker Pro (ST-21)',
                  style: TextStyle(fontSize: isMobile ? 17 : 19, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            actions: [
              if (isMobile) ...[
                IconButton(
                  icon: const Icon(Icons.receipt_long_rounded, color: Color(0xFF0284C7)),
                  tooltip: 'Import from Purchase',
                  onPressed: _importFromPurchaseInvoice,
                ),
                IconButton(
                  icon: Icon(Icons.picture_as_pdf, color: AppThemeService().secondaryTextColor),
                  tooltip: 'Preview Full Sheet',
                  onPressed: _labelItems.isEmpty ? null : _openPdfPreview,
                ),
                IconButton(
                  icon: Icon(Icons.print, color: AppThemeService().primaryTextColor),
                  tooltip: 'Direct Print',
                  onPressed: _labelItems.isEmpty ? null : _directPrint,
                ),
              ] else ...[
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0284C7), foregroundColor: Colors.white),
                  icon: const Icon(Icons.receipt_long_rounded),
                  label: const Text('Add from Purchase'),
                  onPressed: _importFromPurchaseInvoice,
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF64748B), foregroundColor: Colors.white),
                  icon: const Icon(Icons.picture_as_pdf),
                  label: const Text('Preview Full Sheet'),
                  onPressed: _labelItems.isEmpty ? null : _openPdfPreview,
                ),
                const SizedBox(width: 8),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
                  icon: const Icon(Icons.print),
                  label: const Text('Direct Print'),
                  onPressed: _labelItems.isEmpty ? null : _directPrint,
                ),
                const SizedBox(width: 16),
              ],
            ],
          ),
          body: Padding(
            padding: EdgeInsets.all(isMobile ? 8.0 : 12.0),
            child: isMobile
                // ==========================================
                // MOBILE SINGLE-COLUMN FLOW
                // ==========================================
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFormCard(allItems, true),
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6.0),
                        child: Text(
                          'Payload: $total labels | ${_skippedSlots.length} dead slots',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.blue),
                        ),
                      ),
                      Expanded(child: _buildQueueTable()),
                    ],
                  )
                // ==========================================
                // DESKTOP & TABLET TWO-COLUMN LAYOUT
                // ==========================================
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildFormCard(allItems, false),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8.0),
                              child: Text(
                                'Total Payload: $total labels | ${_skippedSlots.length} dead slots marked | Click "Configure Layout" to see exact sheets',
                                style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.blue),
                              ),
                            ),
                            Expanded(child: _buildQueueTable()),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: _buildPreviewBox(),
                      ),
                    ],
                  ),
          ),
        );
      },
    );
  }
}