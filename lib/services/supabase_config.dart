/// Cloud Supabase configuration.
/// Supply values at build/run time using `--dart-define`:
/// `--dart-define=SUPABASE_URL=https://your-project.supabase.co`
/// `--dart-define=SUPABASE_ANON_KEY=your-anon-key`
class SupabaseConfig {
  static const String url = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://your-project-id.supabase.co',
  );
  static const String anonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'your-supabase-anon-key',
  );

  static bool get isConfigured =>
      url.startsWith('https://') &&
      !url.contains('your-project-id') &&
      anonKey.isNotEmpty &&
      anonKey != 'your-supabase-anon-key';
}

