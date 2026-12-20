import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/item_model.dart';

void main() {
  group('ItemModel effectivePurchasePrice tests', () {
    test('returns master purchasePrice when > 0', () {
      final item = ItemModel(
        id: '1',
        name: 'Item A',
        purchasePrice: 150.0,
        lastPurchaseRate: 120.0,
      );
      expect(item.effectivePurchasePrice, 150.0);
    });

    test('falls back to lastPurchaseRate when purchasePrice is 0', () {
      final item = ItemModel(
        id: '2',
        name: 'Item B',
        purchasePrice: 0.0,
        lastPurchaseRate: 85.5,
      );
      expect(item.effectivePurchasePrice, 85.5);
    });

    test('returns 0 when both purchasePrice and lastPurchaseRate are 0', () {
      final item = ItemModel(
        id: '3',
        name: 'Item C',
        purchasePrice: 0.0,
        lastPurchaseRate: 0.0,
      );
      expect(item.effectivePurchasePrice, 0.0);
    });
  });
}

