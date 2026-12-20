import 'package:flutter_test/flutter_test.dart';
import 'package:busy_bridge_erp/services/gemini_config.dart';

void main() {
  group('GeminiConfig Unit Tests', () {
    test('Validates Google AI Studio Gemini API Key format', () {
      expect(GeminiConfig.isValidKeyFormat(''), isFalse);
      expect(GeminiConfig.isValidKeyFormat('abc12345'), isFalse);
      expect(GeminiConfig.isValidKeyFormat('AIzaSyShort'), isFalse);

      // Realistic 39-character Google AI Studio key format
      const validKey = 'AIzaSyDemoSampleKey1234567890abcdefghijk';
      expect(GeminiConfig.isValidKeyFormat(validKey), isTrue);
      expect(GeminiConfig.isValidKeyFormat('  $validKey  '), isTrue);
    });

    test('Rejects invalid empty or null-like key connection test without network call', () async {
      final res = await GeminiConfig.testConnection('');
      expect(res['success'], isFalse);
      expect(res['message'], contains('empty'));
    });
  });
}

