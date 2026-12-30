import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_private_media_controller.dart';
import '../domain/progress.dart';
import 'progress_media_grant_http_v01.dart';
import 'progress_media_grant_source_v01.dart';
import 'progress_media_http.dart';
import 'progress_media_transport.dart';
import 'supabase_progress_gateway.dart';
import 'supabase_progress_media_credentials.dart';

/// Owned composition of the EXISTING grant/read SDK ports for a future reviewed
/// Android host. Merely importing/constructing it performs no HTTP/Auth request.
/// Not installed in default app providers: grant mint is backend metadata write
/// and needs its own live authority, even though image bytes are read-only.
final class ProgressPrivateMediaRuntime implements ProgressPrivateMediaGateway {
  ProgressPrivateMediaRuntime._(this._grants, this._transport);

  factory ProgressPrivateMediaRuntime.fromSdk({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
  }) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      throw const ProgressMediaFailure();
    }
    // Validate config before constructing native ports or touching SDK state.
    if (!config.isValid || config.normalizedUrl != progressMediaOrigin) {
      throw const ProgressMediaFailure();
    }
    final grants = HttpProgressMediaGrantSource.fromSdk(
      config: config,
      http: createProgressMediaGrantHttp(),
      client: client,
      source: source,
    );
    final transport = ProgressMediaTransport(
      config: config,
      credentials: SupabaseProgressMediaCredentials(
        client: client,
        source: source,
      ),
      grants: grants,
      http: createProgressMediaHttp(),
    );
    return ProgressPrivateMediaRuntime._(grants, transport);
  }

  /// Synthetic injected transports only; no implicit fake or production fallback.
  factory ProgressPrivateMediaRuntime.forTesting({
    required SupabaseConfig config,
    required ProgressMediaCredentials credentials,
    required String Function(ProgressMediaLease) bearerFor,
    required ProgressMediaHttp grantHttp,
    required ProgressMediaHttp readHttp,
    required String Function() nonceFactory,
  }) {
    final grants = HttpProgressMediaGrantSource(
      config: config,
      http: grantHttp,
      bearerFor: bearerFor,
      nonceFactory: nonceFactory,
    );
    final transport = ProgressMediaTransport(
      config: config,
      credentials: credentials,
      grants: grants,
      http: readHttp,
      nonceFactory: nonceFactory,
    );
    return ProgressPrivateMediaRuntime._(grants, transport);
  }

  final HttpProgressMediaGrantSource _grants;
  final ProgressMediaTransport _transport;
  bool _disposed = false;

  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  ) async {
    if (_disposed) throw const ProgressMediaFailure();
    return await _transport.read(scope, photo);
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _transport.dispose();
    _grants.dispose();
  }

  @override
  String toString() => 'ProgressPrivateMediaRuntime(redacted)';
}
