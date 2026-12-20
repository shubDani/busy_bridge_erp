import 'package:flutter/foundation.dart';

/// Supported printer hardware classes for label & sticker printing.
enum LabelPrinterType {
  laserInkjet,
  thermalRoll,
  posReceipt,
}

extension LabelPrinterTypeX on LabelPrinterType {
  String get id {
    switch (this) {
      case LabelPrinterType.laserInkjet:
        return 'laser_inkjet';
      case LabelPrinterType.thermalRoll:
        return 'thermal_roll';
      case LabelPrinterType.posReceipt:
        return 'pos_receipt';
    }
  }

  String get displayName {
    switch (this) {
      case LabelPrinterType.laserInkjet:
        return 'Laser / Inkjet (A4 & Letter)';
      case LabelPrinterType.thermalRoll:
        return 'Thermal Label Printer (TSC / Zebra / TVS / Brother)';
      case LabelPrinterType.posReceipt:
        return 'Thermal POS Receipt Printer (58mm / 80mm)';
    }
  }

  String get shortLabel {
    switch (this) {
      case LabelPrinterType.laserInkjet:
        return 'Laser / Inkjet';
      case LabelPrinterType.thermalRoll:
        return 'Thermal Roll';
      case LabelPrinterType.posReceipt:
        return 'POS Receipt';
    }
  }

  bool get isMonochromeThermal =>
      this == LabelPrinterType.thermalRoll || this == LabelPrinterType.posReceipt;

  static LabelPrinterType fromId(String? id) {
    switch (id) {
      case 'thermal_roll':
        return LabelPrinterType.thermalRoll;
      case 'pos_receipt':
        return LabelPrinterType.posReceipt;
      case 'laser_inkjet':
      default:
        return LabelPrinterType.laserInkjet;
    }
  }
}

/// Paper / roll category used to group sticker sheet templates in UI selectors.
enum LabelSheetCategory {
  a4Sheet,
  letterSheet,
  thermalRoll,
  posRoll,
  custom,
}

extension LabelSheetCategoryX on LabelSheetCategory {
  String get label {
    switch (this) {
      case LabelSheetCategory.a4Sheet:
        return 'A4 Sticker Sheets';
      case LabelSheetCategory.letterSheet:
        return 'US Letter Sheets';
      case LabelSheetCategory.thermalRoll:
        return 'Thermal Barcode Rolls';
      case LabelSheetCategory.posRoll:
        return 'POS Receipt Rolls';
      case LabelSheetCategory.custom:
        return 'Custom Size';
    }
  }
}

/// Immutable geometry & layout specification for any sticker sheet or thermal roll.
@immutable
class LabelSheetPreset {
  final String id;
  final String name;
  final String shortName;
  final LabelSheetCategory category;
  final LabelPrinterType recommendedPrinter;
  final double pageWidthMm;
  final double pageHeightMm;
  final int columns;
  final int rows;
  final double labelWidthMm;
  final double labelHeightMm;
  final double hGapMm;
  final double vGapMm;
  final double defaultTopMarginMm;
  final double defaultLeftMarginMm;
  final bool isContinuousRoll;

  const LabelSheetPreset({
    required this.id,
    required this.name,
    required this.shortName,
    required this.category,
    required this.recommendedPrinter,
    required this.pageWidthMm,
    required this.pageHeightMm,
    required this.columns,
    required this.rows,
    required this.labelWidthMm,
    required this.labelHeightMm,
    required this.hGapMm,
    required this.vGapMm,
    required this.defaultTopMarginMm,
    required this.defaultLeftMarginMm,
    this.isContinuousRoll = false,
  });

  int get labelsPerPage => (columns < 1 ? 1 : columns) * (rows < 1 ? 1 : rows);

  double get aspectRatio => labelHeightMm <= 0 ? 1.5 : labelWidthMm / labelHeightMm;

  String get dimensionsSummary =>
      '${labelWidthMm.toStringAsFixed(1)}×${labelHeightMm.toStringAsFixed(1)} mm • '
      '$columns×$rows ($labelsPerPage/pg)';

  LabelSheetPreset copyWith({
    String? id,
    String? name,
    String? shortName,
    LabelSheetCategory? category,
    LabelPrinterType? recommendedPrinter,
    double? pageWidthMm,
    double? pageHeightMm,
    int? columns,
    int? rows,
    double? labelWidthMm,
    double? labelHeightMm,
    double? hGapMm,
    double? vGapMm,
    double? defaultTopMarginMm,
    double? defaultLeftMarginMm,
    bool? isContinuousRoll,
  }) {
    return LabelSheetPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      shortName: shortName ?? this.shortName,
      category: category ?? this.category,
      recommendedPrinter: recommendedPrinter ?? this.recommendedPrinter,
      pageWidthMm: pageWidthMm ?? this.pageWidthMm,
      pageHeightMm: pageHeightMm ?? this.pageHeightMm,
      columns: columns ?? this.columns,
      rows: rows ?? this.rows,
      labelWidthMm: labelWidthMm ?? this.labelWidthMm,
      labelHeightMm: labelHeightMm ?? this.labelHeightMm,
      hGapMm: hGapMm ?? this.hGapMm,
      vGapMm: vGapMm ?? this.vGapMm,
      defaultTopMarginMm: defaultTopMarginMm ?? this.defaultTopMarginMm,
      defaultLeftMarginMm: defaultLeftMarginMm ?? this.defaultLeftMarginMm,
      isContinuousRoll: isContinuousRoll ?? this.isContinuousRoll,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'shortName': shortName,
        'category': category.name,
        'recommendedPrinter': recommendedPrinter.id,
        'pageWidthMm': pageWidthMm,
        'pageHeightMm': pageHeightMm,
        'columns': columns,
        'rows': rows,
        'labelWidthMm': labelWidthMm,
        'labelHeightMm': labelHeightMm,
        'hGapMm': hGapMm,
        'vGapMm': vGapMm,
        'defaultTopMarginMm': defaultTopMarginMm,
        'defaultLeftMarginMm': defaultLeftMarginMm,
        'isContinuousRoll': isContinuousRoll,
      };

  factory LabelSheetPreset.fromMap(Map<String, dynamic> map) {
    final categoryName = map['category']?.toString();
    final category = LabelSheetCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => LabelSheetCategory.custom,
    );
    return LabelSheetPreset(
      id: map['id']?.toString() ?? 'custom',
      name: map['name']?.toString() ?? 'Custom Sticker Sheet',
      shortName: map['shortName']?.toString() ?? 'Custom',
      category: category,
      recommendedPrinter: LabelPrinterTypeX.fromId(map['recommendedPrinter']?.toString()),
      pageWidthMm: (map['pageWidthMm'] as num?)?.toDouble() ?? 210.0,
      pageHeightMm: (map['pageHeightMm'] as num?)?.toDouble() ?? 297.0,
      columns: ((map['columns'] as num?)?.toInt() ?? 3).clamp(1, 10),
      rows: ((map['rows'] as num?)?.toInt() ?? 7).clamp(1, 30),
      labelWidthMm: ((map['labelWidthMm'] as num?)?.toDouble() ?? 63.5).clamp(15.0, 250.0),
      labelHeightMm: ((map['labelHeightMm'] as num?)?.toDouble() ?? 38.1).clamp(10.0, 250.0),
      hGapMm: ((map['hGapMm'] as num?)?.toDouble() ?? 2.5).clamp(0.0, 50.0),
      vGapMm: ((map['vGapMm'] as num?)?.toDouble() ?? 0.0).clamp(0.0, 50.0),
      defaultTopMarginMm: ((map['defaultTopMarginMm'] as num?)?.toDouble() ?? 15.15).clamp(0.0, 60.0),
      defaultLeftMarginMm: ((map['defaultLeftMarginMm'] as num?)?.toDouble() ?? 7.25).clamp(0.0, 60.0),
      isContinuousRoll: map['isContinuousRoll'] as bool? ?? false,
    );
  }
}

/// Curated catalog covering all standard A4, Letter, Thermal Label Roll & POS sticker sheets.
class LabelSheetPresets {
  static const String st21Id = 'st_21';
  static const String customId = 'custom';

  static const LabelSheetPreset st21 = LabelSheetPreset(
    id: st21Id,
    name: 'ST-21 • A4 21-Up (3×7 • 63.5×38.1 mm)',
    shortName: 'ST-21 (21-Up)',
    category: LabelSheetCategory.a4Sheet,
    recommendedPrinter: LabelPrinterType.laserInkjet,
    pageWidthMm: 210.0,
    pageHeightMm: 297.0,
    columns: 3,
    rows: 7,
    labelWidthMm: 63.5,
    labelHeightMm: 38.1,
    hGapMm: 2.5,
    vGapMm: 0.0,
    defaultTopMarginMm: 15.15,
    defaultLeftMarginMm: 7.25,
  );

  static const LabelSheetPreset customDefault = LabelSheetPreset(
    id: customId,
    name: 'Custom Sheet / Roll Size (Configure mm)',
    shortName: 'Custom',
    category: LabelSheetCategory.custom,
    recommendedPrinter: LabelPrinterType.laserInkjet,
    pageWidthMm: 210.0,
    pageHeightMm: 297.0,
    columns: 3,
    rows: 7,
    labelWidthMm: 63.5,
    labelHeightMm: 38.1,
    hGapMm: 2.5,
    vGapMm: 0.0,
    defaultTopMarginMm: 15.15,
    defaultLeftMarginMm: 7.25,
  );

  static const List<LabelSheetPreset> all = [
    // --- A4 Sticker Sheets (Oddy / Nova / Desmat / Avery L-series equivalents) ---
    st21,
    LabelSheetPreset(
      id: 'st_24',
      name: 'ST-24 • A4 24-Up (3×8 • 64.0×33.9 mm)',
      shortName: 'ST-24 (24-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 3,
      rows: 8,
      labelWidthMm: 64.0,
      labelHeightMm: 33.9,
      hGapMm: 2.5,
      vGapMm: 0.0,
      defaultTopMarginMm: 12.9,
      defaultLeftMarginMm: 6.5,
    ),
    LabelSheetPreset(
      id: 'st_16',
      name: 'ST-16 • A4 16-Up (2×8 • 99.1×33.9 mm)',
      shortName: 'ST-16 (16-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 2,
      rows: 8,
      labelWidthMm: 99.1,
      labelHeightMm: 33.9,
      hGapMm: 2.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 12.9,
      defaultLeftMarginMm: 4.9,
    ),
    LabelSheetPreset(
      id: 'st_12',
      name: 'ST-12 • A4 12-Up (2×6 • 99.1×42.3 mm)',
      shortName: 'ST-12 (12-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 2,
      rows: 6,
      labelWidthMm: 99.1,
      labelHeightMm: 42.3,
      hGapMm: 2.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 21.5,
      defaultLeftMarginMm: 4.9,
    ),
    LabelSheetPreset(
      id: 'st_8',
      name: 'ST-8 • A4 8-Up Carton (2×4 • 99.1×67.7 mm)',
      shortName: 'ST-8 (8-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 2,
      rows: 4,
      labelWidthMm: 99.1,
      labelHeightMm: 67.7,
      hGapMm: 2.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 13.1,
      defaultLeftMarginMm: 4.9,
    ),
    LabelSheetPreset(
      id: 'st_40',
      name: 'ST-40 • A4 40-Up (4×10 • 48.5×25.4 mm)',
      shortName: 'ST-40 (40-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 4,
      rows: 10,
      labelWidthMm: 48.5,
      labelHeightMm: 25.4,
      hGapMm: 2.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 21.5,
      defaultLeftMarginMm: 5.0,
    ),
    LabelSheetPreset(
      id: 'st_48',
      name: 'ST-48 • A4 48-Up (4×12 • 45.7×21.2 mm)',
      shortName: 'ST-48 (48-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 4,
      rows: 12,
      labelWidthMm: 45.7,
      labelHeightMm: 21.2,
      hGapMm: 2.5,
      vGapMm: 0.0,
      defaultTopMarginMm: 21.3,
      defaultLeftMarginMm: 9.8,
    ),
    LabelSheetPreset(
      id: 'st_65',
      name: 'ST-65 • A4 65-Up Micro (5×13 • 38.1×21.2 mm)',
      shortName: 'ST-65 (65-Up)',
      category: LabelSheetCategory.a4Sheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 210.0,
      pageHeightMm: 297.0,
      columns: 5,
      rows: 13,
      labelWidthMm: 38.1,
      labelHeightMm: 21.2,
      hGapMm: 2.5,
      vGapMm: 0.0,
      defaultTopMarginMm: 10.7,
      defaultLeftMarginMm: 4.75,
    ),

    // --- US Letter Sheets ---
    LabelSheetPreset(
      id: 'avery_5160',
      name: 'Letter 30-Up / Avery 5160 (3×10 • 66.7×25.4 mm)',
      shortName: 'Letter 30-Up',
      category: LabelSheetCategory.letterSheet,
      recommendedPrinter: LabelPrinterType.laserInkjet,
      pageWidthMm: 215.9,
      pageHeightMm: 279.4,
      columns: 3,
      rows: 10,
      labelWidthMm: 66.7,
      labelHeightMm: 25.4,
      hGapMm: 3.1,
      vGapMm: 0.0,
      defaultTopMarginMm: 12.7,
      defaultLeftMarginMm: 4.8,
    ),

    // --- Thermal Label Roll Printers (TSC, Zebra, TVS, Rugtek, XP-420B, Brother) ---
    LabelSheetPreset(
      id: 'thermal_50x25_2up',
      name: 'Thermal Roll 2-Across (50×25 mm × 2 • 105 mm Roll)',
      shortName: 'Thermal 50×25 (2-Up)',
      category: LabelSheetCategory.thermalRoll,
      recommendedPrinter: LabelPrinterType.thermalRoll,
      pageWidthMm: 105.0,
      pageHeightMm: 28.0,
      columns: 2,
      rows: 1,
      labelWidthMm: 50.0,
      labelHeightMm: 25.0,
      hGapMm: 2.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 1.5,
      defaultLeftMarginMm: 1.5,
      isContinuousRoll: true,
    ),
    LabelSheetPreset(
      id: 'thermal_50x25',
      name: 'Thermal Roll 1-Up (50×25 mm • Compact)',
      shortName: 'Thermal 50×25',
      category: LabelSheetCategory.thermalRoll,
      recommendedPrinter: LabelPrinterType.thermalRoll,
      pageWidthMm: 52.0,
      pageHeightMm: 27.0,
      columns: 1,
      rows: 1,
      labelWidthMm: 50.0,
      labelHeightMm: 25.0,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 1.0,
      defaultLeftMarginMm: 1.0,
      isContinuousRoll: true,
    ),
    LabelSheetPreset(
      id: 'thermal_50x38',
      name: 'Thermal Roll 1-Up (50×38 mm • Standard Barcode)',
      shortName: 'Thermal 50×38',
      category: LabelSheetCategory.thermalRoll,
      recommendedPrinter: LabelPrinterType.thermalRoll,
      pageWidthMm: 54.0,
      pageHeightMm: 40.0,
      columns: 1,
      rows: 1,
      labelWidthMm: 50.0,
      labelHeightMm: 38.0,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 1.0,
      defaultLeftMarginMm: 2.0,
      isContinuousRoll: true,
    ),
    LabelSheetPreset(
      id: 'thermal_75x50',
      name: 'Thermal Roll 1-Up (75×50 mm • Warehouse Bin/Item)',
      shortName: 'Thermal 75×50',
      category: LabelSheetCategory.thermalRoll,
      recommendedPrinter: LabelPrinterType.thermalRoll,
      pageWidthMm: 79.0,
      pageHeightMm: 54.0,
      columns: 1,
      rows: 1,
      labelWidthMm: 75.0,
      labelHeightMm: 50.0,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 2.0,
      defaultLeftMarginMm: 2.0,
      isContinuousRoll: true,
    ),
    LabelSheetPreset(
      id: 'thermal_100x150',
      name: 'Thermal Shipping Roll (100×150 mm / 4×6 in)',
      shortName: 'Thermal 4×6',
      category: LabelSheetCategory.thermalRoll,
      recommendedPrinter: LabelPrinterType.thermalRoll,
      pageWidthMm: 101.6,
      pageHeightMm: 152.4,
      columns: 1,
      rows: 1,
      labelWidthMm: 97.6,
      labelHeightMm: 148.4,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 2.0,
      defaultLeftMarginMm: 2.0,
      isContinuousRoll: true,
    ),

    // --- POS Receipt Printers (58mm / 80mm Continuous Billing Printers) ---
    LabelSheetPreset(
      id: 'pos_80mm',
      name: 'POS 80mm Receipt Printer (72×42 mm Label/Slip)',
      shortName: 'POS 80mm',
      category: LabelSheetCategory.posRoll,
      recommendedPrinter: LabelPrinterType.posReceipt,
      pageWidthMm: 80.0,
      pageHeightMm: 46.0,
      columns: 1,
      rows: 1,
      labelWidthMm: 72.0,
      labelHeightMm: 42.0,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 2.0,
      defaultLeftMarginMm: 4.0,
      isContinuousRoll: true,
    ),
    LabelSheetPreset(
      id: 'pos_58mm',
      name: 'POS 58mm Receipt Printer (48×35 mm Label/Slip)',
      shortName: 'POS 58mm',
      category: LabelSheetCategory.posRoll,
      recommendedPrinter: LabelPrinterType.posReceipt,
      pageWidthMm: 58.0,
      pageHeightMm: 39.0,
      columns: 1,
      rows: 1,
      labelWidthMm: 48.0,
      labelHeightMm: 35.0,
      hGapMm: 0.0,
      vGapMm: 0.0,
      defaultTopMarginMm: 2.0,
      defaultLeftMarginMm: 5.0,
      isContinuousRoll: true,
    ),

    // --- Custom Sheet / Roll ---
    customDefault,
  ];

  static LabelSheetPreset byId(String? id, {LabelSheetPreset? customOverride}) {
    if (id == customId && customOverride != null) {
      return customOverride.copyWith(id: customId, category: LabelSheetCategory.custom);
    }
    for (final preset in all) {
      if (preset.id == id) return preset;
    }
    return st21;
  }
}
