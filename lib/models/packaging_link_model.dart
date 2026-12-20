import 'item_model.dart';

/// Represents a persistent link between a Parent (e.g. Set, Assembly, Box, Kit)
/// and a Child Component (e.g. Piece, Packet, Hardware Part).
/// A single Parent item can have multiple linked Child items (e.g., 1 Set = 2 Bolts + 4 Washers).
class PackagingLinkModel {
  final String id;
  final String parentId;
  final String parentName;
  final String childId;
  final String childName;
  final double factor;
  final String childUnit;
  final DateTime createdAt;

  PackagingLinkModel({
    required this.id,
    required this.parentId,
    required this.parentName,
    required this.childId,
    required this.childName,
    required this.factor,
    this.childUnit = 'PCS',
    DateTime? createdAt,
  }) : createdAt = createdAt ?? DateTime.now();

  factory PackagingLinkModel.fromMap(Map<String, dynamic> map) {
    final parentId = map['parentId']?.toString() ?? map['parent_id']?.toString() ?? '';
    final childId = map['childId']?.toString() ?? map['child_id']?.toString() ?? '';
    final id = map['id']?.toString() ?? '${parentId}_$childId';

    return PackagingLinkModel(
      id: id,
      parentId: parentId,
      parentName: map['parentName']?.toString() ?? map['parent_name']?.toString() ?? '',
      childId: childId,
      childName: map['childName']?.toString() ?? map['child_name']?.toString() ?? '',
      factor: (map['factor'] is num)
          ? (map['factor'] as num).toDouble()
          : (double.tryParse(map['factor']?.toString() ?? '1') ?? 1.0),
      childUnit: map['childUnit']?.toString() ?? map['child_unit']?.toString() ?? 'PCS',
      createdAt: map['createdAt'] != null
          ? DateTime.tryParse(map['createdAt'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'parentId': parentId,
      'parentName': parentName,
      'childId': childId,
      'childName': childName,
      'factor': (factor % 1 == 0) ? factor.toInt() : factor,
      'childUnit': childUnit,
      'createdAt': createdAt.toIso8601String(),
    };
  }

  PackagingLinkModel copyWith({
    String? id,
    String? parentId,
    String? parentName,
    String? childId,
    String? childName,
    double? factor,
    String? childUnit,
    DateTime? createdAt,
  }) {
    return PackagingLinkModel(
      id: id ?? this.id,
      parentId: parentId ?? this.parentId,
      parentName: parentName ?? this.parentName,
      childId: childId ?? this.childId,
      childName: childName ?? this.childName,
      factor: factor ?? this.factor,
      childUnit: childUnit ?? this.childUnit,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PackagingLinkModel &&
          runtimeType == other.runtimeType &&
          parentId == other.parentId &&
          childId == other.childId;

  @override
  int get hashCode => parentId.hashCode ^ childId.hashCode;
}

/// A component inside a composite set / assembly
class PackagingComponent {
  final String linkId;
  final ItemModel item;
  final double factor;

  const PackagingComponent({
    required this.linkId,
    required this.item,
    required this.factor,
  });
}

/// A Parent Set/Box item grouped with all its component child items
class PackagingSetGroup {
  final ItemModel parent;
  final List<PackagingComponent> components;

  const PackagingSetGroup({
    required this.parent,
    required this.components,
  });

  bool get isMultiComponent => components.length > 1;
  int get componentCount => components.length;
}

