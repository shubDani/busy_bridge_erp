import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/stock_log_model.dart';

void main() {
  test('Supabase stock-log payload preserves stock-affecting metadata', () {
    final log = StockLogModel(
      id: 'busy_100_item_5',
      itemId: 'item_5',
      itemName: 'GI PIPE',
      action: 'Invoice #100',
      change: -4,
      balance: 10,
      unit: 'FEET',
      timestamp: DateTime(2026, 10, 17),
      partyName: 'Buyer',
      voucherType: 'Invoice',
      voucherNo: '100',
      refChallanNos: '50',
      rate: 35,
      affectsStock: false,
    );

    final payload = log.toSupabaseMap();

    expect(payload['affects_stock'], isFalse);
    expect(payload['ref_challan_nos'], '50');
    expect(payload['party_name'], 'Buyer');
    expect(payload['unit'], 'FEET');
    expect(payload['rate'], 35);

    final decoded = StockLogModel.fromMap(payload, 'busy_100_item_5');
    expect(decoded.rate, 35);
  });
}
