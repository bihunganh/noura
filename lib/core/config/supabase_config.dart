import 'dart:convert';

class SupabaseConfig {
  const SupabaseConfig({required this.url, required this.publishableKey});

  factory SupabaseConfig.fromEnvironment() => const SupabaseConfig(
    url: String.fromEnvironment('SUPABASE_URL'),
    publishableKey: String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  final String url;
  final String publishableKey;

  String get normalizedUrl => url.trim();
  String get normalizedPublishableKey => publishableKey.trim();

  String? get validationError {
    if (normalizedUrl.isEmpty) return 'SUPABASE_URL is missing.';
    final uri = Uri.tryParse(normalizedUrl);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return 'SUPABASE_URL must be a valid HTTPS URL.';
    }
    if (normalizedPublishableKey.isEmpty) {
      return 'SUPABASE_PUBLISHABLE_KEY is missing.';
    }
    if (!_isClientPublishableKey(normalizedPublishableKey)) {
      return 'SUPABASE_PUBLISHABLE_KEY must be a client-safe publishable key.';
    }
    return null;
  }

  bool get isValid => validationError == null;

  static bool _isClientPublishableKey(String key) {
    if (key.startsWith('sb_publishable_')) {
      final suffix = key.substring('sb_publishable_'.length);
      return suffix.isNotEmpty && !RegExp(r'\s').hasMatch(suffix);
    }
    if (key.startsWith('sb_secret_')) return false;
    return _isLegacyAnonJwt(key);
  }

  static bool _isLegacyAnonJwt(String key) {
    final segments = key.split('.');
    if (segments.length != 3 || segments.any((segment) => segment.isEmpty)) {
      return false;
    }
    try {
      final payloadBytes = base64Url.decode(base64Url.normalize(segments[1]));
      final payload = jsonDecode(utf8.decode(payloadBytes));
      return payload is Map<String, dynamic> && payload['role'] == 'anon';
    } on FormatException {
      return false;
    }
  }
}
