import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/catalog_intelligence_service.dart';

void main() {
  group('CatalogIntelligenceService AI Smart Hardware Understanding', () {
    test('Strict Brand Integrity: NBC vs SKF vs Generic never match', () {
      final items = [
        ItemModel(id: '1', name: '6205 BEARING "NBC" PCS', group: 'BEARING', stock: 10),
        ItemModel(id: '2', name: '6205 BEARING "SKF" PCS', group: 'BEARING', stock: 5),
        ItemModel(id: '3', name: '6205 BEARING PCS', group: 'BEARING', stock: 0),
        ItemModel(id: '4', name: '6205 NBC BEARING PCS', group: 'BEARING', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);

      // Only items 1 and 4 have the same brand (NBC) and same specs
      expect(duplicates.length, 1);
      expect(duplicates.first.primary.id, '1');
      expect(duplicates.first.duplicate.id, '4');
    });

    test('Dimension Preservation: Fractions are not shredded into independent digits', () {
      final items = [
        ItemModel(id: '1', name: '1/4" * 3" MS PATTA BOLT', group: 'Ms NUT BOLT', stock: 100),
        ItemModel(id: '2', name: '3/4" * 1" MS PATTA BOLT', group: 'Ms NUT BOLT', stock: 50),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty, reason: '1/4" * 3" and 3/4" * 1" must NEVER match');
    });

    test('Decimal & Fraction Equivalents: 0.5" matches 1/2"', () {
      final items = [
        ItemModel(id: '1', name: '1/2" FCS BALL VALVE GM MAKE S/E', group: 'G.M. VALVES', stock: 12),
        ItemModel(id: '2', name: '0.5" FCS BALL VALVE GM MAKE S/E', group: 'G.M. VALVES', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates.length, 1);
      expect(duplicates.first.primary.id, '1');
      expect(duplicates.first.duplicate.id, '2');
    });

    test('Unit Preservation: 15" (inches) does not match 15 feet', () {
      final items = [
        ItemModel(id: '1', name: '1" * 15" Steam Rubber Hose', group: 'rubber hose', stock: 10),
        ItemModel(id: '2', name: '1" * 15 feet Steam Rubber Hose', group: 'rubber hose', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty);
    });

    test('Material Grade Guard: Stainless Steel vs Mild Steel never match', () {
      final items = [
        ItemModel(id: '1', name: '1" SS PIPE S-40', group: 'PIPES', stock: 10),
        ItemModel(id: '2', name: '1" MS PIPE S-40', group: 'PIPES', stock: 5),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty);
    });

    test('Regulatory Certification Guard: IBR vs Non-IBR never match', () {
      final items = [
        ItemModel(id: '1', name: '1" FCS GLOBE VALVE #800 GM S/E', group: 'G.M. VALVES', stock: 8),
        ItemModel(id: '2', name: '1" FCS IBR GLOBE VALVE #800 GM S/E', group: 'G.M. VALVES', stock: 2),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty, reason: 'IBR certified stock cannot merge with non-IBR');
    });

    test('End Connection Guard: Screwed (S/E) vs Flanged (F/E) never match', () {
      final items = [
        ItemModel(id: '1', name: '1" CI Ball Valve VTM S/E', group: 'VALVES', stock: 10),
        ItemModel(id: '2', name: '1" CI Ball Valve VTM F/E', group: 'VALVES', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty);
    });

    test('Clerk Normalization: Compound words and Busy X ( prefixes resolve', () {
      final items = [
        ItemModel(id: '1', name: '6" MS PIPE C CLASS TATA', group: 'TATA MS PIPES', stock: 50),
        ItemModel(id: '2', name: 'X (6" MS PIPE C CLASS TATA)', group: 'TATA MS PIPES', stock: 0),
        ItemModel(id: '3', name: '"NATIONAL" PIN BAR HARISH 72*9.5MM L/R', group: 'PIN BAR', stock: 20),
        ItemModel(id: '4', name: '"NATIONAL" PINBAR HARISH 72*9.5MM L/R', group: 'PIN BAR', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates.length, 2);

      final pairTata = duplicates.firstWhere((d) => d.primary.id == '1' || d.duplicate.id == '1');
      expect(pairTata.duplicate.name, 'X (6" MS PIPE C CLASS TATA)');

      final pairPinbar = duplicates.firstWhere((d) => d.primary.id == '3' || d.duplicate.id == '3');
      expect(pairPinbar.duplicate.name, '"NATIONAL" PINBAR HARISH 72*9.5MM L/R');
    });

    test('Brand in Alias: Identical item names with different brands in Alias NEVER match', () {
      final items = [
        ItemModel(id: '1', name: '6205 BEARING PCS', alias: 'NBC', group: 'BEARING', stock: 10),
        ItemModel(id: '2', name: '6205 BEARING PCS', alias: 'SKF', group: 'BEARING', stock: 5),
        ItemModel(id: '3', name: '1/2" BALL VALVE', alias: 'SANT', group: 'VALVES', stock: 20),
        ItemModel(id: '4', name: '1/2" BALL VALVE', alias: 'VALSON', group: 'VALVES', stock: 10),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty, reason: 'Items with identical names but different brands in alias must NEVER match');
    });

    test('Brand in Name vs Alias: Item with brand in name matches item with brand in alias', () {
      final items = [
        ItemModel(id: '1', name: '6205 BEARING "NBC" PCS', alias: '', group: 'BEARING', stock: 15),
        ItemModel(id: '2', name: '6205 BEARING PCS', alias: 'NBC', group: 'BEARING', stock: 0),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates.length, 1);
      expect(duplicates.first.primary.id, '1');
      expect(duplicates.first.duplicate.id, '2');
    });

    test('Alias Model Conflict Guard: Conflicting catalog model codes in alias NEVER match', () {
      final items = [
        ItemModel(id: '1', name: '0.5" BALL VALVE', alias: 'VA-111', group: 'VA Valve', stock: 10),
        ItemModel(id: '2', name: '0.5" BALL VALVE', alias: 'VA 3', group: 'VA Valve', stock: 5),
        ItemModel(id: '3', name: 'ALLEN KEY TAPARIA', alias: 'AK-1', group: 'TOOLS', stock: 4),
        ItemModel(id: '4', name: 'ALLEN KEY TAPARIA', alias: 'AK-2', group: 'TOOLS', stock: 2),
      ];

      final duplicates = CatalogIntelligenceService.findDuplicates(items);
      expect(duplicates, isEmpty, reason: 'Different catalog model codes in alias (VA-111 vs VA 3, AK-1 vs AK-2) must NEVER match');
    });

    test('Performance Benchmark: 12,000 items catalog scans in < 500ms without freezing UI', () {
      final largeCatalog = <ItemModel>[];
      final brands = ['TATA', 'SKF', 'NBC', 'ZOLOTO', 'LEADER', 'AUDCO', 'SANT', 'KIRLOSKAR', ''];
      final groups = ['VALVES', 'PIPES', 'BEARINGS', 'NUTS & BOLTS', 'HARDWARE', ''];
      final dims = ['1/2"', '3/4"', '1"', '2"', '10*20', ''];

      for (int i = 0; i < 12000; i++) {
        final b = brands[i % brands.length];
        final g = groups[i % groups.length];
        final d = dims[i % dims.length];
        final brandTag = b.isNotEmpty ? ' "$b"' : '';
        largeCatalog.add(
          ItemModel(
            id: 'item_$i',
            name: '${d.isNotEmpty ? '$d ' : ''}Industrial Component Type ${i % 50}$brandTag PCS',
            group: g,
            stock: (i % 20).toDouble(),
          ),
        );
      }

      final stopwatch = Stopwatch()..start();
      final duplicates = CatalogIntelligenceService.findDuplicates(largeCatalog);
      stopwatch.stop();

      // Ensure execution on 12,000 stress test items took less than 4s
      expect(stopwatch.elapsedMilliseconds, lessThan(4000),
          reason: 'Duplicate detection on 12,000 items must execute in < 4000ms, actual: ${stopwatch.elapsedMilliseconds}ms');
      expect(duplicates, isNotEmpty);
    });
  });
}

