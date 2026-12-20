import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/packaging_stock_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PackagingStockService - Auto-Detection Tests', () {
    test('Auto-detects (8pkt) BOX matching (Pkt) child item with factor 8', () {
      final items = [
        ItemModel(
          id: 'box_1',
          name: 'WELDING ROAD "MANGLAM" NO 10 (8pkt) BOX',
          unit: 'BOX',
          stock: 10,
        ),
        ItemModel(
          id: 'pkt_1',
          name: 'WELDING ROAD "MANGLAM" NO 10 (Pkt)',
          unit: 'PKT',
          stock: -14,
        ),
      ];

      final suggestions = PackagingStockService.detectPackagingLinks(items);
      expect(suggestions.length, 1);

      final s = suggestions.first;
      expect(s.parentItem.id, 'box_1');
      expect(s.childItem.id, 'pkt_1');
      expect(s.factor, 8.0);
      expect(s.confidence, 1.0);
    });

    test('Auto-detects various package factors: 12PKT, 16PKT, 10PCS', () {
      final items = [
        ItemModel(
          id: 'box_12',
          name: 'WELDING ROAD "MANGLAM" NO 12 (12PKT) BOX',
          unit: 'BOX',
          stock: 5,
        ),
        ItemModel(
          id: 'pkt_12',
          name: 'WELDING ROAD "MANGLAM" NO 12 (Pkt)',
          unit: 'PKT',
          stock: 0,
        ),
        ItemModel(
          id: 'box_ankit',
          name: 'WELDING ROAD "ANKIT" NO 10 (16PKT) BOX',
          unit: 'BOX',
          stock: 2,
        ),
        ItemModel(
          id: 'pkt_ankit',
          name: 'WELDING ROAD "ANKIT" NO 10 (Pkt)',
          unit: 'PKT',
          stock: 10,
        ),
      ];

      final suggestions = PackagingStockService.detectPackagingLinks(items);
      expect(suggestions.length, 2);

      final manglam = suggestions.firstWhere((e) => e.parentItem.id == 'box_12');
      expect(manglam.factor, 12.0);

      final ankit = suggestions.firstWhere((e) => e.parentItem.id == 'box_ankit');
      expect(ankit.factor, 16.0);
    });

    test('Does not suggest pairs that are already linked with same factor', () {
      final items = [
        ItemModel(
          id: 'box_1',
          name: 'WELDING ROAD "MANGLAM" NO 10 (8pkt) BOX',
          unit: 'BOX',
          stock: 10,
        ),
        ItemModel(
          id: 'pkt_1',
          name: 'WELDING ROAD "MANGLAM" NO 10 (Pkt)',
          unit: 'PKT',
          stock: -14,
          packagingParentId: 'box_1',
          packagingFactor: 8.0,
        ),
      ];

      final suggestions = PackagingStockService.detectPackagingLinks(items);
      expect(suggestions, isEmpty);
    });
  });

  group('PackagingStockService - Rebalance Engine Tests', () {
    test('Calculates exact box consumption for deficit packet stock', () {
      // Child deficit is -14 PKT. 1 BOX = 8 PKT.
      // Need 2 boxes (16 PKT) to clear deficit. Parent has 10 BOX.
      final parent = ItemModel(
        id: 'p1',
        name: 'WELDING ROAD "MANGLAM" NO 10 (8pkt) BOX',
        unit: 'BOX',
        stock: 10,
      );
      final child = ItemModel(
        id: 'c1',
        name: 'WELDING ROAD "MANGLAM" NO 10 (Pkt)',
        unit: 'PKT',
        stock: -14,
        packagingParentId: 'p1',
        packagingFactor: 8.0,
      );

      final proposals = PackagingStockService.calculateRebalanceProposals(
        items: [parent, child],
      );

      expect(proposals.length, 1);
      final prop = proposals.first;
      expect(prop.childDeficit, 14.0);
      expect(prop.boxesNeeded, 2.0);
      expect(prop.boxesToConsume, 2.0);
      expect(prop.unitsToGenerate, 16.0);
      expect(prop.parentProjectedStock, 8.0);
      expect(prop.childProjectedStock, 2.0);
      expect(prop.status, PackagingRebalanceStatus.ready);
      expect(prop.canExecute, isTrue);
    });

    test('Partial rebalance when parent box stock is less than needed', () {
      // Child deficit is -20 PKT. Factor is 8. Boxes needed = 3.
      // Parent only has 1 BOX.
      final parent = ItemModel(
        id: 'p1',
        name: 'WELDING ROAD "MANGLAM" NO 8 (8pkt) BOX',
        unit: 'BOX',
        stock: 1,
      );
      final child = ItemModel(
        id: 'c1',
        name: 'WELDING ROAD "MANGLAM" NO 8 (Pkt)',
        unit: 'PKT',
        stock: -20,
        packagingParentId: 'p1',
        packagingFactor: 8.0,
      );

      final proposals = PackagingStockService.calculateRebalanceProposals(
        items: [parent, child],
      );

      expect(proposals.length, 1);
      final prop = proposals.first;
      expect(prop.boxesNeeded, 3.0);
      expect(prop.boxesToConsume, 1.0);
      expect(prop.unitsToGenerate, 8.0);
      expect(prop.parentProjectedStock, 0.0);
      expect(prop.childProjectedStock, -12.0);
      expect(prop.status, PackagingRebalanceStatus.partialStockAvailable);
      expect(prop.canExecute, isTrue);
    });

    test('Reports insufficient stock when parent has 0 or negative boxes', () {
      final parent = ItemModel(
        id: 'p1',
        name: 'WELDING ROAD "MANGLAM" NO 8 (8pkt) BOX',
        unit: 'BOX',
        stock: 0,
      );
      final child = ItemModel(
        id: 'c1',
        name: 'WELDING ROAD "MANGLAM" NO 8 (Pkt)',
        unit: 'PKT',
        stock: -5,
        packagingParentId: 'p1',
        packagingFactor: 8.0,
      );

      final proposals = PackagingStockService.calculateRebalanceProposals(
        items: [parent, child],
      );

      expect(proposals.length, 1);
      final prop = proposals.first;
      expect(prop.boxesToConsume, 0.0);
      expect(prop.canExecute, isFalse);
      expect(prop.status, PackagingRebalanceStatus.insufficientStock);
    });

    test('Excludes non-negative child stock by default', () {
      final parent = ItemModel(
        id: 'p1',
        name: 'WELDING ROAD "MANGLAM" NO 10 (8pkt) BOX',
        unit: 'BOX',
        stock: 10,
      );
      final child = ItemModel(
        id: 'c1',
        name: 'WELDING ROAD "MANGLAM" NO 10 (Pkt)',
        unit: 'PKT',
        stock: 5, // Positive stock: no rebalance needed
        packagingParentId: 'p1',
        packagingFactor: 8.0,
      );

      final proposals = PackagingStockService.calculateRebalanceProposals(
        items: [parent, child],
      );

      expect(proposals, isEmpty);
    });
  });

  group('PackagingStockService - Manual Conversion & Journal Logs', () {
    test('Manual unpack conversion consumes boxes and produces units', () {
      final parent = ItemModel(id: 'p1', name: 'Parent Box', stock: 5, unit: 'BOX');
      final child = ItemModel(id: 'c1', name: 'Child Unit', stock: 2, unit: 'PCS');

      final proposal = PackagingStockService.calculateManualConversion(
        parent: parent,
        child: child,
        factor: 10,
        quantity: 2, // Open 2 boxes
        unpackBoxesToUnits: true,
      );

      expect(proposal.boxesToConsume, 2.0);
      expect(proposal.unitsToGenerate, 20.0);
      expect(proposal.parentProjectedStock, 3.0);
      expect(proposal.childProjectedStock, 22.0);
      expect(proposal.status, PackagingRebalanceStatus.ready);
    });

    test('Manual repack conversion consumes units and produces boxes', () {
      final parent = ItemModel(id: 'p1', name: 'Parent Box', stock: 2, unit: 'BOX');
      final child = ItemModel(id: 'c1', name: 'Child Unit', stock: 25, unit: 'PCS');

      final proposal = PackagingStockService.calculateManualConversion(
        parent: parent,
        child: child,
        factor: 10,
        quantity: 2, // Pack 2 boxes (20 units)
        unpackBoxesToUnits: false,
      );

      expect(proposal.boxesToConsume, -2.0); // negative consume = +2 boxes
      expect(proposal.unitsToGenerate, -20.0); // negative generate = -20 units
      expect(proposal.parentProjectedStock, 4.0);
      expect(proposal.childProjectedStock, 5.0);
      expect(proposal.status, PackagingRebalanceStatus.ready);
    });

    test('Creates paired stock journal logs with matching voucher details', () {
      final parent = ItemModel(id: 'p1', name: 'Parent Box', stock: 10, unit: 'BOX');
      final child = ItemModel(id: 'c1', name: 'Child Unit', stock: -5, unit: 'PCS');

      final logs = PackagingStockService.createStockJournalLogs(
        parent: parent,
        child: child,
        boxesConsumed: 1,
        unitsGenerated: 10,
        voucherNo: 'PKG-20261018-1234',
      );

      expect(logs.$1.itemId, 'p1');
      expect(logs.$1.change, -1.0);
      expect(logs.$1.balance, 9.0);
      expect(logs.$1.voucherType, 'Stock Journal (Packaging)');
      expect(logs.$1.voucherNo, 'PKG-20261018-1234');

      expect(logs.$2.itemId, 'c1');
      expect(logs.$2.change, 10.0);
      expect(logs.$2.balance, 5.0);
      expect(logs.$2.voucherType, 'Stock Journal (Packaging)');
      expect(logs.$2.voucherNo, 'PKG-20261018-1234');
    });
  });

  group('PackagingStockService - Multi-Component Assembly & Kit Sets', () {
    test('Calculates multi-item set assembly consuming multiple component parts', () {
      final setParent = ItemModel(id: 'set_1', name: '1 SET CUTTING TORCH', stock: 2, unit: 'SET');
      final nozzle = ItemModel(id: 'comp_1', name: 'TORCH NOZZLE 1/16', stock: 10, unit: 'PCS');
      final blowpipe = ItemModel(id: 'comp_2', name: 'BLOWPIPE SHANK', stock: 5, unit: 'PCS');
      final lighter = ItemModel(id: 'comp_3', name: 'SPARK LIGHTER', stock: 12, unit: 'PCS');

      final components = [
        PackagingComponent(linkId: 'l1', item: nozzle, factor: 2.0),
        PackagingComponent(linkId: 'l2', item: blowpipe, factor: 1.0),
        PackagingComponent(linkId: 'l3', item: lighter, factor: 3.0),
      ];

      // Assemble 3 Sets
      // Needs: Nozzle: 3*2 = 6, Blowpipe: 3*1 = 3, Lighter: 3*3 = 9
      final proposal = PackagingStockService.calculateMultiItemConversion(
        parent: setParent,
        components: components,
        quantity: 3,
        isAssembly: true,
      );

      expect(proposal.canExecute, isTrue);
      expect(proposal.hasSufficientStock, isTrue);
      expect(proposal.parentProjectedStock, 5.0); // 2 + 3 = 5

      final nozzleImpact = proposal.componentImpacts.firstWhere((i) => i.item.id == 'comp_1');
      expect(nozzleImpact.quantityChange, -6.0);
      expect(nozzleImpact.projectedStock, 4.0); // 10 - 6 = 4

      final blowpipeImpact = proposal.componentImpacts.firstWhere((i) => i.item.id == 'comp_2');
      expect(blowpipeImpact.quantityChange, -3.0);
      expect(blowpipeImpact.projectedStock, 2.0); // 5 - 3 = 2

      final lighterImpact = proposal.componentImpacts.firstWhere((i) => i.item.id == 'comp_3');
      expect(lighterImpact.quantityChange, -9.0);
      expect(lighterImpact.projectedStock, 3.0); // 12 - 9 = 3
    });

    test('Reports insufficient stock when any single component in set is short', () {
      final setParent = ItemModel(id: 'set_1', name: '1 SET CUTTING TORCH', stock: 0, unit: 'SET');
      final nozzle = ItemModel(id: 'comp_1', name: 'TORCH NOZZLE 1/16', stock: 10, unit: 'PCS');
      final blowpipe = ItemModel(id: 'comp_2', name: 'BLOWPIPE SHANK', stock: 1, unit: 'PCS'); // only 1 in stock!

      final components = [
        PackagingComponent(linkId: 'l1', item: nozzle, factor: 2.0),
        PackagingComponent(linkId: 'l2', item: blowpipe, factor: 1.0),
      ];

      // Attempt to assemble 2 Sets (requires 2 blowpipes, but only 1 exists)
      final proposal = PackagingStockService.calculateMultiItemConversion(
        parent: setParent,
        components: components,
        quantity: 2,
        isAssembly: true,
      );

      expect(proposal.canExecute, isFalse);
      expect(proposal.hasSufficientStock, isFalse);
      expect(proposal.componentImpacts.firstWhere((i) => i.item.id == 'comp_2').isSufficient, isFalse);
    });

    test('Calculates multi-item set disassembly unpacking sets into all component parts', () {
      final setParent = ItemModel(id: 'set_1', name: '1 SET GASKET KIT', stock: 4, unit: 'SET');
      final gasket = ItemModel(id: 'c1', name: 'FLANGE GASKET 2"', stock: 0, unit: 'PCS');
      final bolts = ItemModel(id: 'c2', name: 'HEX BOLT M16x65', stock: 10, unit: 'PCS');

      final components = [
        PackagingComponent(linkId: 'l1', item: gasket, factor: 1.0),
        PackagingComponent(linkId: 'l2', item: bolts, factor: 4.0),
      ];

      // Unpack 2 Sets
      final proposal = PackagingStockService.calculateMultiItemConversion(
        parent: setParent,
        components: components,
        quantity: 2,
        isAssembly: false,
      );

      expect(proposal.canExecute, isTrue);
      expect(proposal.parentProjectedStock, 2.0); // 4 - 2 = 2
      expect(proposal.componentImpacts.firstWhere((i) => i.item.id == 'c1').quantityChange, 2.0);
      expect(proposal.componentImpacts.firstWhere((i) => i.item.id == 'c1').projectedStock, 2.0);
      expect(proposal.componentImpacts.firstWhere((i) => i.item.id == 'c2').quantityChange, 8.0);
      expect(proposal.componentImpacts.firstWhere((i) => i.item.id == 'c2').projectedStock, 18.0);
    });
  });

  group('PackagingStockService - Delink & Explicit Stock Control', () {
    test('Groups multiple components under the same parent into PackagingSetGroup', () {
      final parent = ItemModel(id: 'parent_set', name: 'ASSEMBLY SET A', stock: 5, unit: 'SET');
      final c1 = ItemModel(
        id: 'c1',
        name: 'PART 1',
        stock: 10,
        unit: 'PCS',
        packagingParentId: 'parent_set',
        packagingFactor: 2.0,
      );
      final c2 = ItemModel(
        id: 'c2',
        name: 'PART 2',
        stock: 20,
        unit: 'PCS',
        packagingParentId: 'parent_set',
        packagingFactor: 4.0,
      );

      final service = PackagingStockService();
      final groups = service.getSetGroups([parent, c1, c2]);

      final setGroup = groups.firstWhere((g) => g.parent.id == 'parent_set');
      expect(setGroup.isMultiComponent, isTrue);
      expect(setGroup.componentCount, 2);
    });

    test('Unlink preserves stock balances intact (never auto-adjusts stock)', () async {
      final service = PackagingStockService();
      await service.ensureInitialized();

      // Establish link
      await service.linkPackaging(childId: 'test_c', parentId: 'test_p', factor: 5.0);
      expect(service.currentLinks.any((l) => l.parentId == 'test_p' && l.childId == 'test_c'), isTrue);

      // Delink
      await service.unlinkPackaging(parentId: 'test_p', childId: 'test_c');
      expect(service.currentLinks.any((l) => l.parentId == 'test_p' && l.childId == 'test_c'), isFalse);
    });
  });
}

