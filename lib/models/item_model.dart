import '../utils/unit_helper.dart';

class ItemModel {
  final String id;
  final String name;
  final String alias;
  final String group;
  final double stock;
  final String length;
  final String codeType;
  final String secret;
  final String unit;
  final String mrp;
  final String hsnCode;
  final String format;

  // Pricing fields (from BUSY Master1 & ERP)
  final double salePrice;
  final double purchasePrice; // Landed cost: Bill rate + transport cost

  /// Effective purchase price: returns master purchase price if > 0,
  /// otherwise falls back to last purchase rate from supplier bills.
  double get effectivePurchasePrice =>
      purchasePrice > 0 ? purchasePrice : lastPurchaseRate;

  // Supplier memory fields for intelligent PO generation
  final String lastSupplier;
  final double lastPurchaseRate;
  final String lastPurchaseDate;
  final String lastPurchaseInvoice;

  // Packaging & Box-to-Piece Conversion fields
  final String? packagingParentId; // Linked parent bulk container/box item ID
  final double packagingFactor; // Units in 1 parent box (e.g. 8 for an 8-pkt box)

  // Pre-computed lowercased strings for ultra-fast zero-allocation search & sorting
  late final String nameLower = name.toLowerCase();
  late final String aliasLower = alias.toLowerCase();
  late final String groupLower = group.toLowerCase();

  bool get isPackagingChild =>
      packagingParentId != null &&
      packagingParentId!.trim().isNotEmpty &&
      packagingFactor > 0;

  ItemModel({
    required this.id,
    required this.name,
    this.alias = '',
    this.group = '',
    this.stock = 0.0,
    this.length = '',
    this.codeType = 'AA',
    this.secret = '',
    this.unit = 'PCS',
    this.mrp = '',
    this.hsnCode = '',
    this.format = 'QR',
    this.salePrice = 0.0,
    this.purchasePrice = 0.0,
    this.lastSupplier = '',
    this.lastPurchaseRate = 0.0,
    this.lastPurchaseDate = '',
    this.lastPurchaseInvoice = '',
    this.packagingParentId,
    this.packagingFactor = 0.0,
  });

  factory ItemModel.fromMap(Map<String, dynamic> map, String docId) {
    // Handle mrp gracefully if numeric or string
    String parsedMrp = '';
    if (map['mrp'] != null) {
      if (map['mrp'] is num) {
        final n = map['mrp'] as num;
        parsedMrp = (n % 1 == 0) ? n.toInt().toString() : n.toStringAsFixed(2);
      } else {
        parsedMrp = map['mrp'].toString();
      }
    }

    return ItemModel(
      id: docId.isNotEmpty ? docId : (map['id'] ?? ''),
      name: map['name'] ?? '',
      alias: map['alias'] ?? '',
      group: map['group'] ?? '',
      stock: (map['stock'] is num) ? (map['stock'] as num).toDouble() : 0.0,
      length: map['length'] ?? '',
      codeType: map['codeType'] ?? 'AA',
      secret: map['secret'] ?? '',
      unit: UnitHelper.normalize(map['unit']?.toString()),
      mrp: parsedMrp,
      hsnCode: (map['hsnCode'] ?? map['hsn_code'] ?? map['HSNCode'] ?? '')
          .toString(),
      format: map['format'] ?? 'QR',
      salePrice: (map['salePrice'] is num)
          ? (map['salePrice'] as num).toDouble()
          : ((map['sale_price'] is num)
                ? (map['sale_price'] as num).toDouble()
                : (double.tryParse(
                        (map['salePrice'] ?? map['sale_price'] ?? '0')
                            .toString(),
                      ) ??
                      0.0)),
      purchasePrice: (map['purchasePrice'] is num)
          ? (map['purchasePrice'] as num).toDouble()
          : ((map['purchase_price'] is num)
                ? (map['purchase_price'] as num).toDouble()
                : ((map['pur_price'] is num)
                      ? (map['pur_price'] as num).toDouble()
                      : (double.tryParse(
                              (map['purchasePrice'] ??
                                      map['purchase_price'] ??
                                      map['pur_price'] ??
                                      '0')
                                  .toString(),
                            ) ??
                            0.0))),
      lastSupplier: map['lastSupplier'] ?? map['last_supplier'] ?? '',
      lastPurchaseRate: (map['lastPurchaseRate'] is num)
          ? (map['lastPurchaseRate'] as num).toDouble()
          : ((map['last_purchase_rate'] is num)
                ? (map['last_purchase_rate'] as num).toDouble()
                : 0.0),
      lastPurchaseDate:
          (map['lastPurchaseDate'] ?? map['last_purchase_date'] ?? '')
              .toString(),
      lastPurchaseInvoice:
          (map['lastPurchaseInvoice'] ?? map['last_purchase_invoice'] ?? '')
              .toString(),
      packagingParentId:
          (map['packagingParentId'] ?? map['packaging_parent_id'])?.toString().trim().isEmpty ?? true
              ? null
              : (map['packagingParentId'] ?? map['packaging_parent_id']).toString().trim(),
      packagingFactor: (map['packagingFactor'] is num)
          ? (map['packagingFactor'] as num).toDouble()
          : ((map['packaging_factor'] is num)
                ? (map['packaging_factor'] as num).toDouble()
                : (double.tryParse(
                        (map['packagingFactor'] ??
                                map['packaging_factor'] ??
                                '0')
                            .toString(),
                      ) ??
                      0.0)),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'alias': alias,
      'group': group,
      'stock': (stock % 1 == 0) ? stock.toInt() : stock,
      'length': length,
      'codeType': codeType,
      'secret': secret,
      'unit': UnitHelper.normalize(unit),
      'mrp': mrp,
      'hsnCode': hsnCode,
      'hsn_code': hsnCode,
      'format': format,
      'salePrice': salePrice,
      'sale_price': salePrice,
      'purchasePrice': purchasePrice,
      'purchase_price': purchasePrice,
      'pur_price': purchasePrice,
      'lastSupplier': lastSupplier,
      'lastPurchaseRate': lastPurchaseRate,
      'lastPurchaseDate': lastPurchaseDate,
      'lastPurchaseInvoice': lastPurchaseInvoice,
      'packagingParentId': packagingParentId,
      'packaging_parent_id': packagingParentId,
      'packagingFactor': (packagingFactor % 1 == 0)
          ? packagingFactor.toInt()
          : packagingFactor,
      'packaging_factor': (packagingFactor % 1 == 0)
          ? packagingFactor.toInt()
          : packagingFactor,
    };
  }

  Map<String, dynamic> toSupabaseMap() {
    final map = toMap()..remove('hsnCode');
    return map;
  }

  ItemModel copyWith({
    String? id,
    String? name,
    String? alias,
    String? group,
    double? stock,
    String? length,
    String? codeType,
    String? secret,
    String? unit,
    String? mrp,
    String? hsnCode,
    String? format,
    double? salePrice,
    double? purchasePrice,
    String? lastSupplier,
    double? lastPurchaseRate,
    String? lastPurchaseDate,
    String? lastPurchaseInvoice,
    String? packagingParentId,
    bool clearPackagingParent = false,
    double? packagingFactor,
  }) {
    return ItemModel(
      id: id ?? this.id,
      name: name ?? this.name,
      alias: alias ?? this.alias,
      group: group ?? this.group,
      stock: stock ?? this.stock,
      length: length ?? this.length,
      codeType: codeType ?? this.codeType,
      secret: secret ?? this.secret,
      unit: unit ?? this.unit,
      mrp: mrp ?? this.mrp,
      hsnCode: hsnCode ?? this.hsnCode,
      format: format ?? this.format,
      salePrice: salePrice ?? this.salePrice,
      purchasePrice: purchasePrice ?? this.purchasePrice,
      lastSupplier: lastSupplier ?? this.lastSupplier,
      lastPurchaseRate: lastPurchaseRate ?? this.lastPurchaseRate,
      lastPurchaseDate: lastPurchaseDate ?? this.lastPurchaseDate,
      lastPurchaseInvoice: lastPurchaseInvoice ?? this.lastPurchaseInvoice,
      packagingParentId: clearPackagingParent
          ? null
          : (packagingParentId ?? this.packagingParentId),
      packagingFactor: packagingFactor ?? this.packagingFactor,
    );
  }
}
