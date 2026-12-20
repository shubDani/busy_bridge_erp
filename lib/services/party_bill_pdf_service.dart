import 'dart:typed_data';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';

class PartyBillPdfService {
  static const String defaultCompanyName = 'YOUR COMPANY NAME';
  static const String defaultCompanyTagline =
      'Industrial Goods, Hardware & Equipment Distributors';
  static const String defaultCompanyAddress =
      '123 Business Park, Industrial Area, City - 000000';
  static const String defaultCompanyGstin = '00AAAAA0000A1Z5';
  static const String defaultCompanyUdyam = 'UDYAM-XX-00-0000000';
  static const String defaultCompanyPhone = '9800000000';
  static const String defaultCompanyEmail = 'contact@yourcompany.com';

  static const String defaultBank1Name = 'YOUR BANK NAME';
  static const String defaultBank1Account = '00000000000000';
  static const String defaultBank1Ifsc = 'BANK0000000';
  static const String defaultBank1Branch = 'Main Branch';

  static const String defaultBank2Name = 'SECONDARY BANK NAME';
  static const String defaultBank2Account = '000000000000000';
  static const String defaultBank2Ifsc = 'BANK0000001';
  static const String defaultBank2Branch = 'City Branch';

  static const String defaultUpiId = 'merchant@upi';

  /// Helper to convert numbers to Indian Rupees in words
  static String numberToWords(num number) {
    if (number == 0) return 'Zero Rupees Only';
    final n = number.toInt();

    const units = [
      '', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine',
      'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen',
      'Seventeen', 'Eighteen', 'Nineteen'
    ];
    const tens = [
      '', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'
    ];

    String convertLessThanOneThousand(int num) {
      String current;
      if (num % 100 < 20) {
        current = units[num % 100];
        num ~/= 100;
      } else {
        current = units[num % 10];
        num ~/= 10;
        current = '${tens[num % 10]} $current'.trim();
        num ~/= 10;
      }
      if (num == 0) return current;
      return '${units[num]} Hundred $current'.trim();
    }

    int remaining = n;
    String words = '';

    final crore = remaining ~/ 10000000;
    remaining %= 10000000;
    if (crore > 0) words += '${convertLessThanOneThousand(crore)} Crore ';

    final lakh = remaining ~/ 100000;
    remaining %= 100000;
    if (lakh > 0) words += '${convertLessThanOneThousand(lakh)} Lakh ';

    final thousand = remaining ~/ 1000;
    remaining %= 1000;
    if (thousand > 0) words += '${convertLessThanOneThousand(thousand)} Thousand ';

    if (remaining > 0) words += convertLessThanOneThousand(remaining);

    return 'Rupees ${words.trim()} Only';
  }

  static pw.Widget _buildMetaRow(
    String label,
    String value,
    pw.Font labelFont,
    pw.Font valueFont,
  ) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label, style: pw.TextStyle(font: labelFont, fontSize: 7.5)),
          pw.Expanded(
            child: pw.Text(
              value,
              style: pw.TextStyle(font: valueFont, fontSize: 7.5),
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildAmountRow(
    String label,
    String value,
    pw.Font labelFont,
    pw.Font valueFont, {
    double fontSize = 8,
  }) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 2),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: pw.TextStyle(font: labelFont, fontSize: fontSize)),
          pw.Text(value, style: pw.TextStyle(font: valueFont, fontSize: fontSize)),
        ],
      ),
    );
  }

  /// Generates authentic BUSY 21 standard A4 Bill / Invoice / Credit Note PDF bytes offline
  static Future<Uint8List> generateBillPdf(
    PartyBill bill, {
    String companyName = defaultCompanyName,
    String companyTagline = defaultCompanyTagline,
    String companyAddress = defaultCompanyAddress,
    String companyGstin = defaultCompanyGstin,
    String companyPhone = defaultCompanyPhone,
    String companyEmail = defaultCompanyEmail,
    String companyUdyam = defaultCompanyUdyam,
  }) async {
    final pdf = pw.Document();
    final font = pw.Font.helvetica();
    final fontBold = pw.Font.helveticaBold();
    final fontOblique = pw.Font.helveticaOblique();

    final dateFormat = DateFormat('dd-MMM-yyyy');
    final currencyFormat = NumberFormat('#,##,##0.00', 'en_IN');

    final isReturn = bill.isSaleReturn;
    final docTitle = isReturn
        ? 'SALES RETURN INVOICE'
        : (bill.isChallan
            ? 'DELIVERY CHALLAN'
            : (bill.isPurchase ? 'PURCHASE VOUCHER' : 'GST INVOICE'));
    final vchLabel = isReturn
        ? 'CR Note No. :'
        : (bill.isChallan ? 'Challan No. :' : 'Invoice No. :');

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(22),
        build: (pw.Context context) {
          return [
            // 1. Company Header Box (BUSY 21 style)
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.black, width: 0.8),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    companyName,
                    style: pw.TextStyle(font: fontBold, fontSize: 13),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    companyAddress,
                    style: pw.TextStyle(font: font, fontSize: 7.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    'GSTIN : $companyGstin | UDYAM REGISTRATION : $companyUdyam',
                    style: pw.TextStyle(font: fontBold, fontSize: 7.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 1),
                  pw.Text(
                    'Email : $companyEmail | Phone : $companyPhone',
                    style: pw.TextStyle(font: font, fontSize: 7),
                    textAlign: pw.TextAlign.center,
                  ),
                ],
              ),
            ),

            // 2. Document Title Banner Box
            pw.Container(
              width: double.infinity,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
                color: PdfColor.fromInt(0xFFF1F5F9),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.SizedBox(width: 80),
                  pw.Text(
                    docTitle,
                    style: pw.TextStyle(font: fontBold, fontSize: 10.5, letterSpacing: 1),
                  ),
                  pw.Container(
                    width: 80,
                    alignment: pw.Alignment.centerRight,
                    child: pw.Text(
                      'Original Copy',
                      style: pw.TextStyle(font: fontBold, fontSize: 7.5),
                    ),
                  ),
                ],
              ),
            ),

            // 3. Voucher & Transport Info Grid
            pw.Container(
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // Left: Voucher Details
                  pw.Expanded(
                    flex: 5,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _buildMetaRow('$vchLabel ', bill.voucherNo, fontBold, fontBold),
                          _buildMetaRow('Dated : ', dateFormat.format(bill.date), fontBold, font),
                          _buildMetaRow('Place of Supply : ', bill.partyState.isNotEmpty ? bill.partyState : 'Local State', fontBold, font),
                          _buildMetaRow('Reverse Charge : ', 'N', fontBold, font),
                          if (isReturn) ...[
                            _buildMetaRow('Orig. Inv. No. : ', bill.refChallanNos.isNotEmpty ? bill.refChallanNos : (bill.notes.isNotEmpty ? bill.notes : '-'), fontBold, font),
                            if (bill.eWayBillDate.isNotEmpty)
                              _buildMetaRow('Orig. Inv. Date : ', bill.eWayBillDate, fontBold, font),
                          ],
                          if (!isReturn && bill.refChallanNos.isNotEmpty)
                            _buildMetaRow('Challan No. : ', bill.refChallanNos, fontBold, font),
                        ],
                      ),
                    ),
                  ),
                  pw.Container(width: 0.8, color: PdfColors.black),
                  // Right: Transport & Dispatch Details
                  pw.Expanded(
                    flex: 5,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          _buildMetaRow('Transporter : ', bill.transport.isNotEmpty ? bill.transport : '-', fontBold, font),
                          _buildMetaRow('Vehicle No. : ', bill.vehicleNo.isNotEmpty ? bill.vehicleNo : '-', fontBold, font),
                          _buildMetaRow('Station : ', bill.station.isNotEmpty ? bill.station : '-', fontBold, font),
                          _buildMetaRow('GR/RR No. : ', bill.grNo.isNotEmpty ? (bill.grDate.isNotEmpty ? '${bill.grNo} (Dt: ${bill.grDate})' : bill.grNo) : '-', fontBold, font),
                          if (bill.hasEWayBill)
                            _buildMetaRow('E-Way Bill No. : ', '${bill.eWayBillNo}${bill.eWayBillDate.isNotEmpty ? " (Dt: ${bill.eWayBillDate})" : ""}', fontBold, font),
                          if (bill.hasEInvoice) ...[
                            _buildMetaRow('Ack No. : ', '${bill.eInvAckNo}${bill.eInvAckDate.isNotEmpty ? " (Dt: ${bill.eInvAckDate})" : ""}', fontBold, font),
                            pw.Row(
                              crossAxisAlignment: pw.CrossAxisAlignment.start,
                              children: [
                                pw.Text('IRN : ', style: pw.TextStyle(font: fontBold, fontSize: 6.5)),
                                pw.Expanded(child: pw.Text(bill.eInvIrn, style: pw.TextStyle(font: font, fontSize: 6))),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 4. Billed To & Shipped To Section
            pw.Container(
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // Billed To
                  pw.Expanded(
                    flex: 5,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Billed to :', style: pw.TextStyle(font: fontBold, fontSize: 8)),
                          pw.SizedBox(height: 1.5),
                          pw.Text(bill.partyName, style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
                          if (bill.partyAddress.isNotEmpty) ...[
                            pw.SizedBox(height: 1),
                            pw.Text(bill.partyAddress, style: pw.TextStyle(font: font, fontSize: 7.5)),
                          ],
                          if (bill.partyGstin.isNotEmpty) ...[
                            pw.SizedBox(height: 1),
                            pw.Text('GSTIN / UIN : ${bill.partyGstin}', style: pw.TextStyle(font: fontBold, fontSize: 7.5)),
                          ],
                          pw.SizedBox(height: 1),
                          pw.Text('State Name : ${bill.partyState.isNotEmpty ? bill.partyState : "Local State"}', style: pw.TextStyle(font: font, fontSize: 7.5)),
                          if (bill.partyPhone.isNotEmpty) ...[
                            pw.SizedBox(height: 1),
                            pw.Text('Mobile : ${bill.partyPhone}', style: pw.TextStyle(font: font, fontSize: 7.5)),
                          ],
                        ],
                      ),
                    ),
                  ),
                  pw.Container(width: 0.8, color: PdfColors.black),
                  // Shipped To
                  pw.Expanded(
                    flex: 5,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Shipped to :', style: pw.TextStyle(font: fontBold, fontSize: 8)),
                          pw.SizedBox(height: 1.5),
                          pw.Text(bill.partyName, style: pw.TextStyle(font: fontBold, fontSize: 9.5)),
                          if (bill.partyAddress.isNotEmpty) ...[
                            pw.SizedBox(height: 1),
                            pw.Text(bill.partyAddress, style: pw.TextStyle(font: font, fontSize: 7.5)),
                          ],
                          if (bill.partyGstin.isNotEmpty) ...[
                            pw.SizedBox(height: 1),
                            pw.Text('GSTIN / UIN : ${bill.partyGstin}', style: pw.TextStyle(font: fontBold, fontSize: 7.5)),
                          ],
                          pw.SizedBox(height: 1),
                          pw.Text('State Name : ${bill.partyState.isNotEmpty ? bill.partyState : "Local State"}', style: pw.TextStyle(font: font, fontSize: 7.5)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 5. Items Grid Table (with Clean Vertical Grid Borders)
            pw.TableHelper.fromTextArray(
              headers: ['S.No', 'Description of Goods', 'HSN/SAC', 'Qty', 'Unit', 'Price (Rs.)', 'Amount (Rs.)'],
              data: bill.items.map((item) {
                final desc = item.hasDescription ? '\n${item.description.trim()}' : '';
                return [
                  item.sNo.toString(),
                  '${item.itemName}$desc',
                  item.hsnCode.isNotEmpty ? item.hsnCode : '-',
                  item.qty % 1 == 0 ? item.qty.toInt().toString() : item.qty.toStringAsFixed(2),
                  item.unit,
                  currencyFormat.format(item.rate),
                  currencyFormat.format(item.amount),
                ];
              }).toList(),
              headerStyle: pw.TextStyle(font: fontBold, fontSize: 8),
              cellStyle: pw.TextStyle(font: font, fontSize: 7.5),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 4),
              headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFF1F5F9)),
              border: pw.TableBorder.all(color: PdfColors.black, width: 0.5),
              columnWidths: {
                0: const pw.FixedColumnWidth(24),
                1: const pw.FlexColumnWidth(5.2),
                2: const pw.FlexColumnWidth(1.6),
                3: const pw.FlexColumnWidth(1.2),
                4: const pw.FlexColumnWidth(1.2),
                5: const pw.FlexColumnWidth(1.8),
                6: const pw.FlexColumnWidth(2.2),
              },
              cellAlignments: {
                0: pw.Alignment.center,
                1: pw.Alignment.centerLeft,
                2: pw.Alignment.center,
                3: pw.Alignment.centerRight,
                4: pw.Alignment.center,
                5: pw.Alignment.centerRight,
                6: pw.Alignment.centerRight,
              },
            ),

            // 6. Totals, Tax Breakdown, Bank Details & UPI QR Box
            pw.Container(
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  // Left: Amount in Words, Bank Details, Terms & QR
                  pw.Expanded(
                    flex: 6,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text('Total Amount (in words) :', style: pw.TextStyle(font: fontBold, fontSize: 7.5)),
                          pw.SizedBox(height: 1),
                          pw.Text(numberToWords(bill.totalAmount), style: pw.TextStyle(font: fontBold, fontSize: 8)),
                          pw.Divider(thickness: 0.4, color: PdfColors.grey400),
                          pw.Text('Bank Details :', style: pw.TextStyle(font: fontBold, fontSize: 7.5)),
                          pw.Text('Bank : $defaultBank1Name | A/c No : $defaultBank1Account | IFSC : $defaultBank1Ifsc', style: pw.TextStyle(font: font, fontSize: 6.8)),
                          pw.Text('Branch : $defaultBank1Branch | UPI ID : $defaultUpiId', style: pw.TextStyle(font: font, fontSize: 6.8)),
                          pw.Text('Alt Bank : $defaultBank2Name | A/c No : $defaultBank2Account | IFSC : $defaultBank2Ifsc', style: pw.TextStyle(font: font, fontSize: 6.8)),
                          pw.SizedBox(height: 4),
                          pw.Row(
                            crossAxisAlignment: pw.CrossAxisAlignment.start,
                            children: [
                              pw.BarcodeWidget(
                                barcode: pw.Barcode.qrCode(),
                                data: bill.hasEInvoice
                                    ? bill.eInvIrn
                                    : 'upi://pay?pa=$defaultUpiId&pn=${Uri.encodeComponent(defaultCompanyName)}&am=${bill.totalAmount.toStringAsFixed(2)}&cu=INR',
                                width: 44,
                                height: 44,
                              ),
                              pw.SizedBox(width: 8),
                              pw.Expanded(
                                child: pw.Column(
                                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                                  children: [
                                    pw.Text(
                                      bill.hasEInvoice ? 'E-Invoice QR' : 'Scan & Pay via UPI',
                                      style: pw.TextStyle(font: fontBold, fontSize: 7),
                                    ),
                                    pw.Text(
                                      'Terms & Conditions:\n1. Goods once sold will not be taken back.\n2. Interest @ 18% p.a. charged if bill unpaid after due date.\n3. Subject to local jurisdiction only.',
                                      style: pw.TextStyle(font: font, fontSize: 6, color: PdfColors.grey700),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  pw.Container(width: 0.8, color: PdfColors.black),
                  // Right: Subtotal, Sundries, Taxes, Roundoff, Grand Total
                  pw.Expanded(
                    flex: 4,
                    child: pw.Padding(
                      padding: const pw.EdgeInsets.all(6),
                      child: pw.Column(
                        children: [
                          _buildAmountRow('Amount Before Tax :', currencyFormat.format(bill.subtotal), font, font),
                          if (bill.hasSundries) ...[
                            for (final s in bill.billSundries)
                              _buildAmountRow(
                                '${s.name}${s.rate > 0 ? " (${s.rate.toStringAsFixed(s.rate % 1 == 0 ? 0 : 2)}%)" : ""} :',
                                '${s.isDeductive ? "(-) " : "(+) "}INR ${currencyFormat.format(s.amount.abs())}',
                                font,
                                font,
                              ),
                            pw.Divider(thickness: 0.3, color: PdfColors.grey400),
                          ],
                          _buildAmountRow(
                            'Taxable Amount :',
                            currencyFormat.format(bill.taxableAmount > 0 ? bill.taxableAmount : bill.subtotal),
                            bill.hasSundries ? fontBold : font,
                            bill.hasSundries ? fontBold : font,
                          ),
                          if (bill.cgstAmount > 0)
                            _buildAmountRow('CGST :', currencyFormat.format(bill.cgstAmount), font, font),
                          if (bill.sgstAmount > 0)
                            _buildAmountRow('SGST :', currencyFormat.format(bill.sgstAmount), font, font),
                          if (bill.igstAmount > 0)
                            _buildAmountRow('IGST :', currencyFormat.format(bill.igstAmount), font, font),
                          if (bill.roundOff != 0)
                            _buildAmountRow('Round Off :', currencyFormat.format(bill.roundOff), font, font),
                          pw.Divider(thickness: 0.6, color: PdfColors.black),
                          _buildAmountRow(
                            'Total Amount :',
                            'INR ${currencyFormat.format(bill.totalAmount)}',
                            fontBold,
                            fontBold,
                            fontSize: 9.5,
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // 7. Signatory Box (BUSY 21 standard)
            pw.Container(
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  left: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  right: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text("Customer's Seal & Signature", style: pw.TextStyle(font: font, fontSize: 7.5)),
                      pw.SizedBox(height: 25),
                      pw.Text('(Received Goods in Good Condition)', style: pw.TextStyle(font: fontOblique, fontSize: 6.5, color: PdfColors.grey600)),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text('for $companyName', style: pw.TextStyle(font: fontBold, fontSize: 8)),
                      pw.SizedBox(height: 25),
                      pw.Text('Authorised Signatory', style: pw.TextStyle(font: font, fontSize: 7.5)),
                    ],
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  /// Generates authentic BUSY 21 standard Multi-Page Party Ledger Statement PDF
  static Future<Uint8List> generateStatementPdf({
    required String partyName,
    required List<PartyLedgerEntry> entries,
    required double totalDebit,
    required double totalCredit,
    required double netBalance,
    double openingBalance = 0.0,
    String? periodLabel,
    DateTime? fromDate,
    DateTime? toDate,
    String companyName = defaultCompanyName,
    String companyAddress = defaultCompanyAddress,
    String companyGstin = defaultCompanyGstin,
  }) async {
    final pdf = pw.Document();
    final font = pw.Font.helvetica();
    final fontBold = pw.Font.helveticaBold();
    final fontOblique = pw.Font.helveticaOblique();
    final dateFormat = DateFormat('d-M-yyyy');
    final currencyFormat = NumberFormat('#,##,##0.00', 'en_IN');

    // Date range string matching BUSY 21 header "( From 1-4-2026 to 23-10-2026 )"
    final String dateRangeStr;
    if (fromDate != null && toDate != null) {
      dateRangeStr = '( From ${dateFormat.format(fromDate)} to ${dateFormat.format(toDate)} )';
    } else if (periodLabel != null && periodLabel.isNotEmpty) {
      dateRangeStr = '( $periodLabel )';
    } else if (entries.isNotEmpty) {
      dateRangeStr = '( From ${dateFormat.format(entries.first.date)} to ${dateFormat.format(entries.last.date)} )';
    } else {
      dateRangeStr = '( Current Statement )';
    }

    // Build ledger entries table rows
    final tableRows = <List<String>>[];

    if (openingBalance != 0.0) {
      final opDate = fromDate != null ? dateFormat.format(fromDate) : '';
      final opBalFormatted = '${currencyFormat.format(openingBalance.abs())} ${openingBalance >= 0 ? "Dr" : "Cr"}';
      tableRows.add([
        opDate,
        'OpBal',
        '',
        'Opening Balance',
        '',
        openingBalance > 0 ? currencyFormat.format(openingBalance) : '',
        openingBalance < 0 ? currencyFormat.format(openingBalance.abs()) : '',
        opBalFormatted,
        '',
      ]);
    }

    for (final e in entries) {
      final balFormatted = '${currencyFormat.format(e.balance.abs())} ${e.balance >= 0 ? "Dr" : "Cr"}';
      final typeCode = e.classification.busyTypeCode;
      final narr = e.narration.isNotEmpty
          ? e.narration
          : (e.refChallanNos.isNotEmpty ? 'Challan: ${e.refChallanNos}' : '');

      tableRows.add([
        dateFormat.format(e.date),
        typeCode,
        e.voucherNo,
        e.particulars,
        narr,
        e.debit > 0 ? currencyFormat.format(e.debit) : '',
        e.credit > 0 ? currencyFormat.format(e.credit) : '',
        balFormatted,
        '',
      ]);
    }

    // Totals and Balancing Calculations (BUSY 21 balancing mechanism)
    final opDebit = openingBalance > 0 ? openingBalance : 0.0;
    final opCredit = openingBalance < 0 ? openingBalance.abs() : 0.0;
    final effectiveDebitSum = totalDebit + opDebit;
    final effectiveCreditSum = totalCredit + opCredit;
    final diff = effectiveDebitSum - effectiveCreditSum;
    final hasBalancing = diff.abs() >= 0.005;
    final isDebitBalance = diff > 0;
    final grandTotal = effectiveDebitSum > effectiveCreditSum ? effectiveDebitSum : effectiveCreditSum;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(22),
        build: (pw.Context context) {
          return [
            // 1. Center-Aligned BUSY 21 Header
            pw.Center(
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.center,
                children: [
                  pw.Text(
                    companyName,
                    style: pw.TextStyle(font: fontBold, fontSize: 13),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    companyAddress,
                    style: pw.TextStyle(font: font, fontSize: 8.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 1.5),
                  pw.Text(
                    'GSTIN : $companyGstin',
                    style: pw.TextStyle(font: fontBold, fontSize: 8.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    'L E D G E R',
                    style: pw.TextStyle(font: fontBold, fontSize: 11, letterSpacing: 2),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 2),
                  pw.Text(
                    dateRangeStr,
                    style: pw.TextStyle(font: font, fontSize: 8.5),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 4),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.start,
                    children: [
                      pw.Text(
                        'Account : ',
                        style: pw.TextStyle(font: fontBold, fontSize: 9.5),
                      ),
                      pw.Text(
                        partyName,
                        style: pw.TextStyle(font: fontBold, fontSize: 9.5),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                ],
              ),
            ),
            pw.Divider(thickness: 0.8, color: PdfColors.black),

            // 2. BUSY 21 Ledger Table
            pw.TableHelper.fromTextArray(
              headers: ['Date', 'Type', 'Vch No.', 'Particulars', 'Narration', 'Debit (Rs.)', 'Credit (Rs.)', 'Balance (Rs.)', 'Reconciled'],
              data: tableRows,
              headerStyle: pw.TextStyle(font: fontBold, fontSize: 8),
              cellStyle: pw.TextStyle(font: font, fontSize: 7.5),
              cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
              headerDecoration: const pw.BoxDecoration(
                border: pw.Border(
                  top: pw.BorderSide(color: PdfColors.black, width: 0.8),
                  bottom: pw.BorderSide(color: PdfColors.black, width: 0.8),
                ),
              ),
              border: const pw.TableBorder(
                horizontalInside: pw.BorderSide(color: PdfColor.fromInt(0xFFE2E8F0), width: 0.4),
              ),
              columnWidths: {
                0: const pw.FixedColumnWidth(50),
                1: const pw.FixedColumnWidth(32),
                2: const pw.FixedColumnWidth(44),
                3: const pw.FlexColumnWidth(3.4),
                4: const pw.FlexColumnWidth(2.2),
                5: const pw.FixedColumnWidth(60),
                6: const pw.FixedColumnWidth(60),
                7: const pw.FixedColumnWidth(70),
                8: const pw.FixedColumnWidth(32),
              },
              cellAlignments: {
                0: pw.Alignment.centerLeft,
                1: pw.Alignment.center,
                2: pw.Alignment.centerLeft,
                3: pw.Alignment.centerLeft,
                4: pw.Alignment.centerLeft,
                5: pw.Alignment.centerRight,
                6: pw.Alignment.centerRight,
                7: pw.Alignment.centerRight,
                8: pw.Alignment.center,
              },
            ),

            // 3. Accounting Balancing Summary Table (BUSY 21 Total, Debit/Credit Balance, Grand Total)
            pw.Table(
              columnWidths: {
                0: const pw.FixedColumnWidth(50),
                1: const pw.FixedColumnWidth(32),
                2: const pw.FixedColumnWidth(44),
                3: const pw.FlexColumnWidth(3.4),
                4: const pw.FlexColumnWidth(2.2),
                5: const pw.FixedColumnWidth(60),
                6: const pw.FixedColumnWidth(60),
                7: const pw.FixedColumnWidth(70),
                8: const pw.FixedColumnWidth(32),
              },
              children: [
                // Total Row
                pw.TableRow(
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(top: pw.BorderSide(color: PdfColors.black, width: 0.8)),
                  ),
                  children: [
                    pw.SizedBox(),
                    pw.SizedBox(),
                    pw.SizedBox(),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text('Total', style: pw.TextStyle(font: fontBold, fontSize: 8)),
                    ),
                    pw.SizedBox(),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text(
                        currencyFormat.format(effectiveDebitSum),
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(font: fontBold, fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text(
                        currencyFormat.format(effectiveCreditSum),
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(font: fontBold, fontSize: 8),
                      ),
                    ),
                    pw.SizedBox(),
                    pw.SizedBox(),
                  ],
                ),
                // Balancing Row (Debit Balance in Credit column, or Credit Balance in Debit column)
                if (hasBalancing)
                  pw.TableRow(
                    children: [
                      pw.SizedBox(),
                      pw.SizedBox(),
                      pw.SizedBox(),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: pw.Text(
                          isDebitBalance ? 'Debit Balance' : 'Credit Balance',
                          style: pw.TextStyle(font: fontBold, fontSize: 8),
                        ),
                      ),
                      pw.SizedBox(),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: pw.Text(
                          !isDebitBalance ? currencyFormat.format(diff.abs()) : '',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(font: fontBold, fontSize: 8),
                        ),
                      ),
                      pw.Padding(
                        padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: pw.Text(
                          isDebitBalance ? currencyFormat.format(diff.abs()) : '',
                          textAlign: pw.TextAlign.right,
                          style: pw.TextStyle(font: fontBold, fontSize: 8),
                        ),
                      ),
                      pw.SizedBox(),
                      pw.SizedBox(),
                    ],
                  ),
                // Grand Total Row (Equalized totals with double underline)
                pw.TableRow(
                  decoration: const pw.BoxDecoration(
                    border: pw.Border(
                      top: pw.BorderSide(color: PdfColors.black, width: 0.6),
                      bottom: pw.BorderSide(color: PdfColors.black, width: 0.6),
                    ),
                  ),
                  children: [
                    pw.SizedBox(),
                    pw.SizedBox(),
                    pw.SizedBox(),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text('Grand Total', style: pw.TextStyle(font: fontBold, fontSize: 8)),
                    ),
                    pw.SizedBox(),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text(
                        currencyFormat.format(grandTotal),
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(font: fontBold, fontSize: 8),
                      ),
                    ),
                    pw.Padding(
                      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 2.5),
                      child: pw.Text(
                        currencyFormat.format(grandTotal),
                        textAlign: pw.TextAlign.right,
                        style: pw.TextStyle(font: fontBold, fontSize: 8),
                      ),
                    ),
                    pw.SizedBox(),
                    pw.SizedBox(),
                  ],
                ),
              ],
            ),
            pw.Container(
              margin: const pw.EdgeInsets.only(top: 1.5),
              height: 0.6,
              color: PdfColors.black,
            ),
            pw.SizedBox(height: 12),
            pw.Text(
              '* This is a computer-generated account statement.',
              style: pw.TextStyle(font: fontOblique, fontSize: 7, color: PdfColors.grey700),
            ),
          ];
        },
      ),
    );

    return pdf.save();
  }

  /// Direct Print via System Printer Dialog
  static Future<void> printBill(PartyBill bill) async {
    final bytes = await generateBillPdf(bill);
    await Printing.layoutPdf(
      onLayout: (PdfPageFormat format) async => bytes,
      name: 'Bill_${bill.voucherNo}_${bill.partyName}',
    );
  }

  /// Formats a complete WhatsApp text message for a bill
  static String formatWhatsAppBillMessage(PartyBill bill) {
    final currencyFormat = NumberFormat('#,##,##0.00', 'en_IN');
    final dateFormat = DateFormat('dd-MMM-yyyy');

    final buffer = StringBuffer();
    buffer.writeln('🧾 *$defaultCompanyName*');
    buffer.writeln(defaultCompanyAddress);
    buffer.writeln('Ph: $defaultCompanyPhone | GSTIN: $defaultCompanyGstin');
    buffer.writeln('Email: $defaultCompanyEmail');
    buffer.writeln('----------------------------------------');
    buffer.writeln('Namaste *${bill.partyName}* ji,');
    buffer.writeln('Here is your *${bill.voucherType.toUpperCase()}* details:');
    buffer.writeln('• *Bill No:* ${bill.voucherNo}');
    buffer.writeln('• *Date:* ${dateFormat.format(bill.date)}');
    if (bill.refChallanNos.isNotEmpty) {
      buffer.writeln('• *Ref Challan(s):* ${bill.refChallanNos}');
    }
    if (bill.hasEInvoice) {
      buffer.writeln('• *IRN:* ${bill.eInvIrn}');
      if (bill.eInvAckNo.isNotEmpty) {
        buffer.writeln('• *Ack No:* ${bill.eInvAckNo}${bill.eInvAckDate.isNotEmpty ? " (Dt: ${bill.eInvAckDate})" : ""}');
      }
    }
    if (bill.hasEWayBill) {
      buffer.writeln('• *E-Way Bill No:* ${bill.eWayBillNo}${bill.eWayBillDate.isNotEmpty ? " (Dt: ${bill.eWayBillDate})" : ""}');
    }
    if (bill.hasTransportDetails) {
      final transParts = [
        if (bill.transport.isNotEmpty) 'Transporter: ${bill.transport}',
        if (bill.vehicleNo.isNotEmpty) 'Veh: ${bill.vehicleNo}',
        if (bill.station.isNotEmpty) 'Station: ${bill.station}',
        if (bill.grNo.isNotEmpty) 'GR/LR: ${bill.grNo}',
      ];
      buffer.writeln('• *Dispatch:* ${transParts.join(' | ')}');
    }
    buffer.writeln('----------------------------------------');
    buffer.writeln('*ITEMS:*');
    for (final item in bill.items) {
      final q = item.qty % 1 == 0 ? item.qty.toInt().toString() : item.qty.toStringAsFixed(1);
      buffer.writeln('  - ${item.itemName}: $q ${item.unit} @ ₹${currencyFormat.format(item.rate)} = *₹${currencyFormat.format(item.amount)}*');
      if (item.hasDescription) {
        final cleanDesc = item.description.replaceAll('\n', ' | ').trim();
        buffer.writeln('    _${cleanDesc}_');
      }
    }
    buffer.writeln('----------------------------------------');
    buffer.writeln('💰 *Total Amount:* ₹${currencyFormat.format(bill.totalAmount)}');
    buffer.writeln('(${numberToWords(bill.totalAmount)})');
    buffer.writeln('');
    buffer.writeln('Thank you for your business! 🙏');
    return buffer.toString();
  }

  /// Sends a formatted WhatsApp bill message to the party
  static Future<bool> sendBillViaWhatsApp(PartyBill bill, {String? targetPhone}) async {
    final phone = targetPhone ?? bill.partyPhone;

    String cleanPhone = phone.replaceAll(RegExp(r'\D'), '');
    if (cleanPhone.length == 10) {
      cleanPhone = '91$cleanPhone';
    }

    final messageText = formatWhatsAppBillMessage(bill);
    final messageEncoded = Uri.encodeComponent(messageText);
    final urlStr = cleanPhone.isNotEmpty
        ? 'https://wa.me/$cleanPhone?text=$messageEncoded'
        : 'https://wa.me/?text=$messageEncoded';

    final uri = Uri.parse(urlStr);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
      return true;
    }
    return false;
  }
}
