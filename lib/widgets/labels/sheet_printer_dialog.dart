import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import '../../models/label_sheet_preset.dart';
import '../../services/label_pdf_service.dart';
import '../../utils/responsive_layout.dart';

class SheetPrinterConfigResult {
  final LabelSheetPreset preset;
  final LabelSheetPreset customPreset;
  final LabelPrinterType printerType;
  final String printerName;
  final double topMarginMm;
  final double leftMarginMm;
  final bool showCutBorders;
  final bool saveAsDefault;

  const SheetPrinterConfigResult({
    required this.preset,
    required this.customPreset,
    required this.printerType,
    required this.printerName,
    required this.topMarginMm,
    required this.leftMarginMm,
    required this.showCutBorders,
    required this.saveAsDefault,
  });
}

class SheetPrinterConfigDialog extends StatefulWidget {
  final LabelSheetPreset initialPreset;
  final LabelSheetPreset initialCustomPreset;
  final LabelPrinterType initialPrinterType;
  final String initialPrinterName;
  final double initialTopMarginMm;
  final double initialLeftMarginMm;
  final bool initialShowCutBorders;

  const SheetPrinterConfigDialog({
    super.key,
    required this.initialPreset,
    required this.initialCustomPreset,
    required this.initialPrinterType,
    required this.initialPrinterName,
    required this.initialTopMarginMm,
    required this.initialLeftMarginMm,
    required this.initialShowCutBorders,
  });

  @override
  State<SheetPrinterConfigDialog> createState() => _SheetPrinterConfigDialogState();
}

class _SheetPrinterConfigDialogState extends State<SheetPrinterConfigDialog> {
  late String _selectedPresetId;
  late LabelSheetPreset _customPreset;
  late LabelPrinterType _printerType;
  late String _printerName;
  late bool _showCutBorders;

  late final TextEditingController _topMarginCtrl;
  late final TextEditingController _leftMarginCtrl;
  late final TextEditingController _pageWCtrl;
  late final TextEditingController _pageHCtrl;
  late final TextEditingController _colsCtrl;
  late final TextEditingController _rowsCtrl;
  late final TextEditingController _labelWCtrl;
  late final TextEditingController _labelHCtrl;
  late final TextEditingController _hGapCtrl;
  late final TextEditingController _vGapCtrl;

  List<Printer> _printers = const [];
  bool _loadingPrinters = true;

  @override
  void initState() {
    super.initState();
    _selectedPresetId = widget.initialPreset.id;
    _customPreset = widget.initialCustomPreset;
    _printerType = widget.initialPrinterType;
    _printerName = widget.initialPrinterName;
    _showCutBorders = widget.initialShowCutBorders;

    _topMarginCtrl = TextEditingController(text: widget.initialTopMarginMm.toString());
    _leftMarginCtrl = TextEditingController(text: widget.initialLeftMarginMm.toString());
    _pageWCtrl = TextEditingController(text: _customPreset.pageWidthMm.toString());
    _pageHCtrl = TextEditingController(text: _customPreset.pageHeightMm.toString());
    _colsCtrl = TextEditingController(text: _customPreset.columns.toString());
    _rowsCtrl = TextEditingController(text: _customPreset.rows.toString());
    _labelWCtrl = TextEditingController(text: _customPreset.labelWidthMm.toString());
    _labelHCtrl = TextEditingController(text: _customPreset.labelHeightMm.toString());
    _hGapCtrl = TextEditingController(text: _customPreset.hGapMm.toString());
    _vGapCtrl = TextEditingController(text: _customPreset.vGapMm.toString());

    _loadPrinters();
  }

  @override
  void dispose() {
    _topMarginCtrl.dispose();
    _leftMarginCtrl.dispose();
    _pageWCtrl.dispose();
    _pageHCtrl.dispose();
    _colsCtrl.dispose();
    _rowsCtrl.dispose();
    _labelWCtrl.dispose();
    _labelHCtrl.dispose();
    _hGapCtrl.dispose();
    _vGapCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrinters() async {
    setState(() => _loadingPrinters = true);
    final found = await LabelPdfService.listAvailablePrinters();
    if (!mounted) return;
    setState(() {
      _printers = found;
      _loadingPrinters = false;
    });
  }

  LabelSheetPreset _buildCustomFromControllers() {
    return _customPreset.copyWith(
      id: LabelSheetPresets.customId,
      category: LabelSheetCategory.custom,
      recommendedPrinter: _printerType,
      pageWidthMm: (double.tryParse(_pageWCtrl.text) ?? 210.0).clamp(30.0, 450.0),
      pageHeightMm: (double.tryParse(_pageHCtrl.text) ?? 297.0).clamp(15.0, 450.0),
      columns: (int.tryParse(_colsCtrl.text) ?? 3).clamp(1, 10),
      rows: (int.tryParse(_rowsCtrl.text) ?? 7).clamp(1, 30),
      labelWidthMm: (double.tryParse(_labelWCtrl.text) ?? 63.5).clamp(15.0, 250.0),
      labelHeightMm: (double.tryParse(_labelHCtrl.text) ?? 38.1).clamp(10.0, 250.0),
      hGapMm: (double.tryParse(_hGapCtrl.text) ?? 2.5).clamp(0.0, 50.0),
      vGapMm: (double.tryParse(_vGapCtrl.text) ?? 0.0).clamp(0.0, 50.0),
      defaultTopMarginMm: (double.tryParse(_topMarginCtrl.text) ?? 15.15).clamp(0.0, 60.0),
      defaultLeftMarginMm: (double.tryParse(_leftMarginCtrl.text) ?? 7.25).clamp(0.0, 60.0),
      isContinuousRoll: _printerType.isMonochromeThermal,
    );
  }

  LabelSheetPreset get _effectivePreset {
    if (_selectedPresetId == LabelSheetPresets.customId) {
      return _buildCustomFromControllers();
    }
    return LabelSheetPresets.byId(_selectedPresetId);
  }

  void _onPresetChanged(String? id) {
    if (id == null) return;
    final next = LabelSheetPresets.byId(id, customOverride: _customPreset);
    setState(() {
      _selectedPresetId = next.id;
      _printerType = next.recommendedPrinter;
      _topMarginCtrl.text = next.defaultTopMarginMm.toString();
      _leftMarginCtrl.text = next.defaultLeftMarginMm.toString();
    });
  }

  void _submit({required bool saveAsDefault}) {
    final customBuilt = _buildCustomFromControllers();
    final preset = _selectedPresetId == LabelSheetPresets.customId
        ? customBuilt
        : LabelSheetPresets.byId(_selectedPresetId);

    Navigator.pop(
      context,
      SheetPrinterConfigResult(
        preset: preset,
        customPreset: customBuilt,
        printerType: _printerType,
        printerName: _printerName,
        topMarginMm: double.tryParse(_topMarginCtrl.text) ?? preset.defaultTopMarginMm,
        leftMarginMm: double.tryParse(_leftMarginCtrl.text) ?? preset.defaultLeftMarginMm,
        showCutBorders: _showCutBorders,
        saveAsDefault: saveAsDefault,
      ),
    );
  }

  String _categoryTag(LabelSheetCategory c) {
    switch (c) {
      case LabelSheetCategory.a4Sheet:
        return 'A4';
      case LabelSheetCategory.letterSheet:
        return 'Letter';
      case LabelSheetCategory.thermalRoll:
        return 'Thermal';
      case LabelSheetCategory.posRoll:
        return 'POS';
      case LabelSheetCategory.custom:
        return 'Custom';
    }
  }

  @override
  Widget build(BuildContext context) {
    final preset = _effectivePreset;
    final isCustom = _selectedPresetId == LabelSheetPresets.customId;
    final printerNames = _printers.map((p) => p.name).toSet();
    final safePrinterValue =
        (_printerName.isEmpty || printerNames.contains(_printerName)) ? _printerName : '';

    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.print_rounded, color: Color(0xFF0284C7)),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Sticker Sheet & Printer Setup',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                key: ValueKey('sheet_$_selectedPresetId'),
                isExpanded: true,
                initialValue: _selectedPresetId,
                decoration: const InputDecoration(
                  labelText: 'Sticker Sheet / Thermal Roll Preset',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: LabelSheetPresets.all
                    .map(
                      (p) => DropdownMenuItem<String>(
                        value: p.id,
                        child: Text(
                          '[${_categoryTag(p.category)}] ${p.name}',
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13),
                        ),
                      ),
                    )
                    .toList(),
                onChanged: _onPresetChanged,
              ),
              const SizedBox(height: 6),
              Text(
                'Page: ${preset.pageWidthMm.toStringAsFixed(1)}×${preset.pageHeightMm.toStringAsFixed(1)} mm • '
                '${preset.dimensionsSummary}',
                style: TextStyle(fontSize: 12, color: Colors.blueGrey[700], fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 14),

              DropdownButtonFormField<LabelPrinterType>(
                key: ValueKey('ptype_${_printerType.id}'),
                isExpanded: true,
                initialValue: _printerType,
                decoration: const InputDecoration(
                  labelText: 'Printer Type',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: LabelPrinterType.values
                    .map(
                      (t) => DropdownMenuItem<LabelPrinterType>(
                        value: t,
                        child: Text(t.displayName, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _printerType = v);
                },
              ),
              const SizedBox(height: 12),

              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey('osprinter_$safePrinterValue'),
                      isExpanded: true,
                      initialValue: safePrinterValue,
                      decoration: InputDecoration(
                        labelText: _loadingPrinters ? 'Detecting Printers...' : 'Target Printer',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String>(
                          value: '',
                          child: Text('System Print Dialog (Ask Every Time — All Printers)', style: TextStyle(fontSize: 13)),
                        ),
                        ..._printers.map(
                          (p) => DropdownMenuItem<String>(
                            value: p.name,
                            child: Text(
                              '${p.name}${p.isDefault ? " (OS Default)" : ""}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _printerName = v ?? ''),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton(
                    tooltip: 'Refresh installed printers',
                    onPressed: _loadPrinters,
                    icon: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              if (!_loadingPrinters && _printers.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Uses native OS print sheet (Windows, AirPrint, Android Print Service, USB/Bluetooth/Wi-Fi printers).',
                    style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
                  ),
                ),

              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _topMarginCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Top Margin (mm)', border: OutlineInputBorder(), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _leftMarginCtrl,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Left Margin (mm)', border: OutlineInputBorder(), isDense: true),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Draw Cut Guide Borders', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                  'Useful when printing on plain uncut sticker paper or POS receipt rolls',
                  style: TextStyle(fontSize: 11.5),
                ),
                value: _showCutBorders,
                onChanged: (v) => setState(() => _showCutBorders = v),
              ),

              if (isCustom) ...[
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Custom Dimensions (mm)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                    Wrap(
                      spacing: 6,
                      children: [
                        TextButton(
                          onPressed: () {
                            _pageWCtrl.text = '210.0';
                            _pageHCtrl.text = '297.0';
                            setState(() {});
                          },
                          child: const Text('A4 Page', style: TextStyle(fontSize: 11.5)),
                        ),
                        TextButton(
                          onPressed: () {
                            _pageWCtrl.text = '105.0';
                            _pageHCtrl.text = '55.0';
                            _colsCtrl.text = '2';
                            _rowsCtrl.text = '1';
                            _labelWCtrl.text = '50.0';
                            _labelHCtrl.text = '50.0';
                            _hGapCtrl.text = '2.0';
                            _vGapCtrl.text = '0.0';
                            _topMarginCtrl.text = '2.0';
                            _leftMarginCtrl.text = '1.5';
                            setState(() => _printerType = LabelPrinterType.thermalRoll);
                          },
                          child: const Text('Thermal 2-Up', style: TextStyle(fontSize: 11.5)),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _pageWCtrl, decoration: const InputDecoration(labelText: 'Page W (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _pageHCtrl, decoration: const InputDecoration(labelText: 'Page H (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _colsCtrl, decoration: const InputDecoration(labelText: 'Columns', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _rowsCtrl, decoration: const InputDecoration(labelText: 'Rows', isDense: true), onChanged: (_) => setState(() {}))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: _labelWCtrl, decoration: const InputDecoration(labelText: 'Label W (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _labelHCtrl, decoration: const InputDecoration(labelText: 'Label H (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _hGapCtrl, decoration: const InputDecoration(labelText: 'H-Gap (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: _vGapCtrl, decoration: const InputDecoration(labelText: 'V-Gap (mm)', isDense: true), onChanged: (_) => setState(() {}))),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        OutlinedButton(
          onPressed: () => _submit(saveAsDefault: false),
          child: const Text('Use This Time'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFF0284C7),
            foregroundColor: Colors.white,
          ),
          icon: const Icon(Icons.star_rounded, size: 18),
          label: const Text('Save as Default'),
          onPressed: () => _submit(saveAsDefault: true),
        ),
      ],
    );
  }
}
