import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';

enum SocialAccount {
  google('Google', OAuthProvider.google),
  facebook('Facebook', OAuthProvider.facebook);

  const SocialAccount(this.label, this.provider);
  final String label;
  final OAuthProvider provider;
}

abstract interface class SocialAuth {
  Future<Set<SocialAccount>> available();
  Future<bool> open(SocialAccount account);
}

// Only the reviewed Android M6 entry point installs a service. Email keeps
// working even when the optional public settings endpoint is unavailable.
final socialAuthProvider = Provider<SocialAuth?>((ref) => null);
final socialAccountsProvider = FutureProvider.autoDispose<Set<SocialAccount>>((
  ref,
) async {
  final service = ref.watch(socialAuthProvider);
  if (service == null) return const {};
  try {
    return await service.available().timeout(const Duration(seconds: 5));
  } catch (_) {
    return const {};
  }
});

class M6SocialAuth implements SocialAuth {
  M6SocialAuth(this._config, this._client);

  final SupabaseConfig _config;
  final SupabaseClient _client;
  static const redirect = 'com.example.noura.assistantm6dev://auth/callback';

  // The SDK performs the PKCE check with its persisted verifier, including
  // after Android reclaims the app while the external browser is open.
  static bool isCodeCallback(Uri uri) {
    // Facebook can append #_=_ to the redirect. The marker contains no
    // credentials. Do not allow any other non-empty fragment or extra fields.
    if ((uri.fragment.isNotEmpty && uri.fragment != '_=_') ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.toString().split('?').first != redirect) {
      return false;
    }
    return RegExp(r'^code=[A-Za-z0-9._~-]{1,512}$').hasMatch(uri.query);
  }

  static final options = FlutterAuthClientOptions(
    authFlowType: AuthFlowType.pkce,
    detectSessionInUriPredicate: (uri) =>
        isCodeCallback(uri) &&
        Supabase.instance.client.auth.currentSession == null,
  );

  @override
  Future<Set<SocialAccount>> available() async {
    final httpClient = http.Client();
    try {
      return await readSettings(
        _config,
        httpClient,
      ).timeout(const Duration(seconds: 4));
    } finally {
      httpClient.close();
    }
  }

  static Future<Set<SocialAccount>> readSettings(
    SupabaseConfig config,
    http.Client httpClient,
  ) async {
    if (!config.isValid) return const {};
    final request =
        http.Request(
            'GET',
            Uri.parse('${config.normalizedUrl}/auth/v1/settings'),
          )
          ..followRedirects = false
          ..headers['apikey'] = config.normalizedPublishableKey;
    final response = await httpClient.send(request);
    if (response.statusCode != 200) {
      await response.stream.drain<void>();
      return const {};
    }
    final data = jsonDecode(await response.stream.bytesToString());
    if (data is! Map || data['external'] is! Map) return const {};
    final external = data['external'] as Map;
    return {
      for (final account in SocialAccount.values)
        if (external[account.name] == true) account,
    };
  }

  @override
  Future<bool> open(SocialAccount account) async {
    if (_client.auth.currentSession != null) return false;
    return _client.auth.signInWithOAuth(
      account.provider,
      redirectTo: redirect,
      scopes: account == SocialAccount.facebook ? 'email' : null,
      authScreenLaunchMode: LaunchMode.externalApplication,
    );
  }
}
