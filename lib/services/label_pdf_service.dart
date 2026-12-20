import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../models/models.dart';
import '../utils/unit_helper.dart';
import 'party_bill_pdf_service.dart';

// ============================================================================
// BACKGROUND ISOLATE ENGINE (Runs on a separate CPU core to prevent freezing)
// ============================================================================
Future<Uint8List> _buildPdfTask(Map<String, dynamic> config) async {
  final pdf = pw.Document();
  final queue = (config['queue'] as List<dynamic>).cast<Map<String, dynamic>>();
  final skippedSlots = (config['skippedSlots'] as List<dynamic>).cast<int>().toSet();

  final presetMap = config['preset'] as Map<String, dynamic>?;
  final preset = presetMap != null ? LabelSheetPreset.fromMap(presetMap) : LabelSheetPresets.st21;
  final printerType = LabelPrinterTypeX.fromId(config['printerType']?.toString());
  final showCutBorders = config['showCutBorders'] as bool? ?? false;

  final topMarginMm = (config['topMarginMm'] as num?)?.toDouble() ?? preset.defaultTopMarginMm;
  final leftMarginMm = (config['leftMarginMm'] as num?)?.toDouble() ?? preset.defaultLeftMarginMm;

  const double mmToPt = 2.83465;
  final double labelWidth = preset.labelWidthMm * mmToPt;
  final double labelHeight = preset.labelHeightMm * mmToPt;
  final double hGap = preset.hGapMm * mmToPt;
  final double vGap = preset.vGapMm * mmToPt;
  final int columns = preset.columns < 1 ? 1 : preset.columns;
  final int labelsPerPage = preset.labelsPerPage < 1 ? 1 : preset.labelsPerPage;

  final bool monochromeThermal = printerType.isMonochromeThermal;
  final PdfColor brandColor = monochromeThermal ? PdfColors.black : PdfColors.blueGrey800;

  // Responsive typography & barcode sizing relative to ST-21 (63.5 x 38.1 mm)
  final double scaleW = preset.labelWidthMm / 63.5;
  final double scaleH = preset.labelHeightMm / 38.1;
  final double scale = math.min(scaleW, scaleH).clamp(0.55, 1.45);
  final bool ultraCompact = preset.labelHeightMm < 26.0;

  pw.Widget buildLabelWidget(Map<String, dynamic> item, double width, double height) {
    final name = (item['name'] ?? '').toString().toUpperCase();
    final length = (item['length'] ?? '').toString();
    final unit = UnitHelper.normalize((item['unit'] ?? '').toString());
    final codeType = (item['codeType'] ?? '').toString();
    final secret = (item['secret'] ?? '').toString();
    final rawMrp = (item['mrp'] ?? '').toString().trim();
    final cleanMrp = rawMrp
        .replaceAll('₹', '')
        .replaceAll(RegExp(r'^Rs\.?\s*', caseSensitive: false), '')
        .trim();
    final format = (item['format'] ?? '').toString();
    final id = (item['id'] ?? '').toString();
    final alias = (item['alias'] ?? '').toString();

    final barcodeData = name.trim().isNotEmpty ? name.trim() : (alias.isNotEmpty ? alias : id);
    final qrData = '$name | $codeType-$secret';
    final codeLabel = secret.isNotEmpty ? '$codeType-$secret' : codeType;

    final double hPad = (6.0 * scale).clamp(2.5, 10.0);
    final double vPad = (3.0 * scale).clamp(1.5, 6.0);
    final double qrDim = (height * (ultraCompact ? 0.38 : 0.42)).clamp(20.0, 68.0);
    final double barcodeHeight = (height * (ultraCompact ? 0.32 : 0.34)).clamp(15.0, 54.0);

    return pw.Container(
      width: width,
      height: height,
      padding: pw.EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
      decoration: showCutBorders
          ? pw.BoxDecoration(
              border: pw.Border.all(
                color: monochromeThermal ? PdfColors.black : PdfColors.grey400,
                width: 0.45,
              ),
            )
          : null,
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            PartyBillPdfService.defaultCompanyName,
            maxLines: 1,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(
              fontSize: (6.8 * scale).clamp(4.6, 9.5),
              fontWeight: pw.FontWeight.bold,
              color: brandColor,
            ),
          ),
          pw.SizedBox(height: ultraCompact ? 0.5 : 1),
          pw.Text(
            name,
            maxLines: 1,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(
              fontSize: (8.5 * scale).clamp(5.8, 12.0),
              fontWeight: pw.FontWeight.bold,
              color: PdfColors.black,
            ),
          ),
          pw.SizedBox(height: ultraCompact ? 0.5 : 1),
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Flexible(
                child: pw.Text(
                  length.isNotEmpty ? 'Len: $length | $unit' : 'Unit: $unit',
                  maxLines: 1,
                  overflow: pw.TextOverflow.clip,
                  style: pw.TextStyle(
                    fontSize: (7.4 * scale).clamp(5.0, 10.0),
                    color: PdfColors.black,
                  ),
                ),
              ),
              if (cleanMrp.isNotEmpty)
                pw.Text(
                  'MRP: Rs. $cleanMrp',
                  maxLines: 1,
                  style: pw.TextStyle(
                    fontSize: (8.2 * scale).clamp(5.5, 11.5),
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.black,
                  ),
                ),
            ],
          ),
          if (codeLabel.trim().isNotEmpty) ...[
            pw.SizedBox(height: ultraCompact ? 0.5 : 1),
            pw.Text(
              codeLabel,
              maxLines: 1,
              overflow: pw.TextOverflow.clip,
              style: pw.TextStyle(
                fontSize: (9.2 * scale).clamp(5.8, 12.5),
                fontWeight: pw.FontWeight.bold,
                color: PdfColors.black,
              ),
            ),
          ],
          pw.SizedBox(height: ultraCompact ? 0.5 : 1.5),
          pw.Expanded(
            child: pw.Center(
              child: format == 'QR'
                  ? pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qrData,
                      drawText: false,
                      width: qrDim,
                      height: qrDim,
                      color: PdfColors.black,
                    )
                  : pw.Container(
                      height: barcodeHeight,
                      width: math.max(12.0, width - (hPad * 2.5)),
                      child: pw.BarcodeWidget(
                        barcode: pw.Barcode.code128(),
                        data: barcodeData,
                        drawText: !ultraCompact,
                        color: PdfColors.black,
                        textStyle: pw.TextStyle(
                          fontSize: (6.3 * scale).clamp(4.5, 8.5),
                          color: PdfColors.black,
                        ),
                        margin: const pw.EdgeInsets.symmetric(horizontal: 1),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // Unpack the print queue
  final List<Map<String, dynamic>> printList = [];
  for (final entry in queue) {
    final itemMap = entry['item'] as Map<String, dynamic>;
    final qty = entry['qty'] as int;
    for (int i = 0; i < qty; i++) {
      printList.add(itemMap);
    }
  }

  // Fluid page generation wrapping cleanly around any skipped physical slots
  int itemIndex = 0;
  int physicalSlot = 0;
  final Map<int, List<pw.Widget>> pagesWidgets = {};

  while (itemIndex < printList.length) {
    if (skippedSlots.contains(physicalSlot)) {
      physicalSlot++;
      continue;
    }

    final item = printList[itemIndex];
    final int pageIndex = physicalSlot ~/ labelsPerPage;
    final int slotOnPage = physicalSlot % labelsPerPage;
    final int row = slotOnPage ~/ columns;
    final int col = slotOnPage % columns;

    pagesWidgets.putIfAbsent(pageIndex, () => []);
    pagesWidgets[pageIndex]!.add(
      pw.Positioned(
        left: col * (labelWidth + hGap),
        top: row * (labelHeight + vGap),
        child: buildLabelWidget(item, labelWidth, labelHeight),
      ),
    );

    itemIndex++;
    physicalSlot++;
  }

  final pageFormat = PdfPageFormat(
    preset.pageWidthMm * mmToPt,
    preset.pageHeightMm * mmToPt,
  );

  if (pagesWidgets.isEmpty) {
    pdf.addPage(
      pw.Page(
        pageFormat: pageFormat,
        build: (_) => pw.Center(child: pw.Text('No labels to print')),
      ),
    );
  } else {
    final maxPage = pagesWidgets.keys.reduce((a, b) => a > b ? a : b);
    for (int p = 0; p <= maxPage; p++) {
      pdf.addPage(
        pw.Page(
          pageFormat: pageFormat,
          margin: pw.EdgeInsets.only(
            left: leftMarginMm * mmToPt,
            top: topMarginMm * mmToPt,
          ),
          build: (_) => pw.Stack(children: pagesWidgets[p] ?? []),
        ),
      );
    }
  }

  return await pdf.save();
}

class LabelPdfService {
  /// Generates a multi-page PDF for ANY sticker sheet preset or thermal roll.
  static Future<Uint8List> generateLabelSheet({
    required List<MapEntry<ItemModel, int>> queue,
    LabelSheetPreset preset = LabelSheetPresets.st21,
    LabelPrinterType printerType = LabelPrinterType.laserInkjet,
    Set<int> skippedSlots = const {},
    double? topMarginMm,
    double? leftMarginMm,
    bool showCutBorders = false,
  }) async {
    final flatQueue = queue.map((e) => {'item': e.key.toMap(), 'qty': e.value}).toList();

    return await compute(_buildPdfTask, {
      'queue': flatQueue,
      'preset': preset.toMap(),
      'printerType': printerType.id,
      'skippedSlots': skippedSlots.toList(),
      'topMarginMm': topMarginMm ?? preset.defaultTopMarginMm,
      'leftMarginMm': leftMarginMm ?? preset.defaultLeftMarginMm,
      'showCutBorders': showCutBorders,
    });
  }

  /// Backward-compatible wrapper preserving existing ST-21 callers.
  static Future<Uint8List> generateSt21Sheet({
    required List<MapEntry<ItemModel, int>> queue,
    Set<int> skippedSlots = const {},
    double topMarginMm = 15.15,
    double leftMarginMm = 7.25,
  }) {
    return generateLabelSheet(
      queue: queue,
      preset: LabelSheetPresets.st21,
      skippedSlots: skippedSlots,
      topMarginMm: topMarginMm,
      leftMarginMm: leftMarginMm,
    );
  }

  /// Lists OS-installed printers (available on Windows/macOS/Linux; returns [] on mobile).
  static Future<List<Printer>> listAvailablePrinters() async {
    try {
      final printers = await Printing.listPrinters();
      printers.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      return printers;
    } catch (_) {
      return const [];
    }
  }

  /// Prints to a saved desktop printer directly when available, or opens the system
  /// print sheet on exact physical paper/roll dimensions (all printer types & platforms).
  static Future<void> printPdf(
    Uint8List pdfBytes, {
    LabelSheetPreset preset = LabelSheetPresets.st21,
    String? preferredPrinterName,
    String jobName = 'BusyBridge Labels',
  }) async {
    final pageFormat = PdfPageFormat(
      preset.pageWidthMm * PdfPageFormat.mm,
      preset.pageHeightMm * PdfPageFormat.mm,
    );

    final targetName = preferredPrinterName?.trim() ?? '';
    if (targetName.isNotEmpty) {
      final printers = await listAvailablePrinters();
      final match = printers.cast<Printer?>().firstWhere(
            (p) => p != null && p.name.toLowerCase() == targetName.toLowerCase(),
            orElse: () => null,
          );
      if (match != null && match.isAvailable) {
        final ok = await Printing.directPrintPdf(
          printer: match,
          name: jobName,
          format: pageFormat,
          usePrinterSettings: false,
          onLayout: (_) => pdfBytes,
        );
        if (ok) return;
      }
    }

    await Printing.layoutPdf(
      name: jobName,
      format: pageFormat,
      dynamicLayout: false,
      onLayout: (_) => pdfBytes,
    );
  }

  static Future<void> printDirect(Uint8List pdfBytes) => printPdf(pdfBytes);
}
