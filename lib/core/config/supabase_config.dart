class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.publishableKey});

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  final String url;
  final String publishableKey;

  String? get validationError {
    if (url.trim().isEmpty) return 'SUPABASE_URL is missing.';
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return 'SUPABASE_URL must be a valid HTTPS URL.';
    }
    if (publishableKey.trim().isEmpty) {
      return 'SUPABASE_PUBLISHABLE_KEY is missing.';
    }
    return null;
  }

  bool get isValid => validationError == null;
}
