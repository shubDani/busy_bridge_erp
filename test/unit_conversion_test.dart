import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/utils/utils.dart';

void main() {
  group('Unit Conversion Engine Tests', () {
    test('Converts MTR to FEET correctly', () {
      final res = UnitHelper.convert(qty: 10, fromUnit: 'MTR', toUnit: 'FEET');
      expect(res.wasConverted, isTrue);
      expect(res.convertedQty, equals(32.81));
      expect(res.targetUnit, equals('FEET'));
      expect(res.explanation, contains('10 MTR = 32.81 FEET'));
    });

    test('Converts FEET to MTR correctly', () {
      final res = UnitHelper.convert(
        qty: 32.81,
        fromUnit: 'FEET',
        toUnit: 'MTR',
      );
      expect(res.wasConverted, isTrue);
      expect(res.convertedQty, equals(10.0));
      expect(res.targetUnit, equals('MTR'));
    });

    test('Converts GRAMS to KG correctly', () {
      final res = UnitHelper.convert(qty: 500, fromUnit: 'GRAMS', toUnit: 'KG');
      expect(res.wasConverted, isTrue);
      expect(res.convertedQty, equals(0.5));
      expect(res.targetUnit, equals('KG'));
      expect(res.explanation, contains('500 GRAMS = 0.5 KG'));
    });

    test('Converts KG to GRAMS correctly', () {
      final res = UnitHelper.convert(qty: 2.5, fromUnit: 'KG', toUnit: 'GRAMS');
      expect(res.wasConverted, isTrue);
      expect(res.convertedQty, equals(2500.0));
      expect(res.targetUnit, equals('GRAMS'));
      expect(res.explanation, contains('2.5 KG = 2500 GRAMS'));
    });

    test('Handles identical units with no conversion', () {
      final res = UnitHelper.convert(qty: 25, fromUnit: 'FEET', toUnit: 'FEET');
      expect(res.wasConverted, isFalse);
      expect(res.convertedQty, equals(25));
    });

    test('Handles incompatible units safely without error', () {
      final res = UnitHelper.convert(qty: 10, fromUnit: 'PCS', toUnit: 'KG');
      expect(res.wasConverted, isFalse);
      expect(res.convertedQty, equals(10));
    });

    test('StockBatchItem automatically computes effectiveQty when intake unit differs from DB unit', () {
      final item = ItemModel(
        id: 'pipe1',
        name: '1/2" TATA PIPE',
        stock: 100.0,
        unit: 'FEET',
      );
      final batchItem = StockBatchItem(item: item, quantity: 10.0, unit: 'MTR');

      expect(batchItem.wasConverted, isTrue);
      expect(batchItem.effectiveQty, equals(32.81));
      expect(batchItem.effectiveUnit, equals('FEET'));
      expect(batchItem.unit, equals('MTR'));
    });

    test('UnitHelper.normalize handles common Busy ERP unit strings', () {
      expect(UnitHelper.normalize('pcs'), equals('PCS'));
      expect(UnitHelper.normalize('NOS'), equals('PCS'));
      expect(UnitHelper.normalize('No.'), equals('PCS'));
      expect(UnitHelper.normalize('pieces'), equals('PCS'));
      expect(UnitHelper.normalize('per pcs'), equals('PCS'));
      expect(UnitHelper.normalize('feet'), equals('FEET'));
      expect(UnitHelper.normalize('FT'), equals('FEET'));
      expect(UnitHelper.normalize('Foot'), equals('FEET'));
      expect(UnitHelper.normalize('mtr'), equals('MTR'));
      expect(UnitHelper.normalize('Meters'), equals('MTR'));
      expect(UnitHelper.normalize('KG'), equals('KG'));
      expect(UnitHelper.normalize('kgs'), equals('KG'));
      expect(UnitHelper.normalize('Kilograms'), equals('KG'));
      expect(UnitHelper.normalize('grams'), equals('GRAMS'));
      expect(UnitHelper.normalize('gms'), equals('GRAMS'));
      expect(UnitHelper.normalize('SET'), equals('SET'));
      expect(UnitHelper.normalize('sets'), equals('SET'));
    });

    test('UnitHelper.isRecognizedUnit correctly detects unit columns', () {
      expect(UnitHelper.isRecognizedUnit('PCS'), isTrue);
      expect(UnitHelper.isRecognizedUnit('FEET'), isTrue);
      expect(UnitHelper.isRecognizedUnit('MTR'), isTrue);
      expect(UnitHelper.isRecognizedUnit('KG'), isTrue);
      expect(UnitHelper.isRecognizedUnit('SET'), isTrue);
      expect(UnitHelper.isRecognizedUnit('Random Product Name'), isFalse);
    });

    test('ItemModel correctly persists and serializes unit', () {
      final item = ItemModel(
        id: 'test_1',
        name: 'STAINLESS STEEL FLANGE',
        unit: 'MTR',
      );
      expect(item.unit, equals('MTR'));

      final map = item.toMap();
      expect(map['unit'], equals('MTR'));

      final fromMap = ItemModel.fromMap(map, item.id);
      expect(fromMap.unit, equals('MTR'));
    });

    test('ItemModel sends HSN to Supabase using the canonical column name', () {
      final item = ItemModel(
        id: 'item_hsn',
        name: 'GI PIPE',
        hsnCode: '73071110',
      );

      final payload = item.toSupabaseMap();

      expect(payload['hsn_code'], '73071110');
      expect(payload.containsKey('hsnCode'), isFalse);
    });
  });
}
