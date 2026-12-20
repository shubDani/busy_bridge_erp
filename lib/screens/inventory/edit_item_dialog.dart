import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/models.dart';
import '../../services/app_settings_service.dart';
import '../../services/supabase_service.dart';
import '../../widgets/labels/secret_code_config_dialog.dart';
import '../../utils/utils.dart';

class EditItemDialog extends StatefulWidget {
  final ItemModel? item;
  final List<String> existingGroups;
  const EditItemDialog({super.key, this.item, required this.existingGroups});
  @override
  State<EditItemDialog> createState() => _EditItemDialogState();
}

class _EditItemDialogState extends State<EditItemDialog> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _name,
      _alias,
      _group,
      _stock,
      _mrp,
      _hsnCode,
      _len,
      _secret,
      _salePrice,
      _purchasePrice;
  late String _unit, _codeType, _format;
  late Set<String> _codeTypes;

  @override
  void initState() {
    super.initState();
    final it = widget.item;
    _name = TextEditingController(text: it?.name ?? '');
    _alias = TextEditingController(text: it?.alias ?? '');
    _group = TextEditingController(text: it?.group ?? '');
    _stock = TextEditingController(text: UnitHelper.formatQty(it?.stock ?? 0));
    _mrp = TextEditingController(text: it?.mrp ?? '');
    _hsnCode = TextEditingController(text: it?.hsnCode ?? '');
    _len = TextEditingController(text: it?.length ?? '');
    _secret = TextEditingController(
      text: (it != null && it.secret.trim().isNotEmpty)
          ? it.secret
          : (it == null ? AppSettingsService().generateDefaultSecretCode() : ''),
    );
    if (it == null) {
      AppSettingsService().init().then((_) {
        if (mounted && _secret.text.trim().isEmpty) {
          setState(() => _secret.text = AppSettingsService().generateDefaultSecretCode());
        }
      });
    }
    _salePrice = TextEditingController(
      text: (it != null && it.salePrice > 0)
          ? (it.salePrice % 1 == 0
                ? it.salePrice.toInt().toString()
                : it.salePrice.toStringAsFixed(2))
          : '',
    );
    _purchasePrice = TextEditingController(
      text: (it != null && it.effectivePurchasePrice > 0)
          ? (it.effectivePurchasePrice % 1 == 0
                ? it.effectivePurchasePrice.toInt().toString()
                : it.effectivePurchasePrice.toStringAsFixed(2))
          : '',
    );
    _unit = UnitHelper.normalize(it?.unit);
    _codeType = it?.codeType ?? 'AA';
    _format = it?.format ?? 'QR';
    final dynamicTypes = SupabaseService().currentItems
        .map((e) => e.codeType.trim())
        .where((t) => t.isNotEmpty);
    _codeTypes = {'AA', 'MD', _codeType, ...dynamicTypes};

    final allItems = SupabaseService().currentItems;
    _isPackagingChild = it?.isPackagingChild ?? false;
    if (_isPackagingChild && it?.packagingParentId != null) {
      _selectedParentItem = allItems
          .where((e) => e.id == it!.packagingParentId)
          .firstOrNull;
    }
    _packagingFactor = TextEditingController(
      text: (it != null && it.packagingFactor > 0)
          ? (it.packagingFactor % 1 == 0
              ? it.packagingFactor.toInt().toString()
              : it.packagingFactor.toStringAsFixed(1))
          : '8',
    );
  }

  bool _isPackagingChild = false;
  ItemModel? _selectedParentItem;
  late TextEditingController _packagingFactor;

  @override
  void dispose() {
    _name.dispose();
    _alias.dispose();
    _group.dispose();
    _stock.dispose();
    _mrp.dispose();
    _hsnCode.dispose();
    _len.dispose();
    _secret.dispose();
    _salePrice.dispose();
    _purchasePrice.dispose();
    _packagingFactor.dispose();
    super.dispose();
  }

  Future<void> _openSecretRuleDialog() async {
    final settings = AppSettingsService();
    await settings.init();
    if (!mounted) return;
    final res = await showDialog<SecretCodeConfigResult>(
      context: context,
      builder: (ctx) => SecretCodeConfigDialog(initialConfig: settings.defaultSecretCodeConfig),
    );
    if (res == null || !mounted) return;
    setState(() => _secret.text = res.generatedCode);
    if (res.saveAsDefault) {
      await settings.setSecretCodeConfig(res.config);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Saved Secret Code default: ${res.config.mode.displayName}'),
          backgroundColor: const Color(0xFF0284C7),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  void _promptAddCodeType() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          '➕ Add New Code Type',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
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
              final val = ctrl.text.trim().toUpperCase();
              if (val.isNotEmpty) {
                Navigator.pop(ctx);
                setState(() {
                  _codeTypes.add(val);
                  _codeType = val;
                });
              }
            },
            child: const Text('Add Type'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.item == null ? 'Add New Item' : 'Edit Item',
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 440),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  decoration: const InputDecoration(labelText: 'Item Name *'),
                  validator: (v) => v!.isEmpty ? 'Required' : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _alias,
                  decoration: const InputDecoration(labelText: 'Alias'),
                ),
                const SizedBox(height: 10),
                Autocomplete<String>(
                  initialValue: TextEditingValue(text: _group.text),
                  optionsBuilder: (tv) => widget.existingGroups.where(
                    (g) => g.toLowerCase().contains(tv.text.toLowerCase()),
                  ),
                  onSelected: (v) => _group.text = v,
                  fieldViewBuilder: (ctx, ctrl, fNode, _) {
                    _group = ctrl;
                    return TextFormField(
                      controller: ctrl,
                      focusNode: fNode,
                      decoration: const InputDecoration(
                        labelText: 'Parent Group',
                      ),
                    );
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _stock,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                  ],
                  decoration: InputDecoration(
                    labelText: 'Current Stock ($_unit)',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(_codeType),
                        isExpanded: true,
                        initialValue: _codeType,
                        items: [
                          ...({..._codeTypes, _codeType}.toList()..sort()).map(
                            (t) => DropdownMenuItem(value: t, child: Text(t)),
                          ),
                          const DropdownMenuItem(
                            value: '__ADD_NEW__',
                            child: Text(
                              '➕ Add New...',
                              style: TextStyle(
                                color: Color(0xFF2563EB),
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v == null) return;
                          if (v == '__ADD_NEW__') {
                            _promptAddCodeType();
                          } else {
                            setState(() => _codeType = v);
                          }
                        },
                        decoration: const InputDecoration(labelText: 'Type'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _secret,
                        textCapitalization: TextCapitalization.characters,
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[a-zA-Z0-9_\-]')),
                        ],
                        decoration: InputDecoration(
                          labelText: 'Secret Code',
                          suffixIcon: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.casino_rounded, size: 18),
                                tooltip: 'Generate Random / Default Code',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                onPressed: () => setState(
                                  () => _secret.text = AppSettingsService().generateDefaultSecretCode(),
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.tune_rounded, size: 18),
                                tooltip: 'Custom Secret Code Setup & Save Default',
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                                onPressed: _openSecretRuleDialog,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _hsnCode,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'HSN Code',
                    hintText: 'Tax classification code',
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: _unit,
                        items: {...UnitHelper.standardUnits, _unit}
                            .map(
                              (u) => DropdownMenuItem(value: u, child: Text(u)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _unit = v!),
                        decoration: const InputDecoration(labelText: 'Unit'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _mrp,
                        decoration: const InputDecoration(labelText: 'MRP (₹)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _salePrice,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Sale Price (₹)',
                          hintText: 'Selling Price',
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextFormField(
                        controller: _purchasePrice,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Purchase Price (₹)',
                          hintText: 'Landed cost incl. transport',
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue.shade100),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: const Text(
                          'Bulk Packaging Link (Box ↔ Piece)',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                        ),
                        subtitle: const Text(
                          'Enable if this item is unpacked from a master bulk box (e.g. 1 Box = 8 Packets)',
                          style: TextStyle(fontSize: 11),
                        ),
                        value: _isPackagingChild,
                        onChanged: (val) => setState(() => _isPackagingChild = val),
                      ),
                      if (_isPackagingChild) ...[
                        const SizedBox(height: 8),
                        Autocomplete<ItemModel>(
                          initialValue: TextEditingValue(text: _selectedParentItem?.name ?? ''),
                          displayStringForOption: (item) => '${item.name} (${item.unit})',
                          optionsBuilder: (tv) {
                            if (tv.text.isEmpty) return const Iterable<ItemModel>.empty();
                            return SupabaseService().currentItems.where(
                              (item) => item.id != widget.item?.id &&
                                  (item.name.toLowerCase().contains(tv.text.toLowerCase()) ||
                                   item.alias.toLowerCase().contains(tv.text.toLowerCase())),
                            ).take(15);
                          },
                          onSelected: (item) {
                            setState(() => _selectedParentItem = item);
                          },
                          fieldViewBuilder: (ctx, ctrl, fNode, _) {
                            return TextFormField(
                              controller: ctrl,
                              focusNode: fNode,
                              decoration: InputDecoration(
                                labelText: 'Parent Master Box Item',
                                hintText: 'Search bulk container (e.g. BOX)...',
                                helperText: _selectedParentItem != null
                                    ? 'Selected: ${_selectedParentItem!.name} (Stock: ${_selectedParentItem!.stock.toStringAsFixed(0)} ${_selectedParentItem!.unit})'
                                    : null,
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 10),
                        TextFormField(
                          controller: _packagingFactor,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
                          ],
                          decoration: InputDecoration(
                            labelText: 'Units per Box (Factor)',
                            hintText: 'e.g. 8 (1 Box = 8 $_unit)',
                            helperText: 'How many $_unit are contained in 1 Master Box',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF2563EB),
            foregroundColor: Colors.white,
          ),
          onPressed: () async {
            if (!_formKey.currentState!.validate()) return;
            final factor = _isPackagingChild
                ? (double.tryParse(_packagingFactor.text.trim()) ?? 0.0)
                : 0.0;
            final newItem = ItemModel(
              id: widget.item?.id ?? '',
              name: _name.text.trim(),
              alias: _alias.text.trim(),
              group: _group.text.trim(),
              stock: UnitHelper.parseQty(_stock.text, fallback: 0.0),
              mrp: _mrp.text.trim(),
              hsnCode: _hsnCode.text.trim(),
              salePrice: double.tryParse(_salePrice.text.trim()) ?? 0.0,
              purchasePrice: double.tryParse(_purchasePrice.text.trim()) ?? 0.0,
              length: _len.text.trim(),
              secret: _secret.text.trim(),
              codeType: _codeType,
              unit: _unit,
              format: _format,
              lastSupplier: widget.item?.lastSupplier ?? '',
              lastPurchaseRate: widget.item?.lastPurchaseRate ?? 0.0,
              lastPurchaseDate: widget.item?.lastPurchaseDate ?? '',
              lastPurchaseInvoice: widget.item?.lastPurchaseInvoice ?? '',
              packagingParentId: (_isPackagingChild && _selectedParentItem != null)
                  ? _selectedParentItem!.id
                  : null,
              packagingFactor: factor,
            );
            AppOverlay.showLoader(context, "Saving record...");
            if (widget.item == null) {
              await SupabaseService().saveItem(newItem);
            } else {
              await SupabaseService().updateItemWithAudit(
                widget.item!,
                newItem,
              );
            }
            if (context.mounted) {
              AppOverlay.hideLoader(context);
              Navigator.pop(context);
            }
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
