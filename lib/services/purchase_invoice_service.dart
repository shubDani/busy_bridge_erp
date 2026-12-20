import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'busy_sql_sync_service.dart';
import 'party_ledger_service.dart';
import '../models/party_ledger_model.dart';

/// Represents a Purchase Invoice header
class PurchaseInvoiceHeader {
  final int vchCode;
  final String vchNo;
  final String dbName;
  final DateTime date;
  final String partyName;
  final double totalAmount;
  final int itemCount;

  String get uniqueKey => '${dbName.isNotEmpty ? dbName : "default"}_$vchCode';

  const PurchaseInvoiceHeader({
    required this.vchCode,
    required this.vchNo,
    this.dbName = '',
    required this.date,
    required this.partyName,
    required this.totalAmount,
    this.itemCount = 0,
  });

  factory PurchaseInvoiceHeader.fromMap(Map<String, dynamic> map) {
    DateTime parsedDate;
    final rawDate = map['date'] ?? map['Date'];
    if (rawDate is String && rawDate.startsWith('/Date(')) {
      final ms = int.tryParse(rawDate.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
      parsedDate = DateTime.fromMillisecondsSinceEpoch(ms);
    } else if (rawDate is String) {
      parsedDate = DateTime.tryParse(rawDate) ?? DateTime.now();
    } else {
      parsedDate = DateTime.now();
    }

    final rawDb = (map['dbName'] ?? map['DbName'] ?? '').toString().trim();
    final rawVchNo = (map['vchNo'] ?? map['VchNo'] ?? '').toString().trim();
    final rawParty = (map['partyName'] ?? map['PartyName'] ?? 'Unknown').toString().trim();
    final rawTotal = ((map['totalAmount'] ?? map['TotalAmount'] ?? map['VchAmtBaseCur']) as num?)?.toDouble() ?? 0.0;
    final rawCount = ((map['itemCount'] ?? map['ItemCount']) as num?)?.toInt() ?? 0;
    final rawCode = ((map['vchCode'] ?? map['VchCode']) as num?)?.toInt() ?? 0;

    return PurchaseInvoiceHeader(
      vchCode: rawCode,
      vchNo: rawVchNo.isNotEmpty ? rawVchNo : '#$rawCode',
      dbName: rawDb,
      date: parsedDate,
      partyName: rawParty,
      totalAmount: rawTotal,
      itemCount: rawCount,
    );
  }
}

/// Represents an item extracted from a Purchase Invoice ready for labeling
class PurchaseInvoiceItem {
  final String dbName;
  final int vchCode;
  final String vchNo;
  final String partyName;
  final int srNo;
  final String itemCode;
  final String itemName;
  final String itemAlias;
  final double invoiceQty;
  final double rate; // Kept internal for reference only; NEVER printed on sticker
  final String unit;

  // Customization fields
  int stickerQty; // Defaults to 1 sticker per item
  String codeType; // 'QR Code' or 'Barcode'
  String secretCode; // Entered directly by user
  bool isSelected;

  String get uniqueKey => '${dbName}_${vchCode}_$srNo';

  PurchaseInvoiceItem({
    this.dbName = '',
    required this.vchCode,
    required this.vchNo,
    required this.partyName,
    required this.srNo,
    required this.itemCode,
    required this.itemName,
    this.itemAlias = '',
    required this.invoiceQty,
    required this.rate,
    required this.unit,
    this.stickerQty = 1,
    this.codeType = 'QR Code',
    this.secretCode = '',
    this.isSelected = true,
  });

  factory PurchaseInvoiceItem.fromMap(
    Map<String, dynamic> map, {
    String dbName = '',
    String vchNo = '',
    String partyName = '',
  }) {
    final rawDb = (map['dbName'] ?? map['DbName'] ?? dbName).toString().trim();
    final rawVch = (map['vchCode'] ?? map['VchCode'] as num?)?.toInt() ?? 0;
    final rawSr = (map['srNo'] ?? map['SrNo'] as num?)?.toInt() ?? 1;
    final rawCode = (map['itemCode'] ?? map['ItemCode'] ?? '').toString().trim();
    final rawName = (map['itemName'] ?? map['ItemName'] ?? '').toString().trim();
    final rawAlias = (map['itemAlias'] ?? map['ItemAlias'] ?? '').toString().trim();
    final rawQty = (map['qty'] ?? map['Qty'] as num?)?.toDouble() ?? 1.0;
    final rawRate = (map['rate'] ?? map['Rate'] as num?)?.toDouble() ?? 0.0;
    final rawUnit = (map['unit'] ?? map['Unit'] ?? 'PCS').toString().trim();

    return PurchaseInvoiceItem(
      dbName: rawDb,
      vchCode: rawVch,
      vchNo: vchNo,
      partyName: partyName,
      srNo: rawSr,
      itemCode: rawCode,
      itemName: rawName,
      itemAlias: rawAlias,
      invoiceQty: rawQty,
      rate: rawRate,
      unit: rawUnit.isNotEmpty ? rawUnit : 'PCS',
      stickerQty: 1, // Rule: default 1 sticker per item
      codeType: 'QR Code',
      secretCode: '',
      isSelected: true,
    );
  }
}

/// Service to query and load purchase invoices from BUSY SQL and Cloud Cache
class PurchaseInvoiceService {
  static final PurchaseInvoiceService _instance = PurchaseInvoiceService._internal();
  factory PurchaseInvoiceService() => _instance;
  PurchaseInvoiceService._internal();

  /// Searches purchase invoices by voucher number or supplier name
  Future<List<PurchaseInvoiceHeader>> searchPurchaseInvoices({
    String query = '',
    int limit = 100,
  }) async {
    final cleanQuery = query.trim();

    // 1. If running on Windows, try direct high-speed SQL query first
    if (Platform.isWindows) {
      try {
        final sqlResults = await _queryInvoicesSql(cleanQuery, limit: limit);
        if (sqlResults.isNotEmpty) {
          return sqlResults;
        }
      } catch (e) {
        debugPrint('Direct SQL purchase invoice search fallback: $e');
      }
    }

    // 2. Fallback: Search across cached bills in PartyLedgerService
    return _searchInvoicesFromCloudCache(cleanQuery, limit: limit);
  }

  /// Fetches items for the specified list of voucher codes
  Future<List<PurchaseInvoiceItem>> getInvoiceItems(
    List<PurchaseInvoiceHeader> selectedInvoices,
  ) async {
    if (selectedInvoices.isEmpty) return [];

    // 1. Try Windows SQL first
    if (Platform.isWindows) {
      try {
        final sqlItems = await _queryInvoiceItemsSql(selectedInvoices);
        if (sqlItems.isNotEmpty) {
          return sqlItems;
        }
      } catch (e) {
        debugPrint('Direct SQL purchase items query fallback: $e');
      }
    }

    // 2. Fallback: Extract from PartyLedgerService cached statements
    return _getInvoiceItemsFromCloudCache(selectedInvoices);
  }

  // =========================================================================
  // WINDOWS LOCAL SQL QUERIES
  // =========================================================================

  Future<List<PurchaseInvoiceHeader>> _queryInvoicesSql(
    String query, {
    int limit = 100,
  }) async {
    final config = BusySqlSyncService().config;
    final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
    final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
    final username = config.username.isNotEmpty ? config.username : 'SA';
    final password = config.password;

    final safeFilter = query.replaceAll("'", "''");
    final filterCondition = safeFilter.isNotEmpty
        ? "AND (t1.VchNo LIKE '%$safeFilter%' OR m1.Name LIKE '%$safeFilter%')"
        : '';
    final queryLimit = safeFilter.isNotEmpty ? 500 : limit;

    final psScript = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=3;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    Write-Output "[]"
    exit 0
}

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = "SELECT name FROM sys.databases WHERE name LIKE 'BusyComp0001_db120%' ORDER BY name DESC"
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$dbDt = New-Object System.Data.DataTable
try {
    \$adapter.Fill(\$dbDt) | Out-Null
} catch {}

\$dbList = @()
if (\$dbDt.Rows.Count -gt 0) {
    foreach (\$dRow in \$dbDt.Rows) { \$dbList += \$dRow["name"].ToString() }
}
if (\$dbList.Count -eq 0) {
    \$dbList = @('$database')
}

\$unionQueries = @()
foreach (\$db in \$dbList) {
    \$unionQueries += "SELECT TOP $queryLimit '\$db' as DbName, t1.VchCode, LTRIM(RTRIM(t1.VchNo)) as VchNo, t1.Date, ISNULL(m1.Name, 'Unknown') as PartyName, ISNULL(t1.VchAmtBaseCur, 0) as TotalAmount FROM \$db.dbo.Tran1 t1 WITH (NOLOCK) LEFT JOIN \$db.dbo.Master1 m1 WITH (NOLOCK) ON t1.MasterCode1 = m1.Code WHERE t1.VchType = 2 $filterCondition"
}
\$fullQuery = (\$unionQueries -join "`nUNION ALL`n") + "`nORDER BY Date DESC"

\$cmd.CommandText = \$fullQuery
\$dt = New-Object System.Data.DataTable
try {
    \$adapter.Fill(\$dt) | Out-Null
} catch {}
\$conn.Close()

if (\$dt.Rows.Count -eq 0) {
    Write-Output "[]"
    exit 0
}

\$list = New-Object System.Collections.ArrayList
\$seenCodes = @{}
foreach (\$row in \$dt.Rows) {
    \$db = \$row["DbName"].ToString()
    \$code = \$row["VchCode"]
    \$key = "\${\$db}_\${\$code}"
    if (\$seenCodes.ContainsKey(\$key)) { continue }
    \$seenCodes[\$key] = \$true

    \$item = [PSCustomObject]@{
        dbName = \$db
        vchCode = \$code
        vchNo = \$row["VchNo"].ToString().Trim()
        date = \$row["Date"].ToString("yyyy-MM-ddTHH:mm:ss")
        partyName = \$row["PartyName"].ToString().Trim()
        totalAmount = [Convert]::ToDouble(\$row["TotalAmount"])
    }
    \$list.Add(\$item) | Out-Null
    if (\$list.Count -ge $queryLimit) { break }
}

\$list | ConvertTo-Json -Compress
''';

    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', psScript],
      runInShell: false,
    );

    if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty) {
      return [];
    }

    final out = result.stdout.toString().trim();
    if (out == '[]' || out.isEmpty) return [];

    final dynamic parsed = jsonDecode(out);
    final List<dynamic> rows = parsed is List ? parsed : [parsed];

    return rows
        .map((r) => PurchaseInvoiceHeader.fromMap(Map<String, dynamic>.from(r)))
        .toList();
  }

  Future<List<PurchaseInvoiceItem>> _queryInvoiceItemsSql(
    List<PurchaseInvoiceHeader> selectedInvoices,
  ) async {
    final config = BusySqlSyncService().config;
    final server = config.server.isNotEmpty ? config.server : r'localhost\SQL2017';
    final database = config.database.isNotEmpty ? config.database : 'BusyComp0001_db1';
    final username = config.username.isNotEmpty ? config.username : 'SA';
    final password = config.password;

    final headerByKey = {for (final h in selectedInvoices) h.uniqueKey: h};

    // Group voucher codes by their specific database name
    final Map<String, List<int>> codesByDb = {};
    for (final inv in selectedInvoices) {
      final db = inv.dbName.isNotEmpty ? inv.dbName : database;
      codesByDb.putIfAbsent(db, () => []).add(inv.vchCode);
    }

    final dbQueryBlocks = <String>[];
    for (final entry in codesByDb.entries) {
      final db = entry.key;
      final codesCsv = entry.value.join(',');
      dbQueryBlocks.add(
        "SELECT '$db' as DbName, t2.VchCode, t2.SrNo, t2.MasterCode1 as ItemCode, ISNULL(i.Name, '') as ItemName, ISNULL(i.Alias, '') as ItemAlias, ABS(ISNULL(t2.D1, 0)) as Qty, ISNULL(t2.D2, 0) as Rate, ABS(ISNULL(t2.Value3, 0)) as Amount, ISNULL(u.Name, 'PCS') as Unit FROM $db.dbo.Tran2 t2 WITH (NOLOCK) JOIN $db.dbo.Master1 i WITH (NOLOCK) ON t2.MasterCode1 = i.Code AND i.MasterType = 6 LEFT JOIN $db.dbo.Master1 u WITH (NOLOCK) ON i.CM1 = u.Code WHERE t2.RecType = 2 AND t2.VchCode IN ($codesCsv)"
      );
    }
    final fullItemSql = '${dbQueryBlocks.join("\nUNION ALL\n")}\nORDER BY DbName, VchCode, SrNo';

    final psScript = '''
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Add-Type -AssemblyName System.Data
\$servers = @('$server', 'localhost\\SQL2017', '.\\SQL2017')
\$conn = \$null
foreach (\$srv in \$servers) {
    try {
        \$connStr = "Server=\$srv;Database=$database;User Id=$username;Password=$password;Encrypt=False;TrustServerCertificate=True;Connection Timeout=3;"
        \$conn = New-Object System.Data.SqlClient.SqlConnection(\$connStr)
        \$conn.Open()
        break
    } catch {
        \$conn = \$null
    }
}
if (\$conn -eq \$null -or \$conn.State -ne [System.Data.ConnectionState]::Open) {
    Write-Output "[]"
    exit 0
}

\$cmd = \$conn.CreateCommand()
\$cmd.CommandText = @"
$fullItemSql
"@
\$adapter = New-Object System.Data.SqlClient.SqlDataAdapter(\$cmd)
\$dt = New-Object System.Data.DataTable
try {
    \$adapter.Fill(\$dt) | Out-Null
} catch {}
\$conn.Close()

if (\$dt.Rows.Count -eq 0) {
    Write-Output "[]"
    exit 0
}

\$list = New-Object System.Collections.ArrayList
foreach (\$row in \$dt.Rows) {
    \$item = [PSCustomObject]@{
        dbName = \$row["DbName"].ToString().Trim()
        vchCode = \$row["VchCode"]
        srNo = \$row["SrNo"]
        itemCode = \$row["ItemCode"].ToString()
        itemName = \$row["ItemName"].ToString().Trim()
        itemAlias = \$row["ItemAlias"].ToString().Trim()
        qty = [Convert]::ToDouble(\$row["Qty"])
        rate = [Convert]::ToDouble(\$row["Rate"])
        amount = [Convert]::ToDouble(\$row["Amount"])
        unit = \$row["Unit"].ToString().Trim()
    }
    \$list.Add(\$item) | Out-Null
}

\$list | ConvertTo-Json -Compress
''';

    final result = await Process.run(
      'powershell',
      ['-NoProfile', '-NonInteractive', '-Command', psScript],
      runInShell: false,
    );

    if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty) {
      return [];
    }

    final out = result.stdout.toString().trim();
    if (out == '[]' || out.isEmpty) return [];

    final dynamic parsed = jsonDecode(out);
    final List<dynamic> rows = parsed is List ? parsed : [parsed];

    final List<PurchaseInvoiceItem> items = [];
    for (final r in rows) {
      final map = Map<String, dynamic>.from(r);
      final db = map['dbName']?.toString() ?? '';
      final vCode = (map['vchCode'] as num?)?.toInt() ?? 0;
      final headerKey = '${db.isNotEmpty ? db : "default"}_$vCode';
      final header = headerByKey[headerKey] ??
          headerByKey.values.firstWhere(
            (h) => h.vchCode == vCode,
            orElse: () => selectedInvoices.first,
          );
      items.add(
        PurchaseInvoiceItem.fromMap(
          map,
          dbName: db,
          vchNo: header.vchNo,
          partyName: header.partyName,
        ),
      );
    }
    return items;
  }

  // =========================================================================
  // CLOUD CACHE & FALLBACK RETRIEVAL
  // =========================================================================

  Future<List<PurchaseInvoiceHeader>> _searchInvoicesFromCloudCache(
    String query, {
    int limit = 100,
  }) async {
    try {
      final parties = await PartyLedgerService().fetchLiveBusyParties();
      final qLower = query.toLowerCase();

      // Find parties matching query
      final candidateParties = parties.where((p) {
        if (qLower.isEmpty) return true;
        return p.partyNameLower.contains(qLower) || p.groupNameLower.contains(qLower);
      }).take(10).toList();

      final List<PurchaseInvoiceHeader> headers = [];

      for (final p in candidateParties) {
        final liveData = await PartyLedgerService().fetchLiveBusyPartyData(p.partyName);
        if (liveData == null || !liveData.success) continue;

        for (final bill in liveData.invoices) {
          if (bill.voucherType.toLowerCase().contains('purchase')) {
            if (qLower.isNotEmpty &&
                !bill.voucherNo.toLowerCase().contains(qLower) &&
                !bill.partyName.toLowerCase().contains(qLower)) {
              continue;
            }
            final rawCode = int.tryParse(bill.id.replaceAll(RegExp(r'[^\d]'), '')) ?? 0;
            headers.add(
              PurchaseInvoiceHeader(
                vchCode: rawCode,
                vchNo: bill.voucherNo.isNotEmpty ? bill.voucherNo : bill.id,
                date: bill.date,
                partyName: bill.partyName,
                totalAmount: bill.totalAmount,
                itemCount: bill.items.length,
              ),
            );
            if (headers.length >= limit) break;
          }
        }
        if (headers.length >= limit) break;
      }
      return headers;
    } catch (e) {
      debugPrint('Cloud cache purchase search fallback failed: $e');
      return [];
    }
  }

  Future<List<PurchaseInvoiceItem>> _getInvoiceItemsFromCloudCache(
    List<PurchaseInvoiceHeader> selectedInvoices,
  ) async {
    final List<PurchaseInvoiceItem> items = [];
    for (final h in selectedInvoices) {
      try {
        final liveData = await PartyLedgerService().fetchLiveBusyPartyData(h.partyName);
        if (liveData == null || !liveData.success) continue;

        final matchingBill = liveData.invoices.firstWhere(
          (b) => b.voucherNo == h.vchNo || b.id.contains('${h.vchCode}'),
          orElse: () => PartyBill(
            id: '',
            voucherNo: '',
            voucherType: '',
            series: '',
            partyName: '',
            date: DateTime.now(),
            items: [],
            subtotal: 0.0,
            totalAmount: 0.0,
          ),
        );

        for (final bi in matchingBill.items) {
          items.add(
            PurchaseInvoiceItem(
              vchCode: h.vchCode,
              vchNo: h.vchNo,
              partyName: h.partyName,
              srNo: bi.sNo,
              itemCode: bi.itemId,
              itemName: bi.itemName,
              invoiceQty: bi.qty,
              rate: bi.rate,
              unit: bi.unit.isNotEmpty ? bi.unit : 'PCS',
              stickerQty: 1, // Rule: default 1 sticker per item
              codeType: 'QR Code',
              secretCode: '',
              isSelected: true,
            ),
          );
        }
      } catch (e) {
        debugPrint('Error loading cached items for bill ${h.vchNo}: $e');
      }
    }
    return items;
  }
}
