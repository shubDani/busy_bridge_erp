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
  final queue = config['queue'] as List<Map<String, dynamic>>;
  
  // The new absolute slot skip map
  final skippedSlots = (config['skippedSlots'] as List<int>).toSet();
  
  final topMarginMm = config['topMarginMm'] as double;
  final leftMarginMm = config['leftMarginMm'] as double;

  const double mmToPt = 2.83465;
  final double labelWidth = 63.5 * mmToPt;
  final double labelHeight = 38.1 * mmToPt;
  final double hGap = 2.5 * mmToPt;
  final double vGap = 0.0 * mmToPt;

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

    // 1D Barcode: Uses actual item name for instant recognition in Busy Accounting Software
    final barcodeData = name.trim().isNotEmpty ? name.trim() : (alias.isNotEmpty ? alias : id);

    // QR Code: Stores full human-readable composite product payload
    final qrData = '$name | $codeType-$secret';

    return pw.Container(
      width: width,
      height: height,
      padding: const pw.EdgeInsets.only(left: 6, right: 6, top: 3.5, bottom: 2.5),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            PartyBillPdfService.defaultCompanyName,
            maxLines: 1,
            overflow: pw.TextOverflow.clip,
            style: pw.TextStyle(fontSize: 6.8, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey800),
          ),
          pw.SizedBox(height: 1),
          pw.Text(
            name, 
            maxLines: 1, 
            overflow: pw.TextOverflow.clip, 
            style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)
          ),
          pw.SizedBox(height: 1),
          
          pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Text(length.isNotEmpty ? 'Len: $length | $unit' : 'Unit: $unit', style: const pw.TextStyle(fontSize: 7.5)),
              if (cleanMrp.isNotEmpty) pw.Text('MRP: Rs. $cleanMrp', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
            ]
          ),
          pw.SizedBox(height: 1),
          
          pw.Text(
            secret.isNotEmpty ? '$codeType-$secret' : codeType, 
            style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)
          ),
          pw.SizedBox(height: 1.5),
          
          pw.Expanded(
            child: pw.Center(
              child: format == 'QR'
                  ? pw.BarcodeWidget(
                      barcode: pw.Barcode.qrCode(),
                      data: qrData,
                      drawText: false,
                      width: 50,
                      height: 50,
                    )
                  : pw.Container(
                      height: 36,
                      width: width - 16,
                      child: pw.BarcodeWidget(
                        barcode: pw.Barcode.code128(),
                        data: barcodeData,
                        drawText: true,
                        textStyle: const pw.TextStyle(fontSize: 6.5),
                        margin: const pw.EdgeInsets.symmetric(horizontal: 2),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  // Unpack the print queue
  List<Map<String, dynamic>> printList = [];
  for (var entry in queue) {
    final itemMap = entry['item'] as Map<String, dynamic>;
    final qty = entry['qty'] as int;
    for (int i = 0; i < qty; i++) {
      printList.add(itemMap);
    }
  }

  // ========================================================================
  // THE NEW FIX: Fluid Page generation around skipped rocks
  // ========================================================================
  int itemIndex = 0;
  int physicalSlot = 0;
  
  Map<int, List<pw.Widget>> pagesWidgets = {};

  while (itemIndex < printList.length) {
    if (skippedSlots.contains(physicalSlot)) {
      physicalSlot++;
      continue; // Skip this exact physical slot on the paper
    }

    final item = printList[itemIndex];
    int pageIndex = physicalSlot ~/ 21;
    int slotOnPage = physicalSlot % 21;
    int row = slotOnPage ~/ 3;
    int col = slotOnPage % 3;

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

  if (pagesWidgets.isEmpty) {
    pdf.addPage(pw.Page(build: (c) => pw.Center(child: pw.Text("No labels to print"))));
  } else {
    int maxPage = pagesWidgets.keys.reduce((a, b) => a > b ? a : b);
    for(int p = 0; p <= maxPage; p++) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.only(left: leftMarginMm * mmToPt, top: topMarginMm * mmToPt),
          build: (pw.Context context) {
            return pw.Stack(children: pagesWidgets[p] ?? []);
          },
        ),
      );
    }
  }

  return await pdf.save();
}

class LabelPdfService {
  static Future<Uint8List> generateSt21Sheet({
    required List<MapEntry<ItemModel, int>> queue,
    Set<int> skippedSlots = const {},
    double topMarginMm = 15.15,
    double leftMarginMm = 7.25,
  }) async {
    final flatQueue = queue.map((e) => {'item': e.key.toMap(), 'qty': e.value}).toList();
    
    return await compute(_buildPdfTask, {
      'queue': flatQueue,
      'skippedSlots': skippedSlots.toList(),
      'topMarginMm': topMarginMm,
      'leftMarginMm': leftMarginMm,
    });
  }

  static Future<void> printDirect(Uint8List pdfBytes) async {
    await Printing.layoutPdf(onLayout: (_) => pdfBytes);
  }
}