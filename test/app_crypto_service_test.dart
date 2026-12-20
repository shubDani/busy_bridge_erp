import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/app_crypto_service.dart';

void main() {
  group('AppCryptoService AES-256 Client-Side Encryption Tests', () {
    final crypto = AppCryptoService();

    setUp(() {
      crypto.resetToDefault();
    });

    test('Encrypts and decrypts basic JSON map properly', () {
      final sampleData = {
        'partyName': 'ACME ENTERPRISE',
        'balance': 283613.00,
        'mobile': '9820012345',
        'isCustomer': true,
        'vouchers': [
          {'vchNo': '50810', 'amount': 87085.0, 'items': ['PIN BAR ARTOS']},
          {'vchNo': '50710', 'amount': 38754.0, 'items': ['BOTTOM WITH SINTHERED']},
        ]
      };

      final encrypted = crypto.encryptJson(sampleData);
      expect(encrypted, startsWith('ENC:v1:'));

      // Verify zero plaintext leaks in ciphertext
      expect(encrypted.contains('ACME ENTERPRISE'), isFalse);
      expect(encrypted.contains('283613'), isFalse);
      expect(encrypted.contains('PIN BAR'), isFalse);
      expect(encrypted.contains('9820012345'), isFalse);

      final decrypted = crypto.decryptJson(encrypted);
      expect(decrypted, equals(sampleData));
    });

    test('Produces different ciphertexts for identical plaintext due to random IV', () {
      const text = 'Sensitive financial statement for Demo Enterprise';
      final enc1 = crypto.encryptString(text);
      final enc2 = crypto.encryptString(text);

      expect(enc1, isNot(equals(enc2)));
      expect(crypto.decryptString(enc1), equals(text));
      expect(crypto.decryptString(enc2), equals(text));
    });

    test('Fails decryption when key is changed', () {
      final data = {'secret': 'Confidential Ledger Data 12345'};
      final enc = crypto.encryptJson(data);

      crypto.setPassphrase('WRONG_ENTERPRISE_KEY_XYZ');
      expect(() => crypto.decryptJson(enc), throwsA(isA<CryptoException>()));

      // Restoring key restores decryption
      crypto.resetToDefault();
      expect(crypto.decryptJson(enc), equals(data));
    });

    test('Corrupted ciphertext throws CryptoException', () {
      const corrupted = 'ENC:v1:YWJjZGVmZ2hpamtsbW5vcHFyc3R1dnd4eXoxMjM0NTY=';
      expect(() => crypto.decryptString(corrupted), throwsA(isA<CryptoException>()));
    });

    test('Seamlessly decrypts legacy unencrypted Gzip-Base64 strings', () {
      final map = {'legacyParty': 'OLD PARTY LTD', 'balance': 5000.0};
      final legacyB64 = base64Encode(gzip.encode(utf8.encode(jsonEncode(map))));

      // Should not start with ENC:v1:
      expect(legacyB64.startsWith('ENC:v1:'), isFalse);

      final decrypted = crypto.decryptJson(legacyB64);
      expect(decrypted['legacyParty'], equals('OLD PARTY LTD'));
      expect(decrypted['balance'], equals(5000.0));
    });

    test('High-performance compression ratio on large ledger statements', () {
      final largeStatement = {
        'party': 'ACME LARGE CUSTOMER CORP',
        'vouchers': List.generate(300, (i) => {
          'vchNo': 'VCH-${1000 + i}',
          'date': '2026-10-24',
          'amount': 15000.0 + i * 10,
          'type': i % 2 == 0 ? 'Sale' : 'Payment',
          'particulars': 'BEARING 6205 NBC PRECISION PIN BAR HARISH 72',
        }),
      };

      final rawJsonBytes = utf8.encode(jsonEncode(largeStatement)).length;
      final encrypted = crypto.encryptJson(largeStatement);
      final encryptedBytes = utf8.encode(encrypted).length;

      // Expect at least 70% compression ratio
      expect(encryptedBytes, lessThan(rawJsonBytes * 0.35));

      final decrypted = crypto.decryptJson(encrypted);
      expect(decrypted['party'], equals('ACME LARGE CUSTOMER CORP'));
      expect((decrypted['vouchers'] as List).length, equals(300));
    });
  });
}

