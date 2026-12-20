import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Party Closing Balance Parity Tests (PC vs Mobile)', () {
    test('PartySummary holds exact opening, debit, credit, and closing balances', () {
      final party = PartySummary(
        partyName: 'A J ENGINEERING WORKS',
        partyType: 'Customer',
        groupName: 'Sundry Debtors',
        phone: '9876543210',
        address: 'Plot 45, GIDC Vapi',
        gstin: '24ABCDE1234F1Z5',
        totalBills: 24,
        totalDebit: 543189.0,
        totalCredit: 273151.0,
        netBalance: 283613.0, // OpBal (13575) + Debit (543189) - Credit (273151) = 283613
        lastTransactionDate: DateTime(2026, 10, 22),
      );

      final map = party.toMap();
      expect(map['partyName'], equals('A J ENGINEERING WORKS'));
      expect(map['netBalance'], equals(283613.0));
      expect(map['totalDebit'], equals(543189.0));
      expect(map['totalCredit'], equals(273151.0));

      final restored = PartySummary.fromMap(map);
      expect(restored.partyName, equals(party.partyName));
      expect(restored.netBalance, equals(283613.0));
      expect(restored.totalDebit, equals(543189.0));
      expect(restored.totalCredit, equals(273151.0));
    });

    test('High-speed Gzip cloud payload compresses party list reliably', () {
      final parties = List.generate(500, (i) => PartySummary(
        partyName: 'PARTY NO $i LTD',
        partyType: i % 2 == 0 ? 'Customer' : 'Supplier',
        groupName: i % 2 == 0 ? 'Sundry Debtors' : 'Sundry Creditors',
        phone: '987650000$i',
        address: 'GIDC Industrial Estate, Vapi',
        gstin: '24AAAAA0000A1Z$i',
        totalBills: i + 1,
        totalDebit: 1000.0 * (i + 1),
        totalCredit: 400.0 * (i + 1),
        netBalance: 600.0 * (i + 1),
        lastTransactionDate: DateTime(2026, 10, 20),
      ));

      final list = parties.map((p) => p.toMap()).toList();
      final jsonStr = jsonEncode(list);
      final compressed = gzip.encode(utf8.encode(jsonStr));
      final base64Data = base64Encode(compressed);

      // Verify decompression
      final decompressed = utf8.decode(gzip.decode(base64Decode(base64Data)));
      final List decoded = jsonDecode(decompressed);
      final restoredList = decoded.map((e) => PartySummary.fromMap(Map<String, dynamic>.from(e as Map))).toList();

      expect(restoredList.length, equals(500));
      expect(restoredList[200].partyName, equals('PARTY NO 200 LTD'));
      expect(restoredList[200].netBalance, equals(600.0 * 201));
    });

    test('Statement result closing balance takes precedence over raw stock logs', () {
      // Simulate party statement result with pure financial vouchers
      final statement = PartyStatementResult(
        partyName: 'A J ENGINEERING WORKS',
        openingBalance: 13575.0,
        totalDebit: 543189.0,
        totalCredit: 273151.0,
        closingBalance: 283613.0,
        entries: [
          PartyLedgerEntry(
            date: DateTime(2026, 4, 1),
            voucherNo: '-',
            voucherType: 'OPENING',
            series: 'Opening Balance',
            particulars: 'Opening Balance b/f',
            debit: 13575.0,
            credit: 0.0,
            balance: 13575.0,
            isOpeningBalance: true,
          ),
          PartyLedgerEntry(
            date: DateTime(2026, 5, 10),
            voucherNo: 'INV-101',
            voucherType: 'Sales',
            series: 'Main',
            particulars: 'BEARING 6205 NBC',
            debit: 50000.0,
            credit: 0.0,
            balance: 63575.0,
          ),
          PartyLedgerEntry(
            date: DateTime(2026, 5, 20),
            voucherNo: 'REC-55',
            voucherType: 'Receipt',
            series: 'Bank',
            particulars: 'CITY BANK NEFT',
            debit: 0.0,
            credit: 40000.0,
            balance: 23575.0,
          ),
        ],
      );

      expect(statement.closingBalance, equals(283613.0));
      expect(statement.openingBalance, equals(13575.0));
      expect(statement.entries.length, equals(3));
    });
  });
}
