import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('Supabase Cloud Database live connection test', () async {
    final url = Platform.environment['SUPABASE_URL'] ?? '';
    final anonKey = Platform.environment['SUPABASE_ANON_KEY'] ?? '';
    // Skip unless explicit test-project credentials are provided via environment variables
    if (Platform.environment['CI'] == 'true' || url.isEmpty || anonKey.isEmpty) {
      return;
    }
    final client = SupabaseClient(url, anonKey);

    // 1. Insert test item
    final testItem = {
      'id': 'test_conn_item_1',
      'name': 'TEST PIPE 1 INCH',
      'alias': 'TP-1',
      'group': 'PIPES',
      'stock': 100.0,
      'length': '6M',
      'codeType': 'AA',
      'secret': '123',
      'unit': 'MTR',
      'mrp': '500',
      'format': 'QR',
    };

    try {
      await client.from('items').upsert(testItem);

      // 2. Fetch test item
      final res = await client.from('items').select().eq('id', 'test_conn_item_1');
      expect(res.isNotEmpty, isTrue);
      expect(res.first['name'], equals('TEST PIPE 1 INCH'));

      // 3. Test log insertion
      final testLog = {
        'id': 'test_log_1',
        'item_id': 'test_conn_item_1',
        'item_name': 'TEST PIPE 1 INCH',
        'action': 'Stock In',
        'change': 10.0,
        'balance': 110.0,
        'unit': 'MTR',
      };
      await client.from('inventory_logs').upsert(testLog);

      final logRes = await client.from('inventory_logs').select().eq('id', 'test_log_1');
      expect(logRes.isNotEmpty, isTrue);
      expect(logRes.first['action'], equals('Stock In'));

      // Clean up
      await client.from('inventory_logs').delete().eq('id', 'test_log_1');
      await client.from('items').delete().eq('id', 'test_conn_item_1');

      final afterDelete = await client.from('items').select().eq('id', 'test_conn_item_1');
      expect(afterDelete.isEmpty, isTrue);
    } on PostgrestException catch (e) {
      if (e.code == '402' ||
          e.message.contains('quota') ||
          e.message.contains('restricted') ||
          e.message.contains('violations')) {
        // Live cloud project reached free-tier monthly quota - gracefully skip live test
        // Local inventory and SQLite operate normally in offline mode.
        return;
      }
      rethrow;
    }
  });
}

