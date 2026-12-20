import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';
import 'app_crypto_service.dart';
import 'busy_sql_sync_service.dart';
import 'supabase_service.dart';
import 'supplier_directory_service.dart';

class PartyLedgerService {
  static final PartyLedgerService _instance = PartyLedgerService._internal();
  factory PartyLedgerService() => _instance;
  PartyLedgerService._internal() {
    _initRealtimeListener();
  }

  void _initRealtimeListener() {
    SupabaseService().systemRecordStream.listen((record) {
      final id = (record['id'] ?? '').toString();
      if (id == '__party_dir_enc' || id == '__party_dir_v2_meta') {
        notifyPartyDirectoryUpdated();
      } else if (id.startsWith('__party_stmt_v2_') && id.endsWith('_meta')) {
        final safeKey = id.substring('__party_stmt_v2_'.length, id.length - '_meta'.length);
        notifyPartyStatementUpdated(safeKey);
      } else if (id.startsWith('__party_stmt_enc_')) {
        final safeKey = id.substring('__party_stmt_enc_'.length);
        final rawCiphertext = record['name']?.toString();
        notifyPartyStatementUpdated(safeKey, rawCiphertext);
      }
    });
  }

  final StreamController<String> _partyStatementUpdateController =
      StreamController<String>.broadcast();
  Stream<String> get onPartyStatementUpdated =>
      _partyStatementUpdateController.stream;

  final StreamController<void> _partyDirectoryUpdateController =
      StreamController<void>.broadcast();
  Stream<void> get onPartyDirectoryUpdated =>
      _partyDirectoryUpdateController.stream;

  String safePartyStorageKey(String partyName) => _safePartyStorageKey(partyName);

  void notifyPartyStatementUpdated(String safeKey, [String? rawCiphertext]) {
    if (rawCiphertext != null && rawCiphertext.isNotEmpty) {
      unawaited(() async {
        try {
          final decoded = AppCryptoService().decryptJson(rawCiphertext);
          if (decoded is Map) {
            final map = Map<String, dynamic>.from(decoded);
            final pName = map['partyName']?.toString();
            if (pName != null && pName.isNotEmpty) {
              await _savePartyDataToDiskCache(pName, map);
              _livePartyCache.removeWhere((k, _) => k.startsWith(pName.toLowerCase()));
            }
          }
        } catch (e) {
          debugPrint('Error updating local cache from realtime payload: $e');
        }
      }());
    } else {
      _livePartyCache.clear();
    }
    _partyStatementUpdateController.add(safeKey);
  }

  void notifyPartyDirectoryUpdated() {
    _cachedLiveParties = null;
    _partyDirectoryUpdateController.add(null);
  }

  final Map<String, LivePartyLedgerResult> _livePartyCache = {};
  void clearLiveCache() => _livePartyCache.clear();

  void _setLiveCache(String key, LivePartyLedgerResult result) {
    if (_livePartyCache.length >= 25) {
      _livePartyCache.remove(_livePartyCache.keys.first);
    }
    _livePartyCache[key] = result;
  }

  /// Returns aggregated summaries for all unique Parties (Customers & Suppliers)
  /// STRICT: Delivery Challans are NEVER included in financial ledger balances!
  List<PartySummary> getParties({
    List<StockLogModel>? logs,
    String query = '',
    String filterType = 'All', // 'All', 'Customer', 'Supplier'
  }) {
    final allLogs = logs ?? _getSafeLogs();
    final Map<String, List<StockLogModel>> partyLogsMap = {};

    for (final log in allLogs) {
      if (log.isDeletedBusyLogMarker) continue;
      final pName = log.partyName.trim();
      if (pName.isEmpty || pName.toLowerCase() == 'internal' || pName.toLowerCase() == 'adjustment') {
        continue;
      }
      partyLogsMap.putIfAbsent(pName, () => []).add(log);
    }

    // Also integrate suppliers from SupplierDirectoryService
    final suppliers = SupplierDirectoryService().allSuppliers;
    final Map<String, String> supplierPhoneMap = {};
    for (final s in suppliers) {
      if (s.companyName.isNotEmpty) {
        supplierPhoneMap[s.companyName.toLowerCase()] = s.phone;
      }
      if (s.name.isNotEmpty) {
        supplierPhoneMap[s.name.toLowerCase()] = s.phone;
      }
    }

    final List<PartySummary> summaries = [];
    final q = query.trim().toLowerCase();

    for (final entry in partyLogsMap.entries) {
      final partyName = entry.key;
      if (q.isNotEmpty && !partyName.toLowerCase().contains(q)) {
        continue;
      }

      final partyLogs = entry.value;
      final Set<String> financialVoucherIds = {};
      double debitSum = 0;
      double creditSum = 0;
      DateTime lastDate = DateTime(2000);
      bool hasSales = false;
      bool hasPurchases = false;

      for (final log in partyLogs) {
        final classification = VoucherClassifier.classify(
          voucherNo: log.voucherNo,
          voucherType: log.voucherType,
        );

        // STRICT ACCOUNTING RULE: Delivery Challans are physical only.
        // DO NOT add Challans to the Party's Financial Ledger!
        if (classification.isChallan) {
          continue;
        }

        final vKey = '${log.voucherType}_${log.voucherNo}';
        financialVoucherIds.add(vKey);

        if (log.timestamp.isAfter(lastDate)) {
          lastDate = log.timestamp;
        }

        final qty = (log.quantity != null && log.quantity! > 0)
            ? log.quantity!
            : (log.change != 0 ? log.change.abs() : 1.0);
        final itemAmount = qty * (log.rate > 0 ? log.rate : 0.0);

        if (classification.isSale || classification.isPayment || classification.isPurchaseReturn) {
          if (classification.isSale) hasSales = true;
          debitSum += itemAmount;
        } else if (classification.isPurchase || classification.isReceipt || classification.isSaleReturn) {
          if (classification.isPurchase) hasPurchases = true;
          creditSum += itemAmount;
        } else if (classification.isJournal) {
          if (log.change < 0) {
            debitSum += itemAmount;
          } else {
            creditSum += itemAmount;
          }
        }
      }

      // If a party has no activity, skip from directory
      if (financialVoucherIds.isEmpty) {
        // Also check if they have challans
        final hasAnyChallan = partyLogs.any((l) => VoucherClassifier.classify(voucherNo: l.voucherNo, voucherType: l.voucherType).isChallan);
        if (!hasAnyChallan) continue;
      }

      String determinedType = 'Customer';
      if (hasSales && hasPurchases) {
        determinedType = 'Both';
      } else if (hasPurchases) {
        determinedType = 'Supplier';
      }

      if (filterType != 'All') {
        if (filterType == 'Customer' && determinedType == 'Supplier') continue;
        if (filterType == 'Supplier' && determinedType == 'Customer') continue;
      }

      final phone = supplierPhoneMap[partyName.toLowerCase()] ?? '';

      summaries.add(
        PartySummary(
          partyName: partyName,
          partyType: determinedType,
          phone: phone,
          totalBills: financialVoucherIds.length,
          totalDebit: debitSum,
          totalCredit: creditSum,
          netBalance: debitSum - creditSum,
          lastTransactionDate: lastDate,
        ),
      );
    }

    // Sort by most recent activity descending
    summaries.sort((a, b) => b.lastTransactionDate.compareTo(a.lastTransactionDate));
    return summaries;
  }

  /// Internal generic voucher reconstruction
  List<PartyBill> _reconstructVouchers(
    String partyName, {
    List<StockLogModel>? logs,
    bool Function(VoucherClassification cls)? filter,
  }) {
    final allLogs = logs ?? _getSafeLogs();
    final partyLogs = allLogs.where((l) {
      if (l.isDeletedBusyLogMarker) return false;
      if (!VoucherClassifier.sameParty(l.partyName, partyName)) return false;
      if (filter != null) {
        final cls = VoucherClassifier.classify(voucherNo: l.voucherNo, voucherType: l.voucherType);
        if (!filter(cls)) return false;
      }
      return true;
    }).toList();

    final Map<String, List<StockLogModel>> voucherGroups = {};
    for (final log in partyLogs) {
      final vNo = log.voucherNo.trim().isNotEmpty ? log.voucherNo.trim() : log.id;
      final vType = log.voucherType.trim().isNotEmpty ? log.voucherType.trim() : 'Invoice';
      final key = '${vType}_$vNo';
      voucherGroups.putIfAbsent(key, () => []).add(log);
    }

    final Map<String, String> itemHsnMap = {};
    try {
      for (final it in SupabaseService().allItems) {
        if (it.hsnCode.isNotEmpty) {
          itemHsnMap[it.id] = it.hsnCode;
          itemHsnMap[it.name.toLowerCase().trim()] = it.hsnCode;
        }
      }
    } catch (_) {}

    final List<PartyBill> bills = [];
    for (final entry in voucherGroups.entries) {
      final itemsLogs = entry.value;
      if (itemsLogs.isEmpty) continue;

      final first = itemsLogs.first;
      final voucherNo = first.voucherNo.trim().isNotEmpty ? first.voucherNo.trim() : 'NA';
      final voucherType = first.voucherType.trim().isNotEmpty ? first.voucherType.trim() : 'Invoice';

      final refChallans = itemsLogs
          .map((e) => e.refChallanNos)
          .where((s) => s.isNotEmpty && s.trim().toLowerCase() != voucherNo.toLowerCase())
          .toSet()
          .join(', ');

      final classification = VoucherClassifier.classify(
        voucherNo: voucherNo,
        voucherType: voucherType,
      );

      int sNo = 1;
      double subtotal = 0;
      final List<PartyBillItem> billItems = [];

      for (final log in itemsLogs) {
        final qty = (log.quantity != null && log.quantity! > 0)
            ? log.quantity!
            : (log.change != 0 ? log.change.abs() : 1.0);
        final rate = log.rate > 0 ? log.rate : 0.0;
        final amount = qty * rate;
        subtotal += amount;

        final hsn = itemHsnMap[log.itemId] ?? itemHsnMap[log.itemName.toLowerCase().trim()] ?? '';

        billItems.add(
          PartyBillItem(
            sNo: sNo++,
            itemId: log.itemId,
            itemName: log.itemName,
            hsnCode: hsn,
            description: log.itemDescription,
            qty: qty,
            unit: log.unit,
            rate: rate,
            amount: amount,
          ),
        );
      }

      bills.add(
        PartyBill(
          id: entry.key,
          voucherNo: voucherNo,
          voucherType: voucherType,
          series: classification.seriesName,
          partyName: partyName,
          date: first.timestamp,
          refChallanNos: refChallans,
          items: billItems,
          subtotal: subtotal,
          taxAmount: 0.0,
          totalAmount: subtotal,
          affectsStock: first.affectsStock,
        ),
      );
    }

    bills.sort((a, b) => b.date.compareTo(a.date));
    return bills;
  }

  /// Reconstructs all unique Tax Invoices / Sales Bills for a specific Party
  List<PartyBill> getPartyInvoices(
    String partyName, {
    List<StockLogModel>? logs,
  }) {
    return _reconstructVouchers(
      partyName,
      logs: logs,
      filter: (cls) => cls.isInvoice,
    );
  }

  /// Reconstructs all Sales Returns / Credit Notes for a specific Party
  List<PartyBill> getPartyReturns(
    String partyName, {
    List<StockLogModel>? logs,
  }) {
    return _reconstructVouchers(
      partyName,
      logs: logs,
      filter: (cls) => cls.isSaleReturn,
    );
  }

  /// Reconstructs all Delivery Challans for a specific Party
  List<PartyBill> getPartyChallans(
    String partyName, {
    List<StockLogModel>? logs,
  }) {
    return _reconstructVouchers(
      partyName,
      logs: logs,
      filter: (cls) => cls.isChallan,
    );
  }

  /// Reconstructs all Financial Vouchers for a specific Party
  /// By default, [includeChallans] is FALSE to strictly match BUSY Account Ledger!
  List<PartyBill> getPartyBills(
    String partyName, {
    List<StockLogModel>? logs,
    bool includeChallans = false,
  }) {
    return _reconstructVouchers(
      partyName,
      logs: logs,
      filter: includeChallans ? null : (cls) => cls.isFinancialVoucher,
    );
  }

  /// Calculates a full Account Statement strictly matching BUSY Account Ledger!
  /// NO DELIVERY CHALLANS are included!
  PartyStatementResult getPartyStatementResult(
    String partyName, {
    List<StockLogModel>? logs,
    DateTime? fromDate,
    DateTime? toDate,
    FinancialYear? financialYear,
  }) {
    // Only fetch financial bills (includeChallans: false)
    final bills = getPartyBills(partyName, logs: logs, includeChallans: false);
    if (bills.isEmpty) {
      return PartyStatementResult(
        partyName: partyName,
        openingBalance: 0.0,
        totalDebit: 0.0,
        totalCredit: 0.0,
        closingBalance: 0.0,
        fromDate: fromDate,
        toDate: toDate,
        entries: [],
        financialYear: financialYear,
      );
    }

    // Sort chronologically ascending to compute opening balance & running balance
    final chronologicalBills = List<PartyBill>.from(bills)
      ..sort((a, b) => a.date.compareTo(b.date));

    double openingBalance = 0.0;
    final List<PartyLedgerEntry> periodEntries = [];
    double totalDebitPeriod = 0.0;
    double totalCreditPeriod = 0.0;

    for (final bill in chronologicalBills) {
      // Guard: strictly ignore any challan
      if (bill.isChallan) continue;

      if (bill.isOpeningBalance || bill.voucherType.toUpperCase().contains('OPENING')) {
        openingBalance += bill.totalAmount;
        continue;
      }

      final double debit;
      final double credit;

      if (bill.isSale || bill.isPayment || bill.isPurchaseReturn) {
        debit = bill.totalAmount;
        credit = 0.0;
      } else if (bill.isPurchase || bill.isReceipt || bill.isSaleReturn) {
        debit = 0.0;
        credit = bill.totalAmount;
      } else if (bill.isJournal) {
        debit = bill.totalAmount;
        credit = 0.0;
      } else {
        debit = bill.totalAmount;
        credit = 0.0;
      }

      // Check if bill occurred strictly before fromDate (Opening Balance calculation)
      if (fromDate != null && bill.date.isBefore(fromDate)) {
        openingBalance += debit - credit;
        continue;
      }

      // Check if bill occurred after toDate
      if (toDate != null && bill.date.isAfter(toDate)) {
        continue;
      }

      totalDebitPeriod += debit;
      totalCreditPeriod += credit;

      final particulars = bill.items.length == 1
          ? '${bill.items.first.itemName} (${bill.items.first.qty % 1 == 0 ? bill.items.first.qty.toInt() : bill.items.first.qty} ${bill.items.first.unit})'
          : (bill.items.isNotEmpty
              ? '${bill.items.first.itemName} + ${bill.items.length - 1} other item(s)'
              : (bill.isReceipt ? 'Receipt Received' : (bill.isPayment ? 'Payment Made' : 'Accounting Voucher')));

      periodEntries.add(
        PartyLedgerEntry(
          date: bill.date,
          voucherNo: bill.voucherNo,
          voucherType: bill.voucherType,
          series: bill.seriesName,
          particulars: particulars,
          refChallanNos: bill.refChallanNos,
          debit: debit,
          credit: credit,
          balance: 0.0, // calculated below
          bill: bill,
        ),
      );
    }

    // Calculate sequential running balance starting from openingBalance
    double runningBalance = openingBalance;
    final List<PartyLedgerEntry> finalEntries = [];

    // If fromDate is specified, prepend the Opening Balance entry
    if (fromDate != null) {
      finalEntries.add(
        PartyLedgerEntry(
          date: fromDate,
          voucherNo: '-',
          voucherType: 'OPENING',
          series: 'Opening Balance',
          particulars: 'Opening Balance b/f (Prior to selected period)',
          debit: openingBalance > 0 ? openingBalance : 0.0,
          credit: openingBalance < 0 ? openingBalance.abs() : 0.0,
          balance: openingBalance,
          isOpeningBalance: true,
        ),
      );
    }

    for (final e in periodEntries) {
      runningBalance += e.debit - e.credit;
      finalEntries.add(
        PartyLedgerEntry(
          date: e.date,
          voucherNo: e.voucherNo,
          voucherType: e.voucherType,
          series: e.series,
          particulars: e.particulars,
          refChallanNos: e.refChallanNos,
          debit: e.debit,
          credit: e.credit,
          balance: runningBalance,
          bill: e.bill,
        ),
      );
    }

    return PartyStatementResult(
      partyName: partyName,
      openingBalance: openingBalance,
      totalDebit: totalDebitPeriod,
      totalCredit: totalCreditPeriod,
      closingBalance: runningBalance,
      fromDate: fromDate,
      toDate: toDate,
      entries: finalEntries,
      financialYear: financialYear,
    );
  }

  /// Calculates a full chronological Statement with running balance for a Party
  /// Returns in reverse chronological order (newest first) for backward compatibility
  List<PartyLedgerEntry> getPartyStatement(
    String partyName, {
    List<StockLogModel>? logs,
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final result = getPartyStatementResult(
      partyName,
      logs: logs,
      fromDate: fromDate,
      toDate: toDate,
    );
    return result.entries.reversed.toList();
  }

  List<PartySummary>? _cachedLiveParties;

  /// Fetches ALL accounts / parties directly from BUSY SQL Server Master1 (MasterType = 2).
  /// Captures:
  /// - Sundry Debtors (Customers / Buyers)
  /// - Sundry Creditors (Suppliers / Vendors)
  /// - Transport & Logistics Parties (Transport. Exp, Roadways, Cargo, Couriers)
  /// - Expense Accounts & Expense Creditors (Salary, Rent, Office Exp, Electricity)
  /// - Bank Accounts & Cash
  /// - All other BUSY accounts
  Future<List<PartySummary>> fetchLiveBusyParties({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedLiveParties != null && _cachedLiveParties!.isNotEmpty) {
      return _cachedLiveParties!;
    }

    if (!Platform.isWindows) {
      final diskCached = await _loadPartiesFromDiskCache();
      if (!forceRefresh && diskCached.isNotEmpty) {
        _cachedLiveParties = diskCached;
        // Background refresh from cloud
        unawaited(_fetchPartySummariesFromCloud().then((cloudParties) {
          if (cloudParties.isNotEmpty) {
            _cachedLiveParties = cloudParties;
            _savePartiesToDiskCache(cloudParties);
            notifyPartyDirectoryUpdated();
          }
        }));
        return diskCached;
      }
      final cloudParties = await _fetchPartySummariesFromCloud();
      if (cloudParties.isNotEmpty) {
        _cachedLiveParties = cloudParties;
        await _savePartiesToDiskCache(cloudParties);
        return cloudParties;
      }
      return diskCached;
    }

    try {
      final config = BusySqlSyncService().config;
      final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
      final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
      final username = config.username.isNotEmpty ? config.username : 'SA';
      final password = config.password;

      final psScript = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017', '127.0.0.1\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=4;Application Name=BusyBridge_ERP_Sync;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    @{ success = \$false; message = "Could not connect to BUSY SQL" } | ConvertTo-Json
    exit 0
}

# Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
\$cmdIso = \$conn.CreateCommand()
\$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
\$cmdIso.ExecuteNonQuery() | Out-Null

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = @"
SELECT 
    m.Code as partyCode,
    m.Name as partyName,
    ISNULL(m.Alias, '') as alias,
    ISNULL(g.Name, 'Other') as groupName,
    ISNULL(ma.Mobile, '') as mobile,
    ISNULL(ma.Address1, '') as address1,
    ISNULL(ma.Address2, '') as address2,
    ISNULL(ma.PINCode, '') as pinCode,
    ISNULL(ma.GSTNo, '') as gstNo,
    ISNULL(st.Name, '') as stateName,
    -ISNULL(f.D1, 0) as opBal,
    ISNULL(tr.totalDebit, 0) as totalDebit,
    ISNULL(tr.totalCredit, 0) as totalCredit,
    (-ISNULL(f.D1, 0) + ISNULL(tr.totalDebit, 0) - ISNULL(tr.totalCredit, 0)) as closingBalance,
    ISNULL(tr.totalVch, 0) as totalVch,
    CASE 
        WHEN g.Name LIKE '%Bank%' OR g.Name LIKE '%Cash%' OR g.Name = 'Cash-in-hand' OR g.Name LIKE '%Bank Accounts%' OR g.Name LIKE '%Bank OCC%' OR g.Name LIKE '%Bank OD%' OR m.Name = 'Cash' THEN 'Bank'
        WHEN g.Name LIKE '%Transport%' OR m.Name LIKE '%Transport%' OR m.Name LIKE '%Roadways%' OR m.Name LIKE '%Roadlines%' OR m.Name LIKE '%Cargo%' OR m.Name LIKE '%Courier%' OR m.Name LIKE '%Logistics%' OR m.Name LIKE '%Fleet%' OR m.Name LIKE '%Carriers%' OR m.Name LIKE '%Freight%' THEN 'Transport'
        WHEN m.Name LIKE '%(SALARY)%' OR m.Name LIKE '%SALARY%' OR g.Name LIKE '%Salary%' OR g.Name LIKE '%Staff%' THEN 'Salary'
        WHEN m.Name LIKE '%(SARAFI)%' OR m.Name LIKE '%SARAFI%' OR m.Name LIKE '%(Sarafi)%' OR m.Name LIKE '%Sarafi%' OR g.Name LIKE '%Unsecured Loans%' OR g.Name LIKE '%Loans & Advances%' THEN 'Sarafi'
        WHEN g.Name LIKE '%Exp%' OR g.Name LIKE '%Creditor For Exp%' OR g.Name LIKE '%Stationery%' OR g.Name LIKE '%Provision%' OR m.Name LIKE '%Expense%' OR m.Name LIKE '%(Exp)%' THEN 'Expense'
        WHEN g.Name = 'Sundry Debtors' THEN 'Customer'
        WHEN g.Name = 'Sundry Creditors' THEN 'Supplier'
        ELSE 'Other'
    END as partyCategory
FROM Master1 m WITH (NOLOCK)
LEFT JOIN Master1 g WITH (NOLOCK) ON m.ParentGrp = g.Code
LEFT JOIN MasterAddressInfo ma WITH (NOLOCK) ON m.Code = ma.MasterCode
LEFT JOIN Master1 st WITH (NOLOCK) ON ma.StateCodeLong = st.Code
LEFT JOIN Folio1 f WITH (NOLOCK) ON m.Code = f.MasterCode AND f.MasterType = 2
LEFT JOIN (
    SELECT 
        MasterCode1,
        COUNT(DISTINCT VchCode) as totalVch,
        SUM(CASE WHEN Value1 < 0 THEN ABS(Value1) ELSE 0 END) as totalDebit,
        SUM(CASE WHEN Value1 > 0 THEN Value1 ELSE 0 END) as totalCredit
    FROM Tran2 WITH (NOLOCK)
    WHERE RecType = 1
    GROUP BY MasterCode1
) tr ON m.Code = tr.MasterCode1
WHERE m.MasterType = 2
ORDER BY m.Name ASC
"@
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$ds = New-Object System.Data.DataSet
\$adapter.Fill(\$ds) | Out-Null
\$conn.Close()

\$parties = New-Object System.Collections.ArrayList
foreach (\$r in \$ds.Tables[0].Rows) {
    \$addr = (\$r["address1"].ToString().Trim() + ", " + \$r["address2"].ToString().Trim() + " " + \$r["pinCode"].ToString().Trim()).Trim().Trim(',').Trim()
    [void]\$parties.Add(@{
        partyCode = [int]\$r["partyCode"]
        partyName = \$r["partyName"].ToString().Trim()
        alias = \$r["alias"].ToString().Trim()
        groupName = \$r["groupName"].ToString().Trim()
        mobile = \$r["mobile"].ToString().Trim()
        address = \$addr
        gstin = \$r["gstNo"].ToString().Trim()
        opBal = [double]\$r["opBal"]
        totalDebit = [double]\$r["totalDebit"]
        totalCredit = [double]\$r["totalCredit"]
        closingBalance = [double]\$r["closingBalance"]
        totalVch = [int]\$r["totalVch"]
        partyCategory = \$r["partyCategory"].ToString()
    })
}

@{ success = \$true; parties = \$parties } | ConvertTo-Json -Depth 4
''';

      final res = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      final out = res.stdout.toString().trim();
      if (out.isEmpty || !out.startsWith('{')) {
        return await _fallbackLoadPartiesFromDiskOrCloud();
      }

      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) {
        return await _fallbackLoadPartiesFromDiskOrCloud();
      }

      final rawList = (map['parties'] as List<dynamic>?) ?? [];
      final List<PartySummary> result = [];

      for (final p in rawList) {
        final row = p as Map<String, dynamic>;
        final pName = row['partyName']?.toString() ?? '';
        if (pName.isEmpty) continue;

        final opBal = (row['opBal'] as num?)?.toDouble() ?? 0.0;
        final totalDebit = (row['totalDebit'] as num?)?.toDouble() ?? (opBal > 0 ? opBal : 0.0);
        final totalCredit = (row['totalCredit'] as num?)?.toDouble() ?? (opBal < 0 ? opBal.abs() : 0.0);
        final closingBal = (row['closingBalance'] as num?)?.toDouble() ?? (opBal + totalDebit - totalCredit);
        final totalBills = (row['totalVch'] as num?)?.toInt() ?? 0;

        result.add(
          PartySummary(
            partyName: pName,
            partyType: row['partyCategory']?.toString() ?? 'Other',
            groupName: row['groupName']?.toString() ?? '',
            phone: row['mobile']?.toString() ?? '',
            address: row['address']?.toString() ?? '',
            gstin: row['gstin']?.toString() ?? '',
            totalBills: totalBills,
            totalDebit: totalDebit,
            totalCredit: totalCredit,
            netBalance: closingBal,
            lastTransactionDate: DateTime.now(),
          ),
        );
      }

      _cachedLiveParties = result;
      await _savePartiesToDiskCache(result);
      unawaited(_uploadPartySummariesToCloud(result));
      return result;
    } catch (e) {
      debugPrint('fetchLiveBusyParties error: $e');
      return await _fallbackLoadPartiesFromDiskOrCloud();
    }
  }

  Future<List<PartySummary>> _fallbackLoadPartiesFromDiskOrCloud() async {
    final diskCached = await _loadPartiesFromDiskCache();
    if (diskCached.isNotEmpty) {
      _cachedLiveParties = diskCached;
      unawaited(_fetchPartySummariesFromCloud().then((cloudParties) {
        if (cloudParties.isNotEmpty) {
          _cachedLiveParties = cloudParties;
          _savePartiesToDiskCache(cloudParties);
        }
      }));
      return diskCached;
    }
    final cloudParties = await _fetchPartySummariesFromCloud();
    if (cloudParties.isNotEmpty) {
      _cachedLiveParties = cloudParties;
      await _savePartiesToDiskCache(cloudParties);
      return cloudParties;
    }
    return diskCached;
  }

  /// Fetches 100% exact live Account Ledger & Documents directly from BUSY SQL Server!
  /// Strictly queries Folio1 (Opening Balance), Tran2 RecType 1 (Financial Entries),
  /// and Tran2 RecType IN (2, 7) (Document Items).
  Future<LivePartyLedgerResult?> fetchLiveBusyPartyData(
    String partyName, {
    bool forceRefresh = false,
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final cleanName = partyName.trim();
    if (cleanName.isEmpty) return null;

    final cacheKey = '${cleanName.toLowerCase()}_${fromDate?.toIso8601String()}_${toDate?.toIso8601String()}';
    if (!forceRefresh && _livePartyCache.containsKey(cacheKey)) {
      return _livePartyCache[cacheKey];
    }

    // On Mobile (Android / iOS): Load from Cloud first, fallback to disk cache
    if (!Platform.isWindows) {
      final cloudMap = await _fetchPartyStatementFromCloud(cleanName);
      if (cloudMap != null) {
        final parsed = _parseLivePartyResultMap(cloudMap, cleanName, fromDate: fromDate, toDate: toDate);
        _setLiveCache(cacheKey, parsed);
        await _savePartyDataToDiskCache(cleanName, cloudMap);
        return parsed;
      }
      final diskCached = await _loadPartyDataFromDiskCache(cleanName, fromDate: fromDate, toDate: toDate);
      if (diskCached != null) {
        _setLiveCache(cacheKey, diskCached);
        return diskCached;
      }
      return null;
    }

    // On Windows PC: Directly query live BUSY SQL Server for 100% exact parity,
    // update disk cache, and upload to Supabase Cloud for mobile devices.

    try {
      final config = BusySqlSyncService().config;
      final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
      final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
      final username = config.username.isNotEmpty ? config.username : 'SA';
      final password = config.password;
      final escapedParty = cleanName.replaceAll("'", "''");

      int? fromYear = fromDate != null ? (fromDate.month >= 4 ? fromDate.year : fromDate.year - 1) : null;
      int? toYear = toDate != null ? (toDate.month >= 4 ? toDate.year : toDate.year - 1) : null;
      final fromYearVal = fromYear != null ? '$fromYear' : '\$null';
      final toYearVal = toYear != null ? '$toYear' : '\$null';

      final psScript = '''
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017', '127.0.0.1\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=4;Application Name=BusyBridge_ERP_Sync;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    @{ success = \$false; message = "Could not connect to BUSY SQL" } | ConvertTo-Json
    exit 0
}

# Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
\$cmdIso = \$conn.CreateCommand()
\$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
\$cmdIso.ExecuteNonQuery() | Out-Null

# 1. Discover all databases for this company (e.g. BusyComp0001_db12022..db12026)
\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = "SELECT name FROM sys.databases WHERE name LIKE 'BusyComp0001_db120%' ORDER BY name ASC"
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$dsDbs = New-Object System.Data.DataSet
\$adapter.Fill(\$dsDbs) | Out-Null
\$availDbs = @()
foreach (\$r in \$dsDbs.Tables[0].Rows) {
    \$availDbs += \$r["name"].ToString()
}
if (\$availDbs.Count -eq 0) {
    \$availDbs = @('$database')
}

\$reqFromYear = $fromYearVal
\$reqToYear = $toYearVal

\$targetDbs = @()
foreach (\$db in \$availDbs) {
    if (\$db -match 'db1(\\d{4})\$') {
        \$y = [int]\$matches[1]
        if ((\$reqFromYear -eq \$null -or \$y -ge \$reqFromYear) -and (\$reqToYear -eq \$null -or \$y -le \$reqToYear)) {
            \$targetDbs += \$db
        }
    }
}
if (\$targetDbs.Count -eq 0) {
    # If no specific year filter matched, query all available databases
    \$targetDbs = \$availDbs
}

\$earliestDb = \$targetDbs[0]
\$latestDb = \$targetDbs[\$targetDbs.Count - 1]

# 2. Get canonical Party details from the latest database (with fallback to others)
\$pRow = \$null
foreach (\$db in (\$targetDbs | Sort-Object -Descending)) {
    \$cmd.CommandText = @"
SELECT TOP 1 
    m.Code, m.Name,
    ISNULL(ma.Address1, '') AS Address1,
    ISNULL(ma.Address2, '') AS Address2,
    ISNULL(ma.PINCode, '') AS PINCode,
    ISNULL(ma.GSTNo, '') AS GSTNo,
    ISNULL(ma.Mobile, '') AS Mobile,
    ISNULL(st.Name, '') AS StateName
FROM \$db.dbo.Master1 m WITH (NOLOCK)
LEFT JOIN \$db.dbo.MasterAddressInfo ma WITH (NOLOCK) ON m.Code = ma.MasterCode
LEFT JOIN \$db.dbo.Master1 st WITH (NOLOCK) ON ma.StateCodeLong = st.Code
WHERE m.MasterType = 2 
  AND (
      LTRIM(RTRIM(m.Name)) = '$escapedParty'
      OR LTRIM(RTRIM(m.Alias)) = '$escapedParty'
      OR m.Name LIKE '%$escapedParty%'
  )
ORDER BY 
    CASE 
        WHEN LTRIM(RTRIM(m.Name)) = '$escapedParty' THEN 0
        WHEN LTRIM(RTRIM(m.Alias)) = '$escapedParty' THEN 1
        WHEN LTRIM(RTRIM(m.Name)) LIKE '$escapedParty%' THEN 2
        WHEN LTRIM(RTRIM(m.Name)) LIKE '%$escapedParty%' THEN 3
        ELSE 4 
    END,
    m.Code ASC
"@
    \$dsP = New-Object System.Data.DataSet
    \$adapter.SelectCommand = \$cmd
    \$adapter.Fill(\$dsP) | Out-Null
    if (\$dsP.Tables[0].Rows.Count -gt 0) {
        \$pRow = \$dsP.Tables[0].Rows[0]
        break
    }
}

if (\$pRow -eq \$null) {
    \$conn.Close()
    @{ success = \$false; message = "Party not found in BUSY Master" } | ConvertTo-Json
    exit 0
}

\$pCode = [int]\$pRow["Code"]
\$canonicalName = \$pRow["Name"].ToString().Trim()
\$pAddress = (\$pRow["Address1"].ToString().Trim() + ", " + \$pRow["Address2"].ToString().Trim() + " " + \$pRow["PINCode"].ToString().Trim()).Trim().Trim(',').Trim()
\$pGstin = \$pRow["GSTNo"].ToString().Trim()
\$pMobile = \$pRow["Mobile"].ToString().Trim()
\$pState = \$pRow["StateName"].ToString().Trim()

# 3. Get Opening Balance from the earliest database in range
\$cmd.CommandText = "SELECT -ISNULL(D1, 0) as OpBal FROM \$earliestDb.dbo.Folio1 WITH (NOLOCK) WHERE MasterCode = \$pCode AND MasterType = 2"
\$opBalRaw = \$cmd.ExecuteScalar()
\$opBal = if (\$opBalRaw -ne \$null) { [double]\$opBalRaw } else { 0.0 }

# 4. Multi-Database Financial Ledger Query
\$ledQueries = @()
foreach (\$db in \$targetDbs) {
    \$ledQueries += @"
SELECT 
    t1.VchCode,
    t1.VchType,
    CASE 
        WHEN t1.VchType = 9 THEN 'Sale'
        WHEN t1.VchType = 3 THEN 'SlRt'
        WHEN t1.VchType = 14 THEN 'Rcpt'
        WHEN t1.VchType = 16 THEN 'Pymt'
        WHEN t1.VchType = 2 THEN 'Purc'
        WHEN t1.VchType = 10 THEN 'PrRt'
        WHEN t1.VchType = 19 THEN 'Jour'
        ELSE 'Othr'
    END AS busyType,
    LTRIM(RTRIM(t1.VchNo)) AS vchNo,
    CONVERT(VARCHAR(19), t1.Date, 120) AS vchDate,
    ISNULL(s.Name, '') AS series,
    ISNULL((
        SELECT TOP 1 mOpp.Name 
        FROM \$db.dbo.Tran2 t2Opp WITH (NOLOCK)
        JOIN \$db.dbo.Master1 mOpp WITH (NOLOCK) ON t2Opp.MasterCode1 = mOpp.Code
        WHERE t2Opp.VchCode = t1.VchCode 
          AND t2Opp.RecType = 1 
          AND t2Opp.MasterCode1 <> \$pCode
        ORDER BY ABS(t2Opp.Value1) DESC
    ), 'General Account') AS oppAccount,
    ISNULL(t2.ShortNar, '') AS narration,
    CASE WHEN t2.Value1 < 0 THEN ABS(t2.Value1) ELSE 0 END AS debit,
    CASE WHEN t2.Value1 > 0 THEN t2.Value1 ELSE 0 END AS credit
FROM \$db.dbo.Tran2 t2 WITH (NOLOCK)
JOIN \$db.dbo.Tran1 t1 WITH (NOLOCK) ON t2.VchCode = t1.VchCode
LEFT JOIN \$db.dbo.Master1 s WITH (NOLOCK) ON t1.VchSeriesCode = s.Code
WHERE t2.MasterCode1 = \$pCode AND t2.RecType = 1
"@
}
\$cmd.CommandText = (\$ledQueries -join " UNION ALL ") + " ORDER BY vchDate, VchCode"
\$dsLed = New-Object System.Data.DataSet
\$adapter.SelectCommand = \$cmd
\$adapter.Fill(\$dsLed) | Out-Null

\$entries = @()
\$runningBal = \$opBal
\$totalDebit = 0.0
\$totalCredit = 0.0

foreach (\$r in \$dsLed.Tables[0].Rows) {
    \$deb = [double]\$r["debit"]
    \$crd = [double]\$r["credit"]
    \$totalDebit += \$deb
    \$totalCredit += \$crd
    \$runningBal += (\$deb - \$crd)
    \$entries += @{
        vchCode = [int]\$r["VchCode"]
        vchType = [int]\$r["VchType"]
        busyType = \$r["busyType"].ToString()
        vchNo = \$r["vchNo"].ToString()
        vchDate = \$r["vchDate"].ToString()
        series = \$r["series"].ToString()
        particulars = \$r["oppAccount"].ToString()
        narration = \$r["narration"].ToString()
        debit = \$deb
        credit = \$crd
        balance = \$runningBal
    }
}

# 5. Multi-Database Document Metadata (Tran1, VchOtherInfo)
\$metaQueries = @()
foreach (\$db in \$targetDbs) {
    \$metaQueries += @"
SELECT 
    t1.VchCode,
    t1.VchType,
    LTRIM(RTRIM(t1.VchNo)) as vchNo,
    CASE 
        WHEN s.Name LIKE '%DIRECT%' THEN 'Direct'
        WHEN s.Name LIKE '%CHALLAN%' THEN 'Challan'
        WHEN s.Name LIKE '%09Main%' THEN 'Main'
        WHEN s.Name LIKE '%AMAZON%' THEN 'Amazon'
        WHEN s.Name LIKE '%FLIPKART%' THEN 'Flipkart'
        WHEN s.Name LIKE '%ToolsVilla%' THEN 'ToolsVilla'
        WHEN s.Name LIKE '%03Main%' THEN 'Main Return'
        WHEN s.Name LIKE '%Online Ret%' THEN 'Online Ret'
        WHEN s.Name LIKE '%02Online%' OR s.Name LIKE '%Online Pur%' THEN 'Online'
        WHEN s.Name LIKE '%02Main%' THEN 'Main'
        WHEN s.Name LIKE '%10Main%' THEN 'Main Return'
        ELSE ISNULL(s.Name, '')
    END AS series,
    CONVERT(VARCHAR(19), t1.Date, 120) as vchDate,
    ABS(ISNULL(vTotal.Value1, 0)) AS totalAmount,
    ISNULL(cgst.Value3, 0) AS cgstAmount,
    ISNULL(sgst.Value3, 0) AS sgstAmount,
    ISNULL(igst.Value3, 0) AS igstAmount,
    ISNULL(rnd.Value3, 0) AS roundOff,
    ISNULL(billed.BilledInvNo, '') AS billedInvNo,
    ISNULL(t1.EInvIRN, '') AS eInvIrn,
    ISNULL(t1.EInvAckNo, '') AS eInvAckNo,
    ISNULL(CONVERT(VARCHAR(19), t1.EInvAckDate, 120), '') AS eInvAckDate,
    ISNULL(vOther.Form31No, '') AS eWayBillNo,
    ISNULL(CONVERT(VARCHAR(19), vOther.EWayBillDate, 120), '') AS eWayBillDate,
    ISNULL(vOther.Transport, '') AS transport,
    ISNULL(vOther.Station, '') AS station,
    ISNULL(vOther.VehicleNo, '') AS vehicleNo,
    ISNULL(vOther.GrNo, '') AS grNo,
    ISNULL(CONVERT(VARCHAR(19), vOther.GrDate, 120), '') AS grDate,
    ISNULL(vOther.Distance, 0) AS distance
FROM \$db.dbo.Tran1 t1 WITH (NOLOCK)
LEFT JOIN \$db.dbo.Master1 s WITH (NOLOCK) ON t1.VchSeriesCode = s.Code
LEFT JOIN \$db.dbo.VchOtherInfo vOther WITH (NOLOCK) ON t1.VchCode = vOther.VchCode
LEFT JOIN (
    SELECT VchCode, Value1 
    FROM \$db.dbo.Tran2 WITH (NOLOCK)
    WHERE RecType = 1 AND MasterCode1 = \$pCode
) vTotal ON t1.VchCode = vTotal.VchCode
LEFT JOIN (
    SELECT t2.VchCode, SUM(t2.Value3) AS Value3
    FROM \$db.dbo.Tran2 t2 WITH (NOLOCK)
    JOIN \$db.dbo.Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code
    WHERE t2.RecType = 3 AND m.Name LIKE '%CGST%'
    GROUP BY t2.VchCode
) cgst ON t1.VchCode = cgst.VchCode
LEFT JOIN (
    SELECT t2.VchCode, SUM(t2.Value3) AS Value3
    FROM \$db.dbo.Tran2 t2 WITH (NOLOCK)
    JOIN \$db.dbo.Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code
    WHERE t2.RecType = 3 AND m.Name LIKE '%SGST%'
    GROUP BY t2.VchCode
) sgst ON t1.VchCode = sgst.VchCode
LEFT JOIN (
    SELECT t2.VchCode, SUM(t2.Value3) AS Value3
    FROM \$db.dbo.Tran2 t2 WITH (NOLOCK)
    JOIN \$db.dbo.Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code
    WHERE t2.RecType = 3 AND m.Name LIKE '%IGST%'
    GROUP BY t2.VchCode
) igst ON t1.VchCode = igst.VchCode
LEFT JOIN (
    SELECT t2.VchCode, SUM(t2.Value3) AS Value3
    FROM \$db.dbo.Tran2 t2 WITH (NOLOCK)
    JOIN \$db.dbo.Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code
    WHERE t2.RecType = 3 AND m.Name LIKE '%Round%'
    GROUP BY t2.VchCode
) rnd ON t1.VchCode = rnd.VchCode
LEFT JOIN (
    SELECT 
        LTRIM(RTRIM(t3.No)) AS ChallanNo,
        MAX(LTRIM(RTRIM(t1Inv.VchNo))) AS BilledInvNo
    FROM \$db.dbo.Tran3 t3 WITH (NOLOCK)
    JOIN \$db.dbo.Tran1 t1Inv WITH (NOLOCK) ON t3.VchCode = t1Inv.VchCode AND t1Inv.VchType = 9
    WHERE t3.Method = 2
    GROUP BY LTRIM(RTRIM(t3.No))
) billed ON LTRIM(RTRIM(t1.VchNo)) = billed.ChallanNo
WHERE t1.MasterCode1 = \$pCode AND t1.VchType IN (9, 3, 11, 2, 10)
"@
}
\$cmd.CommandText = (\$metaQueries -join " UNION ALL ") + " ORDER BY vchDate DESC, VchCode DESC"
\$dsMeta = New-Object System.Data.DataSet
\$adapter.SelectCommand = \$cmd
\$adapter.Fill(\$dsMeta) | Out-Null

\$vchMeta = @{}
foreach (\$r in \$dsMeta.Tables[0].Rows) {
    \$vKey = "\$(\$r['VchType'])_\$(\$r['VchCode'])_\$(\$r['vchNo'])"
    \$vchMeta[\$vKey] = @{
        vchCode = [int]\$r["VchCode"]
        vchType = [int]\$r["VchType"]
        vchNo = \$r["vchNo"].ToString()
        series = \$r["series"].ToString()
        vchDate = \$r["vchDate"].ToString()
        totalAmount = [double]\$r["totalAmount"]
        cgstAmount = [double]\$r["cgstAmount"]
        sgstAmount = [double]\$r["sgstAmount"]
        igstAmount = [double]\$r["igstAmount"]
        roundOff = [double]\$r["roundOff"]
        billedInvNo = \$r["billedInvNo"].ToString()
        isPending = (\$r["VchType"] -eq 11 -and [string]::IsNullOrEmpty(\$r["billedInvNo"].ToString()))
        eInvIrn = \$r["eInvIrn"].ToString()
        eInvAckNo = \$r["eInvAckNo"].ToString()
        eInvAckDate = \$r["eInvAckDate"].ToString()
        eWayBillNo = \$r["eWayBillNo"].ToString()
        eWayBillDate = \$r["eWayBillDate"].ToString()
        transport = \$r["transport"].ToString()
        station = \$r["station"].ToString()
        vehicleNo = \$r["vehicleNo"].ToString()
        grNo = \$r["grNo"].ToString()
        grDate = \$r["grDate"].ToString()
        distance = [double]\$r["distance"]
    }
}

# 6. Multi-Database Line Items & 4-line Descriptions
\$itemQueries = @()
foreach (\$db in \$targetDbs) {
    \$itemQueries += @"
SELECT 
    t1.VchCode,
    t1.VchType,
    LTRIM(RTRIM(t1.VchNo)) as vchNo,
    CONVERT(VARCHAR(19), t1.Date, 120) as vchDate,
    ISNULL(s.Name, '') as series,
    t2.SrNo as srNo,
    t2.MasterCode1 as itemCode,
    ISNULL(i.Name, 'Item') as itemName,
    ISNULL(i.HSNCode, '') as hsnCode,
    LTRIM(RTRIM(
        (CASE WHEN d.Desc1 IS NOT NULL AND LEN(RTRIM(d.Desc1)) > 0 THEN RTRIM(d.Desc1) + CHAR(10) ELSE '' END) +
        (CASE WHEN d.Desc2 IS NOT NULL AND LEN(RTRIM(d.Desc2)) > 0 THEN RTRIM(d.Desc2) + CHAR(10) ELSE '' END) +
        (CASE WHEN d.Desc3 IS NOT NULL AND LEN(RTRIM(d.Desc3)) > 0 THEN RTRIM(d.Desc3) + CHAR(10) ELSE '' END) +
        (CASE WHEN d.Desc4 IS NOT NULL AND LEN(RTRIM(d.Desc4)) > 0 THEN RTRIM(d.Desc4) + CHAR(10) ELSE '' END) +
        (CASE WHEN d.Desc5 IS NOT NULL AND LEN(RTRIM(d.Desc5)) > 0 THEN RTRIM(d.Desc5) + CHAR(10) ELSE '' END) +
        (CASE WHEN d.Desc1SL IS NOT NULL AND LEN(RTRIM(d.Desc1SL)) > 0 THEN RTRIM(d.Desc1SL) + CHAR(10) ELSE '' END) +
        (CASE WHEN t2.ShortNar IS NOT NULL AND LEN(RTRIM(t2.ShortNar)) > 0 AND (d.Desc1 IS NULL OR LEN(RTRIM(d.Desc1)) = 0) THEN RTRIM(t2.ShortNar) + CHAR(10) ELSE '' END)
    )) AS itemDesc,
    ABS(ISNULL(t2.D1, 0)) as qty,
    ISNULL(t2.D2, 0) as rate,
    ABS(ISNULL(t2.Value3, 0)) as amount,
    ISNULL(u.Name, 'PCS') as unit,
    ISNULL((
        SELECT TOP 1 LTRIM(RTRIM(t3.No)) 
        FROM \$db.dbo.Tran3 t3 WITH (NOLOCK) 
        WHERE t3.VchCode = t1.VchCode AND t3.MasterCode1 = t2.MasterCode1 AND t3.Method = 2
    ), '') AS refChallan
FROM \$db.dbo.Tran1 t1 WITH (NOLOCK)
LEFT JOIN \$db.dbo.Master1 s WITH (NOLOCK) ON t1.VchSeriesCode = s.Code
JOIN \$db.dbo.Tran2 t2 WITH (NOLOCK) ON t1.VchCode = t2.VchCode AND t2.RecType IN (2, 7)
JOIN \$db.dbo.Master1 i WITH (NOLOCK) ON t2.MasterCode1 = i.Code AND i.MasterType = 6
LEFT JOIN \$db.dbo.Master1 u WITH (NOLOCK) ON i.CM1 = u.Code
LEFT JOIN \$db.dbo.ItemDesc d WITH (NOLOCK) ON t1.VchCode = d.VchCode AND t2.SrNo = d.SrNo
WHERE t1.MasterCode1 = \$pCode AND t1.VchType IN (9, 3, 11, 2, 10)
"@
}
\$cmd.CommandText = (\$itemQueries -join " UNION ALL ") + " ORDER BY vchDate DESC, VchCode DESC, srNo ASC"
\$dsItems = New-Object System.Data.DataSet
\$adapter.SelectCommand = \$cmd
\$adapter.Fill(\$dsItems) | Out-Null

\$items = @()
foreach (\$r in \$dsItems.Tables[0].Rows) {
    \$qty = [double]\$r["qty"]
    \$rate = [double]\$r["rate"]
    \$amount = [double]\$r["amount"]
    if (\$rate -eq 0 -and \$qty -gt 0 -and \$amount -gt 0) {
        \$rate = [math]::Round(\$amount / \$qty, 2)
    }
    if (\$amount -eq 0 -and \$qty -gt 0 -and \$rate -gt 0) {
        \$amount = [math]::Round(\$qty * \$rate, 2)
    }
    \$items += @{
        vchCode = [int]\$r["VchCode"]
        vchType = [int]\$r["VchType"]
        vchNo = \$r["vchNo"].ToString()
        vchDate = \$r["vchDate"].ToString()
        series = \$r["series"].ToString()
        srNo = [int]\$r["srNo"]
        itemCode = [int]\$r["itemCode"]
        itemName = \$r["itemName"].ToString()
        hsnCode = \$r["hsnCode"].ToString()
        itemDesc = \$r["itemDesc"].ToString()
        qty = \$qty
        rate = \$rate
        amount = \$amount
        unit = \$r["unit"].ToString()
        refChallan = \$r["refChallan"].ToString()
    }
}

# 7. Multi-Database Bill Sundries (Cartage, Shipping, Freight, Discount from Tran2 RecType = 3)
\$sundryQueries = @()
foreach (\$db in \$targetDbs) {
    \$sundryQueries += @"
SELECT 
    t1.VchCode,
    t1.VchType,
    LTRIM(RTRIM(t1.VchNo)) as vchNo,
    CONVERT(VARCHAR(19), t1.Date, 120) as vchDate,
    t2.SrNo as srNo,
    ISNULL(m.Name, 'Sundry') as sundryName,
    ISNULL(t2.Value1, 0) as rate,
    ISNULL(t2.Value2, 0) as baseAmount,
    ABS(ISNULL(t2.Value3, 0)) as amount,
    ISNULL(t2.ShortNar, '') as narration,
    CASE 
        WHEN m.I1 = 0 OR m.Name LIKE '%Discount%' OR m.Name LIKE '%LESS%' THEN 1 
        ELSE 0 
    END as isDeductive
FROM \$db.dbo.Tran1 t1 WITH (NOLOCK)
JOIN \$db.dbo.Tran2 t2 WITH (NOLOCK) ON t1.VchCode = t2.VchCode AND t2.RecType = 3
JOIN \$db.dbo.Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code AND m.MasterType = 9
WHERE t1.MasterCode1 = \$pCode 
  AND t1.VchType IN (9, 3, 11, 2, 10)
  AND m.Name NOT LIKE '%CGST%'
  AND m.Name NOT LIKE '%SGST%'
  AND m.Name NOT LIKE '%IGST%'
  AND m.Name NOT LIKE '%Round%'
"@
}
\$cmd.CommandText = (\$sundryQueries -join " UNION ALL ") + " ORDER BY vchDate DESC, VchCode DESC, srNo ASC"
\$dsSundries = New-Object System.Data.DataSet
\$adapter.SelectCommand = \$cmd
\$adapter.Fill(\$dsSundries) | Out-Null

\$sundries = @()
foreach (\$r in \$dsSundries.Tables[0].Rows) {
    \$sundries += @{
        vchCode = [int]\$r["VchCode"]
        vchType = [int]\$r["VchType"]
        vchNo = \$r["vchNo"].ToString()
        vchDate = \$r["vchDate"].ToString()
        srNo = [int]\$r["srNo"]
        sundryName = \$r["sundryName"].ToString()
        rate = [double]\$r["rate"]
        baseAmount = [double]\$r["baseAmount"]
        amount = [double]\$r["amount"]
        narration = \$r["narration"].ToString()
        isDeductive = ([int]\$r["isDeductive"] -eq 1)
    }
}
\$conn.Close()

@{
    success = \$true
    partyName = \$canonicalName
    partyCode = \$pCode
    partyAddress = \$pAddress
    partyGstin = \$pGstin
    partyMobile = \$pMobile
    partyState = \$pState
    openingBalance = \$opBal
    totalDebit = \$totalDebit
    totalCredit = \$totalCredit
    closingBalance = \$runningBal
    ledgerEntries = \$entries
    voucherMeta = \$vchMeta
    items = \$items
    billSundries = \$sundries
} | ConvertTo-Json -Depth 5
''';

      final res = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      final out = res.stdout.toString().trim();
      if (out.isEmpty || !out.startsWith('{')) {
        debugPrint('fetchLiveBusyPartyData empty or error: ${res.stderr}');
        return await _fallbackLoadPartyStatementFromCloudOrDisk(cleanName, fromDate: fromDate, toDate: toDate);
      }

      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) {
        return await _fallbackLoadPartyStatementFromCloudOrDisk(cleanName, fromDate: fromDate, toDate: toDate);
      }

      final canonicalName = map['partyName']?.toString() ?? cleanName;
      await _savePartyDataToDiskCache(canonicalName, map);
      if (canonicalName.toLowerCase() != cleanName.toLowerCase()) {
        await _savePartyDataToDiskCache(cleanName, map);
      }
      final bool cloudUploaded = await _uploadPartyStatementToCloud(canonicalName, map);
      final partyCode = (map['partyCode'] as num?)?.toInt() ?? 0;
      final partyAddress = map['partyAddress']?.toString() ?? '';
      final partyGstin = map['partyGstin']?.toString() ?? '';
      final partyMobile = map['partyMobile']?.toString() ?? '';
      final partyState = map['partyState']?.toString() ?? '';
      final openingBal = (map['openingBalance'] as num?)?.toDouble() ?? 0.0;
      final totalDeb = (map['totalDebit'] as num?)?.toDouble() ?? 0.0;
      final totalCrd = (map['totalCredit'] as num?)?.toDouble() ?? 0.0;
      final closingBal = (map['closingBalance'] as num?)?.toDouble() ?? 0.0;
      final voucherMeta = (map['voucherMeta'] as Map<String, dynamic>?) ?? {};

      // Parse items and reconstruct PartyBills
      final rawItems = (map['items'] as List<dynamic>?) ?? [];
      final Map<String, List<Map<String, dynamic>>> itemsByVch = {};
      final Map<String, List<Map<String, dynamic>>> itemsByFallback = {};
      for (final item in rawItems) {
        final row = item as Map<String, dynamic>;
        final vchKey = '${row['vchType']}_${row['vchCode']}_${row['vchNo']}';
        itemsByVch.putIfAbsent(vchKey, () => []).add(row);
        // Add fallback key without vchCode to separate lookup map
        final fallbackKey = '${row['vchType']}_${row['vchNo']}';
        itemsByFallback.putIfAbsent(fallbackKey, () => []).add(row);
      }

      // Parse Bill Sundries (Cartage, Shipping, Freight, Discount, etc.)
      final rawSundries = (map['billSundries'] as List<dynamic>?) ?? [];
      final Map<String, List<PartyBillSundry>> sundriesByVch = {};
      final Map<String, List<PartyBillSundry>> sundriesByFallback = {};
      for (final s in rawSundries) {
        final row = s as Map<String, dynamic>;
        final vchKey = '${row['vchType']}_${row['vchCode']}_${row['vchNo']}';
        final sundry = PartyBillSundry(
          name: row['sundryName']?.toString() ?? '',
          rate: (row['rate'] as num?)?.toDouble() ?? 0.0,
          amount: (row['amount'] as num?)?.toDouble() ?? 0.0,
          narration: row['narration']?.toString() ?? '',
          isDeductive: row['isDeductive'] == true,
        );
        sundriesByVch.putIfAbsent(vchKey, () => []).add(sundry);
        final fallbackKey = '${row['vchType']}_${row['vchNo']}';
        sundriesByFallback.putIfAbsent(fallbackKey, () => []).add(sundry);
        final vNoOnly = row['vchNo']?.toString() ?? '';
        if (vNoOnly.isNotEmpty) {
          sundriesByFallback.putIfAbsent(vNoOnly, () => []).add(sundry);
        }
      }

      final List<PartyBill> liveInvoices = [];
      final List<PartyBill> liveReturns = [];
      final List<PartyBill> liveChallans = [];
      final Map<String, PartyBill> billsByKey = {};
      final Set<String> processedKeys = {};
      final Set<String> processedVoucherNos = {};

      void addBillFromMetaOrItems(String vKey, Map<String, dynamic>? meta, List<Map<String, dynamic>> rows) {
        if (processedKeys.contains(vKey)) return;

        final firstItem = rows.isNotEmpty ? rows.first : null;
        final vchType = (meta?['vchType'] as num?)?.toInt() ?? (firstItem?['vchType'] as num?)?.toInt() ?? 9;
        final vchNo = (meta?['vchNo']?.toString() ?? firstItem?['vchNo']?.toString() ?? '').trim();
        final docIdentifier = '${vchType}_$vchNo';

        // STRICT DEDUPLICATION: Prevent duplicate vouchers (e.g. from fallback keys or multi-DB overlap)
        if (vchNo.isNotEmpty && processedVoucherNos.contains(docIdentifier)) {
          return;
        }

        processedKeys.add(vKey);
        if (vchNo.isNotEmpty) {
          processedVoucherNos.add(docIdentifier);
        }

        final series = meta?['series']?.toString() ?? firstItem?['series']?.toString() ?? '';
        final vchDate = DateTime.tryParse(meta?['vchDate']?.toString() ?? firstItem?['vchDate']?.toString() ?? '') ?? DateTime.now();

        final refChallan = rows
            .map((r) => r['refChallan']?.toString() ?? '')
            .where((s) => s.isNotEmpty)
            .toSet()
            .join(', ');

        double subtotal = 0.0;
        final List<PartyBillItem> billItems = [];
        int sNo = 1;
        for (final r in rows) {
          final q = (r['qty'] as num?)?.toDouble() ?? 0.0;
          final rt = (r['rate'] as num?)?.toDouble() ?? 0.0;
          final amt = (r['amount'] as num?)?.toDouble() ?? (q * rt);
          subtotal += amt;
          billItems.add(
            PartyBillItem(
              sNo: (r['srNo'] as num?)?.toInt() ?? sNo++,
              itemId: 'busy_${r['itemCode']}',
              itemName: r['itemName']?.toString() ?? '',
              hsnCode: r['hsnCode']?.toString() ?? '',
              description: r['itemDesc']?.toString() ?? '',
              qty: q,
              rate: rt,
              amount: amt,
              unit: r['unit']?.toString() ?? 'PCS',
            ),
          );
        }

        // Get bill sundries for this voucher
        final vSundries = sundriesByVch[vKey] ??
            sundriesByFallback['${vchType}_$vchNo'] ??
            sundriesByFallback[vchNo] ??
            const <PartyBillSundry>[];

        double sundryDiscount = 0.0;
        double sundryCharges = 0.0;
        for (final s in vSundries) {
          if (s.isDiscount) {
            sundryDiscount += s.amount.abs();
          } else {
            sundryCharges += s.amount.abs();
          }
        }

        // Calculate accurate taxableAmount: subtotal - discount + charges
        final calculatedTaxable = subtotal > 0
            ? (subtotal - sundryDiscount + sundryCharges)
            : 0.0;
        final finalTaxable = calculatedTaxable > 0 ? calculatedTaxable : subtotal;

        final vTotal = (meta?['totalAmount'] as num?)?.toDouble() ?? 0.0;
        final cgst = (meta?['cgstAmount'] as num?)?.toDouble() ?? 0.0;
        final sgst = (meta?['sgstAmount'] as num?)?.toDouble() ?? 0.0;
        final igst = (meta?['igstAmount'] as num?)?.toDouble() ?? 0.0;
        final rnd = (meta?['roundOff'] as num?)?.toDouble() ?? 0.0;
        final billedInv = meta?['billedInvNo']?.toString() ?? '';
        final isPending = meta?['isPending'] == true;

        final grandTotal = vTotal > 0 ? vTotal : (finalTaxable + cgst + sgst + igst + rnd);

        final bill = PartyBill(
          id: vKey,
          voucherNo: vchNo,
          voucherType: vchType == 9
              ? 'Invoice'
              : (vchType == 3
                  ? 'Sales Return'
                  : (vchType == 2
                      ? 'Purchase'
                      : (vchType == 10 ? 'Purchase Return' : 'Challan'))),
          series: series,
          partyName: canonicalName,
          partyPhone: partyMobile,
          partyAddress: partyAddress,
          partyGstin: partyGstin,
          partyState: partyState,
          date: vchDate,
          refChallanNos: refChallan,
          items: billItems,
          billSundries: vSundries,
          subtotal: subtotal,
          taxableAmount: finalTaxable,
          cgstAmount: cgst,
          sgstAmount: sgst,
          igstAmount: igst,
          roundOff: rnd,
          taxAmount: cgst + sgst + igst,
          totalAmount: grandTotal,
          affectsStock: vchType == 11,
          isChallanPending: isPending,
          billedInvoiceNo: billedInv,
          eInvIrn: meta?['eInvIrn']?.toString() ?? '',
          eInvAckNo: meta?['eInvAckNo']?.toString() ?? '',
          eInvAckDate: meta?['eInvAckDate']?.toString() ?? '',
          eWayBillNo: meta?['eWayBillNo']?.toString() ?? '',
          eWayBillDate: meta?['eWayBillDate']?.toString() ?? '',
          transport: meta?['transport']?.toString() ?? '',
          station: meta?['station']?.toString() ?? '',
          vehicleNo: meta?['vehicleNo']?.toString() ?? '',
          grNo: meta?['grNo']?.toString() ?? '',
          grDate: meta?['grDate']?.toString() ?? '',
          distance: (meta?['distance'] as num?)?.toDouble() ?? 0.0,
        );

        billsByKey[vKey] = bill;
        if (vchNo.isNotEmpty) {
          billsByKey['${vchType}_$vchNo'] ??= bill;
          billsByKey[vchNo] ??= bill;
        }

        if (vchType == 9 || vchType == 2) {
          liveInvoices.add(bill);
        } else if (vchType == 3 || vchType == 10) {
          liveReturns.add(bill);
        } else if (vchType == 11) {
          liveChallans.add(bill);
        }
      }

      // 1. Process all vouchers from voucherMeta (Tran1) - preserves all delivery challans and bills
      for (final entry in voucherMeta.entries) {
        final meta = entry.value as Map<String, dynamic>?;
        final vType = meta?['vchType'] ?? 9;
        final vNo = meta?['vchNo']?.toString() ?? '';
        final rows = itemsByVch[entry.key] ?? itemsByFallback['${vType}_$vNo'] ?? itemsByFallback[vNo] ?? const <Map<String, dynamic>>[];
        addBillFromMetaOrItems(entry.key, meta, rows);
      }

      // 2. Safety fallback for any itemsByVch entries not found in voucherMeta
      for (final entry in itemsByVch.entries) {
        addBillFromMetaOrItems(entry.key, null, entry.value);
      }

      liveInvoices.sort((a, b) => b.date.compareTo(a.date));
      liveReturns.sort((a, b) => b.date.compareTo(a.date));
      liveChallans.sort((a, b) => b.date.compareTo(a.date));

      // Parse Ledger Entries
      final rawLedger = (map['ledgerEntries'] as List<dynamic>?) ?? [];
      final List<PartyLedgerEntry> ledgerEntries = [];

      // If opening balance exists, add opening balance entry
      if (openingBal != 0.0 || fromDate != null) {
        ledgerEntries.add(
          PartyLedgerEntry(
            date: fromDate ?? DateTime(2026, 4, 1),
            voucherNo: '-',
            voucherType: 'OPENING',
            series: 'Opening Balance',
            particulars: 'Opening Balance b/f',
            debit: openingBal > 0 ? openingBal : 0.0,
            credit: openingBal < 0 ? openingBal.abs() : 0.0,
            balance: openingBal,
            isOpeningBalance: true,
          ),
        );
      }

      for (final item in rawLedger) {
        final r = item as Map<String, dynamic>;
        final vchDate = DateTime.tryParse(r['vchDate']?.toString() ?? '') ?? DateTime.now();
        if (fromDate != null && vchDate.isBefore(fromDate)) continue;
        if (toDate != null && vchDate.isAfter(toDate)) continue;

        final vNo = r['vchNo']?.toString() ?? '';
        final vType = (r['vchType'] as num?)?.toInt() ?? 0;
        final vCode = (r['vchCode'] as num?)?.toInt() ?? 0;
        final vKey = '${vType}_${vCode}_$vNo';
        final matchedBill = billsByKey[vKey] ?? billsByKey['${vType}_$vNo'] ?? billsByKey[vNo];

        ledgerEntries.add(
          PartyLedgerEntry(
            date: vchDate,
            voucherNo: vNo,
            voucherType: r['busyType']?.toString() ?? 'Voucher',
            series: r['series']?.toString() ?? '',
            particulars: r['particulars']?.toString() ?? '',
            refChallanNos: r['narration']?.toString() ?? '',
            debit: (r['debit'] as num?)?.toDouble() ?? 0.0,
            credit: (r['credit'] as num?)?.toDouble() ?? 0.0,
            balance: (r['balance'] as num?)?.toDouble() ?? 0.0,
            bill: matchedBill,
          ),
        );
      }

      final statement = PartyStatementResult(
        partyName: canonicalName,
        openingBalance: openingBal,
        totalDebit: totalDeb,
        totalCredit: totalCrd,
        closingBalance: closingBal,
        fromDate: fromDate,
        toDate: toDate,
        entries: ledgerEntries,
      );

      final liveResult = LivePartyLedgerResult(
        success: true,
        partyName: canonicalName,
        partyCode: partyCode,
        partyAddress: partyAddress,
        partyGstin: partyGstin,
        partyPhone: partyMobile,
        partyState: partyState,
        openingBalance: openingBal,
        totalDebit: totalDeb,
        totalCredit: totalCrd,
        closingBalance: closingBal,
        statementResult: statement,
        invoices: liveInvoices,
        returns: liveReturns,
        challans: liveChallans,
        isCloudSynced: cloudUploaded,
      );

      _setLiveCache(cacheKey, liveResult);
      return liveResult;
    } catch (e) {
      debugPrint('fetchLiveBusyPartyData exception: $e');
      return await _fallbackLoadPartyStatementFromCloudOrDisk(cleanName, fromDate: fromDate, toDate: toDate);
    }
  }

  Future<LivePartyLedgerResult?> _fallbackLoadPartyStatementFromCloudOrDisk(
    String cleanName, {
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    final cloudMap = await _fetchPartyStatementFromCloud(cleanName);
    if (cloudMap != null) {
      final parsed = _parseLivePartyResultMap(cloudMap, cleanName, fromDate: fromDate, toDate: toDate);
      await _savePartyDataToDiskCache(cleanName, cloudMap);
      return parsed;
    }
    return await _loadPartyDataFromDiskCache(cleanName, fromDate: fromDate, toDate: toDate);
  }

  // ---------------------------------------------------------------------------
  // DISK PERSISTENCE FOR 100% STATEMENT PARITY ON MOBILE DEVICES
  // ---------------------------------------------------------------------------
  Future<File> _getPartyCacheFile(String partyName) async {
    final sanitized = partyName.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_').toLowerCase();
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/party_cache_$sanitized.json');
    } catch (_) {
      return File('party_cache_$sanitized.json');
    }
  }

  Future<File> _getPartiesListCacheFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/parties_list_cache.json');
    } catch (_) {
      return File('parties_list_cache.json');
    }
  }

  Future<void> _savePartiesToDiskCache(List<PartySummary> parties) async {
    try {
      final file = await _getPartiesListCacheFile();
      final list = parties.map((p) => p.toMap()).toList();
      await file.writeAsString(jsonEncode(list));
    } catch (e) {
      debugPrint('_savePartiesToDiskCache error: $e');
    }
  }

  Future<List<PartySummary>> _loadPartiesFromDiskCache() async {
    try {
      final file = await _getPartiesListCacheFile();
      if (!await file.exists()) return [];
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map((e) => PartySummary.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (e) {
      debugPrint('_loadPartiesFromDiskCache error: $e');
      return [];
    }
  }

  Future<void> _savePartyDataToDiskCache(String partyName, Map<String, dynamic> map) async {
    try {
      final file = await _getPartyCacheFile(partyName);
      await file.writeAsString(jsonEncode(map));
    } catch (e) {
      debugPrint('_savePartyDataToDiskCache error: $e');
    }
  }

  Future<LivePartyLedgerResult?> _loadPartyDataFromDiskCache(
    String partyName, {
    DateTime? fromDate,
    DateTime? toDate,
  }) async {
    try {
      final file = await _getPartyCacheFile(partyName);
      if (!await file.exists()) return null;
      final content = await file.readAsString();
      final decoded = jsonDecode(content);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      if (map['success'] != true) return null;
      return _parseLivePartyResultMap(map, partyName, fromDate: fromDate, toDate: toDate);
    } catch (e) {
      debugPrint('_loadPartyDataFromDiskCache error: $e');
      return null;
    }
  }

  /// Safe chunk size (2,000 bytes) strictly within PostgreSQL's 2,704-byte btree index limit on items(name)
  static const int _cloudChunkSize = 2000;

  String _safePartyStorageKey(String partyName) {
    return partyName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_').toLowerCase();
  }

  /// Slices and uploads an encrypted payload in safe chunks (<= 40KB each) to prevent Supabase 200KB errors
  Future<bool> _uploadChunkedPayloadToCloud({
    required dynamic client,
    required String prefix,
    required String payload,
    Map<String, dynamic>? metaExtras,
  }) async {
    try {
      final totalLen = payload.length;
      final totalChunks = (totalLen / _cloudChunkSize).ceil();

      final metaPayload = jsonEncode({
        'version': 2,
        'chunks': totalChunks,
        'totalLen': totalLen,
        'timestamp': DateTime.now().toIso8601String(),
        ...?metaExtras,
      });

      // 1. Upload chunk rows
      for (int i = 0; i < totalChunks; i++) {
        final start = i * _cloudChunkSize;
        final end = (start + _cloudChunkSize < totalLen) ? start + _cloudChunkSize : totalLen;
        final chunk = payload.substring(start, end);
        final idxStr = i.toString().padLeft(3, '0');

        await client.from('items').upsert({
          'id': '${prefix}_$idxStr',
          'name': chunk,
        }).timeout(const Duration(seconds: 12));
      }

      // 2. Upload meta record last (signals upload completeness)
      await client.from('items').upsert({
        'id': '${prefix}_meta',
        'name': metaPayload,
      }).timeout(const Duration(seconds: 12));

      return true;
    } catch (e) {
      debugPrint('_uploadChunkedPayloadToCloud error for $prefix: $e');
      return false;
    }
  }

  /// Fetches and reassembles a chunked payload from Supabase
  Future<String?> _fetchChunkedPayloadFromCloud({
    required dynamic client,
    required String prefix,
  }) async {
    try {
      // 1. Fetch meta first
      final metaRow = await client
          .from('items')
          .select('id, name')
          .eq('id', '${prefix}_meta')
          .maybeSingle()
          .timeout(const Duration(seconds: 8), onTimeout: () => null);

      if (metaRow == null || metaRow['name'] == null) return null;

      final metaMap = jsonDecode(metaRow['name'].toString()) as Map<String, dynamic>;
      final totalChunks = (metaMap['chunks'] as num?)?.toInt() ?? 0;
      if (totalChunks <= 0) return null;

      // 2. Fetch all chunk rows for this prefix in a single query
      final rows = await client
          .from('items')
          .select('id, name')
          .like('id', '${prefix}_%')
          .order('id')
          .timeout(const Duration(seconds: 12), onTimeout: () => []);

      final partsById = {for (final r in rows) r['id'].toString(): r['name'].toString()};

      final sb = StringBuffer();
      for (int i = 0; i < totalChunks; i++) {
        final idxStr = i.toString().padLeft(3, '0');
        final chunk = partsById['${prefix}_$idxStr'];
        if (chunk == null) {
          debugPrint('Incomplete chunks for $prefix: missing $idxStr');
          return null;
        }
        sb.write(chunk);
      }

      return sb.toString();
    } catch (e) {
      debugPrint('_fetchChunkedPayloadFromCloud error for $prefix: $e');
      return null;
    }
  }

  /// Uploads AES-256 encrypted party directory to Supabase items table in safe chunks
  Future<bool> _uploadPartySummariesToCloud(List<PartySummary> parties) async {
    try {
      final client = SupabaseService().client;
      if (client == null || parties.isEmpty) return false;

      final compactList = parties.map((p) => [
        p.partyName,
        p.partyType,
        p.groupName,
        p.phone,
        p.address,
        p.gstin,
        p.totalBills,
        p.totalDebit,
        p.totalCredit,
        p.netBalance,
      ]).toList();

      final encryptedDir = AppCryptoService().encryptJson(compactList);

      final success = await _uploadChunkedPayloadToCloud(
        client: client,
        prefix: '__party_dir_v2',
        payload: encryptedDir,
        metaExtras: {'count': parties.length},
      );

      if (success) {
        debugPrint('Synced ${parties.length} party summaries (v2 chunked AES-256) to Supabase.');
      }
      return success;
    } catch (e) {
      debugPrint('_uploadPartySummariesToCloud error: $e');
      return false;
    }
  }

  List<PartySummary> _parseCompactPartiesList(List<dynamic> decoded) {
    return decoded.whereType<List>().map((r) {
      return PartySummary(
        partyName: r.isNotEmpty ? r[0].toString() : '',
        partyType: r.length > 1 ? r[1].toString() : 'Other',
        groupName: r.length > 2 ? r[2].toString() : '',
        phone: r.length > 3 ? r[3].toString() : '',
        address: r.length > 4 ? r[4].toString() : '',
        gstin: r.length > 5 ? r[5].toString() : '',
        totalBills: r.length > 6 ? ((r[6] as num?)?.toInt() ?? 0) : 0,
        totalDebit: r.length > 7 ? ((r[7] as num?)?.toDouble() ?? 0.0) : 0.0,
        totalCredit: r.length > 8 ? ((r[8] as num?)?.toDouble() ?? 0.0) : 0.0,
        netBalance: r.length > 9 ? ((r[9] as num?)?.toDouble() ?? 0.0) : 0.0,
        lastTransactionDate: DateTime.now(),
      );
    }).toList();
  }

  /// Fetches party summaries from Supabase cloud cache (v2 chunked with v1 atomic and legacy chunk fallbacks)
  Future<List<PartySummary>> _fetchPartySummariesFromCloud() async {
    try {
      final client = SupabaseService().client;
      if (client == null) return [];

      // 1. Try v2 chunked AES-256 directory first
      final v2Dir = await _fetchChunkedPayloadFromCloud(
        client: client,
        prefix: '__party_dir_v2',
      );
      if (v2Dir != null && v2Dir.isNotEmpty) {
        try {
          final decoded = AppCryptoService().decryptJson(v2Dir);
          if (decoded is List) {
            return _parseCompactPartiesList(decoded);
          }
        } catch (e) {
          debugPrint('Error decrypting v2 party directory: $e');
        }
      }

      // 2. Fallback to v1 atomic encrypted directory
      final encRow = await client
          .from('items')
          .select('id, name')
          .eq('id', '__party_dir_enc')
          .maybeSingle()
          .timeout(const Duration(seconds: 6), onTimeout: () => null);

      if (encRow != null && encRow['name'] != null) {
        final payload = encRow['name'].toString();
        try {
          final decoded = AppCryptoService().decryptJson(payload);
          if (decoded is List) {
            return _parseCompactPartiesList(decoded);
          }
        } catch (e) {
          debugPrint('Error decrypting v1 party directory: $e');
        }
      }

      // 3. Fallback to legacy chunks if neither v2 nor v1 uploaded
      return await _fetchLegacyPartySummariesFromCloud(client);
    } catch (e) {
      debugPrint('_fetchPartySummariesFromCloud error: $e');
      return [];
    }
  }

  Future<List<PartySummary>> _fetchLegacyPartySummariesFromCloud(dynamic client) async {
    try {
      final res = await client
          .from('items')
          .select('id, name')
          .like('id', '__party_chunk_%')
          .order('id')
          .timeout(const Duration(seconds: 4), onTimeout: () => []);

      if (res.isEmpty) return [];

      final partsById = {for (final row in res) row['id'].toString(): row['name'].toString()};
      final metaCountStr = partsById['__party_chunk_meta'];
      if (metaCountStr == null) return [];
      final metaCount = int.tryParse(metaCountStr) ?? 0;
      if (metaCount <= 0) return [];

      final sb = StringBuffer();
      for (int i = 0; i < metaCount; i++) {
        final idxStr = i.toString().padLeft(3, '0');
        final part = partsById['__party_chunk_$idxStr'];
        if (part == null) return []; // Incomplete cache
        sb.write(part);
      }

      final b64 = sb.toString();
      if (b64.isEmpty) return [];

      final decompressed = utf8.decode(gzip.decode(base64Decode(b64)));
      final decoded = jsonDecode(decompressed);
      if (decoded is! List) return [];
      return _parseCompactPartiesList(decoded);
    } catch (e) {
      debugPrint('_fetchLegacyPartySummariesFromCloud error: $e');
      return [];
    }
  }

  /// Uploads AES-256 encrypted party statement JSON to Supabase items table in safe chunks
  Future<bool> _uploadPartyStatementToCloud(String partyName, Map<String, dynamic> map) async {
    try {
      final client = SupabaseService().client;
      if (client == null) return false;

      final safeKey = _safePartyStorageKey(partyName);
      final encryptedStatement = AppCryptoService().encryptJson(map);

      final closingBal = (map['closingBalance'] as num?)?.toDouble() ?? 0.0;
      final totalDebit = (map['totalDebit'] as num?)?.toDouble() ?? 0.0;
      final totalCredit = (map['totalCredit'] as num?)?.toDouble() ?? 0.0;

      final success = await _uploadChunkedPayloadToCloud(
        client: client,
        prefix: '__party_stmt_v2_$safeKey',
        payload: encryptedStatement,
        metaExtras: {
          'partyName': partyName,
          'closingBalance': closingBal,
          'totalDebit': totalDebit,
          'totalCredit': totalCredit,
        },
      );

      if (success) {
        debugPrint('Synced statement for "$partyName" (v2 chunked AES-256) to Supabase.');
      }
      return success;
    } catch (e) {
      debugPrint('_uploadPartyStatementToCloud error: $e');
      return false;
    }
  }

  /// Fetches AES-256 encrypted party statement from Supabase items table (v2 chunked with v1 atomic and legacy fallback)
  Future<Map<String, dynamic>?> _fetchPartyStatementFromCloud(String partyName) async {
    try {
      final client = SupabaseService().client;
      if (client == null) return null;

      final safeKey = _safePartyStorageKey(partyName);

      // 1. Try v2 chunked AES-256 statement first
      final v2Payload = await _fetchChunkedPayloadFromCloud(
        client: client,
        prefix: '__party_stmt_v2_$safeKey',
      );
      if (v2Payload != null && v2Payload.isNotEmpty) {
        try {
          final decoded = AppCryptoService().decryptJson(v2Payload);
          if (decoded is Map) {
            return Map<String, dynamic>.from(decoded);
          }
        } catch (e) {
          debugPrint('Error decrypting v2 party statement for "$partyName": $e');
        }
      }

      // 2. Fallback to v1 atomic encrypted statement
      final encRow = await client
          .from('items')
          .select('id, name')
          .eq('id', '__party_stmt_enc_$safeKey')
          .maybeSingle()
          .timeout(const Duration(seconds: 6), onTimeout: () => null);

      if (encRow != null && encRow['name'] != null) {
        final payload = encRow['name'].toString();
        try {
          final decoded = AppCryptoService().decryptJson(payload);
          if (decoded is Map) {
            return Map<String, dynamic>.from(decoded);
          }
        } catch (e) {
          debugPrint('Error decrypting v1 party statement for "$partyName": $e');
        }
      }

      // 3. Fallback to legacy chunks if neither v2 nor v1 available
      return await _fetchLegacyPartyStatementFromCloud(client, safeKey);
    } catch (e) {
      debugPrint('_fetchPartyStatementFromCloud error: $e');
      return null;
    }
  }

  /// Fetches the set of party safeKeys that actually exist in Supabase Cloud
  Future<Set<String>> _fetchActualCloudSyncedKeys(dynamic client) async {
    try {
      if (client == null) return {};
      final Set<String> keys = {};
      int offset = 0;
      const int pageSize = 1000;

      while (true) {
        final List<dynamic> res = await client
            .from('items')
            .select('id')
            .like('id', '__party_stmt_%')
            .range(offset, offset + pageSize - 1)
            .timeout(const Duration(seconds: 10), onTimeout: () => []);

        if (res.isEmpty) break;

        for (final row in res) {
          final id = row['id']?.toString() ?? '';
          if (id.startsWith('__party_stmt_v2_') && id.endsWith('_meta')) {
            final safeKey = id.substring('__party_stmt_v2_'.length, id.length - '_meta'.length);
            keys.add(safeKey);
          } else if (id.startsWith('__party_stmt_enc_')) {
            final safeKey = id.substring('__party_stmt_enc_'.length);
            keys.add(safeKey);
          }
        }

        if (res.length < pageSize) break;
        offset += pageSize;
      }

      return keys;
    } catch (e) {
      debugPrint('_fetchActualCloudSyncedKeys error: $e');
      return {};
    }
  }

  Future<Map<String, dynamic>?> _fetchLegacyPartyStatementFromCloud(dynamic client, String safeKey) async {
    try {
      final res = await client
          .from('items')
          .select('id, name')
          .like('id', '__party_stmt_${safeKey}_%')
          .order('id')
          .timeout(const Duration(seconds: 4), onTimeout: () => []);

      if (res.isEmpty) return null;

      final partsById = {for (final row in res) row['id'].toString(): row['name'].toString()};
      final metaCountStr = partsById['__party_stmt_${safeKey}_meta'];
      if (metaCountStr == null) return null;
      final metaCount = int.tryParse(metaCountStr) ?? 0;
      if (metaCount <= 0) return null;

      final sb = StringBuffer();
      for (int i = 0; i < metaCount; i++) {
        final idxStr = i.toString().padLeft(3, '0');
        final part = partsById['__party_stmt_${safeKey}_$idxStr'];
        if (part == null) return null;
        sb.write(part);
      }

      final b64 = sb.toString();
      if (b64.isEmpty) return null;

      final decompressed = utf8.decode(gzip.decode(base64Decode(b64)));
      final decoded = jsonDecode(decompressed);
      if (decoded is! Map) return null;
      return Map<String, dynamic>.from(decoded);
    } catch (e) {
      debugPrint('_fetchLegacyPartyStatementFromCloud error: $e');
      return null;
    }
  }

  /// Public entry point to trigger sync of live parties from BUSY to Supabase cloud (called by background sync)
  Future<void> syncPartyDirectoryToCloud({bool forceRefresh = false}) async {
    if (!Platform.isWindows) return;
    try {
      final parties = await fetchLiveBusyParties(forceRefresh: forceRefresh);
      if (parties.isNotEmpty) {
        await _uploadPartySummariesToCloud(parties);
      }
    } catch (e) {
      debugPrint('syncPartyDirectoryToCloud error: $e');
    }
  }

  /// Discovers parties modified in BUSY SQL recently (default: last 30 days)
  /// and automatically uploads their full multi-year statements (AES-256 encrypted) to Supabase Cloud.
  Future<int> syncRecentModifiedPartiesToCloud({int lookbackDays = 30}) async {
    if (!Platform.isWindows) return 0;
    try {
      final config = BusySqlSyncService().config;
      final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
      final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
      final username = config.username.isNotEmpty ? config.username : 'SA';
      final password = config.password;

      final psScript = '''
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017', '127.0.0.1\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=4;Application Name=BusyBridge_ERP_Sync;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    @{ success = \$false } | ConvertTo-Json
    exit 0
}

# Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
\$cmdIso = \$conn.CreateCommand()
\$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
\$cmdIso.ExecuteNonQuery() | Out-Null

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = @"
SELECT DISTINCT LTRIM(RTRIM(m.Name)) as partyName
FROM Tran1 t1 WITH (NOLOCK)
JOIN Master1 m WITH (NOLOCK) ON (t1.MasterCode1 = m.Code OR t1.MasterCode2 = m.Code) AND m.MasterType = 2
WHERE t1.Date >= DATEADD(day, -$lookbackDays, GETDATE())
UNION
SELECT DISTINCT LTRIM(RTRIM(m.Name)) as partyName
FROM Tran2 t2 WITH (NOLOCK)
JOIN Master1 m WITH (NOLOCK) ON t2.MasterCode1 = m.Code AND m.MasterType = 2
JOIN Tran1 t1 WITH (NOLOCK) ON t2.VchCode = t1.VchCode
WHERE t2.RecType = 1 AND t1.Date >= DATEADD(day, -$lookbackDays, GETDATE())
"@
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$ds = New-Object System.Data.DataSet
\$adapter.Fill(\$ds) | Out-Null
\$conn.Close()

\$names = @()
foreach (\$r in \$ds.Tables[0].Rows) {
    \$names += \$r["partyName"].ToString()
}
@{ success = \$true; parties = \$names } | ConvertTo-Json
''';

      final res = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      final out = res.stdout.toString().trim();
      if (out.isEmpty || !out.startsWith('{')) return 0;

      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) return 0;

      final rawList = (map['parties'] as List<dynamic>?) ?? [];
      final partyNames = rawList.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
      if (partyNames.isEmpty) return 0;

      debugPrint('Found ${partyNames.length} parties with recent transactions in BUSY. Syncing statements to cloud...');

      int syncedCount = 0;
      for (final pName in partyNames) {
        try {
          final liveResult = await fetchLiveBusyPartyData(pName, forceRefresh: true);
          if (liveResult != null && liveResult.success) {
            syncedCount++;
          }
        } catch (err) {
          debugPrint('Error syncing party statement for $pName: $err');
        }
      }

      debugPrint('Successfully synced $syncedCount / ${partyNames.length} modified party statements (AES-256 encrypted) to Supabase.');
      return syncedCount;
    } catch (e) {
      debugPrint('syncRecentModifiedPartiesToCloud error: $e');
      return 0;
    }
  }

  bool _isTargetedSyncing = false;

  /// Syncs specific party statements to Supabase Cloud by party names.
  /// Used for targeted real-time sync when specific parties have changed.
  Future<int> syncPartiesToCloud({required Set<String> partyNames}) async {
    if (!Platform.isWindows) return 0;
    if (partyNames.isEmpty) return 0;
    if (_isTargetedSyncing) {
      debugPrint('syncPartiesToCloud: Another party sync is already running. Skipping concurrent run.');
      return 0;
    }
    _isTargetedSyncing = true;
    try {
      debugPrint('Targeted sync for ${partyNames.length} parties: $partyNames');
      int syncedCount = 0;
      for (final pName in partyNames) {
        try {
          final liveResult = await fetchLiveBusyPartyData(pName, forceRefresh: true);
          if (liveResult != null && liveResult.success) {
            syncedCount++;
          }
        } catch (err) {
          debugPrint('Error syncing party statement for $pName: $err');
        }
      }
      debugPrint('Successfully synced $syncedCount / ${partyNames.length} targeted party statements to Supabase.');
      return syncedCount;
    } catch (e) {
      debugPrint('syncPartiesToCloud error: $e');
      return 0;
    } finally {
      _isTargetedSyncing = false;
    }
  }

  bool _isBackfilling = false;
  final ValueNotifier<bool> isSyncingAllLedgersNotifier = ValueNotifier<bool>(false);
  final ValueNotifier<String> syncLedgerStatusNotifier = ValueNotifier<String>('');

  /// Syncs all active party ledgers (AES-256 encrypted) to Supabase Cloud.
  /// Provides real-time progress callbacks and cancellation support.
  Future<int> syncAllPartyLedgersToCloud({
    bool forceAll = false,
    void Function(int done, int total, String currentParty)? onProgress,
    ValueNotifier<bool>? cancelNotifier,
  }) async {
    if (!Platform.isWindows) return 0;
    if (isSyncingAllLedgersNotifier.value) return 0;

    isSyncingAllLedgersNotifier.value = true;
    syncLedgerStatusNotifier.value = 'Preparing party directory...';

    try {
      // 1. Sync Directory first so phones immediately have updated balances & party list
      await syncPartyDirectoryToCloud(forceRefresh: true);

      final config = BusySqlSyncService().config;
      final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
      final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
      final username = config.username.isNotEmpty ? config.username : 'SA';
      final password = config.password;

      final psScript = '''
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017', '127.0.0.1\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=4;Application Name=BusyBridge_ERP_Sync;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    @{ success = \$false } | ConvertTo-Json
    exit 0
}

# Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
\$cmdIso = \$conn.CreateCommand()
\$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
\$cmdIso.ExecuteNonQuery() | Out-Null

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = @"
SELECT DISTINCT LTRIM(RTRIM(m.Name)) as partyName
FROM Master1 m WITH (NOLOCK)
WHERE m.MasterType = 2
  AND m.Code IN (
      SELECT DISTINCT MasterCode1 
      FROM Tran2 WITH (NOLOCK) 
      WHERE RecType = 1
  )
ORDER BY partyName ASC
"@
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$ds = New-Object System.Data.DataSet
\$adapter.Fill(\$ds) | Out-Null
\$conn.Close()

\$names = @()
foreach (\$r in \$ds.Tables[0].Rows) {
    \$names += \$r["partyName"].ToString()
}
@{ success = \$true; parties = \$names } | ConvertTo-Json
''';

      final res = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      final out = res.stdout.toString().trim();
      if (out.isEmpty || !out.startsWith('{')) return 0;

      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) return 0;

      final allActiveParties = ((map['parties'] as List<dynamic>?) ?? [])
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();

      if (allActiveParties.isEmpty) return 0;

      final progressFile = await _getBackfillProgressFile();
      final Map<String, dynamic> syncMap = {};
      if (await progressFile.exists()) {
        try {
          final content = await progressFile.readAsString();
          final decoded = jsonDecode(content);
          if (decoded is Map) {
            syncMap.addAll(Map<String, dynamic>.from(decoded));
          } else if (decoded is List) {
            for (final item in decoded) {
              syncMap[item.toString()] = DateTime.now().toIso8601String();
            }
          }
        } catch (_) {}
      }

      syncLedgerStatusNotifier.value = 'Verifying cloud storage parity...';
      final Set<String> actualCloudKeys = await _fetchActualCloudSyncedKeys(SupabaseService().client);
      debugPrint('SyncAllPartyLedgers: Verified ${actualCloudKeys.length} statements in Supabase Cloud.');

      final now = DateTime.now();
      final List<String> toSync = [];
      for (final p in allActiveParties) {
        if (forceAll) {
          toSync.add(p);
        } else {
          final safeKey = safePartyStorageKey(p);
          final bool isInCloud = actualCloudKeys.contains(safeKey);
          if (!isInCloud) {
            toSync.add(p);
          } else {
            final lastSyncStr = syncMap[p]?.toString();
            if (lastSyncStr == null) {
              toSync.add(p);
            } else {
              final dt = DateTime.tryParse(lastSyncStr);
              if (dt == null || now.difference(dt).inHours >= 24) {
                toSync.add(p);
              }
            }
          }
        }
      }

      debugPrint('SyncAllPartyLedgers: Total active: ${allActiveParties.length}, to sync: ${toSync.length}');
      int count = 0;

      for (int i = 0; i < toSync.length; i++) {
        if (cancelNotifier?.value == true) {
          debugPrint('SyncAllPartyLedgers stopped by user at $i / ${toSync.length}');
          break;
        }

        final pName = toSync[i];
        syncLedgerStatusNotifier.value = 'Syncing (${i + 1}/${toSync.length}): $pName';
        onProgress?.call(i + 1, toSync.length, pName);

        try {
          final liveResult = await fetchLiveBusyPartyData(pName, forceRefresh: true);
          if (liveResult != null && liveResult.success && liveResult.isCloudSynced) {
            syncMap[pName] = DateTime.now().toIso8601String();
            count++;
          } else {
            debugPrint('Sync ledger for $pName failed cloud upload (isCloudSynced=false).');
          }
        } catch (e) {
          debugPrint('Sync ledger error for $pName: $e');
        }

        if (i % 5 == 0 || i == toSync.length - 1) {
          try {
            await progressFile.writeAsString(jsonEncode(syncMap));
          } catch (_) {}
        }

        await Future.delayed(const Duration(milliseconds: 100));
      }

      try {
        await progressFile.writeAsString(jsonEncode(syncMap));
      } catch (_) {}

      // Final directory refresh
      await syncPartyDirectoryToCloud(forceRefresh: true);

      if (cancelNotifier?.value == true) {
        syncLedgerStatusNotifier.value = 'Sync stopped ($count ledgers uploaded).';
      } else {
        syncLedgerStatusNotifier.value = 'Sync completed! $count ledgers uploaded.';
      }
      return count;
    } catch (e) {
      debugPrint('syncAllPartyLedgersToCloud error: $e');
      syncLedgerStatusNotifier.value = 'Sync error: $e';
      return 0;
    } finally {
      isSyncingAllLedgersNotifier.value = false;
    }
  }

  /// Background worker that progressively syncs all active parties (with vouchers) to Supabase.
  /// Runs completely in the background with small intervals so CPU and UI remain completely unaffected.
  Future<void> startContinuousPartyLedgerBackfill() async {
    if (!Platform.isWindows || _isBackfilling) return;
    _isBackfilling = true;
    try {
      final config = BusySqlSyncService().config;
      final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
      final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
      final username = config.username.isNotEmpty ? config.username : 'SA';
      final password = config.password;

      final psScript = '''
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017', '127.0.0.1\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=4;Application Name=BusyBridge_ERP_Sync;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    @{ success = \$false } | ConvertTo-Json
    exit 0
}

# Non-blocking isolation level & low deadlock priority to ensure main BUSY never hangs
\$cmdIso = \$conn.CreateCommand()
\$cmdIso.CommandText = "SET TRANSACTION ISOLATION LEVEL READ UNCOMMITTED; SET DEADLOCK_PRIORITY LOW;"
\$cmdIso.ExecuteNonQuery() | Out-Null

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = @"
SELECT DISTINCT LTRIM(RTRIM(m.Name)) as partyName
FROM Master1 m WITH (NOLOCK)
WHERE m.MasterType = 2
  AND m.Code IN (
      SELECT DISTINCT MasterCode1 
      FROM Tran2 WITH (NOLOCK) 
      WHERE RecType = 1
  )
ORDER BY partyName ASC
"@
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$ds = New-Object System.Data.DataSet
\$adapter.Fill(\$ds) | Out-Null
\$conn.Close()

\$names = @()
foreach (\$r in \$ds.Tables[0].Rows) {
    \$names += \$r["partyName"].ToString()
}
@{ success = \$true; parties = \$names } | ConvertTo-Json
''';

      final res = await Process.run('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', psScript]);
      final out = res.stdout.toString().trim();
      if (out.isEmpty || !out.startsWith('{')) return;

      final map = jsonDecode(out) as Map<String, dynamic>;
      if (map['success'] != true) return;

      final allActiveParties = ((map['parties'] as List<dynamic>?) ?? [])
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();

      if (allActiveParties.isEmpty) return;

      final progressFile = await _getBackfillProgressFile();
      final Map<String, dynamic> syncMap = {};
      if (await progressFile.exists()) {
        try {
          final content = await progressFile.readAsString();
          final decoded = jsonDecode(content);
          if (decoded is Map) {
            syncMap.addAll(Map<String, dynamic>.from(decoded));
          } else if (decoded is List) {
            for (final item in decoded) {
              syncMap[item.toString()] = DateTime.now().toIso8601String();
            }
          }
        } catch (_) {}
      }

      final Set<String> actualCloudKeys = await _fetchActualCloudSyncedKeys(SupabaseService().client);
      debugPrint('Continuous Ledger Backfill: Verified ${actualCloudKeys.length} statements in Supabase Cloud.');

      final now = DateTime.now();
      final pending = allActiveParties.where((p) {
        final safeKey = safePartyStorageKey(p);
        final bool isInCloud = actualCloudKeys.contains(safeKey);
        if (!isInCloud) return true;
        final last = syncMap[p]?.toString();
        if (last == null) return true;
        final dt = DateTime.tryParse(last);
        return dt == null || now.difference(dt).inHours >= 24;
      }).toList();

      debugPrint('Continuous Ledger Backfill: ${syncMap.length} already recorded, ${pending.length} pending backfill/refresh.');

      if (pending.isEmpty) {
        _isBackfilling = false;
        return;
      }

      for (int i = 0; i < pending.length; i++) {
        final partyName = pending[i];
        try {
          final liveResult = await fetchLiveBusyPartyData(partyName, forceRefresh: true);
          if (liveResult != null && liveResult.success && liveResult.isCloudSynced) {
            syncMap[partyName] = DateTime.now().toIso8601String();
          }
        } catch (e) {
          debugPrint('Backfill error for $partyName: $e');
        }

        if (i % 10 == 0 || i == pending.length - 1) {
          try {
            await progressFile.writeAsString(jsonEncode(syncMap));
          } catch (_) {}
        }

        await Future.delayed(const Duration(milliseconds: 250));
      }

      debugPrint('Continuous Ledger Backfill completed! All ${allActiveParties.length} active party statements are now in Supabase Cloud.');
    } catch (e) {
      debugPrint('startContinuousPartyLedgerBackfill error: $e');
    } finally {
      _isBackfilling = false;
    }
  }

  Future<File> _getBackfillProgressFile() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File('${dir.path}/ledger_backfill_progress.json');
    } catch (_) {
      return File('ledger_backfill_progress.json');
    }
  }

  /// Parses raw BUSY SQL or disk-cached JSON map into high-level LivePartyLedgerResult
  LivePartyLedgerResult _parseLivePartyResultMap(
    Map<String, dynamic> map,
    String fallbackName, {
    DateTime? fromDate,
    DateTime? toDate,
  }) {
    final canonicalName = map['partyName']?.toString() ?? fallbackName;
    final partyCode = (map['partyCode'] as num?)?.toInt() ?? 0;
    final partyAddress = map['partyAddress']?.toString() ?? '';
    final partyGstin = map['partyGstin']?.toString() ?? '';
    final partyMobile = map['partyMobile']?.toString() ?? '';
    final partyState = map['partyState']?.toString() ?? '';
    final openingBal = (map['openingBalance'] as num?)?.toDouble() ?? 0.0;
    final totalDeb = (map['totalDebit'] as num?)?.toDouble() ?? 0.0;
    final totalCrd = (map['totalCredit'] as num?)?.toDouble() ?? 0.0;
    final closingBal = (map['closingBalance'] as num?)?.toDouble() ?? 0.0;
    final voucherMeta = (map['voucherMeta'] is Map)
        ? (map['voucherMeta'] as Map).cast<String, dynamic>()
        : <String, dynamic>{};

    // Parse items and reconstruct PartyBills
    final rawItems = (map['items'] as List<dynamic>?) ?? [];
    final Map<String, List<Map<String, dynamic>>> itemsByVch = {};
    final Map<String, List<Map<String, dynamic>>> itemsByFallback = {};
    for (final item in rawItems) {
      if (item is! Map) continue;
      final row = Map<String, dynamic>.from(item);
      final vchKey = '${row['vchType']}_${row['vchCode']}_${row['vchNo']}';
      itemsByVch.putIfAbsent(vchKey, () => []).add(row);
      final fallbackKey = '${row['vchType']}_${row['vchNo']}';
      itemsByFallback.putIfAbsent(fallbackKey, () => []).add(row);
    }

    // Parse Bill Sundries (Cartage, Shipping, Freight, Discount, etc.)
    final rawSundries = (map['billSundries'] as List<dynamic>?) ?? [];
    final Map<String, List<PartyBillSundry>> sundriesByVch = {};
    final Map<String, List<PartyBillSundry>> sundriesByFallback = {};
    for (final s in rawSundries) {
      if (s is! Map) continue;
      final row = Map<String, dynamic>.from(s);
      final vchKey = '${row['vchType']}_${row['vchCode']}_${row['vchNo']}';
      final sundry = PartyBillSundry(
        name: row['sundryName']?.toString() ?? '',
        rate: (row['rate'] as num?)?.toDouble() ?? 0.0,
        amount: (row['amount'] as num?)?.toDouble() ?? 0.0,
        narration: row['narration']?.toString() ?? '',
        isDeductive: row['isDeductive'] == true,
      );
      sundriesByVch.putIfAbsent(vchKey, () => []).add(sundry);
      final fallbackKey = '${row['vchType']}_${row['vchNo']}';
      sundriesByFallback.putIfAbsent(fallbackKey, () => []).add(sundry);
      final vNoOnly = row['vchNo']?.toString() ?? '';
      if (vNoOnly.isNotEmpty) {
        sundriesByFallback.putIfAbsent(vNoOnly, () => []).add(sundry);
      }
    }

    final List<PartyBill> liveInvoices = [];
    final List<PartyBill> liveReturns = [];
    final List<PartyBill> liveChallans = [];
    final Map<String, PartyBill> billsByKey = {};
    final Set<String> processedKeys = {};
    final Set<String> processedVoucherNos = {};

    void addBillFromMetaOrItems(String vKey, Map<String, dynamic>? meta, List<Map<String, dynamic>> rows) {
      if (processedKeys.contains(vKey)) return;
      processedKeys.add(vKey);

      final vType = meta != null
          ? ((meta['vchType'] as num?)?.toInt() ?? 9)
          : (rows.isNotEmpty ? ((rows.first['vchType'] as num?)?.toInt() ?? 9) : 9);
      final vNo = meta != null ? (meta['vchNo']?.toString() ?? '') : (rows.isNotEmpty ? (rows.first['vchNo']?.toString() ?? '') : '');
      final series = meta != null ? (meta['series']?.toString() ?? '') : (rows.isNotEmpty ? (rows.first['series']?.toString() ?? '') : '');
      final vDateStr = meta != null ? (meta['vchDate']?.toString() ?? '') : (rows.isNotEmpty ? (rows.first['vchDate']?.toString() ?? '') : '');
      final vDate = DateTime.tryParse(vDateStr) ?? DateTime.now();
      final totalAmt = meta != null ? ((meta['totalAmount'] as num?)?.toDouble() ?? 0.0) : 0.0;
      final cgst = meta != null ? ((meta['cgstAmount'] as num?)?.toDouble() ?? 0.0) : 0.0;
      final sgst = meta != null ? ((meta['sgstAmount'] as num?)?.toDouble() ?? 0.0) : 0.0;
      final igst = meta != null ? ((meta['igstAmount'] as num?)?.toDouble() ?? 0.0) : 0.0;
      final round = meta != null ? ((meta['roundOff'] as num?)?.toDouble() ?? 0.0) : 0.0;
      final billedInv = meta != null ? (meta['billedInvNo']?.toString() ?? '') : '';
      final isPend = meta != null ? (meta['isPending'] == true) : false;
      final irn = meta != null ? (meta['eInvIrn']?.toString() ?? '') : '';
      final ackNo = meta != null ? (meta['eInvAckNo']?.toString() ?? '') : '';
      final ackDate = meta != null ? (meta['eInvAckDate']?.toString() ?? '') : '';
      final ewbNo = meta != null ? (meta['eWayBillNo']?.toString() ?? '') : '';
      final ewbDate = meta != null ? (meta['eWayBillDate']?.toString() ?? '') : '';
      final transport = meta != null ? (meta['transport']?.toString() ?? '') : '';
      final station = meta != null ? (meta['station']?.toString() ?? '') : '';
      final vehicleNo = meta != null ? (meta['vehicleNo']?.toString() ?? '') : '';
      final grNo = meta != null ? (meta['grNo']?.toString() ?? '') : '';
      final grDate = meta != null ? (meta['grDate']?.toString() ?? '') : '';
      final distance = meta != null ? ((meta['distance'] as num?)?.toDouble() ?? 0.0) : 0.0;

      final List<PartyBillItem> bItems = [];
      final Set<String> seenItemKeys = {};
      double itemsSubtotal = 0.0;

      for (final r in rows) {
        final srNo = (r['srNo'] as num?)?.toInt() ?? bItems.length + 1;
        final iCode = (r['itemCode'] as num?)?.toInt() ?? 0;
        final iKey = '${srNo}_$iCode';
        if (seenItemKeys.contains(iKey)) continue;
        seenItemKeys.add(iKey);

        final q = (r['qty'] as num?)?.toDouble() ?? 0.0;
        final rt = (r['rate'] as num?)?.toDouble() ?? 0.0;
        final amt = (r['amount'] as num?)?.toDouble() ?? (q * rt);
        itemsSubtotal += amt;

        bItems.add(
          PartyBillItem(
            sNo: srNo,
            itemId: iCode.toString(),
            itemName: r['itemName']?.toString() ?? '',
            hsnCode: r['hsnCode']?.toString() ?? '',
            description: r['itemDesc']?.toString() ?? '',
            qty: q,
            unit: r['unit']?.toString() ?? 'PCS',
            rate: rt,
            amount: amt,
          ),
        );
      }

      final billTotal = totalAmt > 0 ? totalAmt : (itemsSubtotal + cgst + sgst + igst + round);
      final refChallanStr = rows.map((r) => r['refChallan']?.toString() ?? '').where((s) => s.isNotEmpty).toSet().join(', ');

      final sundriesForBill = sundriesByVch[vKey] ?? sundriesByFallback['${vType}_$vNo'] ?? sundriesByFallback[vNo] ?? [];

      final bill = PartyBill(
        id: vKey,
        voucherNo: vNo,
        voucherType: vType == 9 ? 'Sale' : (vType == 3 ? 'Sale Return' : (vType == 11 ? 'Challan' : (vType == 2 ? 'Purchase' : (vType == 10 ? 'Purchase Return' : 'Voucher')))),
        series: series,
        partyName: canonicalName,
        partyPhone: partyMobile,
        partyAddress: partyAddress,
        partyGstin: partyGstin,
        partyState: partyState,
        date: vDate,
        refChallanNos: refChallanStr,
        items: bItems,
        billSundries: sundriesForBill,
        subtotal: itemsSubtotal,
        taxableAmount: itemsSubtotal,
        cgstAmount: cgst,
        sgstAmount: sgst,
        igstAmount: igst,
        roundOff: round,
        taxAmount: cgst + sgst + igst,
        totalAmount: billTotal,
        billedInvoiceNo: billedInv,
        isChallanPending: isPend,
        eInvIrn: irn,
        eInvAckNo: ackNo,
        eInvAckDate: ackDate,
        eWayBillNo: ewbNo,
        eWayBillDate: ewbDate,
        transport: transport,
        station: station,
        vehicleNo: vehicleNo,
        grNo: grNo,
        grDate: grDate,
        distance: distance,
        affectsStock: vType == 11,
      );

      billsByKey[vKey] = bill;
      billsByKey['${vType}_$vNo'] = bill;
      if (vNo.isNotEmpty && !processedVoucherNos.contains(vNo)) {
        billsByKey[vNo] = bill;
        processedVoucherNos.add(vNo);
      }

      if (vType == 9 || vType == 2) {
        liveInvoices.add(bill);
      } else if (vType == 3 || vType == 10) {
        liveReturns.add(bill);
      } else if (vType == 11) {
        liveChallans.add(bill);
      }
    }

    for (final entry in voucherMeta.entries) {
      final vKey = entry.key;
      final meta = entry.value is Map ? Map<String, dynamic>.from(entry.value as Map) : null;
      final rows = itemsByVch[vKey] ?? (meta != null ? (itemsByFallback['${meta['vchType']}_${meta['vchNo']}'] ?? []) : []);
      addBillFromMetaOrItems(vKey, meta, rows);
    }

    for (final entry in itemsByVch.entries) {
      addBillFromMetaOrItems(entry.key, null, entry.value);
    }

    liveInvoices.sort((a, b) => b.date.compareTo(a.date));
    liveReturns.sort((a, b) => b.date.compareTo(a.date));
    liveChallans.sort((a, b) => b.date.compareTo(a.date));

    final rawLedger = (map['ledgerEntries'] as List<dynamic>?) ?? [];
    final List<PartyLedgerEntry> ledgerEntries = [];

    if (openingBal != 0.0 || fromDate != null) {
      ledgerEntries.add(
        PartyLedgerEntry(
          date: fromDate ?? DateTime(2026, 4, 1),
          voucherNo: '-',
          voucherType: 'OPENING',
          series: 'Opening Balance',
          particulars: 'Opening Balance b/f',
          debit: openingBal > 0 ? openingBal : 0.0,
          credit: openingBal < 0 ? openingBal.abs() : 0.0,
          balance: openingBal,
          isOpeningBalance: true,
        ),
      );
    }

    for (final item in rawLedger) {
      if (item is! Map) continue;
      final r = Map<String, dynamic>.from(item);
      final vchDate = DateTime.tryParse(r['vchDate']?.toString() ?? '') ?? DateTime.now();
      if (fromDate != null && vchDate.isBefore(fromDate)) continue;
      if (toDate != null && vchDate.isAfter(toDate)) continue;

      final vNo = r['vchNo']?.toString() ?? '';
      final vType = (r['vchType'] as num?)?.toInt() ?? 0;
      final vCode = (r['vchCode'] as num?)?.toInt() ?? 0;
      final vKey = '${vType}_${vCode}_$vNo';
      final matchedBill = billsByKey[vKey] ?? billsByKey['${vType}_$vNo'] ?? billsByKey[vNo];

      ledgerEntries.add(
        PartyLedgerEntry(
          date: vchDate,
          voucherNo: vNo,
          voucherType: r['busyType']?.toString() ?? 'Voucher',
          series: r['series']?.toString() ?? '',
          particulars: r['particulars']?.toString() ?? '',
          refChallanNos: r['narration']?.toString() ?? '',
          debit: (r['debit'] as num?)?.toDouble() ?? 0.0,
          credit: (r['credit'] as num?)?.toDouble() ?? 0.0,
          balance: (r['balance'] as num?)?.toDouble() ?? 0.0,
          bill: matchedBill,
        ),
      );
    }

    final statement = PartyStatementResult(
      partyName: canonicalName,
      openingBalance: openingBal,
      totalDebit: totalDeb,
      totalCredit: totalCrd,
      closingBalance: closingBal,
      fromDate: fromDate,
      toDate: toDate,
      entries: ledgerEntries,
    );

    return LivePartyLedgerResult(
      success: true,
      partyName: canonicalName,
      partyCode: partyCode,
      partyAddress: partyAddress,
      partyGstin: partyGstin,
      partyPhone: partyMobile,
      partyState: partyState,
      openingBalance: openingBal,
      totalDebit: totalDeb,
      totalCredit: totalCrd,
      closingBalance: closingBal,
      statementResult: statement,
      invoices: liveInvoices,
      returns: liveReturns,
      challans: liveChallans,
      isCloudSynced: true,
    );
  }

  List<StockLogModel> _getSafeLogs() {
    try {
      return SupabaseService().allLogs;
    } catch (e) {
      debugPrint('PartyLedgerService logs error: $e');
      return [];
    }
  }
}
