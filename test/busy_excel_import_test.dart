import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/excel_service.dart';

void main() {
  group('Busy Excel & CSV Import Tests', () {
    test('Parses Busy Stock Status export with Closing Qty and Item Aliases', () {
      final rows = [
        ['ACME INDUSTRIAL TRADERS'],
        ['Stock Status Report (Closing Balances) as on 15-Oct-2026'],
        ['Item Name', 'Alias', 'Group', 'Op. Qty', 'In. Qty', 'Out. Qty', 'Closing Qty', 'Unit'],
        ['M.S. SEAMLESS PIPE 50MM', 'MSP-50', 'PIPES', '10', '50', '20', '40.00', 'MTRS'],
        ['IBR BALL VALVE 1 INCH CL-150', 'BV-150-1', 'VALVES', '0', '30', '5', '25', 'NOS'],
        ['STAINLESS STEEL FLANGE 2 INCH', 'FLG-SS-2', 'FLANGES', '5', '10', '15', '0.00', 'PCS'],
        ['Total:', '', '', '15', '90', '40', '65.00', ''],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);

      expect(items.length, 3); // 'Total:' row must be ignored!

      expect(items[0]['name'], 'M.S. SEAMLESS PIPE 50MM');
      expect(items[0]['alias'], 'MSP-50');
      expect(items[0]['group'], 'PIPES');
      expect(items[0]['unit'], 'MTR');
      expect(items[0]['stock'], '40');

      expect(items[1]['name'], 'IBR BALL VALVE 1 INCH CL-150');
      expect(items[1]['alias'], 'BV-150-1');
      expect(items[1]['group'], 'VALVES');
      expect(items[1]['unit'], 'PCS');
      expect(items[1]['stock'], '25');

      expect(items[2]['name'], 'STAINLESS STEEL FLANGE 2 INCH');
      expect(items[2]['stock'], '0');
    });

    test('Parses Busy Item Master export with Opening Stock when Closing Stock is absent', () {
      final rows = [
        ['Particulars', 'Print Name', 'Category', 'Opening Stock', 'UOM'],
        ['GI UNION 25MM UNIK', 'GIU-25', 'GI FITTINGS', '150.5', 'PCS'],
        ['HEX NIPPLE 1/2 INCH', 'HN-12', 'HARDWARE', '500', 'PCS'],
        ['Grand Total', '', '', '650.5', ''],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);

      expect(items.length, 2);
      expect(items[0]['name'], 'GI UNION 25MM UNIK');
      expect(items[0]['alias'], 'GIU-25');
      expect(items[0]['group'], 'GI FITTINGS');
      expect(items[0]['stock'], '150.5');
      expect(items[0]['unit'], 'PCS');

      expect(items[1]['name'], 'HEX NIPPLE 1/2 INCH');
      expect(items[1]['stock'], '500');
    });

    test('Handles formatted numeric stock: commas, decimals, negative quantities', () {
      final rows = [
        ['Item Name', 'Current Stock', 'Unit'],
        ['ITEM A', '1,250.75', 'KGS'],
        ['ITEM B (Negative in brackets)', '(15.00)', 'PCS'],
        ['ITEM C (Negative with minus)', '-5', 'PCS'],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);
      expect(items.length, 3);
      expect(items[0]['stock'], '1250.75');
      expect(items[1]['stock'], '-15');
      expect(items[2]['stock'], '-5');
    });

    test('Parses CSV bytes exported from Busy or other spreadsheet tools', () {
      const csvData = '''
"Item Name","Alias","Group","Closing Bal.","Unit"
"FORGED ELBOW 90 DEG 1 INCH 3000#","FE-90-1","FORGED FITTINGS","120","PCS"
"BUTTWELD TEE EQUAL 4 INCH","BWT-4","PIPE FITTINGS","18.5","NOS"
"Total","","","138.5",""
''';

      final bytes = Uint8List.fromList(utf8.encode(csvData));
      final items = ExcelService.parseBytesForTesting(bytes);

      expect(items.length, 2);
      expect(items[0]['name'], 'FORGED ELBOW 90 DEG 1 INCH 3000#');
      expect(items[0]['alias'], 'FE-90-1');
      expect(items[0]['stock'], '120');

      expect(items[1]['name'], 'BUTTWELD TEE EQUAL 4 INCH');
      expect(items[1]['stock'], '18.5');
      expect(items[1]['unit'], 'PCS');
    });

    test('Round-trip exportToExcel and parseBytes', () async {
      final sampleItems = [
        ItemModel(
          id: '1',
          name: 'SPIRAL WOUND GASKET 3 INCH 150#',
          alias: 'SWG-3-150',
          group: 'GASKETS',
          stock: 45.0,
          length: '',
          codeType: 'AA',
          secret: '',
          unit: 'PCS',
          mrp: '180',
          format: 'QR',
        ),
      ];

      final excelBytes = await ExcelService.exportToExcel(sampleItems);
      expect(excelBytes, isNotNull);

      final parsed = ExcelService.parseBytesForTesting(excelBytes!);
      expect(parsed.isNotEmpty, isTrue);
      expect(parsed[0]['name'], 'SPIRAL WOUND GASKET 3 INCH 150#');
      expect(parsed[0]['alias'], 'SWG-3-150');
      expect(parsed[0]['group'], 'GASKETS');
      expect(parsed[0]['stock'], '45');
      expect(parsed[0]['unit'], 'PCS');
    });

    test('Parses exact user Busy Stock Status export format seamlessly', () {
      const busyRawCsv = '''
ACME INDUSTRIAL TRADERS,,,
"123 INDUSTRIAL PARK, SECTOR 1",,,
"MUMBAI (MAHARASHTRA), 400001",,,
Stock Status,,,
As On : 15-10-2026,,,
All Items,,All MC,
,,,
Item Details,Parent Group,Qty.,Unit
""" National"" Bottom with sinthered artos",Stenter  Related,230,pcs
"""Gunati"" PIN BAR ARTOS 72*9.5MM L/R",PIN BAR,300,pcs
"""GUNATIT"" PIN BAR HARISH 72*9.5MM L/R",PIN BAR,2050,pcs
"""NALSON"" PIN BAR ARTOS 72*9MM L/R",PIN BAR,-200,pcs
"0.5"" BALL VALVE (A216GR.WCB) 800# BSP&SW",VA Valve,0,Pcs.
"1"" CS Gate valve ""Valtech"" F/E",Valtech,13,pcs
"1"" CS GATE VALVE UTAM MAKE F/E",VA Valve,11,pcs
,,,
,Total,964258.35,
''';

      final bytes = Uint8List.fromList(utf8.encode(busyRawCsv));
      final items = ExcelService.parseBytesForTesting(bytes);

      expect(items.length, 7);

      expect(items[0]['name'], '" National" Bottom with sinthered artos');
      expect(items[0]['group'], 'Stenter  Related');
      expect(items[0]['stock'], '230');
      expect(items[0]['unit'], 'PCS');

      expect(items[1]['name'], '"Gunati" PIN BAR ARTOS 72*9.5MM L/R');
      expect(items[1]['group'], 'PIN BAR');
      expect(items[1]['stock'], '300');
      expect(items[1]['unit'], 'PCS');

      expect(items[2]['name'], '"GUNATIT" PIN BAR HARISH 72*9.5MM L/R');
      expect(items[2]['stock'], '2050');

      expect(items[3]['name'], '"NALSON" PIN BAR ARTOS 72*9MM L/R');
      expect(items[3]['stock'], '-200');

      expect(items[4]['name'], '0.5" BALL VALVE (A216GR.WCB) 800# BSP&SW');
      expect(items[4]['group'], 'VA Valve');
      expect(items[4]['stock'], '0');
      expect(items[4]['unit'], 'PCS');

      expect(items[5]['name'], '1" CS Gate valve "Valtech" F/E');
      expect(items[5]['group'], 'Valtech');
      expect(items[5]['stock'], '13');
      expect(items[5]['unit'], 'PCS');

      expect(items[6]['name'], '1" CS GATE VALVE UTAM MAKE F/E');
      expect(items[6]['group'], 'VA Valve');
      expect(items[6]['stock'], '11');
      expect(items[6]['unit'], 'PCS');
    });

    test('Parses Busy Detailed Stock Status with Cl. Qty (Closing Quantity)', () {
      final rows = [
        ['ACME INDUSTRIAL TRADERS', '', '', '', '', '', '', ''],
        ['Stock Status', '', '', '', '', '', '', ''],
        ['From 1-4-2026 to 15-10-2026', '', '', '', '', '', '', ''],
        ['All Items', '', '', '', 'All MC', '', '', ''],
        ['Item Details', 'Unit', 'Op. Qty', 'Purc.', 'Qty. In(Others)', 'Sale', 'Qty. Out(Others)', 'Cl. Qty'],
        ['" National" Bottom with sinthered artos', 'pcs', '300', '0', '0', '70', '0', '230'],
        ['"Gunati" PIN BAR ARTOS 72*9.5MM L/R', 'pcs', '200', '500', '0', '400', '0', '300'],
        ['"GUNATIT" PIN BAR HARISH 72*9.5MM L/R', 'pcs', '2550', '1500', '0', '2000', '0', '2050'],
        ['1" * 3/4" GI R/TEE ISI PCS', 'pcs', '32', '0', '3', '0', '0', '35'],
        ['', 'Total', '784033.35', '620976.23', '75109.6', '404108.94', '111751.89', '964258.35'],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);
      expect(items.length, 4);

      expect(items[0]['name'], '" National" Bottom with sinthered artos');
      expect(items[0]['unit'], 'PCS');
      expect(items[0]['stock'], '230');

      expect(items[1]['name'], '"Gunati" PIN BAR ARTOS 72*9.5MM L/R');
      expect(items[1]['unit'], 'PCS');
      expect(items[1]['stock'], '300');

      expect(items[2]['name'], '"GUNATIT" PIN BAR HARISH 72*9.5MM L/R');
      expect(items[2]['unit'], 'PCS');
      expect(items[2]['stock'], '2050');

      expect(items[3]['name'], '1" * 3/4" GI R/TEE ISI PCS');
      expect(items[3]['unit'], 'PCS');
      expect(items[3]['stock'], '35');
    });

    test('Parses BUSY ListofItems format with Name, Alias, Parent Group, Op. Stock, Unit', () {
      final rows = [
        ['ACME INDUSTRIAL TRADERS', '', '', '', ''],
        ['List of Items', '', '', '', ''],
        ['Name', 'Alias', 'Parent Group', 'Op. Stock', 'Unit'],
        ['" National" Bottom with sinthered artos', 'NAT-BOT-01', 'Stenter  Related', '300', 'pcs'],
        ['"Gunati" PIN BAR ARTOS 72*9.5MM L/R', 'GPB-72', 'PIN BAR', '200', 'pcs'],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);
      expect(items.length, 2);

      expect(items[0]['name'], '" National" Bottom with sinthered artos');
      expect(items[0]['alias'], 'NAT-BOT-01');
      expect(items[0]['group'], 'Stenter  Related');
      expect(items[0]['stock'], '300');
      expect(items[0]['unit'], 'PCS');
      expect(items[0]['isOpeningOnly'], 'true');

      expect(items[1]['name'], '"Gunati" PIN BAR ARTOS 72*9.5MM L/R');
      expect(items[1]['alias'], 'GPB-72');
      expect(items[1]['group'], 'PIN BAR');
      expect(items[1]['stock'], '200');
    });

    test('Parses BUSY StockStatus format with Item Details, Parent Group, Qty., Unit', () {
      final rows = [
        ['Stock Status', '', '', ''],
        ['As On : 15-10-2026', '', '', ''],
        ['All Items', '', 'All MC', ''],
        ['Item Details', 'Parent Group', 'Qty.', 'Unit'],
        ['" National" Bottom with sinthered artos', 'Stenter  Related', '230', 'pcs'],
      ];

      final items = ExcelService.extractItemsFromRowsForTesting(rows);
      expect(items.length, 1);

      expect(items[0]['name'], '" National" Bottom with sinthered artos');
      expect(items[0]['alias'], '');
      expect(items[0]['group'], 'Stenter  Related');
      expect(items[0]['stock'], '230');
      expect(items[0]['unit'], 'PCS');
      expect(items[0]['isOpeningOnly'], 'false');
    });

    test('AI Column Detection correctly calculates match confidence and detects universal custom headers', () {
      final customRows = [
        ['Product', 'Barcode', 'Family', 'On Hand', 'Measure'],
        ['BALL VALVE SS 316 2 INCH', 'BV-316-2', 'VALVES', '45', 'PCS'],
        ['FLANGE BLIND 4 INCH ANSI 150', 'FB-4-150', 'FLANGES', '12', 'NOS'],
      ];

      final parsed = ExcelService.detectAndExtractForTesting(customRows);

      expect(parsed.nameCol, 0);
      expect(parsed.aliasCol, 1);
      expect(parsed.groupCol, 2);
      expect(parsed.stockCol, 3);
      expect(parsed.unitCol, 4);
      expect(parsed.confidence, 1.0); // 100% confidence match!
      expect(parsed.items.length, 2);
      expect(parsed.items[0]['name'], 'BALL VALVE SS 316 2 INCH');
      expect(parsed.items[0]['alias'], 'BV-316-2');
      expect(parsed.items[0]['group'], 'VALVES');
      expect(parsed.items[0]['stock'], '45');
      expect(parsed.items[0]['unit'], 'PCS');
    });

    test('Interactive Column Re-mapping extracts with custom specified column indices', () {
      // Unusual spreadsheet where columns are in arbitrary positions
      final arbitraryRows = [
        ['Extra Col 1', 'Custom Stock', 'Ignore', 'Item Description', 'Custom Group', 'Custom Unit'],
        ['X-99', '150', 'None', 'SEAMLESS PIPE SCH 40 3 INCH', 'PIPING', 'MTRS'],
      ];

      // User chooses: Header=0, Name=3, Stock=1, Group=4, Unit=5, Alias=-1
      final extracted = ExcelService.extractItemsWithMappingForTesting(
        allRows: arbitraryRows,
        headerRow: 0,
        nameCol: 3,
        aliasCol: -1,
        groupCol: 4,
        stockCol: 1,
        unitCol: 5,
        isOpeningOnly: false,
      );

      expect(extracted.length, 1);
      expect(extracted[0]['name'], 'SEAMLESS PIPE SCH 40 3 INCH');
      expect(extracted[0]['stock'], '150');
      expect(extracted[0]['group'], 'PIPING');
      expect(extracted[0]['unit'], 'MTR');
      expect(extracted[0]['alias'], '');
    });

    test('Non-destructive item update preserves catalog alias and group when importing stock-only files', () {
      final existingCatalog = ItemModel(
        id: '101',
        name: '" National" Bottom with sinthered artos',
        alias: 'NAT-BOT-01',
        group: 'Stenter  Related',
        stock: 300.0,
        length: '',
        codeType: 'AA',
        secret: '',
        unit: 'PCS',
        mrp: '',
        format: 'QR',
      );

      // Incoming stock status file has NO alias column
      final stockFileRows = [
        ['Item Details', 'Parent Group', 'Cl. Qty', 'Unit'],
        ['" National" Bottom with sinthered artos', 'Stenter  Related', '230', 'pcs'],
      ];

      final parsed = ExcelService.detectAndExtractForTesting(stockFileRows);
      final incoming = parsed.items[0];

      // Simulate the non-destructive merge logic from importBusyExcel
      final incomingAlias = (incoming['alias'] ?? '').trim();
      final finalAlias = incomingAlias.isNotEmpty ? incomingAlias : existingCatalog.alias;

      final incomingGroup = (incoming['group'] ?? '').trim();
      final finalGroup = incomingGroup.isNotEmpty ? incomingGroup : existingCatalog.group;

      final parsedStock = double.tryParse(incoming['stock'] ?? '');

      expect(finalAlias, 'NAT-BOT-01'); // Preserved!
      expect(finalGroup, 'Stenter  Related');
      expect(parsedStock, 230.0); // Stock updated to closing qty
    });
  });
}
