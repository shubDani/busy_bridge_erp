import 'item_model.dart';

enum InvoiceMatchStatus {
  high,
  medium,
  manual,
  unmatched,
}

class ItemCandidateMatch {
  final ItemModel item;
  final double confidence;
  final String reason;
  final InvoiceMatchStatus status;

  ItemCandidateMatch({
    required this.item,
    required this.confidence,
    required this.reason,
    required this.status,
  });
}

class InvoiceLineItem {
  final String id;
  final String rawDescription;
  double quantity;
  String unit;
  double rate;
  double amount;
  ItemModel? matchedItem;
  InvoiceMatchStatus matchStatus;
  double matchConfidence;
  String matchReason;
  bool isAccepted;
  List<ItemCandidateMatch> topSuggestions;
  bool rememberAliasForFuture;

  InvoiceLineItem({
    required this.id,
    required this.rawDescription,
    required this.quantity,
    this.unit = 'PCS',
    this.rate = 0.0,
    this.amount = 0.0,
    this.matchedItem,
    this.matchStatus = InvoiceMatchStatus.unmatched,
    this.matchConfidence = 0.0,
    this.matchReason = '',
    this.isAccepted = true,
    this.topSuggestions = const [],
    this.rememberAliasForFuture = true,
  });

  double get stockBefore => matchedItem?.stock ?? 0.0;
  double get stockAfter => stockBefore + quantity;
}

class VendorInvoice {
  final String id;
  final String vendorName;
  final String invoiceNumber;
  final DateTime invoiceDate;
  final List<InvoiceLineItem> items;
  final double totalAmount;
  final String notes;

  VendorInvoice({
    required this.id,
    required this.vendorName,
    required this.invoiceNumber,
    required this.invoiceDate,
    required this.items,
    this.totalAmount = 0.0,
    this.notes = '',
  });

  int get acceptedCount => items.where((i) => i.isAccepted && i.matchedItem != null).length;
  double get totalAcceptedUnits => items
      .where((i) => i.isAccepted && i.matchedItem != null)
      .fold(0.0, (sum, i) => sum + i.quantity);
  double get totalAcceptedAmount => items
      .where((i) => i.isAccepted && i.matchedItem != null)
      .fold(0.0, (sum, i) => sum + (i.amount > 0 ? i.amount : i.quantity * i.rate));
}
