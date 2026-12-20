import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:busy_bridge_erp/models/party_ledger_model.dart';
import 'package:busy_bridge_erp/services/party_bill_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Party Bill & Ledger PDF Tests', () {
    test('Generate basic PDF table with HSN and multi-line item description', () async {
      final pdf = pw.Document();
      pdf.addPage(
        pw.Page(
          build: (context) {
            return pw.TableHelper.fromTextArray(
              headers: ['S.No', 'Description of Goods', 'HSN', 'Qty', 'Unit', 'Rate', 'Amount'],
              data: [
                [
                  '1',
                  '1/2" SS IBR TD Trap Utam\n  • MODEL : UV 156 S\n  • IBR : AV 8596',
                  '8481',
                  '2',
                  'PCS',
                  '1200.00',
                  '2400.00'
                ],
              ],
            );
          },
        ),
      );
      final bytes = await pdf.save();
      expect(bytes, isNotEmpty);
      expect(bytes.length, greaterThan(500));
    });

    test('PartyBillPdfService number to Indian Rupees words converter', () {
      expect(PartyBillPdfService.numberToWords(0), 'Zero Rupees Only');
      expect(PartyBillPdfService.numberToWords(550), 'Rupees Five Hundred Fifty Only');
      expect(PartyBillPdfService.numberToWords(12500), 'Rupees Twelve Thousand Five Hundred Only');
      expect(PartyBillPdfService.numberToWords(150000), 'Rupees One Lakh Fifty Thousand Only');
      expect(PartyBillPdfService.numberToWords(10000000), 'Rupees One Crore Only');
    });

    test('PartyBillPdfService generates valid A4 bill PDF bytes', () async {
      final bill = PartyBill(
        id: '1001',
        voucherNo: 'BB-INV-2026-001',
        voucherType: 'Invoice',
        series: 'MAIN',
        partyName: 'ACME TRADERS',
        partyPhone: '9800000001',
        partyAddress: '100 INDUSTRIAL ROAD, CITY A',
        partyGstin: '00AAAAA0000A1Z5',
        date: DateTime(2026, 10, 20),
        items: const [
          PartyBillItem(
            sNo: 1,
            itemId: '201',
            itemName: '1/2" SS IBR TD Trap Utam',
            description: 'MODEL : UV 156 S\nIBR : AV 8596',
            hsnCode: '8481',
            qty: 2,
            unit: 'PCS',
            rate: 1200.0,
            amount: 2400.0,
          ),
        ],
        subtotal: 2400.0,
        taxableAmount: 2400.0,
        cgstAmount: 216.0,
        sgstAmount: 216.0,
        igstAmount: 0.0,
        roundOff: 0.0,
        taxAmount: 432.0,
        totalAmount: 2832.0,
        eInvIrn: '4b32f91a7e28901cd981ab234567890abcdef1234567890abcdef1234567890a',
        eInvAckNo: '1122334455',
        eInvAckDate: '20-Oct-2026',
        eWayBillNo: '231199887766',
        eWayBillDate: '20-Oct-2026',
        transport: 'V-TRANS LOGISTICS',
        vehicleNo: 'RJ-22-GA-1234',
        grNo: 'LR-98765',
        station: 'CITY A TO CITY B',
      );

      final pdfBytes = await PartyBillPdfService.generateBillPdf(bill);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });

    test('PartyBill with Bill Sundries (Cartage, Discount, Freight) computes amounts and renders PDF', () async {
      final sundries = [
        const PartyBillSundry(
          name: 'Discount',
          rate: 21.0,
          amount: 3857.70,
          isDeductive: true,
        ),
        const PartyBillSundry(
          name: 'CARTAGE ON SALES',
          rate: 0.0,
          amount: 150.0,
          isDeductive: false,
        ),
      ];

      final bill = PartyBill(
        id: '9_14320_50795',
        voucherNo: '50795',
        voucherType: 'Invoice',
        series: 'Main',
        partyName: 'APEX INNOVATION PRIVATE LIMITED',
        partyPhone: '9876543210',
        partyAddress: 'G-12, Industrial Area, Phase-2',
        partyGstin: '00ABCDE1234F1Z5',
        partyState: 'State A',
        date: DateTime(2026, 10, 20),
        items: const [
          PartyBillItem(
            sNo: 1,
            itemId: 'busy_101',
            itemName: 'PP WOVEN BAG 24x36 80 GSM',
            hsnCode: '6305',
            qty: 1000,
            unit: 'PCS',
            rate: 18.37,
            amount: 18370.0,
          ),
        ],
        billSundries: sundries,
        subtotal: 18370.0,
        taxableAmount: 14662.30, // 18370 - 3857.70 + 150
        cgstAmount: 1319.61,
        sgstAmount: 1319.61,
        igstAmount: 0.0,
        roundOff: 0.48,
        taxAmount: 2639.22,
        totalAmount: 17302.0,
      );

      // Verify Sundry getters
      expect(bill.hasSundries, isTrue);
      expect(bill.hasDiscount, isTrue);
      expect(bill.discountAmount, equals(3857.70));
      expect(bill.hasCartage, isTrue);
      expect(bill.cartageAmount, equals(150.0));
      expect(bill.hasFreight, isFalse);
      expect(bill.totalCharges, equals(150.0));
      expect(bill.taxableAmount, equals(14662.30));
      expect(bill.totalAmount, equals(17302.0));

      // Verify PDF generation with sundries succeeds
      final pdfBytes = await PartyBillPdfService.generateBillPdf(bill);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });

    test('PartyBillPdfService generates BUSY 21 standard Ledger Statement PDF with accounting balancing', () async {
      final entries = [
        PartyLedgerEntry(
          date: DateTime(2026, 4, 15),
          voucherNo: '50101',
          voucherType: 'Sale',
          series: 'Main',
          particulars: 'Sales - Main',
          debit: 25000.0,
          credit: 0.0,
          balance: 35000.0,
          narration: 'Invoice 50101',
        ),
        PartyLedgerEntry(
          date: DateTime(2026, 5, 10),
          voucherNo: '102',
          voucherType: 'Receipt',
          series: 'Bank',
          particulars: 'City Bank',
          debit: 0.0,
          credit: 20000.0,
          balance: 15000.0,
          narration: 'NEFT Ref 998877',
        ),
      ];

      final pdfBytes = await PartyBillPdfService.generateStatementPdf(
        partyName: 'ACME TRADERS',
        entries: entries,
        totalDebit: 25000.0,
        totalCredit: 20000.0,
        netBalance: 15000.0,
        openingBalance: 10000.0, // Debit opening balance
        fromDate: DateTime(2026, 4, 1),
        toDate: DateTime(2026, 10, 23),
      );

      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });

    test('PartyBillPdfService generates authentic BUSY 21 Sales Return (Credit Note) PDF', () async {
      final returnBill = PartyBill(
        id: 'ret_1',
        voucherNo: 'SR-2026-004',
        voucherType: 'Sale Return',
        series: 'Main Return',
        partyName: 'APEX HARDWARE',
        partyPhone: '9800001234',
        partyAddress: 'STATION ROAD, CITY C',
        partyGstin: '00ABCDE9999F1Z1',
        date: DateTime(2026, 10, 21),
        refChallanNos: 'Inv #50612',
        items: const [
          PartyBillItem(
            sNo: 1,
            itemId: 'ret_item_1',
            itemName: '2 INCH IBR STEAM TRAP',
            description: 'RETURNED DUE TO SIZE MISMATCH',
            hsnCode: '8481',
            qty: 1,
            unit: 'PCS',
            rate: 4500.0,
            amount: 4500.0,
          ),
        ],
        subtotal: 4500.0,
        taxableAmount: 4500.0,
        cgstAmount: 405.0,
        sgstAmount: 405.0,
        roundOff: 0.0,
        taxAmount: 810.0,
        totalAmount: 5310.0,
        transport: 'Self Return Taxi',
      );

      expect(returnBill.isSaleReturn, isTrue);

      final pdfBytes = await PartyBillPdfService.generateBillPdf(returnBill);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });
  });
}

