import 'dart:async';
import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_private_media_controller.dart';
import '../domain/progress.dart';
import 'progress_media_transport.dart';
import 'supabase_progress_gateway.dart';

const progressMediaGrantProtocol = 'noura-progress-media-grant-v1';

/// Grant mint is a NEW backend metadata write, not a Progress mutation/receipt.
/// This adapter is NOT installed in app providers or authorized to run on DEV.
final class HttpProgressMediaGrantSource implements ProgressMediaGrantSource {
  HttpProgressMediaGrantSource({
    required SupabaseConfig config,
    required this.http,
    required this.bearerFor,
    String Function()? nonceFactory,
  }) : _key = config.normalizedPublishableKey,
       _nonce = nonceFactory ?? newProgressUuid {
    if (!config.isValid || config.normalizedUrl != progressMediaOrigin) {
      throw const ProgressMediaFailure();
    }
  }
  factory HttpProgressMediaGrantSource.fromSdk({
    required SupabaseConfig config,
    required ProgressMediaHttp http,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
  }) => HttpProgressMediaGrantSource(
    config: config,
    http: http,
    bearerFor: (lease) {
      if (!lease.isCurrent() || !identical(source.scope, lease.scope)) {
        throw const ProgressMediaFailure();
      }
      final session = client.auth.currentSession;
      if (session == null || session.user.id != lease.scope.ownerId) {
        throw const ProgressMediaFailure();
      }
      final token = session.accessToken;
      if (!lease.isCurrent()) throw const ProgressMediaFailure();
      return token; // Existing SDK token only; no Auth/getUser/refresh here.
    },
  );
  final ProgressMediaHttp http;
  final String Function(ProgressMediaLease) bearerFor;
  final String _key;
  final String Function() _nonce;
  final _pending = <ProgressMediaCancellation>{};
  bool _disposed = false;
  void dispose() {
    _disposed = true;
    for (final token in _pending) {
      token.cancel();
    }
  }

  @override
  Future<ProgressMediaGrant> acquire(
    ProgressMediaLease lease,
    ProgressPhoto photo,
  ) async {
    final cancel = ProgressMediaCancellation();
    _pending.add(cancel);
    final age = Stopwatch()..start();
    void current() {
      if (_disposed ||
          cancel.cancelled ||
          !lease.isCurrent() ||
          !lease.scope.isCurrent() ||
          photo.ownerId != lease.scope.ownerId ||
          photo.state != ProgressPhotoState.ready ||
          age.elapsed >= const Duration(seconds: 15)) {
        throw const ProgressMediaFailure();
      }
    }

    Future<ProgressMediaGrant> run() async {
      current();
      final bearer = bearerFor(lease);
      current();
      if (bearer.length > 16384 ||
          !RegExp(
            r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
          ).hasMatch(bearer)) {
        throw const ProgressMediaFailure();
      }
      final nonce = _nonce();
      final uuid = RegExp(
        r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
      );
      if (!uuid.hasMatch(nonce) ||
          !uuid.hasMatch(photo.id) ||
          !uuid.hasMatch(photo.ownerId)) {
        throw const ProgressMediaFailure();
      }
      final response = await http.post(
        uri: Uri.parse(
          '$progressMediaOrigin/functions/v1/progress-media/grant',
        ),
        headers: {
          'authorization': 'Bearer $bearer',
          'apikey': _key,
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
        body: jsonEncode({
          'protocol': progressMediaGrantProtocol,
          'photo_id': photo.id,
          'expected_version': photo.version,
          'request_nonce': nonce,
        }),
        cancellation: cancel,
      );
      current();
      final h = response.headers;
      if (response.status != 200 ||
          h['content-type'] != 'application/json' ||
          h['cache-control'] != 'no-store, private, max-age=0' ||
          h['pragma'] != 'no-cache' ||
          h['expires'] != '0' ||
          h['vary'] != 'Authorization' ||
          h['x-content-type-options'] != 'nosniff' ||
          h.containsKey('location') ||
          h.containsKey('set-cookie') ||
          (h['content-encoding'] != null &&
              h['content-encoding'] != 'identity')) {
        throw const ProgressMediaFailure();
      }
      final bytes = <int>[];
      await for (final chunk in response.body) {
        current();
        if (chunk.length > 4096 - bytes.length) {
          throw const ProgressMediaFailure();
        }
        bytes.addAll(chunk);
      }
      current();
      final Object? raw;
      try {
        raw = jsonDecode(utf8.decode(bytes));
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
      if (raw is! Map<String, dynamic> ||
          (raw.keys.toList()..sort()).join(',') !=
              'grant_id,grant_secret,owner_id,photo_id,protocol,remaining_ms,request_nonce,ttl_ms,version') {
        throw const ProgressMediaFailure();
      }
      final ttl = raw['ttl_ms'], remaining = raw['remaining_ms'];
      if (raw['protocol'] != progressMediaGrantProtocol ||
          raw['owner_id'] != lease.scope.ownerId ||
          raw['photo_id'] != photo.id ||
          raw['version'] != photo.version ||
          raw['request_nonce'] != nonce ||
          raw['grant_id'] is! String ||
          !uuid.hasMatch(raw['grant_id'] as String) ||
          raw['grant_secret'] is! String ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(raw['grant_secret'] as String) ||
          ttl is! int ||
          remaining is! int ||
          ttl <= 0 ||
          ttl > 60000 ||
          remaining <= age.elapsedMilliseconds ||
          remaining > ttl) {
        throw const ProgressMediaFailure();
      }
      return ProgressMediaGrant(
        ownerId: lease.scope.ownerId,
        photoId: photo.id,
        version: photo.version,
        id: raw['grant_id'] as String,
        secret: raw['grant_secret'] as String,
        validFor: Duration(milliseconds: remaining),
      );
    }

    try {
      return await run().timeout(
        const Duration(seconds: 15),
        onTimeout: () {
          cancel.cancel();
          throw const ProgressMediaFailure();
        },
      );
    } catch (_) {
      throw const ProgressMediaFailure();
    } finally {
      cancel.cancel();
      _pending.remove(cancel);
      age.stop();
    }
  }
}
