import 'item_model.dart';

enum StockRiskLevel {
  outOfStock, // Stock <= 0
  critical, // Stock > 0 but days remaining <= 7
  low, // Stock > 0 and stock <= safety threshold or days remaining <= 14
  healthy, // Ample stock
}

class StockRequirementItem {
  final ItemModel item;
  final double currentStock;
  final double dailyVelocity;
  final int? daysRemaining;
  final double recommendedReorder;
  final StockRiskLevel riskLevel;
  final double totalDispatched30Days;
  final DateTime? lastDispatchedAt;
  final double historicalDemandSince2022;
  final int historicalDemandYears;

  const StockRequirementItem({
    required this.item,
    required this.currentStock,
    required this.dailyVelocity,
    this.daysRemaining,
    required this.recommendedReorder,
    required this.riskLevel,
    required this.totalDispatched30Days,
    this.lastDispatchedAt,
    this.historicalDemandSince2022 = 0,
    this.historicalDemandYears = 0,
  });

  StockRequirementItem copyWith({
    ItemModel? item,
    double? currentStock,
    double? dailyVelocity,
    int? daysRemaining,
    double? recommendedReorder,
    StockRiskLevel? riskLevel,
    double? totalDispatched30Days,
    DateTime? lastDispatchedAt,
    double? historicalDemandSince2022,
    int? historicalDemandYears,
  }) {
    return StockRequirementItem(
      item: item ?? this.item,
      currentStock: currentStock ?? this.currentStock,
      dailyVelocity: dailyVelocity ?? this.dailyVelocity,
      daysRemaining: daysRemaining ?? this.daysRemaining,
      recommendedReorder: recommendedReorder ?? this.recommendedReorder,
      riskLevel: riskLevel ?? this.riskLevel,
      totalDispatched30Days:
          totalDispatched30Days ?? this.totalDispatched30Days,
      lastDispatchedAt: lastDispatchedAt ?? this.lastDispatchedAt,
      historicalDemandSince2022:
          historicalDemandSince2022 ?? this.historicalDemandSince2022,
      historicalDemandYears:
          historicalDemandYears ?? this.historicalDemandYears,
    );
  }

  factory StockRequirementItem.manual({
    required ItemModel item,
    required double reorderQty,
  }) {
    return StockRequirementItem(
      item: item,
      currentStock: item.stock,
      dailyVelocity: 0,
      daysRemaining: null,
      recommendedReorder: reorderQty,
      riskLevel: item.stock <= 0
          ? StockRiskLevel.outOfStock
          : (item.stock <= 10 ? StockRiskLevel.critical : StockRiskLevel.low),
      totalDispatched30Days: 0,
      historicalDemandSince2022: 0,
      historicalDemandYears: 0,
    );
  }

  bool get needsReorder => riskLevel != StockRiskLevel.healthy;

  String get riskLabel {
    switch (riskLevel) {
      case StockRiskLevel.outOfStock:
        return 'OUT OF STOCK';
      case StockRiskLevel.critical:
        return 'CRITICAL (${daysRemaining ?? 0}d left)';
      case StockRiskLevel.low:
        return daysRemaining != null
            ? 'LOW (${daysRemaining}d left)'
            : 'LOW STOCK';
      case StockRiskLevel.healthy:
        return 'HEALTHY';
    }
  }
}

class StockRequirementSummary {
  final List<StockRequirementItem> allItems;
  final List<StockRequirementItem> requirementItems;
  final int outOfStockCount;
  final int criticalCount;
  final int lowStockCount;
  final double totalReorderUnits;

  const StockRequirementSummary({
    required this.allItems,
    required this.requirementItems,
    required this.outOfStockCount,
    required this.criticalCount,
    required this.lowStockCount,
    required this.totalReorderUnits,
  });

  int get totalAtRiskCount => outOfStockCount + criticalCount + lowStockCount;
}
