import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../application/progress_controller.dart';
import '../application/progress_private_media_controller.dart';
import 'progress_media_transport.dart';
import 'supabase_progress_gateway.dart';

/// Captures only an already-existing SDK lease. Does not log in, getUser,
/// refresh, sign out or parse claims as backend authorization.
final class SupabaseProgressMediaCredentials
    implements ProgressMediaCredentials {
  SupabaseProgressMediaCredentials({
    required this.client,
    required this.source,
  });
  final SupabaseClient client;
  final SupabaseProgressSessionSource source;

  @override
  ProgressMediaLease capture(ProgressSessionScope scope) {
    try {
      final session = client.auth.currentSession;
      if (session == null ||
          !identical(source.scope, scope) ||
          !scope.isCurrent() ||
          session.user.id != scope.ownerId) {
        throw const ProgressMediaFailure();
      }
      final token = session.accessToken;
      final parts = token.split('.');
      if (parts.length != 3) throw const ProgressMediaFailure();
      final claims = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
      );
      if (claims is! Map<String, dynamic> ||
          claims['exp'] is! int ||
          claims['sub'] != scope.ownerId ||
          claims['iss'] != '$progressMediaOrigin/auth/v1' ||
          claims['aud'] != 'authenticated' ||
          claims['role'] != 'authenticated' ||
          claims['is_anonymous'] != false ||
          claims['session_id'] is! String) {
        throw const ProgressMediaFailure();
      }
      final expiry = DateTime.fromMillisecondsSinceEpoch(
        (claims['exp'] as int) * 1000,
        isUtc: true,
      );
      final budget = expiry.difference(DateTime.now().toUtc());
      final age = Stopwatch()..start();
      if (budget <= Duration.zero) throw const ProgressMediaFailure();
      return ProgressMediaLease(
        scope: scope,
        bearer: token,
        isCurrent: () =>
            age.elapsed < budget &&
            DateTime.now().toUtc().isBefore(expiry) &&
            identical(source.scope, scope) &&
            scope.isCurrent() &&
            client.auth.currentSession?.accessToken == token &&
            client.auth.currentSession?.user.id == scope.ownerId,
      );
    } catch (_) {
      throw const ProgressMediaFailure();
    }
  }
}
