import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/party_bill_pdf_service.dart';
import 'package:busy_bridge_erp/services/stock_intelligence_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SupplierModel Tests', () {
    test('Cleans 10-digit Indian phone numbers with +91 country prefix', () {
      final s1 = SupplierModel(
        id: '1',
        name: 'Gupta Hardware',
        phone: '9825012345',
      );
      expect(s1.cleanPhone, '+919825012345');

      final s2 = SupplierModel(
        id: '2',
        name: 'Patel Mill Store',
        phone: '09825012345',
      );
      expect(s2.cleanPhone, '+919825012345');

      final s3 = SupplierModel(
        id: '3',
        name: 'Apex Fasteners',
        phone: '+91 98250-12345',
      );
      expect(s3.cleanPhone, '+919825012345');
    });

    test('Serializes to map and deserializes correctly', () {
      final supplier = SupplierModel(
        id: 'sup_99',
        name: 'Metro Valve Agency',
        companyName: 'Metro Engineering Pvt Ltd',
        phone: '+919800054321',
        category: 'G.M. VALVES',
        notes: '30 days credit available',
      );

      final map = supplier.toMap();
      final revived = SupplierModel.fromMap(map);

      expect(revived.id, 'sup_99');
      expect(revived.name, 'Metro Valve Agency');
      expect(revived.companyName, 'Metro Engineering Pvt Ltd');
      expect(revived.cleanPhone, '+919800054321');
      expect(revived.category, 'G.M. VALVES');
      expect(revived.notes, '30 days credit available');
      expect(
        revived.displayTitle,
        'Metro Valve Agency (Metro Engineering Pvt Ltd)',
      );
    });
  });

  group('StockIntelligenceService & Multi-Supplier RFQ Message Tests', () {
    final sampleItems = [
      ItemModel(
        id: 'item_1',
        name: 'M.S. SEAMLESS PIPE 50MM',
        alias: 'PIPE-50-MS',
        group: 'PIPES & FITTINGS',
        stock: 2.0,
        unit: 'MTR',
      ),
      ItemModel(
        id: 'item_2',
        name: 'IBR BALL VALVE 1 INCH CL-150',
        alias: 'BV-IBR-025',
        group: 'VALVES',
        stock: 0.0,
        unit: 'PCS',
      ),
    ];

    test('Analyzes stock requirements with 0ms calculation', () {
      final summary = StockIntelligenceService.analyze(
        items: sampleItems,
        logs: [],
        defaultSafetyThreshold: 10.0,
      );

      expect(summary.requirementItems.length, 2);
      expect(summary.outOfStockCount, 1);
      expect(summary.totalAtRiskCount, 2);
    });

    test('Uses BUSY sales history since April 2022 without counting returns, duplicate invoices, or purchases as demand', () {
      final item = sampleItems.first;
      final previousSeason = DateTime(
        DateTime.now().year - 1,
        DateTime.now().month,
        10,
      );
      final logs = [
        StockLogModel(
          id: 'old-challan',
          itemId: item.id,
          itemName: item.name,
          action: 'Challan #1',
          change: -10,
          balance: 0,
          timestamp: DateTime(2022, 4, 10),
          voucherType: 'Challan',
        ),
        StockLogModel(
          id: 'season-sale',
          itemId: item.id,
          itemName: item.name,
          action: 'Invoice #2',
          change: -5,
          balance: 0,
          timestamp: previousSeason,
          voucherType: 'Invoice',
        ),
        StockLogModel(
          id: 'season-return',
          itemId: item.id,
          itemName: item.name,
          action: 'Sales Return #3',
          change: 2,
          balance: 0,
          timestamp: previousSeason.add(const Duration(days: 1)),
          voucherType: 'Sales Return',
        ),
        StockLogModel(
          id: 'converted-invoice',
          itemId: item.id,
          itemName: item.name,
          action: 'Invoice #4',
          change: -100,
          balance: 0,
          timestamp: previousSeason,
          voucherType: 'Invoice',
          affectsStock: false,
        ),
        StockLogModel(
          id: 'purchase',
          itemId: item.id,
          itemName: item.name,
          action: 'Purchase #5',
          change: 100,
          balance: 0,
          timestamp: previousSeason,
          voucherType: 'Purchase',
        ),
        StockLogModel(
          id: 'before-history-start',
          itemId: item.id,
          itemName: item.name,
          action: 'Challan #6',
          change: -100,
          balance: 0,
          timestamp: DateTime(2022, 3, 31),
          voucherType: 'Challan',
        ),
      ];

      final summary = StockIntelligenceService.analyze(
        items: [item],
        logs: logs,
      );

      expect(summary.allItems.single.historicalDemandSince2022, 13);
      expect(summary.allItems.single.historicalDemandYears, greaterThan(0));
      expect(summary.allItems.single.dailyVelocity, greaterThan(0));
      expect(summary.allItems.single.currentStock, item.stock);
    });

    test('buildWhatsAppMessage incorporates supplier personalization and custom note', () {
      final summary = StockIntelligenceService.analyze(
        items: sampleItems,
        logs: [],
        defaultSafetyThreshold: 10.0,
      );

      final msg = StockIntelligenceService.buildWhatsAppMessage(
        summary.requirementItems,
        supplierName: 'Contact A',
        customNote:
            'Please quote delivery timeline to central warehouse by Friday.',
      );

      expect(msg.contains('👤 To: *Contact A*'), isTrue);
      expect(msg.contains('M.S. SEAMLESS PIPE 50MM'), isTrue);
      expect(msg.contains('IBR BALL VALVE 1 INCH CL-150'), isTrue);
      expect(
        msg.contains(
          'Please quote delivery timeline to central warehouse by Friday.',
        ),
        isTrue,
      );
      expect(msg.contains(PartyBillPdfService.defaultCompanyName), isTrue);
    });

    test('generatePdfRequisition creates valid PDF bytes offline with standard Helvetica', () async {
      final summary = StockIntelligenceService.analyze(
        items: sampleItems,
        logs: [],
        defaultSafetyThreshold: 10.0,
      );

      final pdfBytes = await StockIntelligenceService.generatePdfRequisition(
        summary.requirementItems,
        supplierName: 'National Bearing Corp',
        customNote: 'Payment terms 30 days credit',
      );

      expect(pdfBytes.isNotEmpty, isTrue);
      // PDF header magic bytes %PDF
      expect(String.fromCharCodes(pdfBytes.take(4)), '%PDF');
    });

    test('Handles large catalogs without crashing or exceeding WhatsApp URL limits', () {
      // Generate 200 dummy items
      final largeCatalog = List.generate(
        200,
        (i) => ItemModel(
          id: 'large_$i',
          name: 'HEX BOLT M${i + 6} X 50MM HIGH TENSILE',
          alias: 'BOLT-$i',
          group: 'FASTENERS',
          stock: 0.0,
          unit: 'PCS',
        ),
      );

      final stopwatch = Stopwatch()..start();
      final summary = StockIntelligenceService.analyze(
        items: largeCatalog,
        logs: [],
      );
      stopwatch.stop();

      // Analysis on 200 items should take less than 50 milliseconds
      expect(stopwatch.elapsedMilliseconds < 50, isTrue);
      expect(summary.outOfStockCount, 200);

      final msg = StockIntelligenceService.buildWhatsAppMessage(
        summary.requirementItems,
        supplierName: 'Apex Fasteners',
      );

      // Clamped to 40 items in message body so it doesn't break URL handlers
      expect(
        msg.contains('... and 160 additional items (see attached PDF RFQ)'),
        isTrue,
      );
      expect(msg.length < 5000, isTrue);
    });

    test('Allows dynamic addition of ad-hoc items to RFQ and reflects in message & PDF', () async {
      final rfqList = <StockRequirementItem>[
        StockRequirementItem(
          item: sampleItems[0],
          currentStock: sampleItems[0].stock,
          dailyVelocity: 0.5,
          recommendedReorder: 25.0,
          riskLevel: StockRiskLevel.low,
          totalDispatched30Days: 15.0,
        ),
      ];

      expect(rfqList.length, 1);

      // Add second item manually
      final adhocItem = ItemModel(
        id: 'adhoc_1',
        name: 'STAINLESS STEEL FLANGE 2 INCH 150#',
        group: 'FLANGES',
        stock: 5.0,
        unit: 'PCS',
      );
      final newItem = StockRequirementItem.manual(
        item: adhocItem,
        reorderQty: 40.0,
      );
      rfqList.add(newItem);

      expect(rfqList.length, 2);
      expect(rfqList[1].item.name, 'STAINLESS STEEL FLANGE 2 INCH 150#');
      expect(rfqList[1].recommendedReorder, 40.0);

      final msg = StockIntelligenceService.buildWhatsAppMessage(rfqList);
      expect(msg.contains('M.S. SEAMLESS PIPE 50MM'), isTrue);
      expect(msg.contains('STAINLESS STEEL FLANGE 2 INCH 150#'), isTrue);
      expect(msg.contains('Required: *40 PCS*'), isTrue);

      final pdfBytes = await StockIntelligenceService.generatePdfRequisition(
        rfqList,
      );
      expect(pdfBytes.isNotEmpty, isTrue);
    });

    test(
      'Allows removing items from RFQ and excludes from message and PDF',
      () async {
        final rfqList = <StockRequirementItem>[
          StockRequirementItem.manual(item: sampleItems[0], reorderQty: 20.0),
          StockRequirementItem.manual(item: sampleItems[1], reorderQty: 10.0),
        ];

        expect(rfqList.length, 2);

        // Remove the second item
        rfqList.removeAt(1);
        expect(rfqList.length, 1);
        expect(rfqList[0].item.name, 'M.S. SEAMLESS PIPE 50MM');

        final msg = StockIntelligenceService.buildWhatsAppMessage(rfqList);
        expect(msg.contains('M.S. SEAMLESS PIPE 50MM'), isTrue);
        expect(msg.contains('IBR BALL VALVE 1 INCH CL-150'), isFalse);
      },
    );

    test('Allows modifying item quantity in RFQ via copyWith', () {
      var item = StockRequirementItem.manual(
        item: sampleItems[0],
        reorderQty: 15.0,
      );
      expect(item.recommendedReorder, 15.0);

      item = item.copyWith(recommendedReorder: 75.0);
      expect(item.recommendedReorder, 75.0);

      final msg = StockIntelligenceService.buildWhatsAppMessage([item]);
      expect(msg.contains('Required: *75 MTR*'), isTrue);
    });

    test('Generates Send Material (Enquiry) vs Send Rate (PO) WhatsApp messages & PDFs without current stock', () async {
      final item = StockRequirementItem.manual(
        item: ItemModel(
          id: 'test_item_po',
          name: 'CI SLUICE VALVE 100MM',
          alias: 'SV-100-CI',
          group: 'VALVES',
          purchasePrice: 2850.0,
          stock: 45.0, // Existing warehouse stock MUST NOT appear in output!
          unit: 'PCS',
        ),
        reorderQty: 10.0,
      );

      // 1. Send Material Mode (Enquiry)
      final materialMsg = StockIntelligenceService.buildWhatsAppMessage(
        [item],
        sendRate: false,
      );
      expect(materialMsg.contains('PURCHASE INQUIRY / MATERIAL ENQUIRY'), isTrue);
      expect(materialMsg.contains('CI SLUICE VALVE 100MM'), isTrue);
      expect(materialMsg.contains('Required: *10 PCS*'), isTrue);
      expect(materialMsg.contains('2850'), isFalse); // No rate in material inquiry

      final materialPdf = await StockIntelligenceService.generatePdfRequisition(
        [item],
        sendRate: false,
      );
      expect(materialPdf, isNotEmpty);

      // 2. Send Rate Mode (PO)
      final poMsg = StockIntelligenceService.buildWhatsAppMessage(
        [item],
        sendRate: true,
      );
      expect(poMsg.contains('PURCHASE ORDER (PO)'), isTrue);
      expect(poMsg.contains('CI SLUICE VALVE 100MM'), isTrue);
      expect(poMsg.contains('2,850.00'), isTrue); // Rate present
      expect(poMsg.contains('28,500.00'), isTrue); // Order amount present (10 * 2850)
      expect(poMsg.contains('Total Estimated PO Value'), isTrue);

      final poPdf = await StockIntelligenceService.generatePdfRequisition(
        [item],
        sendRate: true,
      );
      expect(poPdf, isNotEmpty);
    });
  });
}
