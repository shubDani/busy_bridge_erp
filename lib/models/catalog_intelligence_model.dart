import 'item_model.dart';

enum DuplicateMatchLevel {
  exact, // 100% exact token anagrams or differing only by quotes/stop-words
  high,  // 85-99% token overlap or abbreviation match
  medium // 70-84% specification/dimension match
}

class DuplicateMatch {
  final ItemModel primary;
  final ItemModel duplicate;
  final double similarity;
  final DuplicateMatchLevel level;
  final String reason;

  DuplicateMatch({
    required this.primary,
    required this.duplicate,
    required this.similarity,
    required this.level,
    required this.reason,
  });

  /// Deterministic pair key regardless of order
  String get pairKey {
    final ids = [primary.id, duplicate.id]..sort();
    return ids.join('_');
  }

  double get combinedStock => primary.stock + duplicate.stock;

  /// True if both items currently hold positive stock
  bool get isSplitStock => primary.stock > 0 && duplicate.stock > 0;

  String get levelLabel {
    switch (level) {
      case DuplicateMatchLevel.exact:
        return '100% Exact Anagram';
      case DuplicateMatchLevel.high:
        return '${(similarity * 100).toInt()}% Match';
      case DuplicateMatchLevel.medium:
        return '${(similarity * 100).toInt()}% Similar';
    }
  }
}

class CatalogCleanSummary {
  final int totalDuplicates;
  final int exactCount;
  final int highCount;
  final int splitStockCount;
  final double totalSplitStockUnits;

  CatalogCleanSummary({
    required this.totalDuplicates,
    required this.exactCount,
    required this.highCount,
    required this.splitStockCount,
    required this.totalSplitStockUnits,
  });
}

class DeadStockItem {
  final ItemModel item;
  final int idleDays;
  final double tiedUpValue;
  final DateTime? lastDispatchedDate;

  DeadStockItem({
    required this.item,
    required this.idleDays,
    required this.tiedUpValue,
    this.lastDispatchedDate,
  });
}

class DeadStockSummary {
  final int totalDeadSkus;
  final double totalIdleUnits;
  final double totalTiedUpCapital;

  DeadStockSummary({
    required this.totalDeadSkus,
    required this.totalIdleUnits,
    required this.totalTiedUpCapital,
  });
}

class BusyReconciliationEntry {
  final String id;
  final String masterItemName;
  final String masterItemId;
  final String retiredItemName;
  final String retiredItemId;
  final double transferredQty;
  final String unit;
  final String busyActionNote;
  final DateTime timestamp;
  final bool isReconciledInBusy;

  BusyReconciliationEntry({
    required this.id,
    required this.masterItemName,
    required this.masterItemId,
    required this.retiredItemName,
    required this.retiredItemId,
    required this.transferredQty,
    required this.unit,
    required this.busyActionNote,
    required this.timestamp,
    this.isReconciledInBusy = false,
  });

  BusyReconciliationEntry copyWith({
    bool? isReconciledInBusy,
  }) {
    return BusyReconciliationEntry(
      id: id,
      masterItemName: masterItemName,
      masterItemId: masterItemId,
      retiredItemName: retiredItemName,
      retiredItemId: retiredItemId,
      transferredQty: transferredQty,
      unit: unit,
      busyActionNote: busyActionNote,
      timestamp: timestamp,
      isReconciledInBusy: isReconciledInBusy ?? this.isReconciledInBusy,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'masterItemName': masterItemName,
      'masterItemId': masterItemId,
      'retiredItemName': retiredItemName,
      'retiredItemId': retiredItemId,
      'transferredQty': transferredQty,
      'unit': unit,
      'busyActionNote': busyActionNote,
      'timestamp': timestamp.toIso8601String(),
      'isReconciledInBusy': isReconciledInBusy,
    };
  }

  factory BusyReconciliationEntry.fromMap(Map<String, dynamic> map) {
    return BusyReconciliationEntry(
      id: map['id'] ?? '',
      masterItemName: map['masterItemName'] ?? '',
      masterItemId: map['masterItemId'] ?? '',
      retiredItemName: map['retiredItemName'] ?? '',
      retiredItemId: map['retiredItemId'] ?? '',
      transferredQty: (map['transferredQty'] is num) ? (map['transferredQty'] as num).toDouble() : 0.0,
      unit: map['unit'] ?? 'PCS',
      busyActionNote: map['busyActionNote'] ?? '',
      timestamp: DateTime.tryParse(map['timestamp'] ?? '') ?? DateTime.now(),
      isReconciledInBusy: map['isReconciledInBusy'] ?? false,
    );
  }
}

