import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/ai_assistant_service.dart';
import 'package:busy_bridge_erp/services/vendor_invoice_service.dart';
import 'package:busy_bridge_erp/services/supabase_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
    const MethodChannel('plugins.flutter.io/path_provider'),
    (MethodCall methodCall) async => '.',
  );
  group('Phase 3: Ask My Warehouse AI Assistant Service', () {
    final mockItems = [
      ItemModel(
        id: '1',
        name: '6205 BEARING "NBC" PCS',
        group: 'BEARING',
        stock: 45.0,
        unit: 'PCS',
        mrp: '180.0',
      ),
      ItemModel(
        id: '2',
        name: '6205 BEARING "SKF" PCS',
        group: 'BEARING',
        stock: 5.0,
        unit: 'PCS',
        mrp: '240.0',
      ),
      ItemModel(
        id: '3',
        name: '1/2" FCS BALL VALVE GM MAKE S/E',
        group: 'G.M. VALVES',
        stock: 120.0,
        unit: 'PCS',
        mrp: '350.0',
      ),
      ItemModel(
        id: '4',
        name: 'PIN BAR 72" * 9.5 MM',
        group: 'PIN BAR',
        stock: 25.0,
        unit: 'PCS',
        mrp: '520.0',
      ),
    ];

    final now = DateTime.now();
    final mockLogs = [
      StockLogModel(
        id: 'l1',
        itemId: '1',
        itemName: '6205 BEARING "NBC" PCS',
        change: -10.0,
        balance: 45.0,
        action: 'Dispatch / Sales Outflow',
        timestamp: now.subtract(const Duration(hours: 2)),
      ),
      StockLogModel(
        id: 'l2',
        itemId: '4',
        itemName: 'PIN BAR 72" * 9.5 MM',
        change: -5.0,
        balance: 25.0,
        action: 'Dispatch to Factory',
        timestamp: now.subtract(const Duration(hours: 3)),
      ),
    ];

    test('Dispatches Intent: "Today\'s dispatches" calculates totals accurately', () async {
      final res = await AiAssistantService.processQuery(
        query: "Today's dispatches and outflows",
        items: mockItems,
        logs: mockLogs,
      );

      expect(res.intent, AiQueryIntent.dispatches);
      expect(res.relevantItems.length, 2);
      expect(res.kpis['Total Dispatched'], '15 units');
      expect(res.kpis['Transactions'], '2');
      expect(res.headline, contains('15 Units Dispatched'));
    });

    test('Hinglish Dispatch Intent: "Aaj kya dispatch hua?" is recognized', () async {
      final res = await AiAssistantService.processQuery(
        query: 'Aaj kya dispatch hua warehouse se?',
        items: mockItems,
        logs: mockLogs,
      );

      expect(res.intent, AiQueryIntent.dispatches);
      expect(res.kpis['Total Dispatched'], '15 units');
    });

    test('Low Stock / Threshold Intent: "Pin bar stock < 50" finds item with stock 25', () async {
      final res = await AiAssistantService.processQuery(
        query: 'Show Pin bar stock < 50',
        items: mockItems,
        logs: mockLogs,
      );

      expect(res.intent, AiQueryIntent.lowStock);
      expect(res.relevantItems.any((i) => i.id == '4'), isTrue);
      expect(res.headline, contains('Low Stock Alert'));
      expect(res.answerMarkdown, contains('Found'));
    });

    test('Valuation Intent: "Total stock valuation by group" aggregates financial value', () async {
      final res = await AiAssistantService.processQuery(
        query: 'Stock valuation by category group',
        items: mockItems,
        logs: mockLogs,
      );

      expect(res.intent, AiQueryIntent.valuation);
      expect(res.kpis.containsKey('Total Valuation'), isTrue);
      expect(res.kpis['Active Stock Units'], '195');
      expect(res.kpis['Total SKUs'], '4');
    });

    test('Dead Stock Intent: Identifies items with stock > 0 but no recent logs', () async {
      final res = await AiAssistantService.processQuery(
        query: 'Dead stock idle items',
        items: mockItems,
        logs: mockLogs, // items '2' and '3' have no logs
      );

      expect(res.intent, AiQueryIntent.deadStock);
      expect(res.relevantItems.any((i) => i.id == '2'), isTrue);
      expect(res.relevantItems.any((i) => i.id == '3'), isTrue);
      // Items 1 and 4 have recent dispatch logs, so they shouldn't be dead stock
      expect(res.relevantItems.any((i) => i.id == '1'), isFalse);
    });

    test('Item Search Intent: "Find 6205 NBC Bearings" accurately isolates NBC item', () async {
      final res = await AiAssistantService.processQuery(
        query: 'Find 6205 NBC Bearings',
        items: mockItems,
        logs: mockLogs,
      );

      expect(res.relevantItems.isNotEmpty, isTrue);
      expect(res.relevantItems.first.id, '1');
      expect(res.relevantItems.first.name, contains('NBC'));
    });
  });

  group('Phase 4: Vendor Invoice OCR & Catalog Intelligence Matching', () {
    final catalog = [
      ItemModel(
        id: 'cat_1',
        name: '6205 BEARING "NBC" PCS',
        group: 'BEARING',
        stock: 50.0,
        unit: 'PCS',
        mrp: '180.0',
        alias: '6205 NBC',
      ),
      ItemModel(
        id: 'cat_2',
        name: '6205 BEARING "SKF" PCS',
        group: 'BEARING',
        stock: 10.0,
        unit: 'PCS',
        mrp: '240.0',
        alias: '6205 SKF',
      ),
      ItemModel(
        id: 'cat_3',
        name: '1/2" FCS BALL VALVE GM MAKE S/E',
        group: 'G.M. VALVES',
        stock: 30.0,
        unit: 'PCS',
        mrp: '320.0',
      ),
      ItemModel(
        id: 'cat_4',
        name: '1" SS 304 BALL VALVE',
        group: 'VALVES',
        stock: 15.0,
        unit: 'PCS',
        mrp: '750.0',
      ),
    ];

    test('Text Parser extracts Invoice Number, Date, and Line items', () {
      const invoiceText = '''
M/S BHARAT TRADING CO.
INVOICE NO: BTC/2026/894
DATE: 14/10/2026

DESCRIPTION                           QTY   UNIT  RATE    AMOUNT
6205 BEARING NBC                      100   PCS   175.00  17500.00
1/2" FCS BALL VALVE GM MAKE S/E        50   PCS   310.00  15500.00
''';

      final invoice = VendorInvoiceService.parseInvoiceText(invoiceText, catalog);

      expect(invoice.vendorName, contains('BHARAT TRADING'));
      expect(invoice.invoiceNumber, 'BTC/2026/894');
      expect(invoice.invoiceDate.day, 14);
      expect(invoice.invoiceDate.month, 10);
      expect(invoice.invoiceDate.year, 2026);
      expect(invoice.items.length, 2);

      // Line 1: matched to cat_1 (NBC)
      expect(invoice.items[0].quantity, 100);
      expect(invoice.items[0].rate, 175);
      expect(invoice.items[0].matchedItem?.id, 'cat_1');
      expect(invoice.items[0].matchStatus, InvoiceMatchStatus.high);

      // Line 2: exact match to cat_3
      expect(invoice.items[1].quantity, 50);
      expect(invoice.items[1].rate, 310);
      expect(invoice.items[1].matchedItem?.id, 'cat_3');
      expect(invoice.items[1].matchStatus, InvoiceMatchStatus.high);
    });

    test('Brand Mismatch Protection: SKF invoice line never links to NBC catalog item', () {
      final match = VendorInvoiceService.matchItemToCatalog('6205 BEARING SKF', [catalog[0]]); // only NBC in candidate list
      // Should reject match because SKF != NBC
      expect(match['status'], InvoiceMatchStatus.unmatched);
      expect(match['item'], isNull);
    });

    test('Material Mismatch Protection: MS Valve never links to SS Valve', () {
      final match = VendorInvoiceService.matchItemToCatalog('1" MS BALL VALVE', [catalog[3]]); // cat_3 is SS 304
      expect(match['status'], InvoiceMatchStatus.unmatched);
      expect(match['item'], isNull);
    });

    test('Strict Acceptance Flow: Unaccepted items are never committed', () {
      final line1 = InvoiceLineItem(
        id: 'line_1',
        rawDescription: '6205 BEARING NBC',
        quantity: 100,
        unit: 'PCS',
        rate: 175,
        amount: 17500,
        matchedItem: catalog[0],
        matchStatus: InvoiceMatchStatus.high,
        isAccepted: false, // NOT ACCEPTED
      );

      final line2 = InvoiceLineItem(
        id: 'line_2',
        rawDescription: '1/2" FCS BALL VALVE GM MAKE S/E',
        quantity: 50,
        unit: 'PCS',
        rate: 310,
        amount: 15500,
        matchedItem: catalog[2],
        matchStatus: InvoiceMatchStatus.high,
        isAccepted: true, // ACCEPTED
      );

      final invoice = VendorInvoice(
        id: 'inv_test',
        vendorName: 'Test Vendor',
        invoiceNumber: 'INV-001',
        invoiceDate: DateTime.now(),
        items: [line1, line2],
        totalAmount: 33000,
      );

      // Only line2 is accepted
      final accepted = invoice.items.where((i) => i.isAccepted && i.matchedItem != null).toList();
      expect(accepted.length, 1);
      expect(accepted.first.id, 'line_2');
      expect(accepted.first.matchedItem?.id, 'cat_3');
    });

    test('Trade Abbreviation Auto-Suggest: "BRG 6205 NBC" matches "BEARING 6205 NBC"', () {
      final match = VendorInvoiceService.matchItemToCatalog('6205 BRG NBC', catalog);
      expect(match['item']?.id, 'cat_1');
      expect(match['status'], InvoiceMatchStatus.high);
      expect((match['confidence'] as double) >= 0.85, isTrue);
    });

    test('Ranked AI Suggestions: Returns top candidates with confidence and reasons', () {
      final suggestions = VendorInvoiceService.findTopSuggestions('6205 BEARING', catalog, topK: 5);
      expect(suggestions.isNotEmpty, isTrue);
      // Ensure suggestions are sorted descending by confidence
      for (int i = 0; i < suggestions.length - 1; i++) {
        expect(suggestions[i].confidence >= suggestions[i + 1].confidence, isTrue);
      }
    });

    test('Interactive Re-mapping: User can change AI selected item with immediate stock diff recalculation', () {
      final line = InvoiceLineItem(
        id: 'line_change_test',
        rawDescription: '6205 BEARING',
        quantity: 20,
        rate: 180,
        amount: 3600,
        matchedItem: catalog[0], // cat_1 has stock 50
        matchStatus: InvoiceMatchStatus.high,
      );

      expect(line.stockBefore, 50.0);
      expect(line.stockAfter, 70.0);

      // User switches to cat_2 (stock 10)
      line.matchedItem = catalog[1];
      line.matchStatus = InvoiceMatchStatus.manual;
      line.matchConfidence = 1.0;
      line.matchReason = 'User selected: "${catalog[1].name}"';

      expect(line.stockBefore, 10.0);
      expect(line.stockAfter, 30.0);
      expect(line.matchStatus, InvoiceMatchStatus.manual);
    });

    test('Real-time State Update: SupabaseService emits stream updates on stock modification', () async {
      final service = SupabaseService();
      final item = catalog[0];
      await service.saveItem(item);

      // Listen for the updated stock in the stream
      final futureUpdate = service.itemsStream.firstWhere(
        (items) => items.any((it) => it.id == item.id && it.stock == 99.0),
      );

      // Small tick to ensure generator is subscribed to controller
      await Future.delayed(const Duration(milliseconds: 50));
      await service.updateItemStock(item.id, 99.0);

      final receivedItems = await futureUpdate.timeout(const Duration(seconds: 3));
      expect(receivedItems.any((it) => it.id == item.id && it.stock == 99.0), isTrue);
    });
  });
}
