import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../models/models.dart';
import '../utils/unit_helper.dart';
import 'party_bill_pdf_service.dart';

class StockIntelligenceService {
  static final DateTime historicalDemandStart = DateTime(2022, 4, 1);

  /// Analyzes the catalog and audit history to identify stock replenishment needs.
  /// Optimized for massive catalogs (10,000+ items) in O(N + L) time without UI thread lag.
  static StockRequirementSummary analyze({
    required List<ItemModel> items,
    required List<StockLogModel> logs,
    double defaultSafetyThreshold = 10.0,
    int daysWindow = 30,
  }) {
    final now = DateTime.now();
    final windowCutoff = now.subtract(Duration(days: daysWindow));

    // Pre-aggregate 30-day outflows by itemId in a single O(L) pass
    final Map<String, double> windowDispatchesByItem = {};
    final Map<String, DateTime> latestDispatchByItem = {};
    final Map<String, Map<int, double>> historicalMonthlyDemand = {};
    final Map<String, DateTime> firstHistoricalDemandByItem = {};

    for (final log in logs) {
      _addHistoricalDemand(
        log,
        historicalMonthlyDemand,
        firstHistoricalDemandByItem,
        now,
      );

      final isOut =
          log.change < 0 ||
          log.action.toLowerCase().contains('out') ||
          log.action.toLowerCase().contains('dispatch') ||
          log.action.toLowerCase().contains('remove');

      if (isOut) {
        if (log.timestamp.isAfter(windowCutoff)) {
          windowDispatchesByItem[log.itemId] =
              (windowDispatchesByItem[log.itemId] ?? 0.0) + log.change.abs();
        }
        final existingLatest = latestDispatchByItem[log.itemId];
        if (existingLatest == null || log.timestamp.isAfter(existingLatest)) {
          latestDispatchByItem[log.itemId] = log.timestamp;
        }
      }
    }

    final List<StockRequirementItem> analyzed = [];
    int outOfStock = 0;
    int critical = 0;
    int lowStock = 0;
    double totalReorderUnits = 0;

    for (final item in items) {
      final windowDispatches = windowDispatchesByItem[item.id] ?? 0.0;
      final latestDispatch = latestDispatchByItem[item.id];
      final recentDailyVelocity = windowDispatches / daysWindow.toDouble();
      final itemMonths = historicalMonthlyDemand[item.id] ?? const {};
      final historyUnits = itemMonths.values.fold<double>(
        0,
        (total, monthUnits) => total + (monthUnits > 0 ? monthUnits : 0),
      );
      final firstHistoryDate = firstHistoricalDemandByItem[item.id];
      final historyDays = firstHistoryDate == null
          ? 0
          : now.difference(firstHistoryDate).inDays.clamp(30, 100000);
      final annualDailyVelocity = historyDays == 0
          ? 0.0
          : historyUnits / historyDays;
      final completedSeasonYears = firstHistoryDate == null
          ? 0
          : now.year -
                firstHistoryDate.year -
                (firstHistoryDate.month > now.month ? 1 : 0);
      final seasonalMonthlyUnits = completedSeasonYears > 0
          ? itemMonths.entries
                    .where(
                      (entry) =>
                          entry.key % 12 == now.month - 1 &&
                          entry.key ~/ 12 < now.year,
                    )
                    .fold<double>(0, (sum, entry) => sum + entry.value) /
                completedSeasonYears
          : 0.0;
      final seasonalDailyVelocity =
          seasonalMonthlyUnits / DateTime(now.year, now.month + 1, 0).day;

      var dailyVelocity = recentDailyVelocity;
      if (historyUnits > 0) {
        if (seasonalMonthlyUnits > 0 && completedSeasonYears >= 2) {
          dailyVelocity =
              (recentDailyVelocity * 0.5) +
              (annualDailyVelocity * 0.2) +
              (seasonalDailyVelocity * 0.3);
        } else {
          dailyVelocity =
              (recentDailyVelocity * 0.75) + (annualDailyVelocity * 0.25);
        }
      }
      final historicalYears = itemMonths.keys
          .map((monthKey) => monthKey ~/ 12)
          .toSet()
          .length;

      int? daysRemaining;
      if (item.stock > 0 && dailyVelocity > 0) {
        daysRemaining = (item.stock / dailyVelocity).round();
      } else if (item.stock <= 0) {
        daysRemaining = 0;
      }

      // Determine Risk Level
      StockRiskLevel risk;
      if (item.stock <= 0) {
        risk = StockRiskLevel.outOfStock;
        outOfStock++;
      } else if (daysRemaining != null && daysRemaining <= 7) {
        risk = StockRiskLevel.critical;
        critical++;
      } else if ((daysRemaining != null && daysRemaining <= 14) ||
          item.stock <= defaultSafetyThreshold) {
        risk = StockRiskLevel.low;
        lowStock++;
      } else {
        risk = StockRiskLevel.healthy;
      }

      // Determine Recommended Reorder Quantity (30-day buffer)
      double reorderQty = 0;
      if (risk != StockRiskLevel.healthy) {
        if (dailyVelocity > 0) {
          final target = dailyVelocity * 30.0;
          reorderQty = (target > item.stock) ? (target - item.stock) : 20.0;
        } else if (item.stock <= 0) {
          reorderQty = 50.0;
        } else {
          reorderQty = (defaultSafetyThreshold * 2) - item.stock;
          if (reorderQty < 10) reorderQty = 10;
        }
        totalReorderUnits += reorderQty;
      }

      analyzed.add(
        StockRequirementItem(
          item: item,
          currentStock: item.stock,
          dailyVelocity: dailyVelocity,
          daysRemaining: daysRemaining,
          recommendedReorder: reorderQty,
          riskLevel: risk,
          totalDispatched30Days: windowDispatches,
          lastDispatchedAt: latestDispatch,
          historicalDemandSince2022: historyUnits,
          historicalDemandYears: historicalYears,
        ),
      );
    }

    // Filter to items that need reorder
    final requirements = analyzed.where((e) => e.needsReorder).toList();

    // Out of stock first, then Critical, then Low, then velocity
    requirements.sort((a, b) {
      if (a.riskLevel.index != b.riskLevel.index) {
        return a.riskLevel.index.compareTo(b.riskLevel.index);
      }
      return b.dailyVelocity.compareTo(a.dailyVelocity);
    });

    return StockRequirementSummary(
      allItems: analyzed,
      requirementItems: requirements,
      outOfStockCount: outOfStock,
      criticalCount: critical,
      lowStockCount: lowStock,
      totalReorderUnits: totalReorderUnits,
    );
  }

  static void _addHistoricalDemand(
    StockLogModel log,
    Map<String, Map<int, double>> demandByItem,
    Map<String, DateTime> firstDateByItem,
    DateTime now,
  ) {
    if (log.timestamp.isBefore(historicalDemandStart) ||
        log.timestamp.isAfter(now) ||
        !log.affectsStock ||
        log.isDeletedBusyLogMarker) {
      return;
    }

    final voucherType = log.voucherType.trim().toLowerCase();
    if (voucherType != 'challan' &&
        voucherType != 'invoice' &&
        voucherType != 'sales return') {
      return;
    }

    final monthlyDemand = demandByItem.putIfAbsent(log.itemId, () => {});
    final firstDate = firstDateByItem[log.itemId];
    if (firstDate == null || log.timestamp.isBefore(firstDate)) {
      firstDateByItem[log.itemId] = log.timestamp;
    }

    final monthKey = log.timestamp.year * 12 + log.timestamp.month - 1;
    monthlyDemand[monthKey] = (monthlyDemand[monthKey] ?? 0) - log.change;
  }

  /// Formats the requirements into a clean, ready-to-send WhatsApp message.
  /// When [sendRate] is false: Material Enquiry (quantities only, no rates).
  /// When [sendRate] is true: Official Purchase Order (with purchase rates & PO total).
  static String buildWhatsAppMessage(
    List<StockRequirementItem> items, {
    String? supplierName,
    String? customNote,
    bool sendRate = false,
  }) {
    final now = DateFormat('dd-MMM-yyyy').format(DateTime.now());
    final currencyFormat = NumberFormat('#,##,##0.00', 'en_IN');

    final buffer = StringBuffer();
    if (sendRate) {
      buffer.writeln('*PURCHASE ORDER (PO)*');
      buffer.writeln('*${PartyBillPdfService.defaultCompanyName}*');
      buffer.writeln('📅 Date: $now');
      if (supplierName != null && supplierName.trim().isNotEmpty) {
        buffer.writeln('👤 To: *${supplierName.trim()}*');
      }
      buffer.writeln('📦 Total SKUs: ${items.length}');
      buffer.writeln('------------------------------------------');
      buffer.writeln(
        'Please process the following *Purchase Order* at agreed rates:',
      );
      buffer.writeln('');

      double totalPoVal = 0.0;
      final displayItems = items.take(40).toList();
      for (int i = 0; i < displayItems.length; i++) {
        final it = displayItems[i];
        final unit = UnitHelper.normalize(it.item.unit);
        final qtyStr = UnitHelper.formatQty(it.recommendedReorder);
        final rate = it.item.effectivePurchasePrice;
        final amt = it.recommendedReorder * rate;
        totalPoVal += amt;
        buffer.writeln('${i + 1}. *${it.item.name}*');
        if (it.item.alias.isNotEmpty) {
          buffer.writeln('   (Part/Alias: ${it.item.alias})');
        }
        buffer.writeln(
          '   Order: *$qtyStr $unit* @ ₹${currencyFormat.format(rate)} = *₹${currencyFormat.format(amt)}*',
        );
      }

      if (items.length > 40) {
        buffer.writeln('');
        buffer.writeln(
          '... and ${items.length - 40} additional items (see attached PO PDF)',
        );
        for (int i = 40; i < items.length; i++) {
          totalPoVal +=
              items[i].recommendedReorder * items[i].item.effectivePurchasePrice;
        }
      }

      buffer.writeln('------------------------------------------');
      buffer.writeln(
        '💰 *Total Estimated PO Value:* ₹${currencyFormat.format(totalPoVal)}',
      );
      buffer.writeln('(${PartyBillPdfService.numberToWords(totalPoVal)})');

      if (customNote != null && customNote.trim().isNotEmpty) {
        buffer.writeln('');
        buffer.writeln('📝 *Special Note:*');
        buffer.writeln(customNote.trim());
      }

      buffer.writeln('');
      buffer.writeln(
        'Please confirm order acceptance and dispatch schedule at the earliest.',
      );
      buffer.writeln('Thank you!');
      buffer.writeln('_${PartyBillPdfService.defaultCompanyName}_');
      buffer.writeln(PartyBillPdfService.defaultCompanyAddress);
      buffer.writeln(
        'Ph: ${PartyBillPdfService.defaultCompanyPhone} | Email: ${PartyBillPdfService.defaultCompanyEmail}',
      );
    } else {
      buffer.writeln('*PURCHASE INQUIRY / MATERIAL ENQUIRY*');
      buffer.writeln('*${PartyBillPdfService.defaultCompanyName}*');
      buffer.writeln('📅 Date: $now');
      if (supplierName != null && supplierName.trim().isNotEmpty) {
        buffer.writeln('👤 To: *${supplierName.trim()}*');
      }
      buffer.writeln('📦 Total SKUs Requested: ${items.length}');
      buffer.writeln('------------------------------------------');
      buffer.writeln(
        'Please provide your *best competitive rate & delivery timeline* for:',
      );
      buffer.writeln('');

      final displayItems = items.take(40).toList();
      for (int i = 0; i < displayItems.length; i++) {
        final it = displayItems[i];
        final unit = UnitHelper.normalize(it.item.unit);
        final qtyStr = UnitHelper.formatQty(it.recommendedReorder);
        buffer.writeln('${i + 1}. *${it.item.name}*');
        if (it.item.alias.isNotEmpty) {
          buffer.writeln('   (Part/Alias: ${it.item.alias})');
        }
        buffer.writeln('   Required: *$qtyStr $unit*');
      }

      if (items.length > 40) {
        buffer.writeln('');
        buffer.writeln(
          '... and ${items.length - 40} additional items (see attached PDF RFQ)',
        );
      }

      if (customNote != null && customNote.trim().isNotEmpty) {
        buffer.writeln('');
        buffer.writeln('📝 *Special Note:*');
        buffer.writeln(customNote.trim());
      }

      buffer.writeln('');
      buffer.writeln('------------------------------------------');
      buffer.writeln(
        'Kindly quote your lowest rate and stock availability at the earliest.',
      );
      buffer.writeln('Thank you!');
      buffer.writeln('_${PartyBillPdfService.defaultCompanyName}_');
      buffer.writeln(PartyBillPdfService.defaultCompanyAddress);
      buffer.writeln(
        'Ph: ${PartyBillPdfService.defaultCompanyPhone} | Email: ${PartyBillPdfService.defaultCompanyEmail}',
      );
    }

    return buffer.toString();
  }

  /// Generates a professional printable A4 Purchase Order / Material Requisition PDF.
  /// Current Stock is completely removed from supplier PDF printouts.
  /// When [sendRate] is false: Material Enquiry (quantities only, blank quoted rate line for vendor).
  /// When [sendRate] is true: Official Purchase Order (includes purchase rates, amounts, and total PO value).
  static Future<Uint8List> generatePdfRequisition(
    List<StockRequirementItem> items, {
    String? supplierName,
    String? customNote,
    bool sendRate = false,
  }) async {
    final pdf = pw.Document();
    final font = pw.Font.helvetica();
    final fontBold = pw.Font.helveticaBold();
    final dateStr = DateFormat('dd-MM-yyyy HH:mm').format(DateTime.now());
    final currencyFormat = NumberFormat('#,##,##0.00', 'en_IN');

    // Limit PDF to first 120 items if massive catalog to keep print rendering instant
    final renderItems = items.length > 120 ? items.take(120).toList() : items;

    final double totalPoValue = items.fold(
      0.0,
      (sum, it) =>
          sum + (it.recommendedReorder * it.item.effectivePurchasePrice),
    );

    final title = sendRate
        ? 'PURCHASE ORDER (PO)'
        : 'PURCHASE REQUISITION & MATERIAL ENQUIRY';
    final subtitle = sendRate
        ? 'OFFICIAL PURCHASE ORDER & RATE CONTRACT'
        : 'MATERIAL ENQUIRY / QUOTATION REQUEST SHEET';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return [
            // Header Box
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: sendRate ? const PdfColor.fromInt(0xFF1E3A8A) : const PdfColor.fromInt(0xFF0F172A),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        PartyBillPdfService.defaultCompanyName,
                        style: pw.TextStyle(
                          font: fontBold,
                          fontSize: 14,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        '${PartyBillPdfService.defaultCompanyAddress} | Ph: ${PartyBillPdfService.defaultCompanyPhone}',
                        style: pw.TextStyle(
                          font: font,
                          fontSize: 7.5,
                          color: const PdfColor.fromInt(0xFFCBD5E1),
                        ),
                      ),
                      pw.SizedBox(height: 2),
                      pw.Text(
                        subtitle,
                        style: pw.TextStyle(
                          font: fontBold,
                          fontSize: 8.5,
                          color: sendRate ? const PdfColor.fromInt(0xFF93C5FD) : const PdfColor.fromInt(0xFF86EFAC),
                        ),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Container(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: pw.BoxDecoration(
                          color: sendRate ? const PdfColor.fromInt(0xFF2563EB) : const PdfColor.fromInt(0xFF16A34A),
                          borderRadius: pw.BorderRadius.circular(4),
                        ),
                        child: pw.Text(
                          title,
                          style: pw.TextStyle(
                            font: fontBold,
                            fontSize: 8.5,
                            color: PdfColors.white,
                          ),
                        ),
                      ),
                      pw.SizedBox(height: 3),
                      pw.Text(
                        'DATE: $dateStr',
                        style: pw.TextStyle(
                          font: font,
                          fontSize: 8,
                          color: PdfColors.white,
                        ),
                      ),
                      pw.Text(
                        'SKUs: ${items.length}',
                        style: pw.TextStyle(
                          font: fontBold,
                          fontSize: 8.5,
                          color: PdfColors.white,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 10),

            if (supplierName != null && supplierName.trim().isNotEmpty) ...[
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFF8FAFC),
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFFCBD5E1)),
                ),
                child: pw.Row(
                  children: [
                    pw.Text(
                      'Vendor / Supplier: ',
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 9,
                        color: const PdfColor.fromInt(0xFF334155),
                      ),
                    ),
                    pw.Text(
                      supplierName,
                      style: pw.TextStyle(
                        font: fontBold,
                        fontSize: 9.5,
                        color: const PdfColor.fromInt(0xFF1E3A8A),
                      ),
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 10),
            ],

            if (customNote != null && customNote.trim().isNotEmpty) ...[
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFFFFBEB),
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFFFDE68A)),
                ),
                child: pw.Text(
                  'Note: $customNote',
                  style: pw.TextStyle(
                    font: font,
                    fontSize: 8,
                    color: const PdfColor.fromInt(0xFF92400E),
                  ),
                ),
              ),
              pw.SizedBox(height: 8),
            ],

            // Requisition / PO Items Table (Current Stock is completely excluded!)
            if (sendRate)
              pw.TableHelper.fromTextArray(
                headers: [
                  '#',
                  'Item Description',
                  'Alias',
                  'Group',
                  'Order Qty',
                  'Unit',
                  'Rate (Rs.)',
                  'Amount (Rs.)',
                ],
                headerStyle: pw.TextStyle(
                  font: fontBold,
                  fontSize: 8,
                  color: PdfColors.white,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0xFF1E3A8A),
                ),
                cellStyle: pw.TextStyle(font: font, fontSize: 7.5),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                border: pw.TableBorder.all(color: const PdfColor.fromInt(0xFFCBD5E1), width: 0.5),
                columnWidths: {
                  0: const pw.FixedColumnWidth(22),
                  1: const pw.FlexColumnWidth(4.5),
                  2: const pw.FlexColumnWidth(2),
                  3: const pw.FlexColumnWidth(2),
                  4: const pw.FlexColumnWidth(1.6),
                  5: const pw.FlexColumnWidth(1.2),
                  6: const pw.FlexColumnWidth(2),
                  7: const pw.FlexColumnWidth(2.4),
                },
                cellAlignments: {
                  0: pw.Alignment.center,
                  1: pw.Alignment.centerLeft,
                  2: pw.Alignment.centerLeft,
                  3: pw.Alignment.centerLeft,
                  4: pw.Alignment.centerRight,
                  5: pw.Alignment.center,
                  6: pw.Alignment.centerRight,
                  7: pw.Alignment.centerRight,
                },
                data: List.generate(renderItems.length, (index) {
                  final it = renderItems[index];
                  final unit = UnitHelper.normalize(it.item.unit);
                  final rate = it.item.effectivePurchasePrice;
                  final amt = it.recommendedReorder * rate;
                  return [
                    (index + 1).toString(),
                    it.item.name,
                    it.item.alias.isNotEmpty ? it.item.alias : '-',
                    it.item.group.isNotEmpty ? it.item.group : '-',
                    UnitHelper.formatQty(it.recommendedReorder),
                    unit,
                    currencyFormat.format(rate),
                    currencyFormat.format(amt),
                  ];
                }),
              )
            else
              pw.TableHelper.fromTextArray(
                headers: [
                  '#',
                  'Item Description',
                  'Alias',
                  'Group',
                  'Required Order',
                  'Unit',
                  'Quoted Rate',
                ],
                headerStyle: pw.TextStyle(
                  font: fontBold,
                  fontSize: 8,
                  color: PdfColors.white,
                ),
                headerDecoration: const pw.BoxDecoration(
                  color: PdfColor.fromInt(0xFF0F172A),
                ),
                cellStyle: pw.TextStyle(font: font, fontSize: 7.5),
                cellPadding: const pw.EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 4,
                ),
                border: pw.TableBorder.all(color: const PdfColor.fromInt(0xFFCBD5E1), width: 0.5),
                columnWidths: {
                  0: const pw.FixedColumnWidth(24),
                  1: const pw.FlexColumnWidth(4.5),
                  2: const pw.FlexColumnWidth(2),
                  3: const pw.FlexColumnWidth(2),
                  4: const pw.FlexColumnWidth(2),
                  5: const pw.FlexColumnWidth(1.5),
                  6: const pw.FixedColumnWidth(65),
                },
                cellAlignments: {
                  0: pw.Alignment.center,
                  1: pw.Alignment.centerLeft,
                  2: pw.Alignment.centerLeft,
                  3: pw.Alignment.centerLeft,
                  4: pw.Alignment.centerRight,
                  5: pw.Alignment.center,
                  6: pw.Alignment.center,
                },
                data: List.generate(renderItems.length, (index) {
                  final it = renderItems[index];
                  final unit = UnitHelper.normalize(it.item.unit);
                  return [
                    (index + 1).toString(),
                    it.item.name,
                    it.item.alias.isNotEmpty ? it.item.alias : '-',
                    it.item.group.isNotEmpty ? it.item.group : '-',
                    UnitHelper.formatQty(it.recommendedReorder),
                    unit,
                    '', // Blank line for supplier quotation rate
                  ];
                }),
              ),

            if (items.length > renderItems.length) ...[
              pw.SizedBox(height: 6),
              pw.Text(
                '(+ ${items.length - renderItems.length} more items truncated for PDF view)',
                style: pw.TextStyle(
                  font: font,
                  fontSize: 8,
                  color: PdfColors.grey600,
                ),
              ),
            ],

            // Total PO Value Banner (When sendRate is true)
            if (sendRate) ...[
              pw.SizedBox(height: 8),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFEFF6FF),
                  borderRadius: pw.BorderRadius.circular(4),
                  border: pw.Border.all(color: const PdfColor.fromInt(0xFFBFDBFE)),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'Total Estimated PO Value: INR ${currencyFormat.format(totalPoValue)}',
                      style: pw.TextStyle(font: fontBold, fontSize: 9.5, color: const PdfColor.fromInt(0xFF1E3A8A)),
                    ),
                    pw.Text(
                      '(${PartyBillPdfService.numberToWords(totalPoValue)})',
                      style: pw.TextStyle(font: font, fontSize: 8, color: const PdfColor.fromInt(0xFF3B82F6)),
                    ),
                  ],
                ),
              ),
            ],

            pw.SizedBox(height: 18),
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Authorized Signature: __________________',
                  style: pw.TextStyle(font: font, fontSize: 8.5),
                ),
                pw.Text(
                  'Supplier Acceptance / Stamp: __________________',
                  style: pw.TextStyle(font: font, fontSize: 8.5),
                ),
              ],
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }
}
