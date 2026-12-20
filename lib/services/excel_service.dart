import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';
import 'supabase_service.dart';
import '../screens/inventory/excel_column_mapping_dialog.dart';
import '../screens/inventory/rename_mapping_dialog.dart';
import '../utils/utils.dart';

List<String> _splitCsvLine(String line, String delimiter) {
  final List<String> result = [];
  final StringBuffer sb = StringBuffer();
  bool inQuotes = false;
  for (int i = 0; i < line.length; i++) {
    final char = line[i];
    if (char == '"') {
      if (inQuotes && i + 1 < line.length && line[i + 1] == '"') {
        sb.write('"');
        i++; // Skip escaped double quote
      } else {
        inQuotes = !inQuotes;
      }
    } else if (char == delimiter && !inQuotes) {
      result.add(sb.toString().trim());
      sb.clear();
    } else {
      sb.write(char);
    }
  }
  result.add(sb.toString().trim());
  return result;
}

List<List<String>> _parseCsvToRows(String content) {
  final lines = content.split(RegExp(r'\r?\n'));
  final List<List<String>> rows = [];
  for (var line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final delimiter = line.contains('\t') ? '\t' : (line.contains(';') ? ';' : ',');
    rows.add(_splitCsvLine(line, delimiter));
  }
  return rows;
}

class ExcelParsedData {
  final List<List<String>> allRows;
  final int headerRow;
  final int nameCol;
  final int aliasCol;
  final int groupCol;
  final int stockCol;
  final int unitCol;
  final bool isOpeningOnly;
  final double confidence;
  final List<Map<String, String>> items;

  const ExcelParsedData({
    required this.allRows,
    required this.headerRow,
    required this.nameCol,
    required this.aliasCol,
    required this.groupCol,
    required this.stockCol,
    required this.unitCol,
    required this.isOpeningOnly,
    required this.confidence,
    required this.items,
  });

  static const ExcelParsedData empty = ExcelParsedData(
    allRows: [],
    headerRow: 0,
    nameCol: -1,
    aliasCol: -1,
    groupCol: -1,
    stockCol: -1,
    unitCol: -1,
    isOpeningOnly: false,
    confidence: 0.0,
    items: [],
  );
}

List<Map<String, String>> _extractItemsWithMapping({
  required List<List<String>> allRows,
  required int headerRow,
  required int nameCol,
  required int aliasCol,
  required int groupCol,
  required int stockCol,
  required int unitCol,
  required bool isOpeningOnly,
}) {
  final List<Map<String, String>> extractedItems = [];
  if (allRows.isEmpty || headerRow >= allRows.length || nameCol == -1) {
    return extractedItems;
  }

  for (int r = headerRow + 1; r < allRows.length; r++) {
    final row = allRows[r];
    if (row.length <= nameCol) continue;
    var nameVal = row[nameCol].trim();
    while (nameVal.startsWith('"') && nameVal.endsWith('"') && nameVal.length >= 2) {
      nameVal = nameVal.substring(1, nameVal.length - 1).trim();
    }
    if (nameVal.isEmpty || nameVal.toLowerCase() == 'nan' || nameVal.toLowerCase() == 'none') {
      continue;
    }
    if (nameVal.toLowerCase() == 'total' ||
        nameVal.toLowerCase().startsWith('grand total') ||
        nameVal.toLowerCase().startsWith('total:') ||
        nameVal.toLowerCase() == 'item details') {
      continue;
    }

    final aliasVal = (aliasCol != -1 && row.length > aliasCol) ? row[aliasCol].trim() : '';
    final groupVal = (groupCol != -1 && row.length > groupCol) ? row[groupCol].trim() : '';
    final unitRaw = (unitCol != -1 && row.length > unitCol) ? row[unitCol].trim() : '';
    final unitVal = (unitRaw.isEmpty || unitRaw.toLowerCase() == 'nan' || unitRaw.toLowerCase() == 'none')
        ? 'PCS'
        : UnitHelper.normalize(unitRaw);

    String stockVal = '';
    if (stockCol != -1 && row.length > stockCol) {
      final cellRaw = row[stockCol].replaceAll(',', '').trim();
      if (cellRaw.isNotEmpty && cellRaw.toLowerCase() != 'nan' && cellRaw.toLowerCase() != 'none') {
        final isNegative = cellRaw.contains('-') || (cellRaw.startsWith('(') && cellRaw.endsWith(')'));
        final match = RegExp(r'\d+(\.\d+)?').firstMatch(cellRaw);
        if (match != null) {
          double parsed = double.tryParse(match.group(0) ?? '') ?? 0.0;
          if (isNegative) parsed = -parsed.abs();
          stockVal = (parsed % 1 == 0) ? parsed.toInt().toString() : parsed.toString();
        }
      }
    }

    extractedItems.add({
      'name': nameVal,
      'alias': (aliasVal.toLowerCase() == 'nan') ? '' : aliasVal,
      'group': (groupVal.toLowerCase() == 'nan') ? '' : groupVal,
      'unit': unitVal,
      'stock': stockVal,
      'isOpeningOnly': isOpeningOnly ? 'true' : 'false',
    });
  }

  return extractedItems;
}

ExcelParsedData _detectAndExtract(List<List<String>> allRows) {
  if (allRows.isEmpty) return ExcelParsedData.empty;

  int bestHeaderRow = 0;
  int bestNameCol = -1;
  int bestAliasCol = -1;
  int bestGroupCol = -1;
  int bestStockCol = -1;
  int bestUnitCol = -1;
  bool bestIsOpeningOnly = false;
  int bestScore = -1;

  for (int r = 0; r < allRows.length && r < 15; r++) {
    int candNameCol = -1;
    int candAliasCol = -1;
    int candGroupCol = -1;
    int candUnitCol = -1;
    int closingStockCol = -1;
    int generalStockCol = -1;
    int openingStockCol = -1;

    for (int c = 0; c < allRows[r].length; c++) {
      final val = allRows[r][c].toLowerCase().trim();
      if (val.isEmpty) continue;

      // Item Name: match name, particulars, description, item description, item details, material, product, article
      if ((val.contains('name') || val == 'particulars' || val.contains('description') || val.contains('item') || val == 'particular' || val.contains('product') || val.contains('material') || val.contains('article')) &&
          !val.contains('group') && !val.contains('parent') && !val.contains('print') && !val.contains('alias') &&
          !val.contains('all items') && !val.contains('selected items') && !val.contains('stock status')) {
        if (candNameCol == -1 || val.contains('item') || val == 'name' || val == 'item name' || val == 'particulars') {
          candNameCol = c;
        }
      }

      // Alias / Code / Print Name / Part No / SKU
      if (val.contains('alias') || val.contains('alies') || val.contains('print name') || val.contains('item code') || val == 'code' || val == 'part no' || val.contains('part no') || val.contains('model') || val.contains('sku') || val.contains('barcode')) {
        candAliasCol = c;
      }

      // Group / Category
      if (val.contains('group') || val.contains('category') || val == 'grp' || val.contains('parent') || val.contains('family') || val.contains('brand')) {
        if (c != candAliasCol && c != candNameCol) {
          candGroupCol = c;
        }
      }

      // Unit of measure
      if ((val.contains('unit') || val == 'uom' || val == 'uqc' || val.contains('measure')) &&
          !val.contains('price') && !val.contains('rate') && !val.contains('cost') && !val.contains('amount')) {
        candUnitCol = c;
      }

      // Stock / Quantity:
      // 1. Closing Stock / Balance (Highest priority for true net current stock)
      final isClosing = val.contains('closing') ||
          val.contains('balance') ||
          val.contains('bal qty') ||
          val.contains('bal. qty') ||
          val.contains('bal.qty') ||
          val.contains('current stock') ||
          val.contains('cl. qty') ||
          val.contains('cl.qty') ||
          val.contains('cl qty') ||
          val.startsWith('cl.') ||
          val.startsWith('cl ') ||
          val.contains('net qty') ||
          val.contains('net stock');

      if (isClosing) {
        if (!val.contains('val') && !val.contains('amount') && !val.contains('rate') && !val.contains('price') && !val.contains('cost')) {
          closingStockCol = c;
        }
      }

      // 2. General Stock / Qty
      final isGeneralQty = val.contains('stock') || val == 'qty' || val == 'qty.' || val.contains('quantity') || val.startsWith('qty') || val.contains('on hand') || val.contains('available');
      final isExcludedQty = val.contains('val') ||
          val.contains('amount') ||
          val.contains('rate') ||
          val.contains('price') ||
          val.contains('cost') ||
          val.contains('opening') ||
          val.contains('op.') ||
          val.contains('inward') ||
          val.contains('outward') ||
          val.contains('in.') ||
          val.contains('out.') ||
          val.contains('in(') ||
          val.contains('out(') ||
          val.contains('in (') ||
          val.contains('out (') ||
          val.contains('qty in') ||
          val.contains('qty out') ||
          val.contains('qty. in') ||
          val.contains('qty. out') ||
          val.contains('purc') ||
          val.contains('sale') ||
          val.contains('receipt') ||
          val.contains('issue') ||
          val.contains('min') ||
          val.contains('max') ||
          val.contains('reorder') ||
          val.contains('cl.') ||
          val.contains('closing');

      if (isGeneralQty && !isExcludedQty) {
        generalStockCol = c;
      }

      // 3. Opening Stock (Fallback if only opening stock is available)
      if (val.contains('opening') || val.contains('op. stock') || val.contains('op. qty') || val.contains('op.stock') || val.contains('op stock') || val.contains('op.qty')) {
        if (!val.contains('val') && !val.contains('amount') && !val.contains('rate') && !val.contains('price') && !val.contains('cost')) {
          openingStockCol = c;
        }
      }
    }

    final candStockCol = (closingStockCol != -1)
        ? closingStockCol
        : ((generalStockCol != -1) ? generalStockCol : openingStockCol);

    final candIsOpeningOnly = (closingStockCol == -1 && generalStockCol == -1 && openingStockCol != -1);

    int score = 0;
    if (candNameCol != -1) score += 4;
    if (candStockCol != -1) score += 3;
    if (candUnitCol != -1) score += 2;
    if (candAliasCol != -1) score += 2;
    if (candGroupCol != -1) score += 2;

    if (score > bestScore) {
      bestScore = score;
      bestHeaderRow = r;
      bestNameCol = candNameCol;
      bestAliasCol = candAliasCol;
      bestGroupCol = candGroupCol;
      bestStockCol = candStockCol;
      bestUnitCol = candUnitCol;
      bestIsOpeningOnly = candIsOpeningOnly;
    }
  }

  if (bestNameCol == -1) bestNameCol = 0;

  // Resilient fallback: If unit header wasn't matched by keyword, inspect data rows for recognized units
  if (bestUnitCol == -1 && allRows.length > bestHeaderRow + 1) {
    for (int c = 0; c < allRows[bestHeaderRow].length; c++) {
      if (c == bestNameCol || c == bestAliasCol || c == bestGroupCol || c == bestStockCol) continue;
      int unitMatchCount = 0;
      final checkRows = (allRows.length - bestHeaderRow - 1).clamp(0, 10);
      for (int r = bestHeaderRow + 1; r <= bestHeaderRow + checkRows; r++) {
        if (c < allRows[r].length) {
          final cell = allRows[r][c].trim();
          if (UnitHelper.isRecognizedUnit(cell)) {
            unitMatchCount++;
          }
        }
      }
      if (unitMatchCount >= 2 || (checkRows == 1 && unitMatchCount == 1)) {
        bestUnitCol = c;
        break;
      }
    }
  }

  double confidence = 0.0;
  if (bestNameCol != -1) confidence += 0.40;
  if (bestStockCol != -1) confidence += 0.25;
  if (bestAliasCol != -1) confidence += 0.15;
  if (bestGroupCol != -1) confidence += 0.10;
  if (bestUnitCol != -1) confidence += 0.10;

  final items = _extractItemsWithMapping(
    allRows: allRows,
    headerRow: bestHeaderRow,
    nameCol: bestNameCol,
    aliasCol: bestAliasCol,
    groupCol: bestGroupCol,
    stockCol: bestStockCol,
    unitCol: bestUnitCol,
    isOpeningOnly: bestIsOpeningOnly,
  );

  return ExcelParsedData(
    allRows: allRows,
    headerRow: bestHeaderRow,
    nameCol: bestNameCol,
    aliasCol: bestAliasCol,
    groupCol: bestGroupCol,
    stockCol: bestStockCol,
    unitCol: bestUnitCol,
    isOpeningOnly: bestIsOpeningOnly,
    confidence: confidence,
    items: items,
  );
}

List<Map<String, String>> _extractItemsFromRows(List<List<String>> allRows) {
  return _detectAndExtract(allRows).items;
}

ExcelParsedData _parseExcelInBackground(Uint8List bytes) {
  // Check if XLSX / ZIP binary (magic bytes: 0x50, 0x4B)
  if (bytes.length >= 2 && bytes[0] == 0x50 && bytes[1] == 0x4B) {
    try {
      final excel = Excel.decodeBytes(bytes);
      for (var table in excel.tables.keys) {
        final sheet = excel.tables[table]!;
        if (sheet.maxRows == 0) continue;
        final allRows = sheet.rows;
        final stringRows = allRows
            .map((r) => r.map((c) => c?.value?.toString().trim() ?? '').toList())
            .toList();
        final parsed = _detectAndExtract(stringRows);
        if (parsed.items.isNotEmpty) return parsed;
      }
    } catch (e) {
      debugPrint("Excel decode error: $e");
    }
  }

  // Fallback: Plain text CSV / TSV
  try {
    String content;
    try {
      content = utf8.decode(bytes);
    } catch (_) {
      content = latin1.decode(bytes);
    }
    final rows = _parseCsvToRows(content);
    return _detectAndExtract(rows);
  } catch (e) {
    debugPrint("CSV fallback decode error: $e");
    return ExcelParsedData.empty;
  }
}

class ExcelService {

  static Future<void> importBusyExcel({required BuildContext context, required SupabaseService dbService, Uint8List? droppedBytes}) async {
    Uint8List? bytes = droppedBytes;
    
    if (bytes == null) {
      final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['xlsx', 'xls']);
      if (file != null) bytes = await file.readAsBytes();
    }
    if (bytes == null || !context.mounted) return;

    final ValueNotifier<String> msg = ValueNotifier("Decoding Excel locally...");
    final ValueNotifier<double> progress = ValueNotifier(0.0);
    AppOverlay.showProgressDialog(context, msg, progress);

    await Future.delayed(const Duration(milliseconds: 300));
    ExcelParsedData parsedData = await compute(_parseExcelInBackground, bytes);

    if (context.mounted) AppOverlay.hideLoader(context);

    if (parsedData.items.isEmpty) {
      if (context.mounted) {
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No Items Found'),
            content: const Text('Could not find any inventory items in this file. Please verify the spreadsheet format.'),
            actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
          ),
        );
      }
      return;
    }

    // If AI confidence is low (< 0.75), proactively open the mapping dialog so user can verify columns
    if (parsedData.confidence < 0.75 && context.mounted) {
      final ColumnMappingResult? mappingResult = await showDialog<ColumnMappingResult>(
        context: context,
        barrierDismissible: false,
        builder: (_) => ExcelColumnMappingDialog(
          allRows: parsedData.allRows,
          initialHeaderRow: parsedData.headerRow,
          initialNameCol: parsedData.nameCol,
          initialAliasCol: parsedData.aliasCol,
          initialGroupCol: parsedData.groupCol,
          initialStockCol: parsedData.stockCol,
          initialUnitCol: parsedData.unitCol,
          initialIsOpeningOnly: parsedData.isOpeningOnly,
          confidence: parsedData.confidence,
        ),
      );

      if (mappingResult == null) return; // User cancelled

      final reExtracted = _extractItemsWithMapping(
        allRows: parsedData.allRows,
        headerRow: mappingResult.headerRow,
        nameCol: mappingResult.nameCol,
        aliasCol: mappingResult.aliasCol,
        groupCol: mappingResult.groupCol,
        stockCol: mappingResult.stockCol,
        unitCol: mappingResult.unitCol,
        isOpeningOnly: mappingResult.isOpeningOnly,
      );

      parsedData = ExcelParsedData(
        allRows: parsedData.allRows,
        headerRow: mappingResult.headerRow,
        nameCol: mappingResult.nameCol,
        aliasCol: mappingResult.aliasCol,
        groupCol: mappingResult.groupCol,
        stockCol: mappingResult.stockCol,
        unitCol: mappingResult.unitCol,
        isOpeningOnly: mappingResult.isOpeningOnly,
        confidence: 1.0, // Confirmed by user
        items: reExtracted,
      );
    }

    Map<String, String> activeMappings = {};
    List<ItemModel> updatedItems = [];
    List<ItemModel> addedItems = [];

    // Main review and confirmation loop
    while (context.mounted) {
      final existingMap = {for (var item in dbService.currentItems) item.name.toLowerCase(): item};
      final List<Map<String, String>> existingToUpdate = [];
      final List<Map<String, String>> newItems = [];

      for (var item in parsedData.items) {
        if (existingMap.containsKey(item['name']!.toLowerCase())) {
          existingToUpdate.add(item);
        } else {
          newItems.add(item);
        }
      }

      final hasStockData = parsedData.items.any((e) => (e['stock'] ?? '').isNotEmpty);

      // Helper function to build lists based on mappings
      List<ItemModel> buildUpdatedItems() {
        final List<ItemModel> list = [];
        for (var item in existingToUpdate) {
          final existing = existingMap[item['name']!.toLowerCase()]!;
          final newUnit = (item['unit'] != null && item['unit']!.isNotEmpty) ? item['unit']! : existing.unit;
          final stockStr = item['stock'];
          final parsedStock = (stockStr != null && stockStr.isNotEmpty) ? double.tryParse(stockStr) : null;

          final bool isOpeningOnly = item['isOpeningOnly'] == 'true';
          final targetStock = (isOpeningOnly && existing.stock != 0)
              ? existing.stock
              : (parsedStock ?? existing.stock);

          final incomingAlias = (item['alias'] ?? '').trim();
          final finalAlias = incomingAlias.isNotEmpty ? incomingAlias : existing.alias;

          final incomingGroup = (item['group'] ?? '').trim();
          final finalGroup = incomingGroup.isNotEmpty ? incomingGroup : existing.group;

          final bool stockChanged = parsedStock != null && (existing.stock - targetStock).abs() > 0.0001;
          final bool infoChanged = existing.alias != finalAlias || existing.group != finalGroup || existing.unit != newUnit;

          if (infoChanged || stockChanged) {
            list.add(ItemModel(
              id: existing.id,
              name: existing.name,
              alias: finalAlias,
              group: finalGroup,
              stock: targetStock,
              length: existing.length,
              codeType: existing.codeType,
              secret: existing.secret,
              unit: newUnit,
              mrp: existing.mrp,
              format: existing.format,
            ));
          }
        }

        for (var item in newItems) {
          final newName = item['name']!;
          final oldName = activeMappings[newName];
          if (oldName != null && oldName != '-- Add as New Item --' && existingMap.containsKey(oldName.toLowerCase())) {
            final existing = existingMap[oldName.toLowerCase()]!;
            final parsedUnit = (item['unit'] != null && item['unit']!.isNotEmpty) ? item['unit']! : existing.unit;
            final stockStr = item['stock'];
            final bool isOpeningOnly = item['isOpeningOnly'] == 'true';
            final targetStock = (isOpeningOnly && existing.stock != 0)
                ? existing.stock
                : ((stockStr != null && stockStr.isNotEmpty) ? (double.tryParse(stockStr) ?? existing.stock) : existing.stock);

            final incomingAlias = (item['alias'] ?? '').trim();
            final finalAlias = incomingAlias.isNotEmpty ? incomingAlias : existing.alias;

            final incomingGroup = (item['group'] ?? '').trim();
            final finalGroup = incomingGroup.isNotEmpty ? incomingGroup : existing.group;

            list.add(ItemModel(
              id: existing.id,
              name: newName,
              alias: finalAlias,
              group: finalGroup,
              stock: targetStock,
              length: existing.length,
              codeType: existing.codeType,
              secret: existing.secret,
              unit: parsedUnit.isNotEmpty ? parsedUnit : existing.unit,
              mrp: existing.mrp,
              format: existing.format,
            ));
          }
        }
        return list;
      }

      List<ItemModel> buildAddedItems() {
        final List<ItemModel> list = [];
        int addedCount = 0;
        final nowMicro = DateTime.now().microsecondsSinceEpoch;

        for (var item in newItems) {
          final newName = item['name']!;
          final oldName = activeMappings[newName];
          if (oldName != null && oldName != '-- Add as New Item --' && existingMap.containsKey(oldName.toLowerCase())) {
            continue; // Handled in updatedItems
          }
          final parsedUnit = (item['unit'] != null && item['unit']!.isNotEmpty) ? item['unit']! : 'PCS';
          final stockStr = item['stock'];
          final initialStock = (stockStr != null && stockStr.isNotEmpty) ? (double.tryParse(stockStr) ?? 0.0) : 0.0;

          addedCount++;
          list.add(ItemModel(
            id: '${nowMicro}_$addedCount',
            name: newName,
            alias: (item['alias'] ?? '').trim(),
            group: (item['group'] ?? '').trim(),
            stock: initialStock,
            length: '',
            codeType: 'AA',
            secret: '',
            unit: parsedUnit,
            mrp: '',
            format: 'QR',
          ));
        }
        return list;
      }

      updatedItems = buildUpdatedItems();
      addedItems = buildAddedItems();

      if (updatedItems.isEmpty && addedItems.isEmpty) {
        if (!context.mounted) return;
        final bool? adjust = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('No Changes Required'),
            content: const Text('Your local database is already perfectly synced with this file. If column mappings need correction, you can adjust them.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Adjust Column Mapping'),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('OK'),
              ),
            ],
          ),
        );

        if (adjust == true && context.mounted) {
          final ColumnMappingResult? mappingResult = await showDialog<ColumnMappingResult>(
            context: context,
            barrierDismissible: false,
            builder: (_) => ExcelColumnMappingDialog(
              allRows: parsedData.allRows,
              initialHeaderRow: parsedData.headerRow,
              initialNameCol: parsedData.nameCol,
              initialAliasCol: parsedData.aliasCol,
              initialGroupCol: parsedData.groupCol,
              initialStockCol: parsedData.stockCol,
              initialUnitCol: parsedData.unitCol,
              initialIsOpeningOnly: parsedData.isOpeningOnly,
              confidence: parsedData.confidence,
            ),
          );

          if (mappingResult != null) {
            final reExtracted = _extractItemsWithMapping(
              allRows: parsedData.allRows,
              headerRow: mappingResult.headerRow,
              nameCol: mappingResult.nameCol,
              aliasCol: mappingResult.aliasCol,
              groupCol: mappingResult.groupCol,
              stockCol: mappingResult.stockCol,
              unitCol: mappingResult.unitCol,
              isOpeningOnly: mappingResult.isOpeningOnly,
            );

            parsedData = ExcelParsedData(
              allRows: parsedData.allRows,
              headerRow: mappingResult.headerRow,
              nameCol: mappingResult.nameCol,
              aliasCol: mappingResult.aliasCol,
              groupCol: mappingResult.groupCol,
              stockCol: mappingResult.stockCol,
              unitCol: mappingResult.unitCol,
              isOpeningOnly: mappingResult.isOpeningOnly,
              confidence: 1.0,
              items: reExtracted,
            );
            activeMappings = {};
            continue;
          }
        }
        return;
      }

      // Column name helper
      final headerCells = (parsedData.headerRow < parsedData.allRows.length) ? parsedData.allRows[parsedData.headerRow] : <String>[];
      String colName(int idx) {
        if (idx < 0 || idx >= headerCells.length) return 'None';
        final txt = headerCells[idx].trim();
        return txt.isNotEmpty ? txt : 'Col $idx';
      }

      final confidencePercent = (parsedData.confidence * 100).toInt();

      if (!context.mounted) return;

      // Show confirmation dialog directly
      // 0 = cancel, 1 = confirm & save, 2 = AI Column Mapping, 3 = Map Renames
      final int? choice = await showDialog<int>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: Color(0xFF2563EB), size: 24),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Stock & Catalog Import Ready', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: Color(0xFF1E293B))),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: confidencePercent >= 80 ? const Color(0xFFECFDF5) : const Color(0xFFFEF3C7),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: confidencePercent >= 80 ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A)),
                ),
                child: Text(
                  '$confidencePercent% AI Match',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: confidencePercent >= 80 ? const Color(0xFF065F46) : const Color(0xFF92400E),
                  ),
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('• ${updatedItems.length} Existing Items to Update', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              Text('• ${addedItems.length} Brand New Items to Add', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 12),
              // Mapping overview pills
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Detected Column Mapping:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF475569))),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildMappingChip('Name: ${colName(parsedData.nameCol)}', const Color(0xFFEFF6FF), const Color(0xFF1D4ED8)),
                        if (parsedData.stockCol != -1) _buildMappingChip('Stock: ${colName(parsedData.stockCol)}', const Color(0xFFECFDF5), const Color(0xFF059669)),
                        if (parsedData.aliasCol != -1) _buildMappingChip('Alias: ${colName(parsedData.aliasCol)}', const Color(0xFFF5F3FF), const Color(0xFF7C3AED)),
                        if (parsedData.groupCol != -1) _buildMappingChip('Group: ${colName(parsedData.groupCol)}', const Color(0xFFFFFBEB), const Color(0xFFD97706)),
                        if (parsedData.unitCol != -1) _buildMappingChip('Unit: ${colName(parsedData.unitCol)}', const Color(0xFFF1F5F9), const Color(0xFF334155)),
                      ],
                    ),
                  ],
                ),
              ),
              if (parsedData.isOpeningOnly) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFFDE68A)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.shield_outlined, size: 16, color: Color(0xFFD97706)),
                      SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          'Opening stock file: Active stock will be protected from being overwritten.',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF92400E)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (hasStockData && !parsedData.isOpeningOnly) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFFECFDF5),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFFA7F3D0)),
                  ),
                  child: const Row(
                    children: [
                      Icon(Icons.inventory_2_outlined, size: 16, color: Color(0xFF059669)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Busy Stock/Closing Balances detected and will be imported into ledger.',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF065F46)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 0), // Cancel
              child: const Text('Cancel'),
            ),
            TextButton.icon(
              icon: const Icon(Icons.auto_awesome, size: 16, color: Color(0xFF2563EB)),
              label: const Text('AI Column Mapping', style: TextStyle(color: Color(0xFF2563EB))),
              onPressed: () => Navigator.pop(ctx, 2), // Open Column Mapping Dialog
            ),
            if (newItems.isNotEmpty && existingMap.isNotEmpty)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 3), // Rename Mapping
                child: const Text('Map Renames (Optional)'),
              ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669), foregroundColor: Colors.white),
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('Confirm & Save'),
              onPressed: () => Navigator.pop(ctx, 1), // Confirm
            ),
          ],
        ),
      );

      if (choice == 0 || choice == null) {
        return; // User cancelled
      } else if (choice == 1) {
        break; // Proceed to save!
      } else if (choice == 2) {
        // Open AI Column Mapping Dialog
        if (!context.mounted) return;
        final ColumnMappingResult? mappingResult = await showDialog<ColumnMappingResult>(
          context: context,
          barrierDismissible: false,
          builder: (_) => ExcelColumnMappingDialog(
            allRows: parsedData.allRows,
            initialHeaderRow: parsedData.headerRow,
            initialNameCol: parsedData.nameCol,
            initialAliasCol: parsedData.aliasCol,
            initialGroupCol: parsedData.groupCol,
            initialStockCol: parsedData.stockCol,
            initialUnitCol: parsedData.unitCol,
            initialIsOpeningOnly: parsedData.isOpeningOnly,
            confidence: parsedData.confidence,
          ),
        );

        if (mappingResult != null) {
          final reExtracted = _extractItemsWithMapping(
            allRows: parsedData.allRows,
            headerRow: mappingResult.headerRow,
            nameCol: mappingResult.nameCol,
            aliasCol: mappingResult.aliasCol,
            groupCol: mappingResult.groupCol,
            stockCol: mappingResult.stockCol,
            unitCol: mappingResult.unitCol,
            isOpeningOnly: mappingResult.isOpeningOnly,
          );

          parsedData = ExcelParsedData(
            allRows: parsedData.allRows,
            headerRow: mappingResult.headerRow,
            nameCol: mappingResult.nameCol,
            aliasCol: mappingResult.aliasCol,
            groupCol: mappingResult.groupCol,
            stockCol: mappingResult.stockCol,
            unitCol: mappingResult.unitCol,
            isOpeningOnly: mappingResult.isOpeningOnly,
            confidence: 1.0,
            items: reExtracted,
          );
          activeMappings = {};
        }
        // Loop around to recompute with new mapping!
      } else if (choice == 3) {
        // Rename mapping dialog
        if (!context.mounted) return;
        final customMappings = await showDialog<Map<String, String>>(
          context: context,
          barrierDismissible: false,
          builder: (_) => RenameMappingDialog(
            newItems: newItems.take(150).toList(),
            existingNames: existingMap.values.map((e) => e.name).toList()..sort(),
          ),
        );
        if (customMappings != null) {
          activeMappings = customMappings;
        }
        // Loop around to update items and re-confirm!
      }
    }

    if (!context.mounted) return;
    final ValueNotifier<String> syncMsg = ValueNotifier("Saving locally...");
    final ValueNotifier<double> syncProgress = ValueNotifier(0.0);
    AppOverlay.showProgressDialog(context, syncMsg, syncProgress);
    await Future.delayed(const Duration(milliseconds: 50)); // Yield to paint loader

    bool syncSuccess = false;
    String? syncError;

    try {
      await dbService.bulkSyncExcel(
        updatedItems,
        addedItems,
        onProgress: (m, p) {
          syncMsg.value = m;
          syncProgress.value = p;
        },
      );
      syncSuccess = true;
    } catch (e, stack) {
      debugPrint("Excel Sync Error: $e\n$stack");
      syncError = e.toString();
    } finally {
      if (context.mounted) {
        AppOverlay.hideLoader(context);
      }
    }

    if (!context.mounted) return;

    if (syncSuccess) {
      showDialog(
        context: context,
        barrierDismissible: true,
        useRootNavigator: true,
        builder: (ctx) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.check_circle_rounded, color: Color(0xFF059669)),
              SizedBox(width: 8),
              Text('Sync Complete', style: TextStyle(color: Color(0xFF059669), fontWeight: FontWeight.bold)),
            ],
          ),
          content: Text("Successfully synced ${updatedItems.length} updated and ${addedItems.length} new items to local storage and cloud."),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF059669),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 10),
              ),
              onPressed: () {
                Navigator.of(ctx, rootNavigator: true).pop();
              },
              child: const Text('OK', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      );
    } else if (syncError != null) {
      showDialog(
        context: context,
        barrierDismissible: true,
        useRootNavigator: true,
        builder: (ctx) => AlertDialog(
          title: const Text('Save Error', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          content: Text("Failed to save to local database: $syncError"),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx, rootNavigator: true).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }

  static Future<Uint8List?> exportToExcel(List<ItemModel> items) async {
    final excel = Excel.createExcel();
    final sheet = excel['Inventory'];
    excel.delete('Sheet1');
    sheet.appendRow([
      TextCellValue('Item Name'),
      TextCellValue('Alias'),
      TextCellValue('Parent Group'),
      TextCellValue('Current Stock'),
      TextCellValue('Unit'),
      TextCellValue('MRP'),
    ]);
    for (var item in items) {
      sheet.appendRow([
        TextCellValue(item.name),
        TextCellValue(item.alias),
        TextCellValue(item.group),
        item.stock % 1 == 0 ? IntCellValue(item.stock.toInt()) : DoubleCellValue(item.stock),
        TextCellValue(UnitHelper.normalize(item.unit)),
        TextCellValue(item.mrp),
      ]);
    }
    return Uint8List.fromList(excel.save() ?? []);
  }

  static Future<void> exportAndDownload(BuildContext context, List<ItemModel> items) async {
    if (items.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No items to export.')),
        );
      }
      return;
    }

    AppOverlay.showLoader(context, "Exporting ${items.length} items to Excel...");
    try {
      final bytes = await exportToExcel(items);
      if (bytes == null || bytes.isEmpty) throw "Failed to generate Excel bytes";

      final timestamp = DateTime.now().toString().replaceAll(RegExp(r'[^0-9]'), '_').substring(0, 15);
      final filename = 'BusyBridge_Inventory_Export_$timestamp.xlsx';

      final dir = await getApplicationDocumentsDirectory();
      final exportDir = Directory('${dir.path}/BusyBridge_Exports');
      if (!await exportDir.exists()) await exportDir.create(recursive: true);
      final file = File('${exportDir.path}/$filename');
      await file.writeAsBytes(bytes);

      // Save a copy in workspace exports directory if available
      String? wsPath;
      try {
        final wsDir = Directory('exports');
        if (!await wsDir.exists()) await wsDir.create(recursive: true);
        final wsFile = File('exports/$filename');
        await wsFile.writeAsBytes(bytes);
        wsPath = wsFile.path;
      } catch (_) {}

      if (context.mounted) {
        AppOverlay.hideLoader(context);
        showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Row(
              children: [
                Icon(Icons.check_circle_rounded, color: Color(0xFF059669), size: 24),
                SizedBox(width: 8),
                Text('Excel Export Complete', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Successfully exported ${items.length} items to Excel.', style: const TextStyle(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text('Saved to Documents folder:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF475569))),
                Text(file.path, style: const TextStyle(fontSize: 12, color: Color(0xFF2563EB))),
                if (wsPath != null) ...[
                  const SizedBox(height: 8),
                  const Text('Workspace copy:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Color(0xFF475569))),
                  Text(wsPath, style: const TextStyle(fontSize: 12, color: Color(0xFF64748B))),
                ],
              ],
            ),
            actions: [
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF059669), foregroundColor: Colors.white),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('OK'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        AppOverlay.hideLoader(context);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  static Widget _buildMappingChip(String text, Color bg, Color textCol) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: textCol.withValues(alpha: 0.3)),
      ),
      child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: textCol)),
    );
  }

  @visibleForTesting
  static List<Map<String, String>> parseBytesForTesting(Uint8List bytes) {
    return _parseExcelInBackground(bytes).items;
  }

  @visibleForTesting
  static ExcelParsedData parseExcelDataForTesting(Uint8List bytes) {
    return _parseExcelInBackground(bytes);
  }

  @visibleForTesting
  static List<Map<String, String>> extractItemsFromRowsForTesting(List<List<String>> rows) {
    return _extractItemsFromRows(rows);
  }

  @visibleForTesting
  static ExcelParsedData detectAndExtractForTesting(List<List<String>> rows) {
    return _detectAndExtract(rows);
  }

  @visibleForTesting
  static List<Map<String, String>> extractItemsWithMappingForTesting({
    required List<List<String>> allRows,
    required int headerRow,
    required int nameCol,
    required int aliasCol,
    required int groupCol,
    required int stockCol,
    required int unitCol,
    required bool isOpeningOnly,
  }) {
    return _extractItemsWithMapping(
      allRows: allRows,
      headerRow: headerRow,
      nameCol: nameCol,
      aliasCol: aliasCol,
      groupCol: groupCol,
      stockCol: stockCol,
      unitCol: unitCol,
      isOpeningOnly: isOpeningOnly,
    );
  }
}