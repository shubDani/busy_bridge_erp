import 'package:flutter/material.dart';
import '../../utils/utils.dart';

class ColumnMappingResult {
  final int headerRow;
  final int nameCol;
  final int aliasCol;
  final int groupCol;
  final int stockCol;
  final int unitCol;
  final bool isOpeningOnly;

  const ColumnMappingResult({
    required this.headerRow,
    required this.nameCol,
    this.aliasCol = -1,
    this.groupCol = -1,
    this.stockCol = -1,
    this.unitCol = -1,
    this.isOpeningOnly = false,
  });
}

class ExcelColumnMappingDialog extends StatefulWidget {
  final List<List<String>> allRows;
  final int initialHeaderRow;
  final int initialNameCol;
  final int initialAliasCol;
  final int initialGroupCol;
  final int initialStockCol;
  final int initialUnitCol;
  final bool initialIsOpeningOnly;
  final double confidence;

  const ExcelColumnMappingDialog({
    super.key,
    required this.allRows,
    required this.initialHeaderRow,
    required this.initialNameCol,
    required this.initialAliasCol,
    required this.initialGroupCol,
    required this.initialStockCol,
    required this.initialUnitCol,
    required this.initialIsOpeningOnly,
    required this.confidence,
  });

  @override
  State<ExcelColumnMappingDialog> createState() => _ExcelColumnMappingDialogState();
}

class _ExcelColumnMappingDialogState extends State<ExcelColumnMappingDialog> {
  late int _headerRow;
  late int _nameCol;
  late int _aliasCol;
  late int _groupCol;
  late int _stockCol;
  late int _unitCol;
  late bool _isOpeningOnly;

  @override
  void initState() {
    super.initState();
    _headerRow = widget.initialHeaderRow;
    _nameCol = widget.initialNameCol;
    _aliasCol = widget.initialAliasCol;
    _groupCol = widget.initialGroupCol;
    _stockCol = widget.initialStockCol;
    _unitCol = widget.initialUnitCol;
    _isOpeningOnly = widget.initialIsOpeningOnly;
  }

  List<String> get _headers {
    if (widget.allRows.isEmpty || _headerRow >= widget.allRows.length) return [];
    final row = widget.allRows[_headerRow];
    return List.generate(row.length, (i) {
      final text = row[i].trim();
      return text.isNotEmpty ? 'Col $i: $text' : 'Col $i (Empty)';
    });
  }

  Widget _buildDropdown({
    required String label,
    required IconData icon,
    required Color color,
    required int selectedIndex,
    required ValueChanged<int> onChanged,
    bool required = false,
  }) {
    final headers = _headers;
    final items = <DropdownMenuItem<int>>[
      DropdownMenuItem<int>(
        value: -1,
        child: Text(required ? '-- Select Column * --' : '-- None / Not in File --', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
      ),
      for (int i = 0; i < headers.length; i++)
        DropdownMenuItem<int>(
          value: i,
          child: Text(headers[i], overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
        ),
    ];

    final effectiveValue = (selectedIndex >= -1 && selectedIndex < headers.length) ? selectedIndex : -1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: color)),
            if (required) const Text(' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          ],
        ),
        const SizedBox(height: 4),
        InputDecorator(
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<int>(
              value: effectiveValue,
              isExpanded: true,
              isDense: true,
              items: items,
              onChanged: (val) {
                if (val != null) onChanged(val);
              },
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final headers = _headers;

    // Grab first 4 preview rows after header
    final previewRows = <List<String>>[];
    for (int r = _headerRow + 1; r < widget.allRows.length && previewRows.length < 4; r++) {
      if (widget.allRows[r].any((c) => c.trim().isNotEmpty)) {
        previewRows.add(widget.allRows[r]);
      }
    }

    final confidencePercent = (widget.confidence * 100).toInt();

    return AlertDialog(
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(8)),
            child: const Icon(Icons.auto_awesome, color: Color(0xFF2563EB), size: 22),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('AI Excel Column Detection', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                Text('Universal format mapper for BUSY, Tally, & custom spreadsheets', style: TextStyle(fontSize: 12, color: Color(0xFF64748B))),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: confidencePercent >= 80 ? const Color(0xFFECFDF5) : const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: confidencePercent >= 80 ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  confidencePercent >= 80 ? Icons.check_circle_outline : Icons.help_outline,
                  size: 14,
                  color: confidencePercent >= 80 ? const Color(0xFF059669) : const Color(0xFFD97706),
                ),
                const SizedBox(width: 4),
                Text(
                  '$confidencePercent% AI Match',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: confidencePercent >= 80 ? const Color(0xFF065F46) : const Color(0xFF92400E),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: ResponsiveLayout.dialogWidth(context, maxWidth: 820),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'AI has pre-mapped the columns below based on header names and cell data. You can verify or adjust any mapping:',
                style: TextStyle(fontSize: 13, color: Color(0xFF334155)),
              ),
              const SizedBox(height: 12),
              // Header Row selector
              Row(
                children: [
                  const Icon(Icons.table_rows_outlined, size: 16, color: Color(0xFF475569)),
                  const SizedBox(width: 6),
                  const Text('Header Row:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF334155))),
                  const SizedBox(width: 10),
                  Expanded(
                    child: InputDecorator(
                      decoration: InputDecoration(
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<int>(
                          value: (_headerRow >= 0 && _headerRow < widget.allRows.length) ? _headerRow : 0,
                          isDense: true,
                          isExpanded: true,
                          items: [
                            for (int r = 0; r < widget.allRows.length && r < 20; r++)
                              if (widget.allRows[r].any((c) => c.trim().isNotEmpty))
                                DropdownMenuItem<int>(
                                  value: r,
                                  child: Text(
                                    'Row ${r + 1}: ${widget.allRows[r].where((c) => c.trim().isNotEmpty).take(4).join(" | ")}',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ),
                          ],
                          onChanged: (newRow) {
                            if (newRow != null) {
                              setState(() {
                                _headerRow = newRow;
                                final rowLen = widget.allRows[newRow].length;
                                if (_nameCol >= rowLen) _nameCol = -1;
                                if (_stockCol >= rowLen) _stockCol = -1;
                                if (_aliasCol >= rowLen) _aliasCol = -1;
                                if (_groupCol >= rowLen) _groupCol = -1;
                                if (_unitCol >= rowLen) _unitCol = -1;
                              });
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Column selection grid
              LayoutBuilder(builder: (ctx, constraints) {
                final isWide = constraints.maxWidth > 500;
                return isWide
                    ? Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: _buildDropdown(
                                  label: 'Item Name / Description',
                                  icon: Icons.label,
                                  color: const Color(0xFF1D4ED8),
                                  selectedIndex: _nameCol,
                                  onChanged: (v) => setState(() => _nameCol = v),
                                  required: true,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildDropdown(
                                  label: 'Current Stock / Qty',
                                  icon: Icons.inventory_2,
                                  color: const Color(0xFF059669),
                                  selectedIndex: _stockCol,
                                  onChanged: (v) => setState(() => _stockCol = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _buildDropdown(
                                  label: 'Alias / Print Name',
                                  icon: Icons.tag,
                                  color: const Color(0xFF7C3AED),
                                  selectedIndex: _aliasCol,
                                  onChanged: (v) => setState(() => _aliasCol = v),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildDropdown(
                                  label: 'Parent Group / Category',
                                  icon: Icons.category,
                                  color: const Color(0xFFD97706),
                                  selectedIndex: _groupCol,
                                  onChanged: (v) => setState(() => _groupCol = v),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: _buildDropdown(
                                  label: 'Unit of Measure (UOM)',
                                  icon: Icons.straighten,
                                  color: const Color(0xFF0F172A),
                                  selectedIndex: _unitCol,
                                  onChanged: (v) => setState(() => _unitCol = v),
                                ),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Column(
                        children: [
                          _buildDropdown(
                            label: 'Item Name / Description',
                            icon: Icons.label,
                            color: const Color(0xFF1D4ED8),
                            selectedIndex: _nameCol,
                            onChanged: (v) => setState(() => _nameCol = v),
                            required: true,
                          ),
                          const SizedBox(height: 10),
                          _buildDropdown(
                            label: 'Current Stock / Qty',
                            icon: Icons.inventory_2,
                            color: const Color(0xFF059669),
                            selectedIndex: _stockCol,
                            onChanged: (v) => setState(() => _stockCol = v),
                          ),
                          const SizedBox(height: 10),
                          _buildDropdown(
                            label: 'Alias / Print Name',
                            icon: Icons.tag,
                            color: const Color(0xFF7C3AED),
                            selectedIndex: _aliasCol,
                            onChanged: (v) => setState(() => _aliasCol = v),
                          ),
                          const SizedBox(height: 10),
                          _buildDropdown(
                            label: 'Parent Group / Category',
                            icon: Icons.category,
                            color: const Color(0xFFD97706),
                            selectedIndex: _groupCol,
                            onChanged: (v) => setState(() => _groupCol = v),
                          ),
                          const SizedBox(height: 10),
                          _buildDropdown(
                            label: 'Unit of Measure (UOM)',
                            icon: Icons.straighten,
                            color: const Color(0xFF0F172A),
                            selectedIndex: _unitCol,
                            onChanged: (v) => setState(() => _unitCol = v),
                          ),
                        ],
                      );
              }),

              const SizedBox(height: 20),
              // Data Preview Table
              const Text('Excel Data Preview (First 4 rows):', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF475569))),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: const Color(0xFFCBD5E1)),
                  borderRadius: BorderRadius.circular(8),
                  color: Colors.white,
                ),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 36,
                    dataRowMinHeight: 32,
                    dataRowMaxHeight: 36,
                    headingRowColor: WidgetStateProperty.all(const Color(0xFFF8FAFC)),
                    columns: [
                      for (int c = 0; c < headers.length; c++)
                        DataColumn(
                          label: Text(
                            headers[c],
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: c == _nameCol
                                  ? const Color(0xFF1D4ED8)
                                  : (c == _stockCol
                                      ? const Color(0xFF059669)
                                      : (c == _aliasCol
                                          ? const Color(0xFF7C3AED)
                                          : (c == _groupCol ? const Color(0xFFD97706) : Colors.black87))),
                            ),
                          ),
                        ),
                    ],
                    rows: [
                      for (var r in previewRows)
                        DataRow(
                          cells: [
                            for (int c = 0; c < headers.length; c++)
                              DataCell(
                                Text(
                                  c < r.length ? r[c] : '',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: (c == _nameCol || c == _stockCol) ? FontWeight.bold : FontWeight.normal,
                                  ),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 12),
              // Options
              Row(
                children: [
                  Checkbox(
                    value: _isOpeningOnly,
                    onChanged: (val) => setState(() => _isOpeningOnly = val ?? false),
                    activeColor: const Color(0xFF2563EB),
                  ),
                  const Expanded(
                    child: Text(
                      'Treat stock column as Opening Stock (protects current active stock from being overwritten)',
                      style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, null),
          child: const Text('Cancel'),
        ),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
          icon: const Icon(Icons.check_circle_rounded, size: 18),
          label: const Text('Apply Mapping & Inspect Data'),
          onPressed: _nameCol == -1
              ? null
              : () {
                  Navigator.pop(
                    context,
                    ColumnMappingResult(
                      headerRow: _headerRow,
                      nameCol: _nameCol,
                      aliasCol: _aliasCol,
                      groupCol: _groupCol,
                      stockCol: _stockCol,
                      unitCol: _unitCol,
                      isOpeningOnly: _isOpeningOnly,
                    ),
                  );
                },
        ),
      ],
    );
  }
}
