import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/stock_log_model.dart';
import 'package:busy_bridge_erp/screens/inventory/history_dialog.dart';

void main() {
  test(
    'invoice groups its referenced challan and keeps both transaction details',
    () {
      final challan = StockLogModel(
        id: 'busy_100_item_1',
        itemId: 'item_1',
        itemName: 'TEMPERATURE GAUGE',
        action: 'Challan #49734 to Buyer',
        change: -1,
        balance: 3,
        timestamp: DateTime(2026, 8, 1),
        partyName: 'Buyer',
        voucherType: 'Challan',
        voucherNo: '49734',
        rate: 215,
      );
      final invoice = StockLogModel(
        id: 'busy_200_item_1',
        itemId: 'item_1',
        itemName: 'TEMPERATURE GAUGE',
        action: 'Invoice #4040 to Buyer (Billed from Challan #49734)',
        change: 0,
        balance: 3,
        timestamp: DateTime(2026, 8, 2),
        partyName: 'Buyer',
        voucherType: 'Invoice',
        voucherNo: '4040',
        refChallanNos: '49734',
        rate: 215,
        affectsStock: false,
      );

      final groups = groupChallanInvoices([invoice, challan]);

      expect(groups, hasLength(1));
      expect(groups.single.invoice.voucherNo, '4040');
      expect(groups.single.challans, [challan]);
      expect(groups.single.challans.single.timestamp, DateTime(2026, 8, 1));
      expect(groups.single.issuedQuantity, -1);
    },
  );

  test(
    'invoice does not hide challans without an explicit matching reference',
    () {
      final challan = StockLogModel(
        id: 'busy_101_item_1',
        itemId: 'item_1',
        itemName: 'TEMPERATURE GAUGE',
        action: 'Challan #49735 to Buyer',
        change: -1,
        balance: 3,
        timestamp: DateTime(2026, 8, 1),
        partyName: 'Buyer',
        voucherType: 'Challan',
        voucherNo: '49735',
      );
      final invoice = StockLogModel(
        id: 'busy_201_item_1',
        itemId: 'item_1',
        itemName: 'TEMPERATURE GAUGE',
        action: 'Invoice #4040 to Buyer',
        change: -1,
        balance: 4,
        timestamp: DateTime(2026, 7, 22),
        partyName: 'Buyer',
        voucherType: 'Invoice',
        voucherNo: '4040',
      );

      final groups = groupChallanInvoices([challan, invoice]);

      expect(groups, hasLength(2));
      expect(groups.first.challans, isEmpty);
      expect(groups.last.challans, isEmpty);
    },
  );
}
