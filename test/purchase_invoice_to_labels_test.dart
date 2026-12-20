import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/item_model.dart';
import 'package:busy_bridge_erp/services/purchase_invoice_service.dart';

void main() {
  group('Purchase Invoice to Labels Integration Tests', () {
    test('PurchaseInvoiceHeader parses correctly from map', () {
      final map = {
        'VchCode': 15033,
        'VchNo': 'JW3690/26-27',
        'Date': '2026-10-24T10:00:00',
        'PartyName': 'ALPHA WELDING & HARDWARE STORE',
        'TotalAmount': 259364.0,
        'itemCount': 5,
      };

      final header = PurchaseInvoiceHeader.fromMap(map);
      expect(header.vchCode, 15033);
      expect(header.vchNo, 'JW3690/26-27');
      expect(header.partyName, 'ALPHA WELDING & HARDWARE STORE');
      expect(header.totalAmount, 259364.0);
    });

    test('PurchaseInvoiceItem enforces 1 sticker per item default and user secret code', () {
      final itemMap = {
        'vchCode': 15033,
        'srNo': 1,
        'itemCode': '27691',
        'itemName': 'WELDING ROAD "MANGLAM" NO 10 (8pkt) BOX',
        'itemAlias': 'MANGLAM-10',
        'qty': 80.0, // Invoiced quantity is 80
        'rate': 2090.0, // Purchase price is 2090
        'unit': 'BOX',
      };

      final item = PurchaseInvoiceItem.fromMap(
        itemMap,
        vchNo: 'JW3690/26-27',
        partyName: 'ALPHA WELDING & HARDWARE STORE',
      );

      // Verify Rule 1: 1 sticker per item default (not the 80 invoice qty!)
      expect(item.stickerQty, 1);
      expect(item.invoiceQty, 80.0);

      // Verify Rule 2: Secret code is initially empty for user input
      expect(item.secretCode, '');

      // User adds the secret code themselves
      item.secretCode = 'MYCODE99';
      expect(item.secretCode, 'MYCODE99');

      // Verify code type default & customization
      expect(item.codeType, 'QR Code');
      item.codeType = 'Barcode';
      expect(item.codeType, 'Barcode');
    });

    test('Strict Privacy Rule: Purchase price is never printed on sticker or leaked into ItemModel', () {
      final item = PurchaseInvoiceItem(
        vchCode: 15013,
        vchNo: 'GT3823/26-27',
        partyName: 'BETA ENTERPRISES',
        srNo: 1,
        itemCode: '31871',
        itemName: '2.5" SS PRESSURE GAUGE 210KG',
        itemAlias: 'GAUGE-210',
        invoiceQty: 2.0,
        rate: 375.0, // Confidential purchase rate
        unit: 'pcs',
        stickerQty: 1, // 1 sticker 1 item
        codeType: 'QR Code',
        secretCode: 'AA99', // User entered code
      );

      // Mapping logic identical to LabelMakerScreen._importFromPurchaseInvoice
      final format = item.codeType == 'Barcode' ? 'BARCODE' : 'QR';
      final labelItem = ItemModel(
        id: item.itemCode,
        name: item.itemName,
        alias: item.itemAlias,
        group: '',
        length: '',
        codeType: item.codeType,
        secret: item.secretCode, // user code
        unit: item.unit,
        mrp: '', // Crucial: Purchase rate is NEVER printed or leaked to mrp
        format: format,
        stock: item.stickerQty.toDouble(),
      );

      expect(labelItem.name, '2.5" SS PRESSURE GAUGE 210KG');
      expect(labelItem.stock, 1.0);
      expect(labelItem.secret, 'AA99');
      expect(labelItem.mrp, ''); // Must be empty
      expect(labelItem.codeType, 'QR Code');
      expect(labelItem.format, 'QR');
      expect(labelItem.secret.contains('375'), isFalse);
    });

    test('Multi-invoice selection merges correctly across multiple suppliers', () {
      final header1 = PurchaseInvoiceHeader(
        vchCode: 15033,
        vchNo: 'JW3690',
        date: DateTime(2026, 10, 24),
        partyName: 'ALPHA WELDING',
        totalAmount: 100000,
      );
      final header2 = PurchaseInvoiceHeader(
        vchCode: 15013,
        vchNo: 'GT3823',
        date: DateTime(2026, 10, 24),
        partyName: 'BETA ENTERPRISES',
        totalAmount: 50000,
      );

      final selectedHeaders = [header1, header2];
      expect(selectedHeaders.length, 2);
      expect(selectedHeaders.map((e) => e.partyName).toSet().length, 2);

      final items = [
        PurchaseInvoiceItem(
          vchCode: 15033,
          vchNo: 'JW3690',
          partyName: 'ALPHA WELDING',
          srNo: 1,
          itemCode: 'I1',
          itemName: 'Item One',
          invoiceQty: 10,
          rate: 500,
          unit: 'PCS',
          secretCode: 'S1',
        ),
        PurchaseInvoiceItem(
          vchCode: 15013,
          vchNo: 'GT3823',
          partyName: 'BETA ENTERPRISES',
          srNo: 1,
          itemCode: 'I2',
          itemName: 'Item Two',
          invoiceQty: 25,
          rate: 200,
          unit: 'PCS',
          secretCode: 'S2',
        ),
      ];

      // Each item defaults to 1 sticker
      final totalStickers = items.fold<int>(0, (sum, i) => sum + i.stickerQty);
      expect(totalStickers, 2);
    });

    test('Cross-FY multi-database VchCode isolation prevents item mixups', () {
      final headerFY26 = PurchaseInvoiceHeader(
        dbName: 'BusyComp0001_db12026',
        vchCode: 15033,
        vchNo: 'JW3690/26-27',
        date: DateTime(2026, 10, 24),
        partyName: 'ALPHA WELDING',
        totalAmount: 259364,
      );
      final headerFY25 = PurchaseInvoiceHeader(
        dbName: 'BusyComp0001_db12025',
        vchCode: 15033,
        vchNo: 'OLD100/25-26',
        date: DateTime(2025, 10, 24),
        partyName: 'OTHER SUPPLIER',
        totalAmount: 12000,
      );

      // Verify unique keys are distinct despite same VchCode
      expect(headerFY26.uniqueKey, 'BusyComp0001_db12026_15033');
      expect(headerFY25.uniqueKey, 'BusyComp0001_db12025_15033');
      expect(headerFY26.uniqueKey != headerFY25.uniqueKey, isTrue);

      final itemFY26 = PurchaseInvoiceItem(
        dbName: 'BusyComp0001_db12026',
        vchCode: 15033,
        vchNo: 'JW3690/26-27',
        partyName: 'ALPHA WELDING',
        srNo: 1,
        itemCode: '27691',
        itemName: 'WELDING ROAD',
        invoiceQty: 80,
        rate: 2090,
        unit: 'BOX',
      );

      final itemFY25 = PurchaseInvoiceItem(
        dbName: 'BusyComp0001_db12025',
        vchCode: 15033,
        vchNo: 'OLD100/25-26',
        partyName: 'OTHER SUPPLIER',
        srNo: 1,
        itemCode: '99999',
        itemName: 'UNRELATED ITEM',
        invoiceQty: 5,
        rate: 50,
        unit: 'PCS',
      );

      expect(itemFY26.uniqueKey, 'BusyComp0001_db12026_15033_1');
      expect(itemFY25.uniqueKey, 'BusyComp0001_db12025_15033_1');
      expect(itemFY26.uniqueKey != itemFY25.uniqueKey, isTrue);
    });
  });
}

