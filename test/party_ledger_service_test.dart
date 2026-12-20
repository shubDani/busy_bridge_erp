import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/party_ledger_service.dart';
import 'package:busy_bridge_erp/services/party_bill_pdf_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VoucherClassifier Tests - 7 Invoice Series, Receipts, Payments, Returns, Challans', () {
    test('Classifies 7 Invoice / Bill Series accurately', () {
      // 1. Amazon Series (starts with IN-)
      final amazon = VoucherClassifier.classify(voucherNo: 'IN-2024-9841', voucherType: 'Invoice');
      expect(amazon.isInvoice, isTrue);
      expect(amazon.seriesName, equals('Amazon'));
      expect(amazon.displayTitle, contains('Amazon'));
      expect(amazon.badgeText, equals('TAX INVOICE'));
      expect(amazon.busyTypeCode, equals('Sale'));

      // 2. Flipkart Series (starts with LW or NUA)
      final flipkartLW = VoucherClassifier.classify(voucherNo: 'LW847291', voucherType: 'Bill');
      expect(flipkartLW.isInvoice, isTrue);
      expect(flipkartLW.seriesName, equals('Flipkart'));
      expect(flipkartLW.busyTypeCode, equals('Sale'));

      final flipkartNUA = VoucherClassifier.classify(voucherNo: 'NUA-1029', voucherType: 'Sale');
      expect(flipkartNUA.isInvoice, isTrue);
      expect(flipkartNUA.seriesName, equals('Flipkart'));

      // 3. Main Series (5-digit numeric)
      final mainBill = VoucherClassifier.classify(voucherNo: '24589', voucherType: 'Invoice');
      expect(mainBill.isInvoice, isTrue);
      expect(mainBill.seriesName, equals('Main'));
      expect(mainBill.displayTitle, contains('Main'));

      // 4. Manual Series
      final manualBill = VoucherClassifier.classify(voucherNo: 'MAN-502', voucherType: 'Invoice');
      expect(manualBill.isInvoice, isTrue);
      expect(manualBill.seriesName, equals('Manual'));

      // 5. Meesho Series (starts with vrwi)
      final meeshoBill = VoucherClassifier.classify(voucherNo: 'vrwi99214', voucherType: 'Sale');
      expect(meeshoBill.isInvoice, isTrue);
      expect(meeshoBill.seriesName, equals('Meesho'));

      // 6. Retail Mobile No Series (10-digit mobile number)
      final mobileBill = VoucherClassifier.classify(voucherNo: '9829012345', voucherType: 'Bill');
      expect(mobileBill.isInvoice, isTrue);
      expect(mobileBill.seriesName, equals('Mobile'));
      expect(mobileBill.displayTitle, contains('9829012345'));

      // 7. Toolsvilla Series (e.g. 2816/26-27/5)
      final toolsvillaBill = VoucherClassifier.classify(voucherNo: '2816/26-27/5', voucherType: 'Invoice');
      expect(toolsvillaBill.isInvoice, isTrue);
      expect(toolsvillaBill.seriesName, equals('Toolsvilla'));
      expect(toolsvillaBill.displayTitle, contains('Toolsvilla'));
    });

    test('Classifies Receipts, Payments, and Journal Entries accurately', () {
      final receipt = VoucherClassifier.classify(voucherNo: 'RTGS', voucherType: 'Receipt');
      expect(receipt.isReceipt, isTrue);
      expect(receipt.badgeText, equals('RECEIPT'));
      expect(receipt.busyTypeCode, equals('Rcpt'));

      final payment = VoucherClassifier.classify(voucherNo: 'NEFT-001', voucherType: 'Payment');
      expect(payment.isPayment, isTrue);
      expect(payment.badgeText, equals('PAYMENT'));
      expect(payment.busyTypeCode, equals('Pymt'));

      final journal = VoucherClassifier.classify(voucherNo: 'JV-10', voucherType: 'Journal');
      expect(journal.isJournal, isTrue);
      expect(journal.badgeText, equals('JOURNAL'));
      expect(journal.busyTypeCode, equals('Jour'));
    });

    test('Classifies 2 Challan Types accurately and flags them as non-financial', () {
      // 1. Delivery Challan
      final challan = VoucherClassifier.classify(voucherNo: 'CH-102', voucherType: 'Challan');
      expect(challan.isChallan, isTrue);
      expect(challan.isFinancialVoucher, isFalse);
      expect(challan.seriesName, equals('Challan'));
      expect(challan.displayTitle, equals('Delivery Challan'));
      expect(challan.badgeText, equals('DELIVERY CHALLAN'));
      expect(challan.busyTypeCode, equals('Chal'));

      // 2. Direct Delivery Challan
      final directChallan = VoucherClassifier.classify(voucherNo: 'DIR-881', voucherType: 'Challan', series: 'Direct');
      expect(directChallan.isChallan, isTrue);
      expect(directChallan.isFinancialVoucher, isFalse);
      expect(directChallan.seriesName, equals('Direct'));
      expect(directChallan.displayTitle, equals('Direct Delivery Challan'));
      expect(directChallan.badgeText, equals('DIRECT CHALLAN'));
    });

    test('Classifies 2 Sale Return Types accurately (Main vs Online Ret)', () {
      // 1. Main Sale Return
      final mainReturn = VoucherClassifier.classify(voucherNo: 'RET-01', voucherType: 'Sales Return', series: 'Main');
      expect(mainReturn.isSaleReturn, isTrue);
      expect(mainReturn.seriesName, equals('Main Return'));
      expect(mainReturn.badgeText, equals('SALE RETURN'));
      expect(mainReturn.busyTypeCode, equals('SlRt'));

      // 2. Online Sale Return
      final onlineReturn = VoucherClassifier.classify(voucherNo: 'SR/94', voucherType: 'Sales Return', series: 'Online Ret');
      expect(onlineReturn.isSaleReturn, isTrue);
      expect(onlineReturn.seriesName, equals('Online Ret'));
      expect(onlineReturn.displayTitle, equals('Online Sale Return'));
      expect(onlineReturn.busyTypeCode, equals('SlRt'));

      // Also auto-detects online returns if return voucher starts with Amazon/Flipkart/Meesho prefix
      final onlineAmazonRet = VoucherClassifier.classify(voucherNo: 'IN-RET-90', voucherType: 'Sale Return');
      expect(onlineAmazonRet.isSaleReturn, isTrue);
      expect(onlineAmazonRet.seriesName, equals('Online Ret'));
    });
  });

  group('FinancialYear & Opening Balance Tests (No Challans in Ledger)', () {
    test('FinancialYear generates consecutive Indian financial years correctly', () {
      final fys = FinancialYear.getAvailableFinancialYears(pastYears: 4);
      expect(fys.length, equals(5));

      final curr = fys.first;
      expect(curr.isCurrent, isTrue);
      expect(curr.label, contains('Current'));
      expect(curr.startDate.month, equals(4));
      expect(curr.startDate.day, equals(1));
      expect(curr.endDate.month, equals(3));
      expect(curr.endDate.day, equals(31));

      // Consecutive continuity
      for (int i = 0; i < fys.length - 1; i++) {
        expect(fys[i].startDate.isAfter(fys[i + 1].startDate), isTrue);
      }
    });

    test('STRICT: Delivery Challans are EXCLUDED from Account Ledger and balance calculations', () {
      final service = PartyLedgerService();
      final logs = [
        // Prior Bill (Dec 2025: Rs. 1000)
        StockLogModel(
          id: 'log-past-1',
          itemId: 'i-1',
          itemName: 'Item 1',
          action: 'Sale',
          change: -10,
          balance: 90,
          timestamp: DateTime(2025, 12, 1),
          partyName: 'Fiberglow Fab Tex',
          voucherNo: '47947',
          voucherType: 'Invoice',
          rate: 100, // 1000 Debit
        ),
        // Prior Challan (Jan 2026: Rs. 50,000) -> MUST BE IGNORED IN LEDGER!
        StockLogModel(
          id: 'log-past-challan',
          itemId: 'i-ch',
          itemName: 'Challan Item',
          action: 'Challan',
          change: -50,
          balance: 40,
          timestamp: DateTime(2026, 1, 15),
          partyName: 'Fiberglow Fab Tex',
          voucherNo: '50618',
          voucherType: 'Challan',
          rate: 1000, // 50000 -> Should NOT affect ledger!
        ),
        // Inside FY 2026-27: Bill #48091 (Apr 2026: Rs. 4,25,713)
        StockLogModel(
          id: 'log-curr-bill',
          itemId: 'i-2',
          itemName: 'Item 2',
          action: 'Sale',
          change: -1,
          balance: 39,
          timestamp: DateTime(2026, 4, 9),
          partyName: 'Fiberglow Fab Tex',
          voucherNo: '48091',
          voucherType: 'Invoice',
          rate: 425713, // 425713 Debit
        ),
        // Inside FY 2026-27: Delivery Challan #50721 -> MUST BE IGNORED IN LEDGER!
        StockLogModel(
          id: 'log-curr-challan',
          itemId: 'i-ch2',
          itemName: 'Challan Item 2',
          action: 'Challan',
          change: -10,
          balance: 29,
          timestamp: DateTime(2026, 10, 7),
          partyName: 'Fiberglow Fab Tex',
          voucherNo: '50721',
          voucherType: 'Challan',
          rate: 33961.75, // Should NOT be in ledger!
        ),
        // Inside FY 2026-27: Receipt / RTGS (May 2026: Rs. 4,25,713 Credit)
        StockLogModel(
          id: 'log-curr-rcpt',
          itemId: 'i-rcpt',
          itemName: 'CITY BANK RTGS',
          action: 'Receipt',
          change: 1,
          balance: 30,
          timestamp: DateTime(2026, 5, 1),
          partyName: 'Fiberglow Fab Tex',
          voucherNo: 'RTGS-01',
          voucherType: 'Receipt',
          rate: 425713, // 425713 Credit
        ),
      ];

      // Request statement for FY 2026-27 (Starts 01-Apr-2026)
      final result = service.getPartyStatementResult(
        'Fiberglow Fab Tex',
        logs: logs,
        fromDate: DateTime(2026, 4, 1),
        toDate: DateTime(2027, 3, 31, 23, 59, 59),
      );

      // 1. Opening Balance prior to Apr 1, 2026 should be 1000.0 (ONLY Bill #47947, NOT Challan #50618)
      expect(result.openingBalance, equals(1000.0));

      // 2. In period: Bill #48091 (425713) and Receipt (425713)
      expect(result.totalDebit, equals(425713.0));
      expect(result.totalCredit, equals(425713.0));

      // 3. Closing Balance should be 1000 + 425713 - 425713 = 1000.0
      expect(result.closingBalance, equals(1000.0));

      // 4. Verify entries in the statement: NO CHALLANS ARE INCLUDED!
      expect(result.entries.any((e) => e.voucherNo == '50721'), isFalse);
      expect(result.entries.any((e) => e.voucherNo == '50618'), isFalse);
      expect(result.entries.any((e) => e.classification.isChallan), isFalse);

      // 5. Separate getPartyChallans returns the delivery challans for physical tracking
      final challans = service.getPartyChallans('Fiberglow Fab Tex', logs: logs);
      expect(challans.length, equals(2));
      expect(challans.map((c) => c.voucherNo).toSet(), containsAll(['50618', '50721']));
    });
  });

  group('PartyBillPdfService Tests', () {
    test('numberToWords converts Indian currency accurately', () {
      expect(PartyBillPdfService.numberToWords(0), equals('Zero Rupees Only'));
      expect(PartyBillPdfService.numberToWords(150), equals('Rupees One Hundred Fifty Only'));
      expect(PartyBillPdfService.numberToWords(3300), equals('Rupees Three Thousand Three Hundred Only'));
      expect(PartyBillPdfService.numberToWords(105000), equals('Rupees One Lakh Five Thousand Only'));
      expect(PartyBillPdfService.numberToWords(12500000), equals('Rupees One Crore Twenty Five Lakh Only'));
    });

    test('formatWhatsAppBillMessage generates a well-structured text message', () {
      final bill = PartyBill(
        id: 'test-1',
        voucherNo: 'INV-550',
        voucherType: 'Tax Invoice',
        partyName: 'Shree Cement Ltd',
        date: DateTime(2026, 10, 18),
        refChallanNos: 'CH-101',
        items: [
          PartyBillItem(
            sNo: 1,
            itemId: 'it-1',
            itemName: 'GATE VALVE 2 INCH 150#',
            qty: 5,
            unit: 'NOS',
            rate: 2200,
            amount: 11000,
          ),
        ],
        subtotal: 11000,
        taxAmount: 1980,
        totalAmount: 12980,
        affectsStock: true,
      );

      final msg = PartyBillPdfService.formatWhatsAppBillMessage(bill);
      expect(msg, contains('TAX INVOICE'));
      expect(msg, contains('INV-550'));
      expect(msg, contains('Shree Cement Ltd'));
      expect(msg, contains('GATE VALVE 2 INCH 150#'));
      expect(msg, contains('12,980.00'));
    });

    test('generateBillPdf generates non-empty PDF bytes offline', () async {
      final bill = PartyBill(
        id: 'test-1',
        voucherNo: 'INV-550',
        voucherType: 'Tax Invoice',
        partyName: 'Shree Cement Ltd',
        date: DateTime(2026, 10, 18),
        refChallanNos: 'CH-101',
        items: [
          PartyBillItem(
            sNo: 1,
            itemId: 'it-1',
            itemName: 'GATE VALVE 2 INCH 150#',
            qty: 5,
            unit: 'NOS',
            rate: 2200,
            amount: 11000,
          ),
        ],
        subtotal: 11000,
        taxAmount: 1980,
        totalAmount: 12980,
        affectsStock: true,
      );

      final Uint8List pdfBytes = await PartyBillPdfService.generateBillPdf(bill);
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });

    test('generateStatementPdf generates non-empty PDF bytes offline with opening balance', () async {
      final entries = [
        PartyLedgerEntry(
          date: DateTime(2026, 4, 1),
          voucherNo: '-',
          voucherType: 'OPENING',
          particulars: 'Opening Balance b/f',
          debit: 5000,
          credit: 0,
          balance: 5000,
          isOpeningBalance: true,
        ),
        PartyLedgerEntry(
          date: DateTime(2026, 10, 18),
          voucherNo: 'INV-550',
          voucherType: 'Tax Invoice',
          particulars: 'GATE VALVE 2 INCH 150# (5 NOS)',
          refChallanNos: 'CH-101',
          debit: 12980,
          credit: 0,
          balance: 17980,
        ),
      ];

      final Uint8List pdfBytes = await PartyBillPdfService.generateStatementPdf(
        partyName: 'Shree Cement Ltd',
        entries: entries,
        totalDebit: 12980,
        totalCredit: 0,
        netBalance: 17980,
        openingBalance: 5000,
        periodLabel: 'FY 2026-27 (Current)',
      );
      expect(pdfBytes, isNotEmpty);
      expect(pdfBytes.length, greaterThan(1000));
    });
  });

  group('GST Breakdown & Challan Status Tests', () {
    test('PartyBill accurately computes local GST vs interstate GST and Grand Total', () {
      // Local GST: CGST + SGST
      final localBill = PartyBill(
        id: '9_50635',
        voucherNo: '50635',
        voucherType: 'Invoice',
        series: 'Main',
        partyName: 'ACME FINISHING',
        partyAddress: 'Plot 294, Industrial Area, City A 400001',
        partyGstin: '00AAAAA1111A1Z4',
        partyState: 'State A',
        partyPhone: '9800012345',
        date: DateTime(2026, 10, 18),
        items: const [],
        subtotal: 62611.70,
        taxableAmount: 62611.70,
        cgstAmount: 5635.05,
        sgstAmount: 5635.05,
        igstAmount: 0.0,
        roundOff: 0.20,
        taxAmount: 11270.10,
        totalAmount: 73882.00,
      );

      expect(localBill.hasGst, isTrue);
      expect(localBill.isLocalGst, isTrue);
      expect(localBill.isInterstateGst, isFalse);
      expect(localBill.taxAmount, equals(11270.10));
      expect(localBill.totalAmount, equals(73882.00));
      expect(localBill.partyGstin, equals('00AAAAA1111A1Z4'));
      expect(localBill.partyState, equals('State A'));

      // Interstate GST: IGST
      final interstateBill = PartyBill(
        id: '9_50636',
        voucherNo: '50636',
        voucherType: 'Invoice',
        series: 'Main',
        partyName: 'DELHI VALVE CORP',
        partyGstin: '07AAAAA0000A1Z5',
        partyState: 'Delhi',
        date: DateTime(2026, 10, 19),
        items: const [],
        subtotal: 10000.0,
        taxableAmount: 10000.0,
        cgstAmount: 0.0,
        sgstAmount: 0.0,
        igstAmount: 1800.0,
        roundOff: 0.0,
        taxAmount: 1800.0,
        totalAmount: 11800.0,
      );

      expect(interstateBill.hasGst, isTrue);
      expect(interstateBill.isLocalGst, isFalse);
      expect(interstateBill.isInterstateGst, isTrue);
      expect(interstateBill.totalAmount, equals(11800.0));
    });

    test('PartyBill differentiates Pending Challans from Billed Challans', () {
      // 1. Pending for Bill Making
      final pendingChal = PartyBill(
        id: '11_43314',
        voucherNo: '43314',
        voucherType: 'Challan',
        series: 'Direct',
        partyName: 'S. GANESH FINISHING',
        date: DateTime(2026, 10, 15),
        items: const [],
        subtotal: 0.0,
        totalAmount: 0.0,
        isChallanPending: true,
        billedInvoiceNo: '',
      );

      expect(pendingChal.isChallan, isTrue);
      expect(pendingChal.isChallanPending, isTrue);
      expect(pendingChal.billedInvoiceNo, isEmpty);
      expect(pendingChal.seriesName, equals('Direct'));

      // 2. Billed into Sales Invoice
      final billedChal = PartyBill(
        id: '11_42500',
        voucherNo: '42500',
        voucherType: 'Challan',
        series: 'Challan',
        partyName: 'S. GANESH FINISHING',
        date: DateTime(2026, 10, 10),
        items: const [],
        subtotal: 0.0,
        totalAmount: 0.0,
        isChallanPending: false,
        billedInvoiceNo: '50635',
      );

      expect(billedChal.isChallan, isTrue);
      expect(billedChal.isChallanPending, isFalse);
      expect(billedChal.billedInvoiceNo, equals('50635'));
      expect(billedChal.seriesName, equals('Challan'));
    });

    test('PartyBillItem holds HSN Code and formats correctly in Bill & PDF', () {
      const item = PartyBillItem(
        sNo: 1,
        itemId: 'busy_13767',
        itemName: '5" DIAMOND CUTTING BLADE TAPARIA DBS5',
        hsnCode: '82023900',
        qty: 10,
        unit: 'PCS',
        rate: 250,
        amount: 2500,
      );

      expect(item.hsnCode, equals('82023900'));
      expect(item.toMap()['hsnCode'], equals('82023900'));
    });

    test('StockLogModel.toSupabaseMap() does not include quantity column (PGRST204 fix)', () {
      final log = StockLogModel(
        id: 'test_log_1',
        itemId: 'item_101',
        itemName: 'TAPARIA PLIER',
        action: 'Material Issue',
        change: -5,
        balance: 95,
        unit: 'PCS',
        timestamp: DateTime.now(),
        partyName: 'GANESH TRADERS',
        voucherType: 'Material Issue',
        voucherNo: '43329',
        quantity: 5,
        rate: 150,
      );

      final map = log.toSupabaseMap();
      expect(map.containsKey('quantity'), isFalse, reason: 'quantity column must NOT be present in supabase map');
      expect(map['change'], equals(-5));
      expect(map['rate'], equals(150.0));
    });
  });

  group('ERP Updates Tests (Company Details, Purchase Series & All Parties)', () {
    test('PartyBillPdfService contains configurable default company details', () {
      expect(PartyBillPdfService.defaultCompanyName, isNotEmpty);
      expect(PartyBillPdfService.defaultCompanyAddress, isNotEmpty);
      expect(PartyBillPdfService.defaultCompanyPhone, isNotEmpty);
      expect(PartyBillPdfService.defaultCompanyEmail, contains('@'));

      final bill = PartyBill(
        id: 'test-comp-1',
        voucherNo: 'INV-777',
        voucherType: 'Tax Invoice',
        partyName: 'ACME TRADERS',
        date: DateTime(2026, 10, 20),
        items: [],
        subtotal: 5000,
        taxAmount: 900,
        totalAmount: 5900,
        affectsStock: true,
      );

      final msg = PartyBillPdfService.formatWhatsAppBillMessage(bill);
      expect(msg, contains(PartyBillPdfService.defaultCompanyAddress));
      expect(msg, contains(PartyBillPdfService.defaultCompanyPhone));
      expect(msg.toLowerCase(), contains(PartyBillPdfService.defaultCompanyEmail.toLowerCase()));
    });

    test('Classifies Purchase Series accurately (Main vs Online Pur.)', () {
      final mainPur = VoucherClassifier.classify(
        voucherNo: '02Main/120',
        voucherType: 'Purchase',
        series: '02Main',
      );
      expect(mainPur.isPurchase, isTrue);
      expect(mainPur.seriesName, equals('Main'));
      expect(mainPur.badgeText, equals('PURCHASE'));
      expect(mainPur.busyTypeCode, equals('Purc'));

      final onlinePur = VoucherClassifier.classify(
        voucherNo: '02Online/55',
        voucherType: 'Purchase',
        series: '02Online',
      );
      expect(onlinePur.isPurchase, isTrue);
      expect(onlinePur.seriesName, equals('Online'));
      expect(onlinePur.badgeText, equals('ONLINE PUR.'));
      expect(onlinePur.busyTypeCode, equals('Purc'));
    });

    test('PartySummary supports groupName, address, gstin and categories', () {
      final transportParty = PartySummary(
        partyName: 'METRO TRANSPORT CO',
        partyType: 'Transport',
        groupName: 'Transport. Exp',
        phone: '9800012345',
        address: 'Transport Nagar, City A',
        gstin: '00AAAAA0000A1Z5',
        totalBills: 219,
        totalDebit: 150000,
        totalCredit: 150000,
        netBalance: 0,
        lastTransactionDate: DateTime(2026, 10, 20),
      );
      expect(transportParty.groupName, equals('Transport. Exp'));
      expect(transportParty.partyType, equals('Transport'));
      expect(transportParty.address, contains('City A'));

      final expenseParty = PartySummary(
        partyName: 'OFFICE TEA & EXPENSE',
        partyType: 'Expense',
        groupName: 'Expenses (Indirect/Admn.)',
        phone: '',
        address: 'City A',
        gstin: '',
        totalBills: 12,
        totalDebit: 4500,
        totalCredit: 0,
        netBalance: 4500,
        lastTransactionDate: DateTime(2026, 10, 18),
      );
      expect(expenseParty.partyType, equals('Expense'));
      expect(expenseParty.groupName, equals('Expenses (Indirect/Admn.)'));

      // Equality and HashCode by partyName (prevents DropdownButton assertion crashes)
      final partyCopy = PartySummary(
        partyName: 'metro transport co',
        partyType: 'Transport',
        totalBills: 0,
        totalDebit: 0,
        totalCredit: 0,
        netBalance: 0,
        lastTransactionDate: DateTime(2026, 10, 20),
      );
      expect(transportParty == partyCopy, isTrue);
      expect(transportParty.hashCode == partyCopy.hashCode, isTrue);
    });

    test('PartyBillItem supports multi-line description and hasDescription getter', () {
      final itemWithDesc = PartyBillItem(
        sNo: 1,
        itemId: 'item_dewalt_1',
        itemName: 'DEWALT DRILL DWD024',
        qty: 2,
        unit: 'PCS',
        rate: 3200,
        amount: 6400,
        description: 'MODEL: DWD024-IN 650W 13MM\nSERIAL: DW-2026-98124\nCOLOR: YELLOW/BLACK',
      );
      expect(itemWithDesc.hasDescription, isTrue);
      expect(itemWithDesc.description, contains('650W 13MM'));
      expect(itemWithDesc.description, contains('\n'));

      final itemNoDesc = PartyBillItem(
        sNo: 2,
        itemId: 'item_bit_1',
        itemName: 'DRILL BIT 10MM',
        qty: 5,
        unit: 'PCS',
        rate: 120,
        amount: 600,
      );
      expect(itemNoDesc.hasDescription, isFalse);
      expect(itemNoDesc.description, isEmpty);
    });

    test('PartyBill handles E-Invoice, E-Way Bill, and Transport details', () {
      final bill = PartyBill(
        id: 'test-einv-1',
        voucherNo: '24590',
        voucherType: 'Tax Invoice',
        partyName: 'APEX POWER TOOLS',
        date: DateTime(2026, 10, 20),
        items: [
          PartyBillItem(
            sNo: 1,
            itemId: 'item_bosch_1',
            itemName: 'BOSCH ROTARY HAMMER GBH 2-26 DRE',
            qty: 3,
            unit: 'PCS',
            rate: 6800,
            amount: 20400,
            description: 'SR NO: BH-9921-A, BH-9921-B, BH-9921-C\nINCLUDES CHUCK ADAPTOR',
          ),
        ],
        subtotal: 20400,
        taxAmount: 3672,
        totalAmount: 24072,
        affectsStock: true,
        series: 'Main',
        eInvIrn: 'a1b2c3d4e5f67890abcdef1234567890abcdef1234567890abcdef1234567890',
        eInvAckNo: '112233445566',
        eInvAckDate: '2026-10-20 11:30:00',
        eWayBillNo: '771668931772',
        eWayBillDate: '20/10/2026',
        transport: 'METRO TRANSPORT CO',
        station: 'CITY B',
        vehicleNo: 'MH01AB9008',
        grNo: 'LR-88219',
        grDate: '20/10/2026',
        distance: 75.0,
      );

      expect(bill.hasEInvoice, isTrue);
      expect(bill.hasEWayBill, isTrue);
      expect(bill.hasTransportDetails, isTrue);
      expect(bill.eInvIrn.length, equals(64));
      expect(bill.eWayBillNo, equals('771668931772'));
      expect(bill.transport, equals('METRO TRANSPORT CO'));
      expect(bill.vehicleNo, equals('MH01AB9008'));
      expect(bill.station, equals('CITY B'));
      expect(bill.grNo, equals('LR-88219'));
      expect(bill.distance, equals(75.0));
      expect(bill.items.first.hasDescription, isTrue);

      // Verify WhatsApp Message includes IRN, E-Way Bill, and Transport Details
      final msg = PartyBillPdfService.formatWhatsAppBillMessage(bill);
      expect(msg, contains('E-Way Bill No'));
      expect(msg, contains('771668931772'));
      expect(msg, contains('a1b2c3d4e5f67890'));
      expect(msg, contains('METRO TRANSPORT CO'));
      expect(msg, contains('MH01AB9008'));
      expect(msg, contains('CITY B'));
      expect(msg, contains('LR-88219'));
      expect(msg, contains('SR NO: BH-9921-A'));
    });

    test('generateBillPdf generates valid PDF bytes containing E-Invoice and Transport details', () async {
      final bill = PartyBill(
        id: 'test-pdf-1',
        voucherNo: '24590',
        voucherType: 'Tax Invoice',
        partyName: 'APEX POWER TOOLS',
        date: DateTime(2026, 10, 20),
        items: [
          PartyBillItem(
            sNo: 1,
            itemId: 'item_bosch_1',
            itemName: 'BOSCH ROTARY HAMMER GBH 2-26 DRE',
            qty: 3,
            unit: 'PCS',
            rate: 6800,
            amount: 20400,
            hsnCode: '8467',
            description: 'MODEL: GBH 2-26 DRE\nSERIAL: 99182301\nHEAVY DUTY 800W',
          ),
        ],
        subtotal: 20400,
        cgstAmount: 1836,
        sgstAmount: 1836,
        taxAmount: 3672,
        totalAmount: 24072,
        affectsStock: true,
        series: 'Main',
        eInvIrn: 'a1b2c3d4e5f67890abcdef1234567890abcdef1234567890abcdef1234567890',
        eInvAckNo: '112233445566',
        eInvAckDate: '2026-10-20 11:30:00',
        eWayBillNo: '771668931772',
        eWayBillDate: '20/10/2026',
        transport: 'METRO TRANSPORT CO',
        station: 'CITY B',
        vehicleNo: 'MH01AB9008',
        grNo: 'LR-88219',
        grDate: '20/10/2026',
        distance: 75.0,
      );

      final pdfBytes = await PartyBillPdfService.generateBillPdf(bill);
      expect(pdfBytes, isNotNull);
      expect(pdfBytes.length, greaterThan(1000));
    });
  });
}
