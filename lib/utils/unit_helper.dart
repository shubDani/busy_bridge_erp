class UnitConversionResult {
  final double convertedQty;
  final String targetUnit;
  final bool wasConverted;
  final String explanation;

  const UnitConversionResult({
    required this.convertedQty,
    required this.targetUnit,
    required this.wasConverted,
    required this.explanation,
  });
}

class UnitHelper {
  /// Standard units supported by BusyBridge ERP inventory
  static const List<String> standardUnits = ['PCS', 'KG', 'GRAMS', 'FEET', 'MTR', 'SET'];

  /// Standard conversion factor: 1 Meter = 3.28084 Feet (0.3048 m = 1 ft)
  static const double meterToFeetFactor = 3.28084;
  static const double feetToMeterFactor = 0.3048;

  /// Standard conversion factor: 1 KG = 1000 Grams
  static const double kgToGramFactor = 1000.0;
  static const double gramToKgFactor = 0.001;

  /// Normalizes any legacy or free-text unit into standard uppercase unit
  static String normalize(String? raw) {
    if (raw == null) return 'PCS';
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 'PCS';
    final lower = trimmed.toLowerCase();

    if (lower.contains('pc') || lower.contains('piece') || lower == 'nos' || lower == 'no' || lower == 'no.' || lower.contains('number')) return 'PCS';
    if (lower.contains('kilo') || lower == 'kg' || lower.contains('kg')) return 'KG';
    if (lower.contains('gram') || lower == 'gm' || lower.contains('gm') || lower == 'g') return 'GRAMS';
    if (lower.contains('feet') || lower.contains('foot') || lower == 'ft' || lower.contains('ft')) return 'FEET';
    if (lower.contains('meter') || lower == 'mtr' || lower.contains('mtr') || lower == 'mt') return 'MTR';
    if (lower.contains('set')) return 'SET';

    // Fallback: Return uppercase version of clean unit
    return trimmed.toUpperCase();
  }

  /// Checks if a string contains a recognized unit keyword
  static bool isRecognizedUnit(String? text) {
    if (text == null) return false;
    final t = text.trim().toLowerCase();
    if (t.isEmpty) return false;
    return t.contains('pc') ||
        t.contains('piece') ||
        t == 'nos' ||
        t == 'no' ||
        t == 'no.' ||
        t.contains('number') ||
        t.contains('kilo') ||
        t == 'kg' ||
        t.contains('kg') ||
        t.contains('gram') ||
        t == 'gm' ||
        t.contains('gm') ||
        t == 'g' ||
        t.contains('feet') ||
        t.contains('foot') ||
        t == 'ft' ||
        t.contains('ft') ||
        t.contains('meter') ||
        t == 'mtr' ||
        t.contains('mtr') ||
        t == 'mt' ||
        t.contains('set');
  }

  /// Checks if two units belong to the same dimension and can be mathematically converted
  static bool canConvert(String unitA, String unitB) {
    final a = normalize(unitA);
    final b = normalize(unitB);
    if (a == b) return true;
    if ((a == 'FEET' && b == 'MTR') || (a == 'MTR' && b == 'FEET')) return true;
    if ((a == 'KG' && b == 'GRAMS') || (a == 'GRAMS' && b == 'KG')) return true;
    return false;
  }

  /// Converts a quantity from one unit to another (e.g. MTR -> FEET, GRAMS -> KG)
  static UnitConversionResult convert({
    required double qty,
    required String fromUnit,
    required String toUnit,
  }) {
    final from = normalize(fromUnit);
    final to = normalize(toUnit);

    if (from == to || qty <= 0) {
      return UnitConversionResult(
        convertedQty: qty,
        targetUnit: to,
        wasConverted: false,
        explanation: '',
      );
    }

    // 1. Length: MTR <-> FEET
    if (from == 'MTR' && to == 'FEET') {
      final converted = double.parse((qty * meterToFeetFactor).toStringAsFixed(2));
      return UnitConversionResult(
        convertedQty: converted,
        targetUnit: 'FEET',
        wasConverted: true,
        explanation: '${formatQty(qty)} MTR = ${formatQty(converted)} FEET',
      );
    }

    if (from == 'FEET' && to == 'MTR') {
      final converted = double.parse((qty * feetToMeterFactor).toStringAsFixed(2));
      return UnitConversionResult(
        convertedQty: converted,
        targetUnit: 'MTR',
        wasConverted: true,
        explanation: '${formatQty(qty)} FEET = ${formatQty(converted)} MTR',
      );
    }

    // 2. Weight: GRAMS <-> KG
    if (from == 'GRAMS' && to == 'KG') {
      final converted = double.parse((qty * gramToKgFactor).toStringAsFixed(3));
      return UnitConversionResult(
        convertedQty: converted,
        targetUnit: 'KG',
        wasConverted: true,
        explanation: '${formatQty(qty)} GRAMS = ${formatQty(converted)} KG',
      );
    }

    if (from == 'KG' && to == 'GRAMS') {
      final converted = double.parse((qty * kgToGramFactor).toStringAsFixed(2));
      return UnitConversionResult(
        convertedQty: converted,
        targetUnit: 'GRAMS',
        wasConverted: true,
        explanation: '${formatQty(qty)} KG = ${formatQty(converted)} GRAMS',
      );
    }

    // Non-convertible dimensions
    return UnitConversionResult(
      convertedQty: qty,
      targetUnit: to,
      wasConverted: false,
      explanation: '',
    );
  }

  /// Formats quantity cleanly:
  /// - whole numbers without decimals: 10.0 -> "10"
  /// - decimal numbers without trailing zeroes: 12.50 -> "12.5", 0.75 -> "0.75"
  static String formatQty(num qty) {
    if (qty % 1 == 0) {
      return qty.toInt().toString();
    }
    final fixed = qty.toStringAsFixed(2);
    return fixed.replaceAll(RegExp(r'\.?0+$'), '');
  }

  /// Parses quantity safely from user input string, defaulting to fallback
  static double parseQty(String val, {double fallback = 1.0}) {
    final clean = val.trim();
    if (clean.isEmpty) return fallback;
    final parsed = double.tryParse(clean);
    return (parsed != null && parsed >= 0) ? parsed : fallback;
  }
}
