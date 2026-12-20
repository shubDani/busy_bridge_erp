import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../utils/app_storage_helper.dart';
import 'app_crypto_service.dart';

/// Cloud Supabase & AES-256 Vault configuration.
/// Supports BOTH compile-time `--dart-define` values AND runtime user setup
/// stored per device in `Documents/BusyBridgeERP/cloud_connection.json`.
class SupabaseConfig {
  static const String _configFileName = 'cloud_connection.json';
  static const String _envUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project-id.supabase.co',
  );
  static const String _envAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'your-supabase-anon-key',
  );
  static const String _envCryptoSeed = String.fromEnvironment(
    'LEDGER_CRYPTO_SEED',
    defaultValue: '',
  );

  static String _runtimeUrl = '';
  static String _runtimeAnonKey = '';
  static String _runtimeCryptoSeed = '';

  static String get url => _runtimeUrl.isNotEmpty ? _runtimeUrl : _envUrl;
  static String get anonKey => _runtimeAnonKey.isNotEmpty ? _runtimeAnonKey : _envAnonKey;
  static String get cryptoSeed => _runtimeCryptoSeed.isNotEmpty ? _runtimeCryptoSeed : _envCryptoSeed;

  static bool get isConfigured =>
      url.startsWith('https://') &&
      !url.contains('your-project-id') &&
      anonKey.isNotEmpty &&
      anonKey != 'your-supabase-anon-key';

  static bool get isSdkInitialized {
    try {
      Supabase.instance.client;
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Complete copy-paste SQL script for new users creating their own Supabase project.
  /// Idempotent and sets up tables, columns, Realtime, and per-user `auth.uid()` RLS isolation.
  static const String fullSetupSql = '''
-- BusyBridge ERP — Complete Supabase Cloud Setup SQL
-- Run once in Supabase Dashboard -> SQL Editor -> New Query

CREATE TABLE IF NOT EXISTS public.items (
  id text PRIMARY KEY,
  name text NOT NULL DEFAULT '',
  alias text NOT NULL DEFAULT '',
  "group" text NOT NULL DEFAULT '',
  stock numeric NOT NULL DEFAULT 0,
  length text NOT NULL DEFAULT '',
  "codeType" text NOT NULL DEFAULT 'AA',
  secret text NOT NULL DEFAULT '',
  unit text NOT NULL DEFAULT 'PCS',
  mrp text NOT NULL DEFAULT '',
  hsn_code text NOT NULL DEFAULT '',
  format text NOT NULL DEFAULT 'QR',
  packaging_parent_id text DEFAULT '',
  packaging_factor numeric DEFAULT 1,
  sale_price numeric DEFAULT 0,
  purchase_price numeric DEFAULT 0,
  owner_id uuid DEFAULT auth.uid(),
  updated_at timestamptz DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.inventory_logs (
  id text PRIMARY KEY,
  item_id text NOT NULL DEFAULT '',
  item_name text NOT NULL DEFAULT '',
  action text NOT NULL DEFAULT '',
  change numeric NOT NULL DEFAULT 0,
  balance numeric NOT NULL DEFAULT 0,
  unit text NOT NULL DEFAULT 'PCS',
  party_name text NOT NULL DEFAULT '',
  voucher_no text NOT NULL DEFAULT '',
  rate numeric DEFAULT 0,
  notes text NOT NULL DEFAULT '',
  owner_id uuid DEFAULT auth.uid(),
  timestamp timestamptz DEFAULT now()
);

ALTER TABLE public.items ADD COLUMN IF NOT EXISTS hsn_code text NOT NULL DEFAULT '';
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS packaging_parent_id text DEFAULT '';
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS packaging_factor numeric DEFAULT 1;
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS sale_price numeric DEFAULT 0;
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS purchase_price numeric DEFAULT 0;
ALTER TABLE public.items ADD COLUMN IF NOT EXISTS owner_id uuid DEFAULT auth.uid();

ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS unit text NOT NULL DEFAULT 'PCS';
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS party_name text NOT NULL DEFAULT '';
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS voucher_no text NOT NULL DEFAULT '';
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS rate numeric DEFAULT 0;
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS notes text NOT NULL DEFAULT '';
ALTER TABLE public.inventory_logs ADD COLUMN IF NOT EXISTS owner_id uuid DEFAULT auth.uid();

CREATE INDEX IF NOT EXISTS idx_items_name ON public.items (name);
CREATE INDEX IF NOT EXISTS idx_items_owner ON public.items (owner_id);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_item_id ON public.inventory_logs (item_id);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_owner ON public.inventory_logs (owner_id);
CREATE INDEX IF NOT EXISTS idx_inventory_logs_timestamp ON public.inventory_logs (timestamp DESC);

-- Enable Row Level Security so only authenticated User IDs can access their own data
ALTER TABLE public.items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.inventory_logs ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Owner access items" ON public.items;
CREATE POLICY "Owner access items" ON public.items
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() OR owner_id IS NULL)
  WITH CHECK (owner_id = auth.uid());

DROP POLICY IF EXISTS "Owner access logs" ON public.inventory_logs;
CREATE POLICY "Owner access logs" ON public.inventory_logs
  FOR ALL TO authenticated
  USING (owner_id = auth.uid() OR owner_id IS NULL)
  WITH CHECK (owner_id = auth.uid());

-- Enable Realtime WebSocket sync across Windows, Android, and iOS
DO \$\$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.items;
EXCEPTION WHEN duplicate_object THEN NULL;
END \$\$;

DO \$\$
BEGIN
  ALTER PUBLICATION supabase_realtime ADD TABLE public.inventory_logs;
EXCEPTION WHEN duplicate_object THEN NULL;
END \$\$;
''';

  /// Loads saved Supabase credentials & AES-256 seed on app startup.
  static Future<void> loadSavedConfig() async {
    try {
      final file = await AppStorageHelper.getDataFile(_configFileName);
      if (await file.exists()) {
        final raw = await file.readAsString();
        if (raw.trim().isNotEmpty) {
          final map = jsonDecode(raw) as Map<String, dynamic>;
          _runtimeUrl = (map['url'] ?? '').toString().trim();
          _runtimeAnonKey = (map['anonKey'] ?? '').toString().trim();
          _runtimeCryptoSeed = (map['cryptoSeed'] ?? '').toString().trim();
        }
      }
      if (cryptoSeed.isNotEmpty) {
        AppCryptoService().setPassphrase(cryptoSeed);
      }
    } catch (e) {
      debugPrint('SupabaseConfig loadSavedConfig notice: $e');
    }
  }

  /// Persists Supabase URL, Anon Key, and AES-256 seed locally, and initializes the SDK.
  static Future<void> saveAndInitialize({
    required String url,
    required String anonKey,
    String cryptoSeed = '',
    bool initializeSdk = true,
  }) async {
    final cleanUrl = url.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanKey = anonKey.trim();
    final cleanSeed = cryptoSeed.trim();

    if (!cleanUrl.startsWith('https://') || cleanUrl.contains('your-project-id')) {
      throw const FormatException('Please enter a valid Supabase Project URL starting with https://');
    }
    if (cleanKey.isEmpty || cleanKey == 'your-supabase-anon-key') {
      throw const FormatException('Please enter your Supabase Anon Public Key.');
    }

    _runtimeUrl = cleanUrl;
    _runtimeAnonKey = cleanKey;
    _runtimeCryptoSeed = cleanSeed;

    if (cleanSeed.isNotEmpty) {
      AppCryptoService().setPassphrase(cleanSeed);
    } else {
      AppCryptoService().resetToDefault();
    }

    final file = await AppStorageHelper.getDataFile(_configFileName);
    await file.writeAsString(
      jsonEncode({
        'url': cleanUrl,
        'anonKey': cleanKey,
        'cryptoSeed': cleanSeed,
        'updatedAt': DateTime.now().toIso8601String(),
      }),
      flush: true,
    );

    if (initializeSdk) {
      await initializeIfConfigured(forceReinit: true);
    }
  }

  static Future<void> initializeIfConfigured({bool forceReinit = false}) async {
    if (!isConfigured) return;
    if (forceReinit && isSdkInitialized) {
      try {
        await Supabase.instance.dispose();
      } catch (_) {}
    }
    if (!isSdkInitialized) {
      await Supabase.initialize(
        url: url,
        // ignore: deprecated_member_use
        anonKey: anonKey,
      );
    }
  }

  static Future<void> clearSavedConfig() async {
    _runtimeUrl = '';
    _runtimeAnonKey = '';
    _runtimeCryptoSeed = '';
    AppCryptoService().resetToDefault();
    try {
      final file = await AppStorageHelper.getDataFile(_configFileName);
      if (await file.exists()) await file.delete();
    } catch (_) {}
    if (isSdkInitialized) {
      try {
        await Supabase.instance.dispose();
      } catch (_) {}
    }
  }

  /// Generates a cryptographically random 24-char AES-256 vault key for a new business.
  static String generateRandomEncryptionSeed() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghjkmnpqrstuvwxyz23456789!@#%';
    final rng = Random.secure();
    return List.generate(24, (_) => chars[rng.nextInt(chars.length)]).join();
  }

  /// Encodes URL, Anon Key, AES Seed, and Email into a single copy-paste pairing code
  /// so users can link Android & iOS phones in seconds without typing long JWT keys.
  static String exportMobilePairingBundle({String email = ''}) {
    final payload = {
      'v': 1,
      'url': url,
      'anonKey': anonKey,
      'cryptoSeed': cryptoSeed,
      'email': email.trim(),
    };
    return 'BB-PAIR-1:${base64Url.encode(utf8.encode(jsonEncode(payload)))}';
  }

  static Map<String, String> parseMobilePairingBundle(String raw) {
    final trimmed = raw.trim();
    const prefix = 'BB-PAIR-1:';
    if (!trimmed.startsWith(prefix)) {
      throw const FormatException('Invalid pairing code. Code must start with BB-PAIR-1:');
    }
    final encoded = trimmed.substring(prefix.length).trim();
    final decoded = utf8.decode(base64Url.decode(encoded));
    final map = jsonDecode(decoded) as Map<String, dynamic>;
    final parsedUrl = (map['url'] ?? '').toString().trim();
    final parsedKey = (map['anonKey'] ?? '').toString().trim();
    if (!parsedUrl.startsWith('https://') || parsedKey.isEmpty) {
      throw const FormatException('Pairing code is missing Supabase URL or Anon Key.');
    }
    return {
      'url': parsedUrl,
      'anonKey': parsedKey,
      'cryptoSeed': (map['cryptoSeed'] ?? '').toString().trim(),
      'email': (map['email'] ?? '').toString().trim(),
    };
  }

  @visibleForTesting
  static void resetInMemoryForTesting() {
    _runtimeUrl = '';
    _runtimeAnonKey = '';
    _runtimeCryptoSeed = '';
  }
}
