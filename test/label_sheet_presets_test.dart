import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/app_settings_service.dart';
import 'package:busy_bridge_erp/services/label_pdf_service.dart';

void main() {
  group('LabelSheetPresets Catalog & Geometry Tests', () {
    test('All presets have unique IDs and fit cleanly within physical page dimensions', () {
      final seenIds = <String>{};
      for (final preset in LabelSheetPresets.all) {
        expect(seenIds.add(preset.id), isTrue, reason: 'Duplicate preset id: ${preset.id}');
        expect(preset.columns, greaterThanOrEqualTo(1));
        expect(preset.rows, greaterThanOrEqualTo(1));
        expect(preset.labelWidthMm, greaterThan(0));
        expect(preset.labelHeightMm, greaterThan(0));

        final usedWidth = preset.defaultLeftMarginMm +
            (preset.columns * preset.labelWidthMm) +
            ((preset.columns - 1) * preset.hGapMm);
        final usedHeight = preset.defaultTopMarginMm +
            (preset.rows * preset.labelHeightMm) +
            ((preset.rows - 1) * preset.vGapMm);

        expect(
          usedWidth,
          lessThanOrEqualTo(preset.pageWidthMm + 0.5),
          reason: '${preset.id} horizontal footprint ($usedWidth mm) exceeds page (${preset.pageWidthMm} mm)',
        );
        expect(
          usedHeight,
          lessThanOrEqualTo(preset.pageHeightMm + 0.5),
          reason: '${preset.id} vertical footprint ($usedHeight mm) exceeds page (${preset.pageHeightMm} mm)',
        );
      }
    });

    test('ST-21 default preset preserves exact 21-up 63.5x38.1mm measurements', () {
      final st21 = LabelSheetPresets.byId(LabelSheetPresets.st21Id);
      expect(st21.columns, equals(3));
      expect(st21.rows, equals(7));
      expect(st21.labelsPerPage, equals(21));
      expect(st21.labelWidthMm, equals(63.5));
      expect(st21.labelHeightMm, equals(38.1));
      expect(st21.hGapMm, equals(2.5));
      expect(st21.defaultTopMarginMm, equals(15.15));
      expect(st21.defaultLeftMarginMm, equals(7.25));
      expect(st21.recommendedPrinter, equals(LabelPrinterType.laserInkjet));
    });

    test('Preset map serialization round-trips custom presets faithfully', () {
      const custom = LabelSheetPreset(
        id: LabelSheetPresets.customId,
        name: 'Custom Die-Cut 2x5',
        shortName: 'Custom 2x5',
        category: LabelSheetCategory.custom,
        recommendedPrinter: LabelPrinterType.thermalRoll,
        pageWidthMm: 108.0,
        pageHeightMm: 220.0,
        columns: 2,
        rows: 5,
        labelWidthMm: 50.0,
        labelHeightMm: 40.0,
        hGapMm: 2.0,
        vGapMm: 2.0,
        defaultTopMarginMm: 5.0,
        defaultLeftMarginMm: 3.0,
        isContinuousRoll: true,
      );

      final roundTripped = LabelSheetPreset.fromMap(custom.toMap());
      expect(roundTripped.id, equals(LabelSheetPresets.customId));
      expect(roundTripped.columns, equals(2));
      expect(roundTripped.rows, equals(5));
      expect(roundTripped.labelWidthMm, equals(50.0));
      expect(roundTripped.labelHeightMm, equals(40.0));
      expect(roundTripped.recommendedPrinter, equals(LabelPrinterType.thermalRoll));
      expect(roundTripped.isContinuousRoll, isTrue);
    });
  });

  group('LabelPdfService Universal Sheet & Printer PDF Generation', () {
    final sampleItems = [
      MapEntry(
        ItemModel(
          id: 'item_qr_1',
          name: 'BEARING 6205 ZZ',
          length: '50',
          codeType: 'AA',
          secret: '104',
          unit: 'PCS',
          mrp: '450',
          format: 'QR',
          stock: 3,
        ),
        3,
      ),
      MapEntry(
        ItemModel(
          id: 'item_bc_2',
          name: 'SS BALL VALVE 1/2 INCH',
          length: '',
          codeType: 'MD',
          secret: '220',
          unit: 'PCS',
          mrp: '',
          format: 'BARCODE',
          stock: 2,
        ),
        2,
      ),
    ];

    test('Generates valid PDF across A4, Letter, Thermal Roll, POS & Custom sheets', () async {
      final testPresetIds = [
        'st_21',
        'st_12',
        'st_40',
        'st_65',
        'avery_5160',
        'thermal_50x25_2up',
        'thermal_50x25',
        'thermal_100x150',
        'pos_80mm',
        'pos_58mm',
      ];

      for (final id in testPresetIds) {
        final preset = LabelSheetPresets.byId(id);
        final bytes = await LabelPdfService.generateLabelSheet(
          queue: sampleItems,
          preset: preset,
          printerType: preset.recommendedPrinter,
          skippedSlots: const {0, 2},
          showCutBorders: true,
        );

        expect(bytes.length, greaterThan(500), reason: 'Empty PDF for preset $id');
        expect(ascii.decode(bytes.sublist(0, 5)), equals('%PDF-'), reason: 'Invalid PDF header for $id');
      }
    });

    test('Legacy generateSt21Sheet wrapper remains compatible', () async {
      final bytes = await LabelPdfService.generateSt21Sheet(
        queue: sampleItems,
        skippedSlots: const {1},
      );
      expect(bytes.length, greaterThan(500));
      expect(ascii.decode(bytes.sublist(0, 5)), equals('%PDF-'));
    });
  });

  group('AppSettingsService Sticker Sheet & Printer Persistence', () {
    test('Saves default sheet, printer type, printer name, margins & custom preset across reload', () async {
      final tempDir = await Directory.systemTemp.createTemp('label_settings_test_');
      try {
        final configFile = File('${tempDir.path}/app_settings.json');
        final settings = AppSettingsService();
        settings.setConfigFileForTesting(configFile);
        await settings.init();

        const custom = LabelSheetPreset(
          id: LabelSheetPresets.customId,
          name: 'Shop Thermal 50x30',
          shortName: 'Thermal 50x30',
          category: LabelSheetCategory.custom,
          recommendedPrinter: LabelPrinterType.thermalRoll,
          pageWidthMm: 54.0,
          pageHeightMm: 34.0,
          columns: 1,
          rows: 1,
          labelWidthMm: 50.0,
          labelHeightMm: 30.0,
          hGapMm: 0.0,
          vGapMm: 0.0,
          defaultTopMarginMm: 2.0,
          defaultLeftMarginMm: 2.0,
          isContinuousRoll: true,
        );

        await settings.setLabelDefaults(
          sheetId: 'st_24',
          printerType: LabelPrinterType.laserInkjet,
          printerName: 'HP LaserJet Pro MFP',
          topMarginMm: 13.5,
          leftMarginMm: 6.2,
          showCutBorders: true,
          customSheet: custom,
        );

        // Simulate next app startup by re-initializing against the same saved file
        settings.setConfigFileForTesting(configFile);
        await settings.init();

        expect(settings.defaultLabelSheet.id, equals('st_24'));
        expect(settings.defaultLabelPrinterType, equals(LabelPrinterType.laserInkjet));
        expect(settings.defaultLabelPrinterName, equals('HP LaserJet Pro MFP'));
        expect(settings.defaultLabelTopMargin, equals(13.5));
        expect(settings.defaultLabelLeftMargin, equals(6.2));
        expect(settings.defaultLabelCutBorders, isTrue);
        expect(settings.customLabelSheetNotifier.value?.labelHeightMm, equals(30.0));
      } finally {
        AppSettingsService().setConfigFileForTesting(null);
        await tempDir.delete(recursive: true);
      }
    });
  });
}
