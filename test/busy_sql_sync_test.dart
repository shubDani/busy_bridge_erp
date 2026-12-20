import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/busy_sql_sync_service.dart';
import 'package:busy_bridge_erp/services/windows_startup_service.dart';

void main() {
  group('BusySqlSyncService Real-Time Business Rules', () {
    late List<ItemModel> initialCatalog;
    late List<StockLogModel> initialLogs;

    setUp(() {
      initialCatalog = [
        ItemModel(
          id: 'item_101',
          name: '6205 BEARING "NBC"',
          alias: '6205 NBC',
          group: 'Bearings',
          stock: 100.0,
          unit: 'PCS',
        ),
        ItemModel(
          id: 'item_102',
          name: '1/2" FCS BALL VALVE GM',
          alias: 'BV-1/2-GM',
          group: 'G.M. Valves',
          stock: 50.0,
          unit: 'PCS',
        ),
      ];
      initialLogs = [];
    });

    test('RULE 1: Delivery Challan (Material Issue VchType=11) deducts stock immediately with party name', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '1001',
          'vch_type': 11, // Material Issue / Delivery Challan in BUSY
          'vch_no': '50',
          'party_name': 'M/S Shree Ram Mills',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 10.0,
          'rate': 160.0,
          'vch_date': '2026-10-15T11:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.challansProcessed, 1);
      expect(updatedItems.length, 1);
      // Stock deducted from 100 to 90
      expect(updatedItems.first.stock, 90.0);

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, -10.0);
      expect(log.balance, 90.0);
      expect(log.partyName, 'M/S Shree Ram Mills');
      expect(log.voucherType, 'Challan');
      expect(log.voucherNo, '50');
      expect(log.affectsStock, isTrue);
      expect(log.rate, 160);
    });

    test('A later BUSY voucher edit updates the logged transaction rate', () {
      final previousLog = StockLogModel(
        id: 'busy_7100_B101',
        itemId: initialCatalog.first.id,
        itemName: initialCatalog.first.name,
        action: 'Challan #CH-7100 to Test Buyer',
        change: -4,
        balance: 96,
        timestamp: DateTime(2026, 10, 16, 10),
        partyName: 'Test Buyer',
        voucherType: 'Challan',
        voucherNo: 'CH-7100',
        rate: 0,
      );
      final updatedLogs = <StockLogModel>[];
      final updatedItems = <ItemModel>[];

      BusySqlSyncService.processRawBusyData(
        rawMasters: const [],
        rawVouchers: [
          {
            'vch_code': '7100',
            'vch_type': 11,
            'vch_no': 'CH-7100',
            'party_name': 'Test Buyer',
            'item_name': initialCatalog.first.name,
            'busy_item_code': 'B101',
            'qty': 4,
            'rate': 32.5,
            'vch_date': '2026-10-16T10:00:00',
          },
        ],
        currentCatalog: [initialCatalog.first.copyWith(stock: 96)],
        currentLogs: [previousLog],
        onItemAdded: (_) {},
        onItemUpdated: updatedItems.add,
        onLogAdded: updatedLogs.add,
      );

      expect(updatedItems, hasLength(1));
      expect(updatedItems.single.stock, 96);
      expect(updatedLogs, hasLength(1));
      expect(updatedLogs.single.rate, 32.5);
    });

    test(
      'Single-row BUSY SQL JSON object is retained and a challan updates stock',
      () {
        final rows = BusySqlSyncService.normalizeSqlRows({
          'vch_code': '7001',
          'vch_type': 11,
          'vch_no': 'CH-7001',
          'party_name': 'Test Buyer',
          'item_name': initialCatalog.first.name,
          'busy_item_code': 'B101',
          'qty': 6.0,
          'rate': 150.0,
          'vch_date': '2026-10-16T10:00:00',
        });
        final updates = <ItemModel>[];
        final logs = <StockLogModel>[];
        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: const [],
          rawVouchers: rows,
          currentCatalog: initialCatalog,
          currentLogs: const [],
          onItemAdded: (_) {},
          onItemUpdated: updates.add,
          onLogAdded: logs.add,
        );

        expect(rows, hasLength(1));
        expect(result.challansProcessed, 1);
        expect(updates.single.stock, 94);
        expect(logs.single.partyName, 'Test Buyer');
        expect(
          BusySqlSyncService.normalizeSqlRows([
            {'busy_code': '101'},
          ]),
          hasLength(1),
        );
        expect(BusySqlSyncService.normalizeSqlRows(null), isEmpty);
      },
    );

    test('Repeated item lines in a challan aggregate and reconcile the existing ledger entry', () {
      final oldLog = StockLogModel(
        id: 'busy_7002_B101',
        itemId: 'item_101',
        itemName: initialCatalog.first.name,
        action: 'Challan #CH-7002 to Test Buyer',
        change: -4,
        balance: 96,
        timestamp: DateTime(2026, 10, 16),
        partyName: 'Test Buyer',
        voucherType: 'Challan',
        voucherNo: 'CH-7002',
      );
      final appAdjustment = StockLogModel(
        id: 'app_adjustment_7002',
        itemId: initialCatalog.first.id,
        itemName: initialCatalog.first.name,
        action: 'Staff damage adjustment',
        change: -2,
        balance: 94,
        timestamp: DateTime(2026, 10, 16),
      );
      final updates = <ItemModel>[];
      final logs = <StockLogModel>[];
      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: const [],
        rawVouchers: [
          {
            'vch_code': '7002',
            'vch_type': 11,
            'vch_no': 'CH-7002',
            'party_name': 'Test Buyer',
            'item_name': initialCatalog.first.name,
            'busy_item_code': 'B101',
            'qty': 3.0,
            'rate': 150.0,
            'vch_date': '2026-10-16T10:00:00',
          },
          {
            'vch_code': '7002',
            'vch_type': 11,
            'vch_no': 'CH-7002',
            'party_name': 'Test Buyer',
            'item_name': initialCatalog.first.name,
            'busy_item_code': 'B101',
            'qty': 4.0,
            'rate': 150.0,
            'vch_date': '2026-10-16T10:00:00',
          },
        ],
        currentCatalog: [initialCatalog.first.copyWith(stock: 96)],
        currentLogs: [oldLog, appAdjustment],
        onItemAdded: (_) {},
        onItemUpdated: updates.add,
        onLogAdded: logs.add,
      );

      expect(result.challansProcessed, 1);
      expect(updates.single.stock, 93);
      expect(logs.single.id, oldLog.id);
      expect(logs.single.change, -7);
    });

    test(
      'RULE 2: Converted Invoice from Challans DOES NOT deduct stock twice',
      () {
        // Step A: First issue Challan #50, #90, #101 (Total 10 + 20 + 15 = 45 PCS)
        final logsWithChallans = [
          StockLogModel(
            id: 'log_c50',
            itemId: 'item_101',
            itemName: '6205 BEARING "NBC"',
            action: 'Challan #50 to Shree Ram Mills',
            change: -10.0,
            balance: 90.0,
            timestamp: DateTime(2026, 10, 10),
            partyName: 'M/S Shree Ram Mills',
            voucherType: 'Challan',
            voucherNo: '50',
            affectsStock: true,
          ),
        ];

        // Item stock is already at 90.0
        final catalogAfterChallan = [
          initialCatalog.first.copyWith(stock: 90.0),
        ];

        final List<ItemModel> updatedItems = [];
        final List<StockLogModel> generatedLogs = [];

        // Step B: Later, Tax Invoice INV-550 is made referencing Challan #50
        final rawVouchers = [
          {
            'vch_code': '2001',
            'vch_type': 1, // Sales Invoice
            'vch_no': 'INV-550',
            'party_name': 'M/S Shree Ram Mills',
            'item_name': '6205 BEARING "NBC"',
            'busy_item_code': 'B101',
            'qty': 10.0,
            'rate': 160.0,
            'ref_challan_no': '50', // Reference to previous challan!
            'affects_stock': 0, // BUSY flags: does not affect stock
            'vch_date': '2026-10-15T15:00:00',
          },
        ];

        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: [],
          rawVouchers: rawVouchers,
          currentCatalog: catalogAfterChallan,
          currentLogs: logsWithChallans,
          onItemAdded: (_) {},
          onItemUpdated: (item) => updatedItems.add(item),
          onLogAdded: (log) => generatedLogs.add(log),
        );

        expect(result.success, isTrue);
        expect(result.doubleDeductionsPrevented, 1);
        // Item stock was NOT deducted again; remains 90.0
        expect(updatedItems.isEmpty, isTrue);

        // Audit log was created with 0 change and conversion reference
        expect(generatedLogs.length, 1);
        final log = generatedLogs.first;
        expect(log.change, 0.0);
        expect(log.balance, 90.0);
        expect(log.affectsStock, isFalse);
        expect(log.refChallanNos, '50');
        expect(log.action, contains('Billed from Challan #50'));
      },
    );

    test('RULE 3: Standalone Direct Sales Invoice (no challan) deducts stock normally', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '3001',
          'vch_type': 1, // Sales Invoice
          'vch_no': 'INV-102',
          'party_name': 'Apex Power Ltd',
          'item_name': '1/2" FCS BALL VALVE GM',
          'busy_item_code': 'B102',
          'qty': 5.0,
          'rate': 185.0,
          'ref_challan_no': '', // Direct Sale!
          'affects_stock': 1,
          'vch_date': '2026-10-15T12:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.doubleDeductionsPrevented, 0);
      expect(updatedItems.length, 1);
      expect(updatedItems.first.stock, 45.0); // 50 - 5 = 45

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, -5.0);
      expect(log.balance, 45.0);
      expect(log.partyName, 'Apex Power Ltd');
      expect(log.affectsStock, isTrue);
      expect(log.rate, 185);
    });

    test('RULE 4: Purchase Inward adds stock and saves Supplier Memory for PO making', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '4001',
          'vch_type': 2, // Purchase Bill
          'vch_no': 'NB/2026/894',
          'party_name': 'M/S National Bearing Corp',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 50.0,
          'rate': 145.0,
          'vch_date': '2026-10-15T10:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.purchasesProcessed, 1);
      expect(updatedItems.length, 1);

      final item = updatedItems.first;
      // Stock increased from 100 to 150
      expect(item.stock, 150.0);
      // Supplier memory is saved!
      expect(item.lastSupplier, 'M/S National Bearing Corp');
      expect(item.lastPurchaseRate, 145.0);
      expect(item.lastPurchaseInvoice, 'NB/2026/894');
      expect(item.lastPurchaseDate, '15-10-2026');

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, 50.0);
      expect(log.balance, 150.0);
      expect(log.partyName, 'M/S National Bearing Corp');
      expect(log.voucherType, 'Purchase');
      expect(log.rate, 145);
    });

    test(
      'RULE 5: Newly created items in Master1 are auto-discovered into catalog',
      () {
        final List<ItemModel> newItems = [];

        final rawMasters = [
          {
            'busy_code': '9999',
            'item_name': '3" SS FLANGED BALL VALVE 150#',
            'alias': 'BV-3-SS-FLG',
            'parent_group': 'S.S. Valves',
            'unit': 'PCS',
            'opening_stock': 12.0,
          },
        ];

        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: rawMasters,
          rawVouchers: [],
          currentCatalog: initialCatalog,
          currentLogs: initialLogs,
          onItemAdded: (item) => newItems.add(item),
          onItemUpdated: (_) {},
          onLogAdded: (_) {},
        );

        expect(result.success, isTrue);
        expect(result.newItemsCount, 1);
        expect(newItems.length, 1);

        final created = newItems.first;
        expect(created.name, '3" SS FLANGED BALL VALVE 150#');
        expect(created.alias, 'BV-3-SS-FLG');
        expect(created.group, 'S.S. Valves');
        expect(created.stock, 12.0);
        expect(created.unit, 'PCS');
      },
    );

    test('RULE 6: Multiple days hold challans (#50, #90, #101) combined into 1 invoice prevents double deduction', () {
      // Step A: Challans issued across multiple different days and held unbilled
      // Day 1: Challan #50 (10 pcs)
      // Day 5: Challan #90 (20 pcs)
      // Day 12: Challan #101 (15 pcs)
      // Total issued = 45 pcs. Initial stock was 100 pcs -> remaining stock is 55 pcs.
      final historicalLogs = [
        StockLogModel(
          id: 'log_c50',
          itemId: 'item_101',
          itemName: '6205 BEARING "NBC"',
          action: 'Challan #50 to Shree Ram Mills',
          change: -10.0,
          balance: 90.0,
          timestamp: DateTime(2026, 10, 1),
          partyName: 'M/S Shree Ram Mills',
          voucherType: 'Challan',
          voucherNo: '50',
          affectsStock: true,
        ),
        StockLogModel(
          id: 'log_c90',
          itemId: 'item_101',
          itemName: '6205 BEARING "NBC"',
          action: 'Challan #90 to Shree Ram Mills',
          change: -20.0,
          balance: 70.0,
          timestamp: DateTime(2026, 10, 5),
          partyName: 'M/S Shree Ram Mills',
          voucherType: 'Challan',
          voucherNo: '90',
          affectsStock: true,
        ),
        StockLogModel(
          id: 'log_c101',
          itemId: 'item_101',
          itemName: '6205 BEARING "NBC"',
          action: 'Challan #101 to Shree Ram Mills',
          change: -15.0,
          balance: 55.0,
          timestamp: DateTime(2026, 10, 12),
          partyName: 'M/S Shree Ram Mills',
          voucherType: 'Challan',
          voucherNo: '101',
          affectsStock: true,
        ),
      ];

      final catalogAfterChallans = [initialCatalog.first.copyWith(stock: 55.0)];

      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      // Step B: On Day 15, single tax invoice INV-880 is created combining all 3 challans
      final rawVouchers = [
        {
          'vch_code': '5001',
          'vch_type': 1, // Sales Invoice
          'vch_no': 'INV-880',
          'party_name': 'M/S Shree Ram Mills',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 45.0, // Combined quantity
          'rate': 160.0,
          'ref_challan_no':
              '50, 90, 101', // Multi-challan reference across multiple days
          'affects_stock': 0, // BUSY flags: stock already deducted at challan
          'vch_date': '2026-10-15T16:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: catalogAfterChallans,
        currentLogs: historicalLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.doubleDeductionsPrevented, 1);
      // Item stock was NOT deducted again; remains 55.0
      expect(updatedItems.isEmpty, isTrue);

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, 0.0);
      expect(log.balance, 55.0);
      expect(log.affectsStock, isFalse);
      expect(log.refChallanNos, '50, 90, 101');
      expect(log.action, contains('Billed from Challan #50, #90, #101'));
      expect(log.partyName, 'M/S Shree Ram Mills');
    });

    test('RULE 7: Sales Return (Credit Note VchType=3) adds stock inward and logs customer party name', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '6001',
          'vch_type': 3, // Sales Return
          'vch_no': 'SR-12',
          'party_name': 'M/S Shree Ram Mills',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 5.0,
          'rate': 160.0,
          'vch_date': '2026-10-15T16:30:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.salesReturnsProcessed, 1);
      expect(updatedItems.length, 1);
      // Stock increased from 100 to 105
      expect(updatedItems.first.stock, 105.0);

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, 5.0);
      expect(log.balance, 105.0);
      expect(log.partyName, 'M/S Shree Ram Mills');
      expect(log.voucherType, 'Sales Return');
      expect(log.voucherNo, 'SR-12');
      expect(log.affectsStock, isTrue);
    });

    test('RULE 8: Purchase Return (Debit Note VchType=4) deducts stock outward and logs vendor party name', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '7001',
          'vch_type': 4, // Purchase Return
          'vch_no': 'PR-08',
          'party_name': 'M/S National Bearing Corp',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 8.0,
          'rate': 145.0,
          'vch_date': '2026-10-15T17:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.purchaseReturnsProcessed, 1);
      expect(updatedItems.length, 1);
      // Stock decreased from 100 to 92
      expect(updatedItems.first.stock, 92.0);

      expect(generatedLogs.length, 1);
      final log = generatedLogs.first;
      expect(log.change, -8.0);
      expect(log.balance, 92.0);
      expect(log.partyName, 'M/S National Bearing Corp');
      expect(log.voucherType, 'Purchase Return');
      expect(log.voucherNo, 'PR-08');
      expect(log.affectsStock, isTrue);
    });

    test('RULE 9: New item auto-discovery captures MRP, Sale Price, and Pur Price (Landed Cost: Bill Rate + Transport)', () {
      final List<ItemModel> newItems = [];

      final rawMasters = [
        {
          'busy_code': '8888',
          'item_name': '2" SS 304 BALL VALVE 150# FLANGED',
          'alias': 'BV-2-SS304-FLG',
          'parent_group': 'S.S. Valves',
          'unit': 'PCS',
          'opening_stock': 25.0,
          'mrp': 1850.0,
          'hsn_code': '84818090',
          'hsn_code_available': true,
          'sale_price': 1450.0,
          'pur_price': 1180.0, // Bill Rate + Transport Cost
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: rawMasters,
        rawVouchers: [],
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (item) => newItems.add(item),
        onItemUpdated: (_) {},
        onLogAdded: (_) {},
      );

      expect(result.success, isTrue);
      expect(result.newItemsCount, 1);
      expect(newItems.length, 1);

      final item = newItems.first;
      expect(item.name, '2" SS 304 BALL VALVE 150# FLANGED');
      expect(item.mrp, '1850');
      expect(item.hsnCode, '84818090');
      expect(item.salePrice, 1450.0);
      expect(item.purchasePrice, 1180.0); // Landed cost captured!
    });

    test(
      'BUSY Master1 D2, D3, and D4 map to MRP, sale, and purchase prices',
      () {
        final addedItems = <ItemModel>[];
        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: [
            {
              'busy_code': '24277',
              'item_name': '1.5" GI PIPE B CLASS PRAKASH SURYA',
              'alias': '',
              'parent_group': 'GI Pipes',
              'unit': 'FEET',
              'D2': 340.0,
              'D3': 105.0,
              'D4': 85.0,
            },
          ],
          rawVouchers: const [],
          currentCatalog: const [],
          currentLogs: const [],
          onItemAdded: addedItems.add,
          onItemUpdated: (_) {},
          onLogAdded: (_) {},
        );

        expect(result.success, isTrue);
        expect(addedItems, hasLength(1));
        expect(addedItems.single.mrp, '340');
        expect(addedItems.single.salePrice, 105.0);
        expect(addedItems.single.purchasePrice, 85.0);
      },
    );

    test('RULE 10: Daily check detects updated pricing in BUSY Master1 and skips if unchanged', () {
      final List<ItemModel> updatedItems = [];

      // Existing item currently has salePrice = 180, purchasePrice = 140, mrp = '220'
      final catalog = [
        ItemModel(
          id: 'item_101',
          name: '6205 BEARING "NBC"',
          alias: '6205 NBC',
          group: 'Bearings',
          stock: 100.0,
          unit: 'PCS',
          salePrice: 180.0,
          purchasePrice: 140.0,
          mrp: '220',
        ),
      ];

      // Scenario A: Supplier cost increased (transport increased), so Pur Price became 155, Sale Price became 195, MRP became 250
      final rawMastersUpdated = [
        {
          'busy_code': 'B101',
          'item_name': '6205 BEARING "NBC"',
          'alias': '6205 NBC',
          'parent_group': 'Bearings',
          'unit': 'PCS',
          'opening_stock': 100.0,
          'mrp': 250.0, // Changed
          'hsn_code': '84821011',
          'hsn_code_available': true,
          'sale_price': 195.0, // Changed
          'pur_price': 155.0, // Changed: Bill rate + new transport
        },
      ];

      final resultA = BusySqlSyncService.processRawBusyData(
        rawMasters: rawMastersUpdated,
        rawVouchers: [],
        currentCatalog: catalog,
        currentLogs: [],
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (_) {},
      );

      expect(resultA.success, isTrue);
      expect(resultA.pricesUpdatedCount, 1);
      expect(updatedItems.length, 1);
      final updated = updatedItems.first;
      expect(updated.salePrice, 195.0);
      expect(updated.purchasePrice, 155.0);
      expect(updated.mrp, '250');
      expect(updated.hsnCode, '84821011');

      // Scenario B: Next day sync runs, but prices DID NOT change in BUSY
      final List<ItemModel> unchangedUpdates = [];
      final resultB = BusySqlSyncService.processRawBusyData(
        rawMasters: rawMastersUpdated, // Same prices as updated
        rawVouchers: [],
        currentCatalog: [updated],
        currentLogs: [],
        onItemAdded: (_) {},
        onItemUpdated: (item) => unchangedUpdates.add(item),
        onLogAdded: (_) {},
      );

      expect(resultB.success, isTrue);
      // No unnecessary updates!
      expect(resultB.pricesUpdatedCount, 0);
      expect(unchangedUpdates.isEmpty, isTrue);
    });

    test(
      'Changed BUSY masters update metadata without replacing app stock',
      () {
        final updates = <ItemModel>[];
        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: [
            {
              'busy_code': 'item_101',
              'item_name': '6205 BEARING NBC',
              'alias': '6205-NBC',
              'parent_group': 'Industrial Bearings',
              'unit': 'BOX',
              'opening_stock': 10.0,
              'current_stock': 27.0,
              'mrp': 0.0,
              'sale_price': 0.0,
              'pur_price': 0.0,
            },
          ],
          rawVouchers: const [],
          currentCatalog: [
            initialCatalog.first.copyWith(
              stock: 10,
              alias: '',
              group: 'General',
              unit: 'PCS',
              mrp: '220',
              salePrice: 180,
              purchasePrice: 140,
            ),
          ],
          currentLogs: const [],
          onItemAdded: (_) {},
          onItemUpdated: updates.add,
          onLogAdded: (_) {},
        );

        expect(result.success, isTrue);
        expect(updates.last.name, '6205 BEARING NBC');
        expect(updates.last.alias, '6205-NBC');
        expect(updates.last.group, 'Industrial Bearings');
        expect(updates.last.unit, 'BOX');
        expect(updates.last.mrp, isEmpty);
        // Preserves existing pricing when raw sync pricing is 0 to prevent wipeout
        expect(updates.last.salePrice, 180);
        expect(updates.last.purchasePrice, 140);
        expect(updates.last.stock, 10);
      },
    );

    test(
      'Full BUSY sync reconciles stale stock and records the correction',
      () {
        final updates = <ItemModel>[];
        final logs = <StockLogModel>[];
        final item = initialCatalog.first.copyWith(stock: 13);
        final currentLogs = [
          StockLogModel(
            id: 'busy_1200_B101',
            itemId: item.id,
            itemName: item.name,
            action: 'Purchase #1200',
            change: 12,
            balance: 13,
            timestamp: DateTime(2026, 10, 12),
            voucherType: 'Purchase',
            rate: 1010,
          ),
        ];
        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: [
            {
              'busy_code': 'B101',
              'item_name': item.name,
              'alias': item.alias,
              'parent_group': item.group,
              'unit': item.unit,
              'current_stock': 3,
            },
          ],
          rawVouchers: const [],
          currentCatalog: [item],
          currentLogs: currentLogs,
          onItemAdded: (_) {},
          onItemUpdated: updates.add,
          onLogAdded: logs.add,
          reconcileStockFromBusy: true,
        );

        expect(result.success, isTrue);
        expect(updates.single.stock, 3);
        expect(logs.single.voucherType, 'Stock Reconciliation');
        expect(logs.single.change, -10);
        expect(logs.single.balance, 3);

        final rerunUpdates = <ItemModel>[];
        final rerunLogs = <StockLogModel>[];
        BusySqlSyncService.processRawBusyData(
          rawMasters: [
            {
              'busy_code': 'B101',
              'item_name': item.name,
              'alias': item.alias,
              'parent_group': item.group,
              'unit': item.unit,
              'current_stock': 3,
            },
          ],
          rawVouchers: const [],
          currentCatalog: [item.copyWith(stock: updates.single.stock)],
          currentLogs: [...currentLogs, ...logs],
          onItemAdded: (_) {},
          onItemUpdated: rerunUpdates.add,
          onLogAdded: rerunLogs.add,
          reconcileStockFromBusy: true,
        );
        expect(rerunUpdates, isEmpty);
        expect(rerunLogs, isEmpty);
      },
    );

    test(
      'Full BUSY stock reconciliation preserves app-only stock adjustments',
      () {
        final updates = <ItemModel>[];
        final logs = <StockLogModel>[];
        final item = initialCatalog.first.copyWith(stock: 13);
        BusySqlSyncService.processRawBusyData(
          rawMasters: [
            {
              'busy_code': 'B101',
              'item_name': item.name,
              'alias': item.alias,
              'parent_group': item.group,
              'unit': item.unit,
              'current_stock': 3,
            },
          ],
          rawVouchers: const [],
          currentCatalog: [item],
          currentLogs: [
            StockLogModel(
              id: 'app_adjustment_1',
              itemId: item.id,
              itemName: item.name,
              action: 'Manual stock adjustment',
              change: 2,
              balance: 13,
              timestamp: DateTime(2026, 10, 12),
            ),
          ],
          onItemAdded: (_) {},
          onItemUpdated: updates.add,
          onLogAdded: logs.add,
          reconcileStockFromBusy: true,
        );

        expect(updates.single.stock, 5);
        expect(logs.single.change, -8);
        expect(logs.single.balance, 5);
      },
    );

    test(
      'BUSY stock journal imports positive and negative stock movements',
      () {
        final updates = <ItemModel>[];
        final logs = <StockLogModel>[];
        final result = BusySqlSyncService.processRawBusyData(
          rawMasters: const [],
          rawVouchers: [
            {
              'vch_code': '801',
              'vch_type': 8,
              'vch_no': 'SJ-801',
              'party_name': 'Warehouse',
              'item_name': initialCatalog.first.name,
              'busy_item_code': 'B101',
              'qty': 5.0,
              'signed_qty': -5.0,
              'vch_date': '2026-10-16T10:00:00',
            },
            {
              'vch_code': '802',
              'vch_type': 8,
              'vch_no': 'SJ-802',
              'party_name': 'Warehouse',
              'item_name': initialCatalog.first.name,
              'busy_item_code': 'B101',
              'qty': 3.0,
              'signed_qty': 3.0,
              'vch_date': '2026-10-16T11:00:00',
            },
          ],
          currentCatalog: initialCatalog,
          currentLogs: const [],
          onItemAdded: (_) {},
          onItemUpdated: updates.add,
          onLogAdded: logs.add,
        );

        expect(result.stockJournalsProcessed, 2);
        expect(updates.last.stock, 98);
        expect(logs.map((log) => log.change), [-5, 3]);
        expect(
          logs.map((log) => log.voucherType),
          everyElement('Stock Journal'),
        );
      },
    );

    test('Changed BUSY vouchers replace prior ledger movements without double counting', () {
      final oldLog = StockLogModel(
        id: 'busy_600_B101',
        itemId: initialCatalog.first.id,
        itemName: initialCatalog.first.name,
        action: 'Invoice #INV-600 to Buyer (Direct Sale)',
        change: -2,
        balance: 98,
        timestamp: DateTime(2026, 10, 15, 10),
        partyName: 'Buyer',
        voucherType: 'Invoice',
        voucherNo: 'INV-600',
      );
      final updates = <ItemModel>[];
      final logs = <StockLogModel>[];
      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: const [],
        rawVouchers: [
          {
            'vch_code': '600',
            'vch_type': 1,
            'vch_no': 'INV-600',
            'party_name': 'Updated Buyer',
            'item_name': initialCatalog.first.name,
            'busy_item_code': 'B101',
            'qty': 5.0,
            'rate': 160.0,
            'vch_date': '2026-10-15T10:00:00',
          },
        ],
        currentCatalog: [initialCatalog.first.copyWith(stock: 98)],
        currentLogs: [oldLog],
        onItemAdded: (_) {},
        onItemUpdated: updates.add,
        onLogAdded: logs.add,
      );

      expect(result.invoicesProcessed, 1);
      expect(updates.single.stock, 95);
      expect(logs.single.id, oldLog.id);
      expect(logs.single.change, -5);
      expect(logs.single.partyName, 'Updated Buyer');
    });

    test('Deleted BUSY history entries stay deleted during later syncs', () {
      final deletedLogId = 'busy_601_B101';
      final deletionMarker = StockLogModel(
        id: StockLogModel.busyDeletionMarkerId(deletedLogId),
        itemId: initialCatalog.first.id,
        itemName: initialCatalog.first.name,
        action: StockLogModel.deletedBusyLogAction,
        change: 0,
        balance: 100,
        timestamp: DateTime(2026, 10, 16, 12),
        affectsStock: false,
      );
      final updates = <ItemModel>[];
      final logs = <StockLogModel>[];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: const [],
        rawVouchers: [
          {
            'vch_code': '601',
            'vch_type': 1,
            'vch_no': 'INV-601',
            'party_name': 'Buyer',
            'item_name': initialCatalog.first.name,
            'busy_item_code': 'B101',
            'qty': 2.0,
            'rate': 160.0,
            'vch_date': '2026-10-15T10:00:00',
          },
        ],
        currentCatalog: [initialCatalog.first.copyWith(stock: 100)],
        currentLogs: [deletionMarker],
        onItemAdded: (_) {},
        onItemUpdated: updates.add,
        onLogAdded: logs.add,
      );

      expect(result.invoicesProcessed, 0);
      expect(updates, isEmpty);
      expect(logs, isEmpty);
    });

    test('Full BUSY sync query reads all vouchers and current stock calculation remains read-only', () {
      final masterQuery = BusySqlSyncService.buildMasterQuery(
        includeCurrentStock: true,
      ).toUpperCase();
      final fullTranQuery = BusySqlSyncService.buildTranQuery(
        '2026-10-15 00:00:00',
        fullSync: true,
      ).toUpperCase();
      final deltaTranQuery = BusySqlSyncService.buildTranQuery(
        '2026-10-15 00:00:00',
        lastSyncVchCode: 1200,
      ).toUpperCase();

      expect(masterQuery, contains('AS CURRENT_STOCK'));
      expect(masterQuery, contains('ISNULL(M.D4, 0) AS PUR_PRICE'));
      expect(masterQuery, contains('ISNULL(M.D3, 0) AS SALE_PRICE'));
      expect(masterQuery, contains('ISNULL(M.D2, 0) AS MRP'));
      expect(
        masterQuery,
        contains(
          'ISNULL(M.D1, 0) + ISNULL(MOVEMENT.NET_CHANGE, 0) AS CURRENT_STOCK',
        ),
      );
      expect(
        RegExp(r'LEFT JOIN\s*\(\s*SELECT VCHCODE, MASTERCODE1\s+FROM TRAN3')
            .hasMatch(masterQuery),
        isTrue,
      );
      expect(masterQuery, contains('CHALLAN_REFERENCE.VCHCODE IS NULL'));
      expect(masterQuery, isNot(contains('NOT EXISTS')));
      expect(masterQuery, contains('AS HSN_CODE'));
      expect(masterQuery, contains('AS HSN_CODE_AVAILABLE'));
      expect(masterQuery, contains('FROM TRAN1 T1 WITH (NOLOCK)'));
      expect(fullTranQuery, contains('FROM TRAN1 T1 WITH (NOLOCK)'));
      expect(fullTranQuery, contains('ISNULL(T2.D2, 0) AS RATE'));
      expect(fullTranQuery, isNot(contains('GETDATE()')));
      expect(deltaTranQuery, contains('SIGNED_QTY'));
      expect(
        deltaTranQuery,
        contains('T1.VCHTYPE IN (1, 2, 3, 4, 8, 9, 10, 11)'),
      );
      expect(deltaTranQuery, contains('DATEADD(DAY, -7'));
      expect(deltaTranQuery, contains('T1.VCHCODE > 1200'));
      final initialDeltaQuery = BusySqlSyncService.buildTranQuery(
        '2026-10-15 00:00:00',
      ).toUpperCase();
      expect(initialDeltaQuery, contains('DATEADD(DAY, -7'));
      for (final query in [masterQuery, fullTranQuery]) {
        expect(query.startsWith('SELECT'), isTrue);
        expect(query.contains('WITH (NOLOCK)'), isTrue);
        expect(query.contains('INSERT '), isFalse);
        expect(query.contains('UPDATE '), isFalse);
        expect(query.contains('DELETE '), isFalse);
        expect(query.contains('DROP '), isFalse);
        expect(query.contains('ALTER '), isFalse);
        expect(query.contains('TRUNCATE '), isFalse);
        expect(query.contains('EXEC '), isFalse);
      }
    });

    test('RULE 11: Absolute Read-Only Guarantee: All queries to BUSY SQL Server are strictly SELECT with NOLOCK and contain ZERO mutation statements', () {
      final masterQ = BusySqlSyncService.buildMasterQuery().toUpperCase();
      final tranQ = BusySqlSyncService.buildTranQuery('2026-10-15 00:00:00')
          .toUpperCase();

      for (final q in [masterQ, tranQ]) {
        // Assert starts with SELECT
        expect(q.startsWith('SELECT'), isTrue);

        // Assert WITH (NOLOCK) is applied on tables to guarantee zero locks and zero lag
        expect(q.contains('WITH (NOLOCK)'), isTrue);

        // Assert ZERO mutation commands targeting BUSY database
        expect(q.contains('INSERT '), isFalse);
        expect(q.contains('UPDATE '), isFalse);
        expect(q.contains('DELETE '), isFalse);
        expect(q.contains('DROP '), isFalse);
        expect(q.contains('ALTER '), isFalse);
        expect(q.contains('TRUNCATE '), isFalse);
        expect(q.contains('EXEC '), isFalse);
      }
    });

    test('RULE 12: Live BUSY 21 VchType schema: VchType=9 (Sale Invoice) and VchType=10 (Purchase Return) process accurately', () {
      final List<ItemModel> updatedItems = [];
      final List<StockLogModel> generatedLogs = [];

      final rawVouchers = [
        {
          'vch_code': '5001',
          'vch_type': 9, // Sales Invoice in BUSY 21
          'vch_no': '43185',
          'party_name': 'ALPHA TEXTILES PRIVATE LIMITED',
          'item_name': '6205 BEARING "NBC"',
          'busy_item_code': 'B101',
          'qty': 4.0,
          'rate': 190.0,
          'ref_challan_no': '',
          'affects_stock': 1,
          'vch_date': '2026-10-15T10:00:00',
        },
        {
          'vch_code': '5002',
          'vch_type': 10, // Purchase Return in BUSY 21
          'vch_no': 'PR/2',
          'party_name': 'BETA PACKAGING PVT LTD',
          'item_name': '1/2" FCS BALL VALVE GM',
          'busy_item_code': 'B102',
          'qty': 2.0,
          'rate': 180.0,
          'vch_date': '2026-10-15T11:00:00',
        },
      ];

      final result = BusySqlSyncService.processRawBusyData(
        rawMasters: [],
        rawVouchers: rawVouchers,
        currentCatalog: initialCatalog,
        currentLogs: initialLogs,
        onItemAdded: (_) {},
        onItemUpdated: (item) => updatedItems.add(item),
        onLogAdded: (log) => generatedLogs.add(log),
      );

      expect(result.success, isTrue);
      expect(result.invoicesProcessed, 1);
      expect(result.purchaseReturnsProcessed, 1);
      expect(updatedItems.length, 2);

      // Bearing was 100, sold 4 via VchType=11 -> 96
      final bearing = updatedItems.firstWhere(
        (it) => it.name == '6205 BEARING "NBC"',
      );
      expect(bearing.stock, 96.0);

      // Valve was 50, returned 2 via VchType=10 -> 48
      final valve = updatedItems.firstWhere(
        (it) => it.name == '1/2" FCS BALL VALVE GM',
      );
      expect(valve.stock, 48.0);
    });

    test('RULE 13: autoDetectLanConfig reads local BUSY Server.Txt settings or returns null gracefully', () {
      final detected = BusySqlSyncService.autoDetectLanConfig();
      // On this machine with C:\BusyWin\SYSTEM\Server.Txt present, it will auto-detect
      if (detected != null) {
        expect(detected.server, isNotEmpty);
        expect(detected.username, isNotEmpty);
        expect(detected.database, contains('BusyComp'));
      }
    });

    test('RULE 14: Background sync timer controls and Windows autoStartWithWindows configuration serialize correctly', () async {
      final service = BusySqlSyncService();

      final cfg = BusySqlConfig(
        server: r'SERVER\SQL2017',
        database: 'BusyComp0001_db12026',
        authType: 'sql',
        username: 'SA',
        password: 'sample_password',
        syncIntervalSeconds: 30,
        isAutoSyncEnabled: true,
        autoStartWithWindows: true,
      );

      final map = cfg.toMap();
      expect(map['autoStartWithWindows'], isTrue);
      expect(map['syncIntervalSeconds'], 30);
      expect(map['isAutoSyncEnabled'], isTrue);
      expect(map['lastSyncVchCode'], isNull);

      final deserialized = BusySqlConfig.fromMap(map);
      expect(deserialized.autoStartWithWindows, isTrue);
      expect(deserialized.syncIntervalSeconds, 30);
      expect(deserialized.isAutoSyncEnabled, isTrue);
      expect(
        BusySqlConfig.fromMap({...map, 'lastSyncVchCode': '14475'})
            .lastSyncVchCode,
        14475,
      );

      // Verify timer controls
      service.startPeriodicSync();
      expect(service.isPeriodicSyncActive, isTrue);
      expect(service.nextSyncTimeNotifier.value, isNotNull);

      service.stopPeriodicSync();
      expect(service.isPeriodicSyncActive, isFalse);
      expect(service.nextSyncTimeNotifier.value, isNull);

      // Verify Windows startup service safe call
      final isEnabled = await WindowsStartupService.isAutoStartEnabled();
      expect(isEnabled, isA<bool>());
    });
  });
}
