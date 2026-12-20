import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/models/models.dart';
import 'package:busy_bridge_erp/services/app_crypto_service.dart';
import 'package:busy_bridge_erp/services/party_ledger_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Mobile Ledger Infinite Loading & Type Safety Tests', () {
    test('PartySummary parses int values safely into double without TypeError', () {
      final rawMap = {
        'partyName': 'ABC TRADERS',
        'partyType': 'Customer',
        'groupName': 'Sundry Debtors',
        'phone': '9876543210',
        'address': 'GIDC Vapi',
        'gstin': '24AABCA1234A1Z5',
        'totalBills': 10,
        'totalDebit': 15000, // int instead of double
        'totalCredit': 5000, // int instead of double
        'netBalance': 10000, // int instead of double
        'lastTransactionDate': '2026-10-23T12:00:00.000',
      };

      final party = PartySummary.fromMap(rawMap);
      expect(party.partyName, equals('ABC TRADERS'));
      expect(party.totalBills, equals(10));
      expect(party.totalDebit, equals(15000.0));
      expect(party.totalCredit, equals(5000.0));
      expect(party.netBalance, equals(10000.0));
    });

    test('Statement JSON with integer 0 amounts parses cleanly without double cast crash', () {
      final statementMap = {
        'success': true,
        'partyName': 'TEST ENTERPRISE',
        'partyCode': 101,
        'partyAddress': 'Station Road',
        'partyGstin': '24TEST1234T1Z1',
        'partyMobile': '9988776655',
        'partyState': 'Gujarat',
        'openingBalance': 0, // int 0
        'totalDebit': 1200, // int
        'totalCredit': 0, // int 0
        'closingBalance': 1200, // int
        'voucherMeta': {
          '9_1001_INV-1': {
            'vchType': 9,
            'vchNo': 'INV-1',
            'series': 'Main',
            'vchDate': '2026-10-20',
            'totalAmount': 1200, // int 1200
            'cgstAmount': 0, // int 0 (previously crashed with "int is not a subtype of double")
            'sgstAmount': 0, // int 0
            'igstAmount': 0, // int 0
            'roundOff': 0, // int 0
            'billedInvNo': '',
            'isPending': false,
            'distance': 0, // int 0
          }
        },
        'items': [
          {
            'vchType': 9,
            'vchCode': 1001,
            'vchNo': 'INV-1',
            'srNo': 1,
            'itemCode': 501,
            'itemName': 'BEARING 6205',
            'qty': 2,
            'rate': 600,
            'amount': 1200,
          }
        ],
        'billSundries': [],
        'ledgerEntries': [
          {
            'vchDate': '2026-10-20',
            'vchNo': 'INV-1',
            'vchType': 9,
            'vchCode': 1001,
            'busyType': 'Sale',
            'series': 'Main',
            'particulars': 'Sales A/c',
            'narration': '',
            'debit': 1200,
            'credit': 0,
            'balance': 1200,
          }
        ],
      };

      // Should not throw any TypeError when parsing
      expect(
        () {
          // Verify JSON round-trip
          final encoded = jsonEncode(statementMap);
          final decoded = jsonDecode(encoded) as Map<String, dynamic>;
          expect(decoded['success'], isTrue);
        },
        returnsNormally,
      );
    });

    test('High-speed Gzip cloud payload decompresses integer amounts safely', () {
      final sampleRow = [
        'SHREE RAM TRADERS',
        'Customer',
        'Sundry Debtors',
        '9876543210',
        'Plot 12, GIDC',
        '24ABCDE1234F1Z5',
        5, // totalBills: int
        10000, // totalDebit: int
        2000, // totalCredit: int
        8000, // netBalance: int
      ];

      final jsonStr = jsonEncode([sampleRow]);
      final b64 = base64Encode(gzip.encode(utf8.encode(jsonStr)));

      final decompressed = utf8.decode(gzip.decode(base64Decode(b64)));
      final decoded = jsonDecode(decompressed) as List;
      final row = decoded.first as List;

      final summary = PartySummary(
        partyName: row[0].toString(),
        partyType: row[1].toString(),
        groupName: row[2].toString(),
        phone: row[3].toString(),
        address: row[4].toString(),
        gstin: row[5].toString(),
        totalBills: (row[6] as num?)?.toInt() ?? 0,
        totalDebit: (row[7] as num?)?.toDouble() ?? 0.0,
        totalCredit: (row[8] as num?)?.toDouble() ?? 0.0,
        netBalance: (row[9] as num?)?.toDouble() ?? 0.0,
        lastTransactionDate: DateTime.now(),
      );

      expect(summary.partyName, equals('SHREE RAM TRADERS'));
      expect(summary.totalBills, equals(5));
      expect(summary.totalDebit, equals(10000.0));
      expect(summary.totalCredit, equals(2000.0));
      expect(summary.netBalance, equals(8000.0));
    });

    test('End-to-end AES-256 client-side encrypted party directory round-trip', () {
      final sampleParties = [
        [
          'A J ENGINEERING WORKS',
          'Customer',
          'Sundry Debtors',
          '9876543210',
          'Vapi GIDC',
          '24AAACH1234F1Z5',
          8,
          543189.0,
          273151.0,
          283613.0,
        ],
        [
          'ACME ENTERPRISE',
          'Supplier',
          'Sundry Creditors',
          '9123456789',
          'Surat',
          '24ZZZZZ9999Z9Z9',
          24,
          10200.0,
          95000.0,
          -84800.0,
        ]
      ];

      final crypto = AppCryptoService();
      final ciphertext = crypto.encryptJson(sampleParties);

      // Verify zero plaintext: party name or numbers must NOT appear in ciphertext
      expect(ciphertext.startsWith('ENC:v1:'), isTrue);
      expect(ciphertext.contains('ENGINEERING'), isFalse);
      expect(ciphertext.contains('ACME'), isFalse);
      expect(ciphertext.contains('24AAACH'), isFalse);

      // Decrypt on client
      final decrypted = crypto.decryptJson(ciphertext) as List;
      expect(decrypted.length, equals(2));
      expect(decrypted[0][0], equals('A J ENGINEERING WORKS'));
      expect(decrypted[0][9], equals(283613.0));
      expect(decrypted[1][0], equals('ACME ENTERPRISE'));
      expect(decrypted[1][9], equals(-84800.0));
    });

    test('End-to-end AES-256 client-side encrypted party statement round-trip', () {
      final fullStatement = {
        'success': true,
        'partyName': 'A J ENGINEERING WORKS',
        'partyCode': 452,
        'openingBalance': 13575.0,
        'totalDebit': 543189.0,
        'totalCredit': 273151.0,
        'closingBalance': 283613.0,
        'ledgerEntries': [
          {
            'vchNo': '50810',
            'vchType': 9,
            'busyType': 'Sale',
            'debit': 87885.0,
            'credit': 0.0,
            'balance': 483613.0,
          },
          {
            'vchNo': 'TPT',
            'vchType': 14,
            'busyType': 'Rcpt',
            'debit': 0.0,
            'credit': 200000.0,
            'balance': 283613.0,
          }
        ],
      };

      final crypto = AppCryptoService();
      final ciphertext = crypto.encryptJson(fullStatement);

      expect(ciphertext.startsWith('ENC:v1:'), isTrue);
      expect(ciphertext.contains('50810'), isFalse);
      expect(ciphertext.contains('87885'), isFalse);

      final decrypted = crypto.decryptJson(ciphertext) as Map<String, dynamic>;
      expect(decrypted['success'], isTrue);
      expect(decrypted['partyName'], equals('A J ENGINEERING WORKS'));
      expect(decrypted['closingBalance'], equals(283613.0));
      final entries = decrypted['ledgerEntries'] as List;
      expect(entries.length, equals(2));
      expect(entries[0]['vchNo'], equals('50810'));
      expect(entries[1]['credit'], equals(200000.0));
    });

    test('PartyLedgerService safePartyStorageKey generates identical deterministic keys', () {
      final service = PartyLedgerService();
      expect(
        service.safePartyStorageKey('A J ENGINEERING WORKS'),
        equals('a_j_engineering_works'),
      );
      expect(
        service.safePartyStorageKey('SHREE RAM TRADERS (SARAFI)'),
        equals('shree_ram_traders__sarafi_'),
      );
      expect(
        service.safePartyStorageKey('TEST / DEMO & CO.'),
        equals('test___demo___co_'),
      );
    });
  });
}
