import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import 'supabase_service.dart';

/// Status of a proposed stock rebalance
enum PackagingRebalanceStatus {
  ready,
  partialStockAvailable,
  insufficientStock,
  balanced,
}

/// A suggested parent-box to child-unit link discovered automatically from catalog names
class PackagingLinkSuggestion {
  final ItemModel parentItem;
  final ItemModel childItem;
  final double factor;
  final double confidence;
  final String reason;
  final String extractedParentPackaging;
  final String extractedChildPackaging;

  const PackagingLinkSuggestion({
    required this.parentItem,
    required this.childItem,
    required this.factor,
    required this.confidence,
    required this.reason,
    required this.extractedParentPackaging,
    required this.extractedChildPackaging,
  });

  String get pairKey => '${parentItem.id}_${childItem.id}';
}

/// A calculated rebalance proposal for an item with deficit/negative stock
class PackagingRebalanceProposal {
  final ItemModel parentItem;
  final ItemModel childItem;
  final double factor;
  final double childDeficit;
  final double boxesNeeded;
  final double boxesToConsume;
  final double unitsToGenerate;
  final double parentCurrentStock;
  final double parentProjectedStock;
  final double childCurrentStock;
  final double childProjectedStock;
  final PackagingRebalanceStatus status;
  final String message;

  const PackagingRebalanceProposal({
    required this.parentItem,
    required this.childItem,
    required this.factor,
    required this.childDeficit,
    required this.boxesNeeded,
    required this.boxesToConsume,
    required this.unitsToGenerate,
    required this.parentCurrentStock,
    required this.parentProjectedStock,
    required this.childCurrentStock,
    required this.childProjectedStock,
    required this.status,
    required this.message,
  });

  bool get canExecute => boxesToConsume > 0;
  bool get hasSufficientStock => status == PackagingRebalanceStatus.ready;
  bool get isPartial => status == PackagingRebalanceStatus.partialStockAvailable;
}

/// Stock impact for an individual component in a multi-item set conversion
class ComponentStockImpact {
  final ItemModel item;
  final double factor;
  final double currentStock;
  final double quantityChange; // negative if consumed, positive if generated
  final double projectedStock;
  final bool isSufficient;

  const ComponentStockImpact({
    required this.item,
    required this.factor,
    required this.currentStock,
    required this.quantityChange,
    required this.projectedStock,
    required this.isSufficient,
  });
}

/// Proposal for converting/rebalancing a composite multi-item set or kit
class MultiItemConversionProposal {
  final ItemModel parent;
  final List<PackagingComponent> components;
  final double quantity; // number of sets to assemble or disassemble
  final bool isAssembly; // true = Assemble parts -> Set, false = Disassemble Set -> parts
  final double parentCurrentStock;
  final double parentProjectedStock;
  final List<ComponentStockImpact> componentImpacts;
  final bool hasSufficientStock;
  final String message;

  const MultiItemConversionProposal({
    required this.parent,
    required this.components,
    required this.quantity,
    required this.isAssembly,
    required this.parentCurrentStock,
    required this.parentProjectedStock,
    required this.componentImpacts,
    required this.hasSufficientStock,
    required this.message,
  });

  bool get canExecute => quantity > 0 && hasSufficientStock;
}

/// Outcome of executing a stock journal conversion
class PackagingConversionResult {
  final bool success;
  final String voucherNo;
  final int itemsRebalanced;
  final double totalBoxesConsumed;
  final double totalUnitsGenerated;
  final String message;
  final List<StockLogModel> createdLogs;

  const PackagingConversionResult({
    required this.success,
    required this.voucherNo,
    required this.itemsRebalanced,
    required this.totalBoxesConsumed,
    required this.totalUnitsGenerated,
    required this.message,
    this.createdLogs = const [],
  });
}

class PackagingStockService {
  static final PackagingStockService _instance = PackagingStockService._internal();
  factory PackagingStockService() => _instance;
  PackagingStockService._internal();

  List<PackagingLinkModel> _links = [];
  File? _linksFile;
  bool _initialized = false;

  /// Returns cached list of active packaging & set links
  List<PackagingLinkModel> get currentLinks => List.unmodifiable(_links);

  /// Initializes persistent storage for packaging & set links
  Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _linksFile = File('${dir.path}/local_packaging_links.json');

      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        try {
          final cwdFile = File('local_packaging_links.json');
          if (await cwdFile.exists() && !(await _linksFile!.exists())) {
            await cwdFile.copy(_linksFile!.path);
          }
        } catch (_) {}
      }

      if (await _linksFile!.exists()) {
        final content = await _linksFile!.readAsString();
        if (content.trim().isNotEmpty) {
          final List<dynamic> jsonList = jsonDecode(content);
          _links = jsonList
              .map((e) => PackagingLinkModel.fromMap(e as Map<String, dynamic>))
              .toList();
        }
      }
    } catch (e) {
      debugPrint('Packaging links disk init warning: $e');
    }

    // Always sync with items that have legacy packaging fields set
    _syncLegacyItems();
    _initialized = true;
  }

  void _syncLegacyItems([List<ItemModel>? catalogItems]) {
    List<ItemModel> items = catalogItems ?? const [];
    if (items.isEmpty) {
      try {
        items = SupabaseService().currentItems;
      } catch (_) {}
    }
    if (items.isEmpty) return;

    final itemMap = {for (final it in items) it.id: it};
    bool changed = false;

    for (final child in items) {
      if (child.isPackagingChild) {
        final parentId = child.packagingParentId!;
        final parent = itemMap[parentId];
        final exists = _links.any((l) => l.parentId == parentId && l.childId == child.id);
        if (!exists) {
          _links.add(
            PackagingLinkModel(
              id: '${parentId}_${child.id}',
              parentId: parentId,
              parentName: parent?.name ?? 'Parent Item',
              childId: child.id,
              childName: child.name,
              factor: child.packagingFactor,
              childUnit: child.unit,
            ),
          );
          changed = true;
        }
      }
    }

    if (changed) {
      _saveLinks();
    }
  }

  Future<void> _saveLinks() async {
    try {
      final jsonStr = jsonEncode(_links.map((l) => l.toMap()).toList());
      if (_linksFile != null) {
        await _linksFile!.writeAsString(jsonStr);
      }
      if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
        try {
          await File('local_packaging_links.json').writeAsString(jsonStr);
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('Error saving packaging links: $e');
    }
  }

  /// Groups links into composite Parent Sets with their respective components
  List<PackagingSetGroup> getSetGroups(List<ItemModel> allItems) {
    _syncLegacyItems(allItems);
    final itemMap = {for (final it in allItems) it.id: it};
    final Map<String, List<PackagingComponent>> parentComponentMap = {};

    for (final link in _links) {
      final childItem = itemMap[link.childId];
      if (childItem == null) continue;
      parentComponentMap.putIfAbsent(link.parentId, () => []).add(
        PackagingComponent(
          linkId: link.id,
          item: childItem,
          factor: link.factor,
        ),
      );
    }

    final List<PackagingSetGroup> groups = [];
    for (final entry in parentComponentMap.entries) {
      final parentItem = itemMap[entry.key];
      if (parentItem == null) continue;
      groups.add(
        PackagingSetGroup(
          parent: parentItem,
          components: entry.value,
        ),
      );
    }

    // Sort by parent name
    groups.sort((a, b) => a.parent.name.compareTo(b.parent.name));
    return groups;
  }

  /// Regex pattern to detect packaging count and unit inside parentheses or prefixes
  /// E.g.: (8pkt) BOX, (12PKT) BOX, (16 PKT) BOX, (10pcs) BOX, (25 PAIR) BOX, (100 NOS) BOX
  static final RegExp _factorInBoxRegex = RegExp(
    r'\(?\b(\d+(?:\.\d+)?)\s*(pkt|pkts|pcs|pc|nos|no|pair|pairs|set|sets|kg|mtr|meter|meters)\b\)?\s*box\b',
    caseSensitive: false,
  );

  /// Secondary regex for "N PKT BOX" or "N PCS BOX" without parentheses
  static final RegExp _looseFactorRegex = RegExp(
    r'\b(\d+(?:\.\d+)?)\s*(pkt|pkts|pcs|pc|nos|no|pair|pairs|set|sets)\b',
    caseSensitive: false,
  );

  /// Strips packaging qualifiers from item name to get the canonical base stem
  static String extractBaseStem(String name) {
    String cleaned = name;

    // Remove (8pkt) BOX or (8 PKT) BOX or (Pkt) or (PCS)
    cleaned = cleaned.replaceAll(
      RegExp(r'\(\s*\d*\.?\d*\s*(?:pkt|pkts|pcs|pc|nos|no|pair|pairs|set|sets|kg|mtr|meter|meters)\s*\)', caseSensitive: false),
      ' ',
    );

    // Remove standalone packaging qualifiers
    cleaned = cleaned.replaceAll(
      RegExp(r'\b\d*\.?\d*\s*(?:pkt|pkts|pcs|pc|nos|no|pair|pairs|set|sets)\b\s*box\b', caseSensitive: false),
      ' ',
    );

    cleaned = cleaned.replaceAll(
      RegExp(r'\b(?:box|pkt|pkts|pcs|pc|nos|no|box/pkt)\b', caseSensitive: false),
      ' ',
    );

    // Normalize whitespace and quotes
    cleaned = cleaned.replaceAll(RegExp(r'["\(\)\-_/]+'), ' ');
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();

    return cleaned;
  }

  /// Scans catalog items and auto-detects potential Parent Box ↔ Child Unit links
  static List<PackagingLinkSuggestion> detectPackagingLinks(List<ItemModel> items) {
    final List<PackagingLinkSuggestion> suggestions = [];
    final Map<String, List<ItemModel>> baseStemGroups = {};

    for (final item in items) {
      final stem = extractBaseStem(item.name);
      if (stem.length < 3) continue;
      baseStemGroups.putIfAbsent(stem, () => []).add(item);
    }

    for (final entry in baseStemGroups.entries) {
      final groupItems = entry.value;
      if (groupItems.length < 2) continue;

      // Classify items into box candidates and unit candidates
      final List<(ItemModel item, double factor, String matchStr)> boxCandidates = [];
      final List<ItemModel> unitCandidates = [];

      for (final item in groupItems) {
        final upperName = item.name.toUpperCase();
        final upperUnit = item.unit.toUpperCase();

        // Check for factor in name
        final match = _factorInBoxRegex.firstMatch(item.name);
        if (match != null) {
          final factor = double.tryParse(match.group(1) ?? '') ?? 0.0;
          if (factor > 1.0) {
            boxCandidates.add((item, factor, match.group(0) ?? ''));
            continue;
          }
        }

        // Check if item is designated as BOX
        final isBox = upperName.contains('BOX') || upperUnit == 'BOX';
        if (isBox) {
          // Check if loose factor is present
          final looseMatch = _looseFactorRegex.firstMatch(item.name);
          final factor = looseMatch != null ? (double.tryParse(looseMatch.group(1) ?? '') ?? 0.0) : 0.0;
          boxCandidates.add((item, factor > 1.0 ? factor : 0.0, isBox ? 'BOX' : ''));
        } else {
          // Unit candidate (PKT, PCS, NOS, etc.)
          final isUnitCandidate = upperName.contains('(PKT)') ||
              upperName.contains('PKT') ||
              upperName.contains('PCS') ||
              upperName.contains('(PCS)') ||
              upperUnit == 'PKT' ||
              upperUnit == 'PCS' ||
              upperUnit == 'NOS';
          if (isUnitCandidate) {
            unitCandidates.add(item);
          }
        }
      }

      // Match box candidates with unit candidates
      for (final boxEntry in boxCandidates) {
        final parent = boxEntry.$1;
        final factor = boxEntry.$2;
        final boxTag = boxEntry.$3;

        for (final child in unitCandidates) {
          if (parent.id == child.id) continue;

          // If child is already linked to this parent with this factor, skip
          if (child.packagingParentId == parent.id && child.packagingFactor == factor) {
            continue;
          }

          // Ensure they don't match identical strings
          if (parent.name.trim().toLowerCase() == child.name.trim().toLowerCase()) {
            continue;
          }

          final bool hasExplicitFactor = factor > 1.0;
          final double effectiveFactor = hasExplicitFactor ? factor : 10.0;
          final double confidence = hasExplicitFactor ? 1.0 : 0.75;
          final String reason = hasExplicitFactor
              ? 'Found $factor units in "${parent.name}" matching "${child.name}"'
              : 'Matched base name between BOX and ${child.unit} item';

          suggestions.add(
            PackagingLinkSuggestion(
              parentItem: parent,
              childItem: child,
              factor: effectiveFactor,
              confidence: confidence,
              reason: reason,
              extractedParentPackaging: boxTag,
              extractedChildPackaging: child.unit,
            ),
          );
        }
      }
    }

    // Sort by confidence descending, then by parent name
    suggestions.sort((a, b) {
      final confCmp = b.confidence.compareTo(a.confidence);
      if (confCmp != 0) return confCmp;
      return a.parentItem.name.compareTo(b.parentItem.name);
    });

    return suggestions;
  }

  /// Calculates End-of-Day or on-demand rebalance proposals for linked items
  static List<PackagingRebalanceProposal> calculateRebalanceProposals({
    required List<ItemModel> items,
    bool includeNonNegative = false,
  }) {
    final Map<String, ItemModel> itemMap = {for (final it in items) it.id: it};
    final List<PackagingRebalanceProposal> proposals = [];

    // Find all items that are linked to a parent box
    for (final child in items) {
      if (!child.isPackagingChild) continue;
      final parentId = child.packagingParentId!;
      final parent = itemMap[parentId];
      if (parent == null) continue;

      final factor = child.packagingFactor;
      if (factor <= 0) continue;

      final childStock = child.stock;
      final parentStock = parent.stock;

      if (childStock >= 0 && !includeNonNegative) {
        continue;
      }

      final double deficit = childStock < 0 ? -childStock : 0.0;
      final double boxesNeeded = deficit > 0 ? (deficit / factor).ceilToDouble() : 0.0;

      double boxesToConsume = 0.0;
      PackagingRebalanceStatus status;
      String message;

      if (deficit <= 0) {
        status = PackagingRebalanceStatus.balanced;
        message = 'Stock is currently balanced (${childStock.toStringAsFixed(0)} ${child.unit})';
      } else if (parentStock >= boxesNeeded) {
        boxesToConsume = boxesNeeded;
        status = PackagingRebalanceStatus.ready;
        message = 'Ready to rebalance: open ${boxesToConsume.toStringAsFixed(0)} box(es) to cover deficit';
      } else if (parentStock > 0) {
        boxesToConsume = parentStock.floorToDouble();
        if (boxesToConsume > 0) {
          status = PackagingRebalanceStatus.partialStockAvailable;
          message = 'Partial rebalance: only ${boxesToConsume.toStringAsFixed(0)} box(es) available in parent stock';
        } else {
          status = PackagingRebalanceStatus.insufficientStock;
          message = 'Parent stock (${parentStock.toStringAsFixed(1)}) is insufficient for full box conversion';
        }
      } else {
        status = PackagingRebalanceStatus.insufficientStock;
        message = 'Parent box stock is empty or negative (${parentStock.toStringAsFixed(0)})';
      }

      final double unitsToGenerate = boxesToConsume * factor;
      final double parentProjected = parentStock - boxesToConsume;
      final double childProjected = childStock + unitsToGenerate;

      proposals.add(
        PackagingRebalanceProposal(
          parentItem: parent,
          childItem: child,
          factor: factor,
          childDeficit: deficit,
          boxesNeeded: boxesNeeded,
          boxesToConsume: boxesToConsume,
          unitsToGenerate: unitsToGenerate,
          parentCurrentStock: parentStock,
          parentProjectedStock: parentProjected,
          childCurrentStock: childStock,
          childProjectedStock: childProjected,
          status: status,
          message: message,
        ),
      );
    }

    // Sort: proposals ready to execute first, then by highest deficit
    proposals.sort((a, b) {
      if (a.canExecute && !b.canExecute) return -1;
      if (!a.canExecute && b.canExecute) return 1;
      return b.childDeficit.compareTo(a.childDeficit);
    });

    return proposals;
  }

  /// Calculates a manual conversion (Unpack boxes into units, or repack units into boxes)
  static PackagingRebalanceProposal calculateManualConversion({
    required ItemModel parent,
    required ItemModel child,
    required double factor,
    required double quantity,
    required bool unpackBoxesToUnits,
  }) {
    if (unpackBoxesToUnits) {
      final boxesToConsume = quantity;
      final unitsToGenerate = quantity * factor;
      final parentProjected = parent.stock - boxesToConsume;
      final childProjected = child.stock + unitsToGenerate;

      PackagingRebalanceStatus status;
      String msg;
      if (parent.stock >= boxesToConsume) {
        status = PackagingRebalanceStatus.ready;
        msg = 'Unpack ${boxesToConsume.toStringAsFixed(0)} box(es) into ${unitsToGenerate.toStringAsFixed(0)} ${child.unit}';
      } else {
        status = PackagingRebalanceStatus.insufficientStock;
        msg = 'Parent stock has only ${parent.stock.toStringAsFixed(0)} box(es); cannot unpack $boxesToConsume';
      }

      return PackagingRebalanceProposal(
        parentItem: parent,
        childItem: child,
        factor: factor,
        childDeficit: 0,
        boxesNeeded: boxesToConsume,
        boxesToConsume: boxesToConsume,
        unitsToGenerate: unitsToGenerate,
        parentCurrentStock: parent.stock,
        parentProjectedStock: parentProjected,
        childCurrentStock: child.stock,
        childProjectedStock: childProjected,
        status: status,
        message: msg,
      );
    } else {
      final boxesToGenerate = quantity;
      final unitsToConsume = quantity * factor;
      final parentProjected = parent.stock + boxesToGenerate;
      final childProjected = child.stock - unitsToConsume;

      PackagingRebalanceStatus status;
      String msg;
      if (child.stock >= unitsToConsume) {
        status = PackagingRebalanceStatus.ready;
        msg = 'Repack ${unitsToConsume.toStringAsFixed(0)} ${child.unit} into ${boxesToGenerate.toStringAsFixed(0)} box(es)';
      } else {
        status = PackagingRebalanceStatus.insufficientStock;
        msg = 'Child stock has only ${child.stock.toStringAsFixed(0)} ${child.unit}; cannot repack $unitsToConsume';
      }

      return PackagingRebalanceProposal(
        parentItem: parent,
        childItem: child,
        factor: factor,
        childDeficit: 0,
        boxesNeeded: boxesToGenerate,
        boxesToConsume: -boxesToGenerate,
        unitsToGenerate: -unitsToConsume,
        parentCurrentStock: parent.stock,
        parentProjectedStock: parentProjected,
        childCurrentStock: child.stock,
        childProjectedStock: childProjected,
        status: status,
        message: msg,
      );
    }
  }

  /// Calculates a multi-item composite set conversion (Assembly or Disassembly)
  static MultiItemConversionProposal calculateMultiItemConversion({
    required ItemModel parent,
    required List<PackagingComponent> components,
    required double quantity,
    required bool isAssembly,
  }) {
    if (components.isEmpty) {
      return MultiItemConversionProposal(
        parent: parent,
        components: components,
        quantity: quantity,
        isAssembly: isAssembly,
        parentCurrentStock: parent.stock,
        parentProjectedStock: parent.stock,
        componentImpacts: [],
        hasSufficientStock: false,
        message: 'No components linked to this set.',
      );
    }

    if (isAssembly) {
      // Assemble: Consume components, produce parent set
      final parentProjected = parent.stock + quantity;
      bool allSufficient = true;
      final List<ComponentStockImpact> impacts = [];

      for (final comp in components) {
        final needed = quantity * comp.factor;
        final compProjected = comp.item.stock - needed;
        final sufficient = comp.item.stock >= needed;
        if (!sufficient) allSufficient = false;

        impacts.add(
          ComponentStockImpact(
            item: comp.item,
            factor: comp.factor,
            currentStock: comp.item.stock,
            quantityChange: -needed,
            projectedStock: compProjected,
            isSufficient: sufficient,
          ),
        );
      }

      final msg = allSufficient
          ? 'Assemble ${quantity.toStringAsFixed(0)} ${parent.unit} of "${parent.name}"'
          : 'Insufficient stock in some components to assemble ${quantity.toStringAsFixed(0)} sets.';

      return MultiItemConversionProposal(
        parent: parent,
        components: components,
        quantity: quantity,
        isAssembly: isAssembly,
        parentCurrentStock: parent.stock,
        parentProjectedStock: parentProjected,
        componentImpacts: impacts,
        hasSufficientStock: allSufficient,
        message: msg,
      );
    } else {
      // Disassemble / Unpack: Consume parent set, produce components
      final parentProjected = parent.stock - quantity;
      final bool parentSufficient = parent.stock >= quantity;
      final List<ComponentStockImpact> impacts = [];

      for (final comp in components) {
        final produced = quantity * comp.factor;
        final compProjected = comp.item.stock + produced;

        impacts.add(
          ComponentStockImpact(
            item: comp.item,
            factor: comp.factor,
            currentStock: comp.item.stock,
            quantityChange: produced,
            projectedStock: compProjected,
            isSufficient: true,
          ),
        );
      }

      final msg = parentSufficient
          ? 'Unpack ${quantity.toStringAsFixed(0)} ${parent.unit} of "${parent.name}" into components'
          : 'Parent set stock (${parent.stock.toStringAsFixed(0)}) is less than requested quantity ($quantity).';

      return MultiItemConversionProposal(
        parent: parent,
        components: components,
        quantity: quantity,
        isAssembly: isAssembly,
        parentCurrentStock: parent.stock,
        parentProjectedStock: parentProjected,
        componentImpacts: impacts,
        hasSufficientStock: parentSufficient,
        message: msg,
      );
    }
  }

  /// Creates paired StockLogModel entries for a packaging conversion
  static (StockLogModel parentLog, StockLogModel childLog) createStockJournalLogs({
    required ItemModel parent,
    required ItemModel child,
    required double boxesConsumed,
    required double unitsGenerated,
    required String voucherNo,
    String? note,
  }) {
    final now = DateTime.now();
    final bool isUnpack = boxesConsumed >= 0;

    final parentAction = isUnpack
        ? 'Packaging Conversion (Break Box: -${boxesConsumed.toStringAsFixed(0)})'
        : 'Packaging Conversion (Repack into Box: +${(-boxesConsumed).toStringAsFixed(0)})';

    final childAction = isUnpack
        ? 'Packaging Conversion (Unpacked from Box: +${unitsGenerated.toStringAsFixed(0)})'
        : 'Packaging Conversion (Repacked into Box: -${(-unitsGenerated).toStringAsFixed(0)})';

    final parentLog = StockLogModel(
      id: 'pkg_parent_${voucherNo}_${parent.id}',
      itemId: parent.id,
      itemName: parent.name,
      action: parentAction,
      change: -boxesConsumed,
      balance: parent.stock - boxesConsumed,
      unit: parent.unit,
      timestamp: now,
      partyName: note ?? 'Internal Conversion (Box ➔ Pcs)',
      voucherType: 'Stock Journal (Packaging)',
      voucherNo: voucherNo,
      affectsStock: true,
    );

    final childLog = StockLogModel(
      id: 'pkg_child_${voucherNo}_${child.id}',
      itemId: child.id,
      itemName: child.name,
      action: childAction,
      change: unitsGenerated,
      balance: child.stock + unitsGenerated,
      unit: child.unit,
      timestamp: now,
      partyName: note ?? 'Internal Conversion (Box ➔ Pcs)',
      voucherType: 'Stock Journal (Packaging)',
      voucherNo: voucherNo,
      affectsStock: true,
    );

    return (parentLog, childLog);
  }

  /// Generates a standardized voucher number for internal stock journals
  static String generateVoucherNo() {
    final now = DateTime.now();
    final dateStr = '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final rand = (now.microsecond % 9000 + 1000).toString();
    return 'PKG-$dateStr-$rand';
  }

  /// Executes a single rebalance proposal, updating local and cloud stocks and recording audit logs
  Future<PackagingConversionResult> executeRebalanceProposal(
    PackagingRebalanceProposal proposal, {
    String? customVoucherNo,
  }) async {
    if (!proposal.canExecute) {
      return const PackagingConversionResult(
        success: false,
        voucherNo: '',
        itemsRebalanced: 0,
        totalBoxesConsumed: 0,
        totalUnitsGenerated: 0,
        message: 'Cannot execute proposal: insufficient parent stock or 0 boxes to consume.',
      );
    }

    final voucherNo = customVoucherNo ?? generateVoucherNo();
    final logs = createStockJournalLogs(
      parent: proposal.parentItem,
      child: proposal.childItem,
      boxesConsumed: proposal.boxesToConsume,
      unitsGenerated: proposal.unitsToGenerate,
      voucherNo: voucherNo,
    );

    final supabaseService = SupabaseService();

    // 1. Update parent stock
    final parentOk = await supabaseService.updateItemStock(
      proposal.parentItem.id,
      proposal.parentProjectedStock,
    );

    // 2. Update child stock
    final childOk = await supabaseService.updateItemStock(
      proposal.childItem.id,
      proposal.childProjectedStock,
    );

    if (!parentOk || !childOk) {
      return PackagingConversionResult(
        success: false,
        voucherNo: voucherNo,
        itemsRebalanced: 0,
        totalBoxesConsumed: 0,
        totalUnitsGenerated: 0,
        message: 'Failed to update item stocks in database.',
      );
    }

    // 3. Log stock changes
    await supabaseService.logStockChange(logs.$1);
    await supabaseService.logStockChange(logs.$2);

    return PackagingConversionResult(
      success: true,
      voucherNo: voucherNo,
      itemsRebalanced: 1,
      totalBoxesConsumed: proposal.boxesToConsume,
      totalUnitsGenerated: proposal.unitsToGenerate,
      message: 'Successfully converted ${proposal.boxesToConsume.toStringAsFixed(0)} box(es) into ${proposal.unitsToGenerate.toStringAsFixed(0)} ${proposal.childItem.unit}.',
      createdLogs: [logs.$1, logs.$2],
    );
  }

  /// Executes a multi-item set conversion (Assembling or Disassembling a Set)
  Future<PackagingConversionResult> executeMultiItemConversion(
    MultiItemConversionProposal proposal, {
    String? customVoucherNo,
  }) async {
    if (proposal.quantity <= 0) {
      return const PackagingConversionResult(
        success: false,
        voucherNo: '',
        itemsRebalanced: 0,
        totalBoxesConsumed: 0,
        totalUnitsGenerated: 0,
        message: 'Invalid conversion quantity.',
      );
    }

    final voucherNo = customVoucherNo ?? generateVoucherNo();
    final supabase = SupabaseService();
    final now = DateTime.now();
    final List<StockLogModel> logs = [];

    // 1. Update Parent Stock
    final parentOk = await supabase.updateItemStock(
      proposal.parent.id,
      proposal.parentProjectedStock,
    );
    if (!parentOk) {
      return PackagingConversionResult(
        success: false,
        voucherNo: voucherNo,
        itemsRebalanced: 0,
        totalBoxesConsumed: 0,
        totalUnitsGenerated: 0,
        message: 'Failed to update parent stock in database.',
      );
    }

    final parentAction = proposal.isAssembly
        ? 'Set Assembly (Produced: +${proposal.quantity.toStringAsFixed(0)})'
        : 'Set Disassembly (Unpacked: -${proposal.quantity.toStringAsFixed(0)})';

    logs.add(
      StockLogModel(
        id: 'set_parent_${voucherNo}_${proposal.parent.id}',
        itemId: proposal.parent.id,
        itemName: proposal.parent.name,
        action: parentAction,
        change: proposal.isAssembly ? proposal.quantity : -proposal.quantity,
        balance: proposal.parentProjectedStock,
        unit: proposal.parent.unit,
        timestamp: now,
        partyName: proposal.isAssembly ? 'Internal Assembly (Parts ➔ Set)' : 'Internal Disassembly (Set ➔ Parts)',
        voucherType: 'Stock Journal (Set Assembly)',
        voucherNo: voucherNo,
        affectsStock: true,
      ),
    );

    // 2. Update all components
    double totalChildUnits = 0;
    for (final impact in proposal.componentImpacts) {
      final compOk = await supabase.updateItemStock(
        impact.item.id,
        impact.projectedStock,
      );
      if (!compOk) {
        debugPrint('Failed to update component ${impact.item.name} stock');
      }

      totalChildUnits += impact.quantityChange.abs();
      final childAction = proposal.isAssembly
          ? 'Set Assembly (Consumed for Set: ${impact.quantityChange.toStringAsFixed(0)})'
          : 'Set Disassembly (Generated from Set: +${impact.quantityChange.toStringAsFixed(0)})';

      logs.add(
        StockLogModel(
          id: 'set_comp_${voucherNo}_${impact.item.id}',
          itemId: impact.item.id,
          itemName: impact.item.name,
          action: childAction,
          change: impact.quantityChange,
          balance: impact.projectedStock,
          unit: impact.item.unit,
          timestamp: now,
          partyName: proposal.isAssembly ? 'Internal Assembly (Parts ➔ Set)' : 'Internal Disassembly (Set ➔ Parts)',
          voucherType: 'Stock Journal (Set Assembly)',
          voucherNo: voucherNo,
          affectsStock: true,
        ),
      );
    }

    // 3. Log all stock changes
    for (final log in logs) {
      await supabase.logStockChange(log);
    }

    final actionLabel = proposal.isAssembly ? 'assembled' : 'unpacked';
    return PackagingConversionResult(
      success: true,
      voucherNo: voucherNo,
      itemsRebalanced: 1 + proposal.components.length,
      totalBoxesConsumed: proposal.isAssembly ? 0 : proposal.quantity,
      totalUnitsGenerated: proposal.isAssembly ? proposal.quantity : totalChildUnits,
      message: 'Successfully $actionLabel ${proposal.quantity.toStringAsFixed(0)} ${proposal.parent.unit} of "${proposal.parent.name}" across ${proposal.components.length} component item(s).',
      createdLogs: logs,
    );
  }

  /// Executes multiple rebalance proposals in a single batch
  Future<PackagingConversionResult> executeBatchRebalance(
    List<PackagingRebalanceProposal> proposals,
  ) async {
    final executable = proposals.where((p) => p.canExecute).toList();
    if (executable.isEmpty) {
      return const PackagingConversionResult(
        success: false,
        voucherNo: '',
        itemsRebalanced: 0,
        totalBoxesConsumed: 0,
        totalUnitsGenerated: 0,
        message: 'No executable rebalance proposals found.',
      );
    }

    final voucherNo = generateVoucherNo();
    int count = 0;
    double totalBoxes = 0;
    double totalUnits = 0;
    final List<StockLogModel> allLogs = [];

    for (final prop in executable) {
      final res = await executeRebalanceProposal(prop, customVoucherNo: voucherNo);
      if (res.success) {
        count++;
        totalBoxes += prop.boxesToConsume;
        totalUnits += prop.unitsToGenerate;
        allLogs.addAll(res.createdLogs);
      }
    }

    return PackagingConversionResult(
      success: count > 0,
      voucherNo: voucherNo,
      itemsRebalanced: count,
      totalBoxesConsumed: totalBoxes,
      totalUnitsGenerated: totalUnits,
      message: 'Batch rebalance complete: converted $totalBoxes box(es) across $count item(s).',
      createdLogs: allLogs,
    );
  }

  /// Links a child item to a parent box item with a packaging factor.
  /// Never mutates stock automatically unless requested.
  Future<bool> linkPackaging({
    required String childId,
    required String parentId,
    required double factor,
    String? parentName,
    String? childName,
  }) async {
    await ensureInitialized();
    ItemModel? child;
    ItemModel? parent;
    try {
      final supabaseService = SupabaseService();
      child = supabaseService.currentItems.where((e) => e.id == childId).firstOrNull;
      parent = supabaseService.currentItems.where((e) => e.id == parentId).firstOrNull;
    } catch (_) {}

    final resolvedParentName = parentName ?? parent?.name ?? 'Parent Item';
    final resolvedChildName = childName ?? child?.name ?? 'Child Item';

    // 1. Update or insert into persistent links list
    final linkId = '${parentId}_$childId';
    final idx = _links.indexWhere((l) => l.parentId == parentId && l.childId == childId);
    final newLink = PackagingLinkModel(
      id: linkId,
      parentId: parentId,
      parentName: resolvedParentName,
      childId: childId,
      childName: resolvedChildName,
      factor: factor,
      childUnit: child?.unit ?? 'PCS',
    );

    if (idx != -1) {
      _links[idx] = newLink;
    } else {
      _links.add(newLink);
    }
    await _saveLinks();

    // 2. Maintain backward compatibility in Supabase ItemModel for primary parent
    if (child != null && (child.packagingParentId == null || child.packagingParentId == parentId)) {
      try {
        final updated = child.copyWith(
          packagingParentId: parentId,
          packagingFactor: factor,
        );
        await SupabaseService().updateItemWithAudit(child, updated);
      } catch (_) {}
    }

    return true;
  }

  /// Links multiple component items to a parent set / kit.
  /// Never mutates stock automatically unless requested.
  Future<bool> linkMultipleComponents({
    required String parentId,
    required List<(String childId, double factor)> components,
  }) async {
    await ensureInitialized();
    ItemModel? parent;
    try {
      parent = SupabaseService().currentItems.where((e) => e.id == parentId).firstOrNull;
    } catch (_) {}
    final parentName = parent?.name ?? 'Assembly Set';

    for (final comp in components) {
      final childId = comp.$1;
      final factor = comp.$2;
      ItemModel? child;
      try {
        child = SupabaseService().currentItems.where((e) => e.id == childId).firstOrNull;
      } catch (_) {}

      final linkId = '${parentId}_$childId';
      final idx = _links.indexWhere((l) => l.parentId == parentId && l.childId == childId);
      final newLink = PackagingLinkModel(
        id: linkId,
        parentId: parentId,
        parentName: parentName,
        childId: childId,
        childName: child?.name ?? 'Component Item',
        factor: factor,
        childUnit: child?.unit ?? 'PCS',
      );

      if (idx != -1) {
        _links[idx] = newLink;
      } else {
        _links.add(newLink);
      }

      // Backward compatible item fields if not already assigned to another parent
      if (child != null && (child.packagingParentId == null || child.packagingParentId == parentId)) {
        try {
          final updated = child.copyWith(
            packagingParentId: parentId,
            packagingFactor: factor,
          );
          await SupabaseService().updateItemWithAudit(child, updated);
        } catch (_) {}
      }
    }

    await _saveLinks();
    return true;
  }

  /// Links components with an explicit user option to adjust stock quantities now.
  /// If [adjustStockNow] is false, stock remains completely untouched.
  Future<PackagingConversionResult?> linkComponentsWithOptionalAdjustment({
    required ItemModel parent,
    required List<(ItemModel item, double factor)> components,
    bool adjustStockNow = false,
    bool isAssembly = true,
    double quantityToAdjust = 0.0,
  }) async {
    // 1. Establish the links
    final componentTuples = components.map((c) => (c.$1.id, c.$2)).toList();
    final linkOk = await linkMultipleComponents(
      parentId: parent.id,
      components: componentTuples,
    );
    if (!linkOk) return null;

    // 2. Adjust stock ONLY if requested explicitly
    if (adjustStockNow && quantityToAdjust > 0) {
      final packagingComponents = components
          .map((c) => PackagingComponent(
                linkId: '${parent.id}_${c.$1.id}',
                item: c.$1,
                factor: c.$2,
              ))
          .toList();

      final proposal = calculateMultiItemConversion(
        parent: parent,
        components: packagingComponents,
        quantity: quantityToAdjust,
        isAssembly: isAssembly,
      );

      return executeMultiItemConversion(proposal);
    }

    return null;
  }

  /// Removes packaging link between a specific parent and child item.
  /// Never modifies item stock balances.
  Future<bool> unlinkPackaging({
    required String parentId,
    required String childId,
  }) async {
    await ensureInitialized();

    // 1. Remove from _links
    _links.removeWhere((l) => l.parentId == parentId && l.childId == childId);
    await _saveLinks();

    // 2. Update child item model in SupabaseService if it referenced this parent
    try {
      final supabaseService = SupabaseService();
      final child = supabaseService.currentItems.where((e) => e.id == childId).firstOrNull;
      if (child != null && child.packagingParentId == parentId) {
        // Check if child has another active link
        final remaining = _links.where((l) => l.childId == childId).firstOrNull;
        if (remaining != null) {
          final updated = child.copyWith(
            packagingParentId: remaining.parentId,
            packagingFactor: remaining.factor,
          );
          await supabaseService.updateItemWithAudit(child, updated);
        } else {
          final updated = child.copyWith(
            clearPackagingParent: true,
            packagingFactor: 0.0,
          );
          await supabaseService.updateItemWithAudit(child, updated);
        }
      }
    } catch (_) {}

    return true;
  }

  /// Delinks an entire set (all component items connected to this parent)
  Future<bool> unlinkEntireSet(String parentId) async {
    await ensureInitialized();

    final removedLinks = _links.where((l) => l.parentId == parentId).toList();
    _links.removeWhere((l) => l.parentId == parentId);
    await _saveLinks();

    try {
      final supabaseService = SupabaseService();
      for (final link in removedLinks) {
        final child = supabaseService.currentItems.where((e) => e.id == link.childId).firstOrNull;
        if (child != null && child.packagingParentId == parentId) {
          final remaining = _links.where((l) => l.childId == child.id).firstOrNull;
          if (remaining != null) {
            final updated = child.copyWith(
              packagingParentId: remaining.parentId,
              packagingFactor: remaining.factor,
            );
            await supabaseService.updateItemWithAudit(child, updated);
          } else {
            final updated = child.copyWith(
              clearPackagingParent: true,
              packagingFactor: 0.0,
            );
            await supabaseService.updateItemWithAudit(child, updated);
          }
        }
      }
    } catch (_) {}

    return true;
  }

  /// Batch links multiple suggested pairs
  Future<int> batchAcceptSuggestions(List<PackagingLinkSuggestion> suggestions) async {
    int linked = 0;
    for (final s in suggestions) {
      final ok = await linkPackaging(
        childId: s.childItem.id,
        parentId: s.parentItem.id,
        factor: s.factor,
      );
      if (ok) linked++;
    }
    return linked;
  }
}
