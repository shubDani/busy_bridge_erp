import '../utils/unit_helper.dart';

class StockLogModel {
  static const String deletedBusyLogAction = '__deleted_busy_log__';
  static const String busyDeletionMarkerPrefix = 'busy_deleted_';

  final String id;
  final String itemId;
  final String itemName;
  final String action;
  final double change;
  final double balance;
  final String unit;
  final DateTime timestamp;

  // Real-world ERP Ledger Fields
  final String
  partyName; // e.g. "M/S Shree Ram Mills" or "National Bearing Corp"
  final String voucherType; // "Challan", "Invoice", "Purchase", "Adjustment"
  final String voucherNo; // e.g. "50", "90", "INV-550", "NB-894"
  final String refChallanNos; // e.g. "50, 90, 101" (if converted from challans)
  final double rate;
  final bool
  affectsStock; // false if invoice was made against already-deducted challan
  final double? quantity; // Real voucher line item quantity (even if change is 0.0)
  final String itemDescription; // Multi-line item description (specs, model, IBR)

  bool get isDeletedBusyLogMarker => action == deletedBusyLogAction;

  static String busyDeletionMarkerId(String logId) =>
      '$busyDeletionMarkerPrefix$logId';

  StockLogModel({
    required this.id,
    required this.itemId,
    required this.itemName,
    required this.action,
    required this.change,
    required this.balance,
    this.unit = 'PCS',
    required this.timestamp,
    this.partyName = '',
    this.voucherType = '',
    this.voucherNo = '',
    this.refChallanNos = '',
    this.rate = 0,
    this.affectsStock = true,
    this.quantity,
    this.itemDescription = '',
  });

  factory StockLogModel.fromMap(Map<String, dynamic> map, String docId) {
    DateTime ts = DateTime.now();
    if (map['timestamp'] != null) {
      if (map['timestamp'] is String) {
        ts = DateTime.tryParse(map['timestamp']) ?? DateTime.now();
      } else if (map['timestamp'] is int) {
        ts = DateTime.fromMillisecondsSinceEpoch(map['timestamp']);
      }
    }

    final pName = (map['partyName'] ?? map['party_name'] ?? '').toString();
    final vType = (map['voucherType'] ?? map['voucher_type'] ?? '').toString();
    final vNo = (map['voucherNo'] ?? map['voucher_no'] ?? '').toString();
    final refChallans = (map['refChallanNos'] ?? map['ref_challan_nos'] ?? '')
        .toString();
    final rateValue = map['rate'] ?? map['unit_rate'] ?? 0;
    final affStock = map['affectsStock'] ?? map['affects_stock'] ?? true;
    final qtyVal = map['quantity'] ?? map['qty'];
    final parsedQty = qtyVal is num
        ? qtyVal.toDouble()
        : (qtyVal != null ? double.tryParse(qtyVal.toString()) : null);
    final desc = (map['itemDescription'] ?? map['item_description'] ?? '').toString();

    return StockLogModel(
      id: docId.isNotEmpty ? docId : (map['id'] ?? ''),
      itemId: (map['itemId'] ?? map['item_id'] ?? '').toString(),
      itemName: (map['itemName'] ?? map['item_name'] ?? '').toString(),
      action: (map['action'] ?? '').toString(),
      change: (map['change'] is num) ? (map['change'] as num).toDouble() : 0.0,
      balance: (map['balance'] is num)
          ? (map['balance'] as num).toDouble()
          : 0.0,
      unit: UnitHelper.normalize(map['unit']?.toString()),
      timestamp: ts,
      partyName: pName,
      voucherType: vType,
      voucherNo: vNo,
      refChallanNos: refChallans,
      rate: rateValue is num
          ? rateValue.toDouble()
          : double.tryParse(rateValue.toString()) ?? 0,
      affectsStock: affStock is bool ? affStock : true,
      quantity: parsedQty,
      itemDescription: desc,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'itemId': itemId,
      'itemName': itemName,
      'action': action,
      'change': (change % 1 == 0) ? change.toInt() : change,
      'balance': (balance % 1 == 0) ? balance.toInt() : balance,
      'unit': UnitHelper.normalize(unit),
      'timestamp': timestamp.toIso8601String(),
      'partyName': partyName,
      'voucherType': voucherType,
      'voucherNo': voucherNo,
      'refChallanNos': refChallanNos,
      'rate': rate,
      'affectsStock': affectsStock,
      if (quantity != null) 'quantity': quantity,
      if (itemDescription.isNotEmpty) 'itemDescription': itemDescription,
    };
  }

  Map<String, dynamic> toSupabaseMap() {
    return {
      'id': id,
      'item_id': itemId,
      'item_name': itemName,
      'action': action,
      'change': (change % 1 == 0) ? change.toInt() : change,
      'balance': (balance % 1 == 0) ? balance.toInt() : balance,
      'unit': UnitHelper.normalize(unit),
      'timestamp': timestamp.toIso8601String(),
      'party_name': partyName,
      'voucher_type': voucherType,
      'voucher_no': voucherNo,
      'ref_challan_nos': refChallanNos,
      'rate': rate,
      'affects_stock': affectsStock,
    };
  }
}
