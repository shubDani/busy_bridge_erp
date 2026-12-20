import 'package:flutter/material.dart';
import '../../models/models.dart';
import '../../utils/responsive_layout.dart';

class VisualSheetLayoutResult {
  final LabelSheetPreset preset;
  final LabelPrinterType printerType;
  final Set<int> skippedSlots;
  final bool saveAsDefault;

  const VisualSheetLayoutResult({
    required this.preset,
    required this.printerType,
    required this.skippedSlots,
    required this.saveAsDefault,
  });
}

/// Interactive visual grid editor that adapts dynamically to ANY sticker sheet
/// (A4 ST-8..ST-65, Letter, Thermal 1-Up/2-Up, POS 58/80mm, Custom) and printer type.
class VisualSheetLayoutDialog extends StatefulWidget {
  final List<ItemModel> labelItems;
  final LabelSheetPreset initialPreset;
  final LabelSheetPreset customPreset;
  final LabelPrinterType initialPrinterType;
  final Set<int> initialSkippedSlots;

  const VisualSheetLayoutDialog({
    super.key,
    required this.labelItems,
    required this.initialPreset,
    required this.customPreset,
    required this.initialPrinterType,
    required this.initialSkippedSlots,
  });

  @override
  State<VisualSheetLayoutDialog> createState() => _VisualSheetLayoutDialogState();
}

class _VisualSheetLayoutDialogState extends State<VisualSheetLayoutDialog> {
  late LabelSheetPreset _preset;
  late LabelPrinterType _printerType;
  late Set<int> _skippedSlots;
  late List<ItemModel> _flatItems;
  int _extraBlankPages = 1;

  @override
  void initState() {
    super.initState();
    _preset = widget.initialPreset;
    _printerType = widget.initialPrinterType;
    _skippedSlots = Set<int>.from(widget.initialSkippedSlots);
    _flatItems = _expandQueue(widget.labelItems);
  }

  List<ItemModel> _expandQueue(List<ItemModel> items) {
    final list = <ItemModel>[];
    for (final item in items) {
      final qty = item.stock.toInt();
      for (int i = 0; i < qty; i++) {
        list.add(item);
      }
    }
    return list;
  }

  /// Computes which physical slot each label lands on, identical to LabelPdfService.
  Map<int, ItemModel> _computeSlotAssignments() {
    final Map<int, ItemModel> assigned = {};
    int physicalSlot = 0;
    int idx = 0;
    while (idx < _flatItems.length) {
      if (!_skippedSlots.contains(physicalSlot)) {
        assigned[physicalSlot] = _flatItems[idx];
        idx++;
      }
      physicalSlot++;
    }
    return assigned;
  }

  int get _leadingSkipCount {
    int count = 0;
    while (_skippedSlots.contains(count)) {
      count++;
    }
    return count;
  }

  void _setLeadingSkips(int targetCount) {
    final clamped = targetCount.clamp(0, _preset.labelsPerPage * 5);
    final currentLeading = _leadingSkipCount;
    setState(() {
      for (int i = 0; i < currentLeading; i++) {
        _skippedSlots.remove(i);
      }
      for (int i = 0; i < clamped; i++) {
        _skippedSlots.add(i);
      }
    });
  }

  void _onSheetChanged(String? presetId) {
    if (presetId == null) return;
    final next = LabelSheetPresets.byId(presetId, customOverride: widget.customPreset);
    setState(() {
      _preset = next;
      _printerType = next.recommendedPrinter;
      _extraBlankPages = 1;
    });
  }

  void _finish({required bool saveAsDefault}) {
    Navigator.pop(
      context,
      VisualSheetLayoutResult(
        preset: _preset,
        printerType: _printerType,
        skippedSlots: _skippedSlots,
        saveAsDefault: saveAsDefault,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assigned = _computeSlotAssignments();
    final perPage = _preset.labelsPerPage;
    int maxSlot = 0;
    if (assigned.isNotEmpty) {
      maxSlot = assigned.keys.reduce((a, b) => a > b ? a : b);
    }
    if (_skippedSlots.isNotEmpty) {
      final maxSkipped = _skippedSlots.reduce((a, b) => a > b ? a : b);
      if (maxSkipped > maxSlot) maxSlot = maxSkipped;
    }

    final int activePages = _flatItems.isEmpty && _skippedSlots.isEmpty
        ? 1
        : (maxSlot ~/ perPage) + 1;
    final int totalPages = activePages + _extraBlankPages;
    final int leadingSkips = _leadingSkipCount;
    final bool isThermal = _printerType.isMonochromeThermal;

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 740),
        height: (MediaQuery.sizeOf(context).height * 0.9).clamp(320.0, 720.0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    isThermal ? Icons.receipt_long_rounded : Icons.view_comfy_alt_rounded,
                    color: const Color(0xFF0284C7),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Visual Sheet & Skip Editor (${_preset.shortName})',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    tooltip: 'Cancel',
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              // 1. Live Sheet & Printer Switcher (adapts grid instantaneously)
              Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                border: Border.all(color: const Color(0xFFCBD5E1)),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: DropdownButtonFormField<String>(
                          key: ValueKey('vis_sheet_${_preset.id}'),
                          isExpanded: true,
                          initialValue: _preset.id,
                          decoration: const InputDecoration(
                            labelText: 'Page / Sheet / Roll Type',
                            isDense: true,
                            border: OutlineInputBorder(),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                          items: LabelSheetPresets.all
                              .map(
                                (p) => DropdownMenuItem<String>(
                                  value: p.id,
                                  child: Text(
                                    p.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: _onSheetChanged,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<LabelPrinterType>(
                          key: ValueKey('vis_printer_${_printerType.id}'),
                          isExpanded: true,
                          initialValue: _printerType,
                          decoration: const InputDecoration(
                            labelText: 'Printer Type',
                            isDense: true,
                            border: OutlineInputBorder(),
                            filled: true,
                            fillColor: Colors.white,
                          ),
                          items: LabelPrinterType.values
                              .map(
                                (t) => DropdownMenuItem<LabelPrinterType>(
                                  value: t,
                                  child: Text(
                                    t.shortLabel,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12.5),
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _printerType = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  // 2. Quick Leading Skip Stepper & Row Skip Controls
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Skip First Labels:',
                        style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5, color: Colors.blueGrey[800]),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton.outlined(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.remove, size: 16),
                            tooltip: 'Skip 1 fewer at start',
                            onPressed: leadingSkips > 0 ? () => _setLeadingSkips(leadingSkips - 1) : null,
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: Text(
                              '$leadingSkips',
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                            ),
                          ),
                          IconButton.outlined(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.add, size: 16),
                            tooltip: 'Skip 1 more from start',
                            onPressed: () => _setLeadingSkips(leadingSkips + 1),
                          ),
                        ],
                      ),
                      if (_preset.columns > 1)
                        ActionChip(
                          avatar: const Icon(Icons.table_rows_rounded, size: 15),
                          label: Text('Skip +1 Row (${_preset.columns})'),
                          onPressed: () => _setLeadingSkips(leadingSkips + _preset.columns),
                        ),
                      Chip(
                        backgroundColor: Colors.blue[50],
                        label: Text(
                          '${_preset.pageWidthMm.toStringAsFixed(0)}×${_preset.pageHeightMm.toStringAsFixed(0)} mm • '
                          '${_preset.columns}×${_preset.rows} ($perPage/pg)',
                          style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),
            Text(
              _flatItems.isEmpty
                  ? 'No labels queued yet — tap any slot below to pre-mark used/torn stickers before adding items.'
                  : 'Tap any slot to mark Missing/Used (Red X). Labels automatically shift into remaining slots (${_flatItems.length} queued, ${_skippedSlots.length} skipped).',
              style: TextStyle(fontSize: 12, color: Colors.grey[700]),
            ),
            const SizedBox(height: 8),

            // 3. Scrollable Visual Sheets / Strips
            Expanded(
              child: ListView.builder(
                itemCount: totalPages,
                itemBuilder: (c, pIndex) {
                  final double sheetBoxMaxWidth =
                      _preset.columns == 1 ? 260.0 : (_preset.columns == 2 ? 460.0 : double.infinity);

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 18.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _preset.isContinuousRoll
                                  ? 'Roll Unit / Strip ${pIndex + 1}'
                                  : 'Paper Sheet ${pIndex + 1} (${_preset.shortName})',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: Color(0xFF0284C7),
                              ),
                            ),
                            TextButton.icon(
                              icon: const Icon(Icons.select_all_rounded, size: 15),
                              label: const Text('Toggle Page Skip', style: TextStyle(fontSize: 12)),
                              onPressed: () {
                                setState(() {
                                  final start = pIndex * perPage;
                                  final end = start + perPage;
                                  bool allSkipped = true;
                                  for (int s = start; s < end; s++) {
                                    if (!_skippedSlots.contains(s)) {
                                      allSkipped = false;
                                      break;
                                    }
                                  }
                                  for (int s = start; s < end; s++) {
                                    if (allSkipped) {
                                      _skippedSlots.remove(s);
                                    } else {
                                      _skippedSlots.add(s);
                                    }
                                  }
                                });
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Center(
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: sheetBoxMaxWidth),
                            child: Container(
                              decoration: BoxDecoration(
                                color: isThermal ? const Color(0xFFE2E8F0) : Colors.grey[200],
                                border: Border.all(color: Colors.grey.shade400),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              padding: const EdgeInsets.all(8),
                              child: GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: _preset.columns,
                                  childAspectRatio: _preset.aspectRatio.clamp(0.55, 3.2),
                                  crossAxisSpacing: 4,
                                  mainAxisSpacing: 4,
                                ),
                                itemCount: perPage,
                                itemBuilder: (c, slotIndex) {
                                  final int absoluteSlot = (pIndex * perPage) + slotIndex;
                                  final bool isSkipped = _skippedSlots.contains(absoluteSlot);
                                  final ItemModel? assignedItem = assigned[absoluteSlot];
                                  final bool isUsed = !isSkipped && assignedItem != null;

                                  return InkWell(
                                    onTap: () {
                                      setState(() {
                                        if (isSkipped) {
                                          _skippedSlots.remove(absoluteSlot);
                                        } else {
                                          _skippedSlots.add(absoluteSlot);
                                        }
                                      });
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 160),
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: isSkipped
                                            ? Colors.red[50]
                                            : (isUsed
                                                ? (isThermal ? const Color(0xFFDBEAFE) : Colors.blue[50])
                                                : Colors.white),
                                        border: Border.all(
                                          color: isSkipped
                                              ? Colors.red
                                              : (isUsed ? const Color(0xFF2563EB) : Colors.grey.shade400),
                                          width: isUsed || isSkipped ? 1.4 : 1.0,
                                        ),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: isSkipped
                                            ? Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(Icons.close, color: Colors.red, size: 22),
                                                  Text(
                                                    'Skip #${absoluteSlot + 1}',
                                                    style: const TextStyle(
                                                      color: Colors.red,
                                                      fontWeight: FontWeight.bold,
                                                      fontSize: 10,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            : isUsed
                                                ? Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      const Icon(Icons.print_rounded, color: Color(0xFF1D4ED8), size: 16),
                                                      Text(
                                                        '#${absoluteSlot + 1}',
                                                        style: const TextStyle(
                                                          color: Color(0xFF1D4ED8),
                                                          fontWeight: FontWeight.bold,
                                                          fontSize: 10,
                                                        ),
                                                      ),
                                                      ConstrainedBox(
                                                        constraints: const BoxConstraints(maxWidth: 90),
                                                        child: Text(
                                                          assignedItem.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow.ellipsis,
                                                          style: const TextStyle(
                                                            fontSize: 9,
                                                            fontWeight: FontWeight.w600,
                                                            color: Color(0xFF0F172A),
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  )
                                                : Column(
                                                    mainAxisSize: MainAxisSize.min,
                                                    children: [
                                                      Text(
                                                        '#${absoluteSlot + 1}',
                                                        style: TextStyle(
                                                          color: Colors.grey[600],
                                                          fontWeight: FontWeight.w600,
                                                          fontSize: 10.5,
                                                        ),
                                                      ),
                                                      Text(
                                                        'Empty',
                                                        style: TextStyle(color: Colors.grey[500], fontSize: 9.5),
                                                      ),
                                                    ],
                                                  ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.add_box_outlined, size: 17),
                    label: const Text('Add Sheet'),
                    onPressed: () => setState(() => _extraBlankPages++),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF0F172A), foregroundColor: Colors.white),
                    onPressed: () => setState(() => _skippedSlots.clear()),
                    child: const Text('Reset All Skips'),
                  ),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.star_rounded, size: 17),
                    label: const Text('Save Default'),
                    onPressed: () => _finish(saveAsDefault: true),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: Colors.green, foregroundColor: Colors.white),
                    onPressed: () => _finish(saveAsDefault: false),
                    child: const Text('Apply'),
                  ),
                ],
              ),
            ),
          ],
        ),
        ),
      ),
    );
  }
}
