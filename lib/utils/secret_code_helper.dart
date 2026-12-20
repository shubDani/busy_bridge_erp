import 'dart:math';
import 'package:flutter/foundation.dart';

/// How BusyBridge ERP generates default Secret Codes when adding items or labels.
enum SecretCodeMode {
  randomNumeric,
  randomAlphanumeric,
  fixedCustom,
}

extension SecretCodeModeX on SecretCodeMode {
  String get id {
    switch (this) {
      case SecretCodeMode.randomNumeric:
        return 'random_numeric';
      case SecretCodeMode.randomAlphanumeric:
        return 'random_alphanumeric';
      case SecretCodeMode.fixedCustom:
        return 'fixed_custom';
    }
  }

  String get displayName {
    switch (this) {
      case SecretCodeMode.randomNumeric:
        return 'Random Numbers (Default)';
      case SecretCodeMode.randomAlphanumeric:
        return 'Random Letters + Numbers';
      case SecretCodeMode.fixedCustom:
        return 'My Own Custom Secret Code';
    }
  }

  static SecretCodeMode fromId(String? id) {
    switch (id) {
      case 'random_alphanumeric':
        return SecretCodeMode.randomAlphanumeric;
      case 'fixed_custom':
        return SecretCodeMode.fixedCustom;
      case 'random_numeric':
      default:
        return SecretCodeMode.randomNumeric;
    }
  }
}

/// Persistent preference defining how default Secret Codes are generated.
@immutable
class SecretCodeConfig {
  static const String _alnumAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final Random _defaultRandom = Random.secure();

  final SecretCodeMode mode;
  final int length;
  final String prefix;
  final String customValue;

  const SecretCodeConfig({
    this.mode = SecretCodeMode.randomNumeric,
    this.length = 4,
    this.prefix = '',
    this.customValue = '',
  });

  static const SecretCodeConfig defaultConfig = SecretCodeConfig();

  int get safeLength => length.clamp(3, 10);

  String generate({Random? random}) {
    final rng = random ?? _defaultRandom;
    final cleanPrefix = prefix.trim().toUpperCase();

    switch (mode) {
      case SecretCodeMode.fixedCustom:
        final cleanCustom = customValue.trim().toUpperCase();
        if (cleanCustom.isNotEmpty) return cleanCustom;
        // Fallback to random numeric if user selected custom mode but left value blank
        return _randomDigits(safeLength, rng, cleanPrefix);
      case SecretCodeMode.randomAlphanumeric:
        final buf = StringBuffer(cleanPrefix);
        for (int i = 0; i < safeLength; i++) {
          buf.write(_alnumAlphabet[rng.nextInt(_alnumAlphabet.length)]);
        }
        return buf.toString();
      case SecretCodeMode.randomNumeric:
        return _randomDigits(safeLength, rng, cleanPrefix);
    }
  }

  static String _randomDigits(int digits, Random rng, String prefix) {
    final buf = StringBuffer(prefix);
    for (int i = 0; i < digits; i++) {
      // Avoid leading zero on unprefixed 4+ digit numeric codes so Excel/text stays crisp
      final d = (i == 0 && prefix.isEmpty && digits >= 2) ? (1 + rng.nextInt(9)) : rng.nextInt(10);
      buf.write(d);
    }
    return buf.toString();
  }

  SecretCodeConfig copyWith({
    SecretCodeMode? mode,
    int? length,
    String? prefix,
    String? customValue,
  }) {
    return SecretCodeConfig(
      mode: mode ?? this.mode,
      length: length ?? this.length,
      prefix: prefix ?? this.prefix,
      customValue: customValue ?? this.customValue,
    );
  }

  Map<String, dynamic> toMap() => {
        'mode': mode.id,
        'length': safeLength,
        'prefix': prefix.trim().toUpperCase(),
        'customValue': customValue.trim().toUpperCase(),
      };

  factory SecretCodeConfig.fromMap(Map<String, dynamic> map) {
    return SecretCodeConfig(
      mode: SecretCodeModeX.fromId(map['mode']?.toString()),
      length: ((map['length'] as num?)?.toInt() ?? 4).clamp(3, 10),
      prefix: map['prefix']?.toString() ?? '',
      customValue: map['customValue']?.toString() ?? '',
    );
  }
}
