/// Supabase project configuration.
///
/// Always pass `--dart-define=SUPABASE_URL=...` and
/// `--dart-define=SUPABASE_ANON_KEY=...` at build time.
class SupabaseConfig {
  SupabaseConfig._();

  static const String _missingUrl =
      'https://MISSING_SUPABASE_URL_SET_DART_DEFINE.invalid';
  static const String _missingKey = 'MISSING_SUPABASE_ANON_KEY_SET_DART_DEFINE';

  static const String projectUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: _missingUrl,
  );

  static const String publishableKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: _missingKey,
  );

  static bool get isConfigured =>
      projectUrl != _missingUrl &&
      projectUrl.trim().isNotEmpty &&
      publishableKey != _missingKey &&
      publishableKey.trim().isNotEmpty;

  static void assertConfigured() {
    if (!isConfigured) {
      throw StateError(
        'SupabaseConfig is not configured: pass --dart-define=SUPABASE_URL=... '
        'and --dart-define=SUPABASE_ANON_KEY=... when building.',
      );
    }
  }
}
