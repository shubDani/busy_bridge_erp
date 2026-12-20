/// Models representing Party Ledger Statements, Party Bills, and Line Items
/// for BusyBridge ERP.
library;

/// High-level ERP voucher classification category
enum VoucherCategory {
  invoice,        // Tax Invoice / Sales Bill / Bill (Debit)
  receipt,        // Receipt / Payment received from customer (Credit)
  payment,        // Payment made to vendor / party (Debit)
  journal,        // Journal Entry / Stock Journal (Debit/Credit)
  saleReturn,     // Sale Return / Credit Note (Credit)
  purchase,       // Purchase Invoice / Inward (Credit)
  purchaseReturn, // Purchase Return / Debit Note (Debit)
  challan,        // Delivery Challan / Direct Challan (PHYSICAL ONLY - EXCLUDED FROM ACCOUNT LEDGER)
  openingBalance, // Opening Balance brought forward
}

/// Structured classification output for a voucher
class VoucherClassification {
  final VoucherCategory category;
  final String seriesName; // 'Amazon', 'Flipkart', 'Main', 'Manual', 'Meesho', 'Mobile', 'Toolsvilla', 'Challan', 'Direct', 'Online Ret', 'Main Return', etc.
  final String displayTitle; // e.g. "Tax Invoice (Amazon)", "Receipt", "Sale Return (Main)"
  final String badgeText; // e.g. "TAX INVOICE", "RECEIPT", "PAYMENT", "SALE RETURN", "PURCHASE", "JOURNAL"
  final String busyTypeCode; // Short BUSY type code: 'Sale', 'Rcpt', 'Pymt', 'SlRt', 'Purc', 'PrRt', 'Jour', 'Chal'

  const VoucherClassification({
    required this.category,
    required this.seriesName,
    required this.displayTitle,
    required this.badgeText,
    this.busyTypeCode = 'Sale',
  });

  bool get isInvoice => category == VoucherCategory.invoice;
  bool get isSale => category == VoucherCategory.invoice;
  bool get isReceipt => category == VoucherCategory.receipt;
  bool get isPayment => category == VoucherCategory.payment;
  bool get isJournal => category == VoucherCategory.journal;
  bool get isSaleReturn => category == VoucherCategory.saleReturn;
  bool get isPurchase => category == VoucherCategory.purchase;
  bool get isPurchaseReturn => category == VoucherCategory.purchaseReturn;
  bool get isChallan => category == VoucherCategory.challan;
  bool get isOpeningBalance => category == VoucherCategory.openingBalance;

  /// True if this voucher affects the party's accounting/financial statement
  /// IMPORTANT: Delivery Challans return FALSE because challans are NOT accounting vouchers!
  bool get isFinancialVoucher => category != VoucherCategory.challan;
}

/// Smart classifier for BUSY ERP voucher series:
/// - 7 Invoice Series: Amazon (IN-), Flipkart (LW/NUA), Main (5-digit numeric), Manual, Meesho (vrwi), Mobile No, Toolsvilla (e.g. 2816/26-27/5)
/// - Receipts / Payments: Rcpt (14) / Pymt (16) / RTGS / NEFT / Bank / Cash
/// - 2 Sale Return Series: Main (03Main), Online Ret (03Online Ret)
/// - Journal: Jour (19) / Journal / Stock Journal (08)
/// - 2 Challan Series: Challan (11CHALLAN), Direct (11DIRECT) -> EXCLUDED FROM ACCOUNT LEDGER
class VoucherClassifier {
  /// Robust comparison of party names ignoring extra spaces, casing, and trailing dots
  static bool sameParty(String? a, String? b) {
    if (a == null || b == null) return false;
    final cleanA = a.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final cleanB = b.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    return cleanA == cleanB;
  }

  static VoucherClassification classify({
    required String voucherNo,
    required String voucherType,
    String? series,
    int? vchTypeNum,
  }) {
    final vNo = voucherNo.trim();
    final vNoUpper = vNo.toUpperCase();
    final rawType = voucherType.trim().toLowerCase();
    final sName = (series ?? '').trim().toLowerCase();

    // 0. Opening Balance check
    if (rawType.contains('opening') || vNoUpper == 'OPENING' || vNoUpper == 'OB') {
      return const VoucherClassification(
        category: VoucherCategory.openingBalance,
        seriesName: 'Opening Balance',
        displayTitle: 'Opening Balance b/f',
        badgeText: 'OPENING BAL',
        busyTypeCode: 'OpBal',
      );
    }

    // 1. Receipts (BUSY VchType 14, e.g. 14Main, RTGS, Cash)
    if (vchTypeNum == 14 ||
        rawType == 'receipt' ||
        rawType == 'rcpt' ||
        sName.startsWith('14') ||
        sName.contains('receipt') ||
        sName.contains('rcpt') ||
        vNoUpper.startsWith('RCPT') ||
        vNoUpper.startsWith('REC-')) {
      return const VoucherClassification(
        category: VoucherCategory.receipt,
        seriesName: 'Receipt',
        displayTitle: 'Receipt / Payment Received',
        badgeText: 'RECEIPT',
        busyTypeCode: 'Rcpt',
      );
    }

    // 2. Payments (BUSY VchType 16, e.g. 16Main)
    if (vchTypeNum == 16 ||
        rawType == 'payment' ||
        rawType == 'pymt' ||
        sName.startsWith('16') ||
        sName.contains('payment') ||
        sName.contains('pymt') ||
        vNoUpper.startsWith('PYMT') ||
        vNoUpper.startsWith('PAY-')) {
      return const VoucherClassification(
        category: VoucherCategory.payment,
        seriesName: 'Payment',
        displayTitle: 'Payment Made',
        badgeText: 'PAYMENT',
        busyTypeCode: 'Pymt',
      );
    }

    // 3. Journal / Contra / Bank (BUSY VchType 19 / 8)
    if (vchTypeNum == 19 ||
        vchTypeNum == 8 ||
        rawType == 'journal' ||
        rawType == 'jour' ||
        sName.startsWith('19') ||
        sName.startsWith('08') ||
        sName.contains('journal') ||
        vNoUpper.startsWith('JV-') ||
        vNoUpper.startsWith('JOUR-')) {
      return const VoucherClassification(
        category: VoucherCategory.journal,
        seriesName: 'Journal',
        displayTitle: 'Journal Entry',
        badgeText: 'JOURNAL',
        busyTypeCode: 'Jour',
      );
    }

    // 4. DELIVERY CHALLANS (BUSY VchType 11, e.g. 11CHALLAN, 11DIRECT)
    // Physical warehouse dispatches ONLY - STRICTLY EXCLUDED FROM ACCOUNT LEDGER!
    if (vchTypeNum == 11 ||
        sName.startsWith('11') ||
        sName.contains('11challan') ||
        sName.contains('11direct') ||
        sName.contains('direct') ||
        rawType == 'challan' ||
        rawType == 'delivery challan' ||
        rawType == 'material issue') {
      final isDirect = sName.contains('direct') ||
          rawType.contains('direct') ||
          vNoUpper.startsWith('DIR-') ||
          vNoUpper.startsWith('DIR/');
      return VoucherClassification(
        category: VoucherCategory.challan,
        seriesName: isDirect ? 'Direct' : 'Challan',
        displayTitle: isDirect ? 'Direct Delivery Challan' : 'Delivery Challan',
        badgeText: isDirect ? 'DIRECT CHALLAN' : 'DELIVERY CHALLAN',
        busyTypeCode: 'Chal',
      );
    }

    // 5. SALE RETURNS / CREDIT NOTES (BUSY VchType 3, e.g. 03Main, 03Online Ret)
    if (vchTypeNum == 3 ||
        sName.startsWith('03') ||
        sName.startsWith('3') ||
        rawType == 'slrt' ||
        rawType.contains('credit note') ||
        rawType.contains('sale return') ||
        rawType.contains('sales return') ||
        vNoUpper.startsWith('SR/') ||
        vNoUpper.startsWith('RET-') ||
        vNoUpper.startsWith('CN-')) {
      final isOnline = sName.contains('online') ||
          vNoUpper.startsWith('IN-') ||
          vNoUpper.startsWith('LW') ||
          vNoUpper.startsWith('NUA') ||
          vNo.toLowerCase().startsWith('vrwi');
      return VoucherClassification(
        category: VoucherCategory.saleReturn,
        seriesName: isOnline ? 'Online Ret' : 'Main Return',
        displayTitle: isOnline ? 'Online Sale Return' : 'Sale Return (Main)',
        badgeText: 'SALE RETURN',
        busyTypeCode: 'SlRt',
      );
    }

    // 6. PURCHASE RETURNS / DEBIT NOTES (BUSY VchType 10, e.g. 10Main)
    if (vchTypeNum == 10 ||
        sName.startsWith('10') ||
        rawType == 'prrt' ||
        rawType.contains('purchase return') ||
        rawType.contains('debit note')) {
      return const VoucherClassification(
        category: VoucherCategory.purchaseReturn,
        seriesName: 'Purchase Return',
        displayTitle: 'Purchase Return (Debit Note)',
        badgeText: 'PUR. RETURN',
        busyTypeCode: 'PrRt',
      );
    }

    // 7. PURCHASES (BUSY VchType 2, e.g. 02Main, 02Online)
    if (vchTypeNum == 2 ||
        sName.startsWith('02') ||
        rawType == 'purchase' ||
        rawType == 'pur' ||
        rawType == 'purc') {
      final isOnline = sName.contains('online') ||
          vNoUpper.startsWith('IN-') ||
          vNoUpper.startsWith('LW') ||
          vNoUpper.startsWith('NUA') ||
          vNoUpper.startsWith('TC') ||
          vNo.toLowerCase().startsWith('vrwi');
      final seriesName = isOnline ? 'Online' : 'Main';
      return VoucherClassification(
        category: VoucherCategory.purchase,
        seriesName: seriesName,
        displayTitle: isOnline ? 'Online Purchase Invoice' : 'Purchase Invoice (Main)',
        badgeText: isOnline ? 'ONLINE PUR.' : 'PURCHASE',
        busyTypeCode: 'Purc',
      );
    }

    // 8. SALES INVOICES / BILLS (BUSY VchType 9 or general sales)
    // 7 Series Classification:
    // (a) Amazon Series: usually starts with "IN-" or series '09AMAZON'
    if (vNoUpper.startsWith('IN-') || sName.contains('amazon') || rawType.contains('amazon')) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Amazon',
        displayTitle: 'Tax Invoice (Amazon)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (b) Flipkart Series: starts with "LW" or "NUA" or series '09FLIPKART'
    if (vNoUpper.startsWith('LW') ||
        vNoUpper.startsWith('NUA') ||
        sName.contains('flipkart') ||
        rawType.contains('flipkart')) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Flipkart',
        displayTitle: 'Tax Invoice (Flipkart)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (c) Meesho Series: starts with "vrwi"
    if (vNo.toLowerCase().startsWith('vrwi') || sName.contains('meesho') || rawType.contains('meesho')) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Meesho',
        displayTitle: 'Tax Invoice (Meesho)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (d) Toolsvilla Series: pattern like "2816/26-27/5" or series '09ToolsVilla'
    final toolsvillaSlashRegex = RegExp(r'\d+/\d{2}-\d{2}/\d+');
    if (toolsvillaSlashRegex.hasMatch(vNo) ||
        sName.contains('toolsvilla') ||
        rawType.contains('toolsvilla')) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Toolsvilla',
        displayTitle: 'Tax Invoice (Toolsvilla)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (e) Retail Mobile No Series: 10-digit mobile number in bill number
    final mobileRegex = RegExp(r'^[6-9]\d{9}$');
    if (mobileRegex.hasMatch(vNo) || sName.contains('mobile') || rawType.contains('mobile')) {
      return VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Mobile',
        displayTitle: 'Retail Bill ($vNo)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (f) Manual Bill Series: used last year
    if (sName.contains('manual') ||
        rawType.contains('manual') ||
        vNoUpper.startsWith('MAN-') ||
        vNoUpper.startsWith('MAN/')) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Manual',
        displayTitle: 'Manual Tax Invoice',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // (g) Main Series: 5-digit numeric (e.g. 48235, 48450, 50635) or series '09Main'
    if (sName.contains('main') ||
        vchTypeNum == 9 ||
        sName.startsWith('09') ||
        RegExp(r'^\d{4,6}$').hasMatch(vNo)) {
      return const VoucherClassification(
        category: VoucherCategory.invoice,
        seriesName: 'Main',
        displayTitle: 'Tax Invoice (Main)',
        badgeText: 'TAX INVOICE',
        busyTypeCode: 'Sale',
      );
    }

    // Fallback: Default to Tax Invoice
    return const VoucherClassification(
      category: VoucherCategory.invoice,
      seriesName: 'Main',
      displayTitle: 'Tax Invoice',
      badgeText: 'TAX INVOICE',
      busyTypeCode: 'Sale',
    );
  }
}

/// Helper model for Indian Financial Years (April 1 to March 31)
class FinancialYear {
  final String label; // e.g. "FY 2026-27 (Current)"
  final String shortName; // "2026-27"
  final DateTime startDate; // 01-Apr-2026 00:00:00
  final DateTime endDate; // 31-Mar-2027 23:59:59
  final bool isCurrent;

  const FinancialYear({
    required this.label,
    required this.shortName,
    required this.startDate,
    required this.endDate,
    this.isCurrent = false,
  });

  /// Returns available financial years starting from current and back [pastYears]
  static List<FinancialYear> getAvailableFinancialYears({int pastYears = 5}) {
    final now = DateTime.now();
    final currentStartYear = now.month >= 4 ? now.year : now.year - 1;
    final List<FinancialYear> list = [];

    for (int i = 0; i <= pastYears; i++) {
      final startYear = currentStartYear - i;
      final endYear = startYear + 1;
      final shortEnd = endYear.toString().substring(2);
      final isCurr = (i == 0);
      final label = isCurr ? 'FY $startYear-$shortEnd (Current)' : 'FY $startYear-$shortEnd';

      list.add(
        FinancialYear(
          label: label,
          shortName: '$startYear-$shortEnd',
          startDate: DateTime(startYear, 4, 1),
          endDate: DateTime(endYear, 3, 31, 23, 59, 59, 999),
          isCurrent: isCurr,
        ),
      );
    }
    return list;
  }

  /// The active current financial year
  static FinancialYear current() {
    return getAvailableFinancialYears(pastYears: 0).first;
  }
}

/// Single line item inside a Party Bill
class PartyBillItem {
  final int sNo;
  final String itemId;
  final String itemName;
  final String hsnCode;
  final String description; // Multi-line item description (e.g. Model, IBR, specs)
  final double qty;
  final String unit;
  final double rate;
  final double amount;

  const PartyBillItem({
    required this.sNo,
    required this.itemId,
    required this.itemName,
    this.hsnCode = '',
    this.description = '',
    required this.qty,
    required this.unit,
    required this.rate,
    required this.amount,
  });

  bool get hasDescription => description.trim().isNotEmpty;

  Map<String, dynamic> toMap() {
    return {
      'sNo': sNo,
      'itemId': itemId,
      'itemName': itemName,
      'hsnCode': hsnCode,
      'description': description,
      'qty': qty,
      'unit': unit,
      'rate': rate,
      'amount': amount,
    };
  }
}

/// Represents a Bill Sundry entry in a BUSY voucher (Cartage, Shipping, Freight, Discount, etc.)
class PartyBillSundry {
  final String name; // e.g. "CARTAGE ON SALES", "CARTAGE", "Freight & Forwarding Charges", "Discount"
  final double rate; // Value1 in Tran2 (percentage if applicable, e.g. 21% discount)
  final double amount; // Value3 in Tran2 (actual amount in INR)
  final String narration;
  final bool isDeductive; // true if discount / subtraction, false if addition/charge

  const PartyBillSundry({
    required this.name,
    this.rate = 0.0,
    required this.amount,
    this.narration = '',
    this.isDeductive = false,
  });

  bool get isCartage => name.toUpperCase().contains('CARTAGE');

  bool get isFreightOrShipping =>
      name.toUpperCase().contains('FREIGHT') ||
      name.toUpperCase().contains('SHIPPING') ||
      name.toUpperCase().contains('FORWARDING') ||
      name.toUpperCase().contains('COURIER');

  bool get isDiscount =>
      isDeductive ||
      name.toUpperCase().contains('DISCOUNT') ||
      name.toUpperCase().contains('LESS') ||
      name.toUpperCase().contains('REBATE');

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'rate': rate,
      'amount': amount,
      'narration': narration,
      'isDeductive': isDeductive,
    };
  }
}

/// A complete reconstructed or synced Party Bill / Invoice
class PartyBill {
  final String id;
  final String voucherNo;
  final String voucherType; // "Invoice", "Challan", "Purchase", "Stock Journal", "Receipt", "Payment"
  final String series; // e.g. "Amazon", "Flipkart", "Main", "Direct", etc.
  final String partyName;
  final String partyPhone;
  final String partyAddress;
  final String partyGstin;
  final String partyState;
  final DateTime date;
  final String refChallanNos;
  final List<PartyBillItem> items;
  final List<PartyBillSundry> billSundries; // Cartage, Freight, Discount, etc.
  final double subtotal; // Line items sum
  final double taxableAmount;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final double roundOff;
  final double taxAmount; // Total GST
  final double totalAmount; // Grand total including GST
  final String notes;
  final bool affectsStock;
  final bool isChallanPending; // For Delivery Challans: true if pending for billing
  final String billedInvoiceNo; // For Delivery Challans: invoice number that billed it

  // E-Invoice details from Government NIC Portal (via BUSY Tran1)
  final String eInvIrn; // 64-character Invoice Reference Number
  final String eInvAckNo; // E-Invoice Acknowledgement Number
  final String eInvAckDate; // Acknowledgement Date / Time

  // E-Way Bill details (via BUSY VchOtherInfo.Form31No)
  final String eWayBillNo; // 12-digit E-Way Bill Number
  final String eWayBillDate; // E-Way Bill Generation Date

  // Transport & Dispatch details (via BUSY VchOtherInfo)
  final String transport; // Transporter Name (e.g. City Transport, Express Logistics)
  final String station; // Destination Station (e.g. Mumbai, Ahmedabad)
  final String vehicleNo; // Vehicle Registration Number
  final String grNo; // GR No / LR No (Bilty Number)
  final String grDate; // GR / LR Date
  final double distance; // Distance in KM

  const PartyBill({
    required this.id,
    required this.voucherNo,
    required this.voucherType,
    this.series = '',
    required this.partyName,
    this.partyPhone = '',
    this.partyAddress = '',
    this.partyGstin = '',
    this.partyState = '',
    required this.date,
    this.refChallanNos = '',
    required this.items,
    this.billSundries = const [],
    required this.subtotal,
    this.taxableAmount = 0.0,
    this.cgstAmount = 0.0,
    this.sgstAmount = 0.0,
    this.igstAmount = 0.0,
    this.roundOff = 0.0,
    this.taxAmount = 0.0,
    required this.totalAmount,
    this.notes = '',
    this.affectsStock = true,
    this.isChallanPending = false,
    this.billedInvoiceNo = '',
    this.eInvIrn = '',
    this.eInvAckNo = '',
    this.eInvAckDate = '',
    this.eWayBillNo = '',
    this.eWayBillDate = '',
    this.transport = '',
    this.station = '',
    this.vehicleNo = '',
    this.grNo = '',
    this.grDate = '',
    this.distance = 0.0,
  });

  bool get hasEInvoice => eInvIrn.trim().isNotEmpty;
  bool get hasEWayBill => eWayBillNo.trim().isNotEmpty;
  bool get hasTransportDetails =>
      transport.trim().isNotEmpty ||
      vehicleNo.trim().isNotEmpty ||
      grNo.trim().isNotEmpty ||
      station.trim().isNotEmpty;

  int get itemCount => items.length;
  double get totalQty => items.fold(0.0, (sum, i) => sum + i.qty);

  // Bill Sundries Getters (Cartage, Freight, Shipping, Discount)
  bool get hasSundries => billSundries.isNotEmpty;

  /// Cartage charges added to the bill (e.g. CARTAGE ON SALES, CARTAGE)
  double get cartageAmount => billSundries
      .where((s) => s.isCartage && !s.isDeductive)
      .fold(0.0, (sum, s) => sum + s.amount.abs());

  /// Freight, shipping or forwarding charges added to the bill
  double get freightAmount => billSundries
      .where((s) => s.isFreightOrShipping && !s.isDeductive)
      .fold(0.0, (sum, s) => sum + s.amount.abs());

  /// Discount deducted from the bill
  double get discountAmount => billSundries
      .where((s) => s.isDiscount)
      .fold(0.0, (sum, s) => sum + s.amount.abs());

  /// Other miscellaneous charges added (packaging, cutting, seal, etc.)
  double get otherChargesAmount => billSundries
      .where((s) => !s.isCartage && !s.isFreightOrShipping && !s.isDiscount && !s.isDeductive)
      .fold(0.0, (sum, s) => sum + s.amount.abs());

  /// Total extra charges (cartage + freight + other charges)
  double get totalCharges => cartageAmount + freightAmount + otherChargesAmount;

  bool get hasCartage => cartageAmount > 0;
  bool get hasFreight => freightAmount > 0;
  bool get hasCharges => totalCharges > 0;
  bool get hasDiscount => discountAmount > 0;

  VoucherClassification get classification => VoucherClassifier.classify(
        voucherNo: voucherNo,
        voucherType: voucherType,
        series: series,
      );

  bool get isSale => classification.category == VoucherCategory.invoice;
  bool get isPurchase => classification.category == VoucherCategory.purchase;
  bool get isChallan => classification.category == VoucherCategory.challan;
  bool get isSaleReturn => classification.category == VoucherCategory.saleReturn;
  bool get isPurchaseReturn => classification.category == VoucherCategory.purchaseReturn;
  bool get isReceipt => classification.category == VoucherCategory.receipt;
  bool get isPayment => classification.category == VoucherCategory.payment;
  bool get isJournal => classification.category == VoucherCategory.journal;
  bool get isOpeningBalance => classification.isOpeningBalance;
  bool get isFinancialVoucher => classification.isFinancialVoucher;

  bool get hasGst => cgstAmount > 0 || sgstAmount > 0 || igstAmount > 0;
  bool get isLocalGst => cgstAmount > 0 || sgstAmount > 0;
  bool get isInterstateGst => igstAmount > 0;

  String get displayType => classification.displayTitle;
  String get seriesName => series.isNotEmpty ? series : classification.seriesName;
  String get badgeText => classification.badgeText;
  String get busyTypeCode => classification.busyTypeCode;
}

/// An entry in the Party Ledger Statement (Debit/Credit/Running Balance)
class PartyLedgerEntry {
  final DateTime date;
  final String voucherNo;
  final String voucherType;
  final String series;
  final String particulars;
  final String refChallanNos;
  final double debit; // Sales / Outward / Payments made (Receivable / Dr)
  final double credit; // Receipts / Returns / Purchases (Received / Cr)
  final double balance; // Running balance
  final String narration;
  final PartyBill? bill;
  final bool isOpeningBalance;
  final VoucherClassification? customClassification;

  const PartyLedgerEntry({
    required this.date,
    required this.voucherNo,
    required this.voucherType,
    this.series = '',
    required this.particulars,
    this.refChallanNos = '',
    required this.debit,
    required this.credit,
    required this.balance,
    this.narration = '',
    this.bill,
    this.isOpeningBalance = false,
    this.customClassification,
  });

  VoucherClassification get classification =>
      customClassification ??
      bill?.classification ??
      (isOpeningBalance
          ? const VoucherClassification(
              category: VoucherCategory.openingBalance,
              seriesName: 'Opening Balance',
              displayTitle: 'Opening Balance b/f',
              badgeText: 'OPENING BAL',
              busyTypeCode: 'OpBal',
            )
          : VoucherClassifier.classify(
              voucherNo: voucherNo,
              voucherType: voucherType,
              series: series,
            ));

  bool get isFinancial => classification.isFinancialVoucher;
  bool get isChallan => classification.isChallan;

  PartyLedgerEntry copyWith({
    DateTime? date,
    String? voucherNo,
    String? voucherType,
    String? series,
    String? particulars,
    String? refChallanNos,
    double? debit,
    double? credit,
    double? balance,
    String? narration,
    PartyBill? bill,
    bool? isOpeningBalance,
    VoucherClassification? customClassification,
  }) {
    return PartyLedgerEntry(
      date: date ?? this.date,
      voucherNo: voucherNo ?? this.voucherNo,
      voucherType: voucherType ?? this.voucherType,
      series: series ?? this.series,
      particulars: particulars ?? this.particulars,
      refChallanNos: refChallanNos ?? this.refChallanNos,
      debit: debit ?? this.debit,
      credit: credit ?? this.credit,
      balance: balance ?? this.balance,
      narration: narration ?? this.narration,
      bill: bill ?? this.bill,
      isOpeningBalance: isOpeningBalance ?? this.isOpeningBalance,
      customClassification: customClassification ?? this.customClassification,
    );
  }
}

/// Summary card for a Party in the directory
class PartySummary {
  final String partyName;
  final String partyType; // 'Customer', 'Supplier', 'Transport', 'Expense', 'Bank', 'Other'
  final String groupName; // e.g. 'Sundry Debtors', 'Sundry Creditors', 'Transport. Exp', 'Creditor For Expenses'
  final String phone;
  final String address;
  final String gstin;
  final int totalBills; // Only financial bills (NO CHALLANS)
  final double totalDebit; // Total Billed / Sales
  final double totalCredit; // Total Purchases / Receipts / Returns
  final double netBalance; // Debit - Credit
  final DateTime lastTransactionDate;

  late final String partyNameLower = partyName.toLowerCase();
  late final String groupNameLower = groupName.toLowerCase();
  late final String gstinLower = gstin.toLowerCase();

  PartySummary({
    required this.partyName,
    required this.partyType,
    this.groupName = '',
    this.phone = '',
    this.address = '',
    this.gstin = '',
    required this.totalBills,
    required this.totalDebit,
    required this.totalCredit,
    required this.netBalance,
    required this.lastTransactionDate,
  });

  Map<String, dynamic> toMap() {
    return {
      'partyName': partyName,
      'partyType': partyType,
      'groupName': groupName,
      'phone': phone,
      'address': address,
      'gstin': gstin,
      'totalBills': totalBills,
      'totalDebit': totalDebit,
      'totalCredit': totalCredit,
      'netBalance': netBalance,
      'lastTransactionDate': lastTransactionDate.toIso8601String(),
    };
  }

  factory PartySummary.fromMap(Map<String, dynamic> map) {
    return PartySummary(
      partyName: map['partyName']?.toString() ?? '',
      partyType: map['partyType']?.toString() ?? 'Other',
      groupName: map['groupName']?.toString() ?? '',
      phone: map['phone']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      gstin: map['gstin']?.toString() ?? '',
      totalBills: (map['totalBills'] as num?)?.toInt() ?? 0,
      totalDebit: (map['totalDebit'] as num?)?.toDouble() ?? 0.0,
      totalCredit: (map['totalCredit'] as num?)?.toDouble() ?? 0.0,
      netBalance: (map['netBalance'] as num?)?.toDouble() ?? 0.0,
      lastTransactionDate: DateTime.tryParse(map['lastTransactionDate']?.toString() ?? '') ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PartySummary &&
          runtimeType == other.runtimeType &&
          partyName.trim().toLowerCase() == other.partyName.trim().toLowerCase();

  @override
  int get hashCode => partyName.trim().toLowerCase().hashCode;
}

/// Result of a Party Statement computation including opening & closing balances
class PartyStatementResult {
  final String partyName;
  final double openingBalance;
  final double totalDebit; // Total debits in period
  final double totalCredit; // Total credits in period
  final double closingBalance; // Net balance at the end of period
  final DateTime? fromDate;
  final DateTime? toDate;
  final List<PartyLedgerEntry> entries; // Chronological or newest first
  final FinancialYear? financialYear;

  const PartyStatementResult({
    required this.partyName,
    required this.openingBalance,
    required this.totalDebit,
    required this.totalCredit,
    required this.closingBalance,
    this.fromDate,
    this.toDate,
    required this.entries,
    this.financialYear,
  });

  int get totalTransactions => entries.where((e) => !e.isOpeningBalance).length;
}

/// Complete live result fetched directly from BUSY SQL Server for a party
class LivePartyLedgerResult {
  final bool success;
  final String partyName;
  final int partyCode;
  final String partyAddress;
  final String partyGstin;
  final String partyPhone;
  final String partyState;
  final double openingBalance;
  final double totalDebit;
  final double totalCredit;
  final double closingBalance;
  final PartyStatementResult statementResult;
  final List<PartyBill> invoices;
  final List<PartyBill> returns;
  final List<PartyBill> challans;
  final String? errorMessage;
  final bool isCloudSynced;

  const LivePartyLedgerResult({
    required this.success,
    required this.partyName,
    required this.partyCode,
    this.partyAddress = '',
    this.partyGstin = '',
    this.partyPhone = '',
    this.partyState = '',
    required this.openingBalance,
    required this.totalDebit,
    required this.totalCredit,
    required this.closingBalance,
    required this.statementResult,
    required this.invoices,
    required this.returns,
    required this.challans,
    this.errorMessage,
    this.isCloudSynced = false,
  });
}
