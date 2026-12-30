import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_private_media_controller.dart';
import '../domain/progress.dart';
import 'supabase_progress_gateway.dart' show newProgressUuid;
import '../application/progress_runtime_policy.dart' show progressMediaOrigin;

export '../application/progress_runtime_policy.dart' show progressMediaOrigin;

const progressMediaProtocol = 'noura-progress-media-read-v1';
final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);

String _secretText(String value, {bool grant = false}) {
  final pattern = grant
      ? RegExp(r'^[0-9a-f]{64}$')
      : RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$');
  if (value.length > 8192 || !pattern.hasMatch(value)) {
    throw const ProgressMediaFailure();
  }
  return value;
}

final class ProgressMediaLease {
  ProgressMediaLease({
    required this.scope,
    required String bearer,
    required this.isCurrent,
  }) : _bearer = _secretText(bearer);

  final ProgressSessionScope scope;
  final String _bearer;
  final bool Function() isCurrent;
  @override
  String toString() => 'ProgressMediaLease(redacted)';
}

abstract interface class ProgressMediaCredentials {
  ProgressMediaLease capture(ProgressSessionScope scope);
}

final class ProgressMediaGrant {
  ProgressMediaGrant({
    required this.ownerId,
    required this.photoId,
    required this.version,
    required this.id,
    required String secret,
    required this.validFor,
  }) : _secret = _secretText(secret, grant: true);

  final String ownerId, photoId, id;
  final int version;
  final String _secret;

  /// Conservative budget at the START of the grant request, at most 60 seconds.
  /// No persisted capability, direct Storage URL or client-supplied lifetime.
  final Duration validFor;
  @override
  String toString() => 'ProgressMediaGrant(redacted)';
}

abstract interface class ProgressMediaGrantSource {
  /// A future real issuer is a separate server metadata write needing its own
  /// approved manifest. No issuer/fake fallback is installed in app providers.
  Future<ProgressMediaGrant> acquire(
    ProgressMediaLease lease,
    ProgressPhoto photo,
  );
}

final class ProgressMediaCancellation {
  final _done = Completer<void>();
  bool get cancelled => _done.isCompleted;
  Future<void> get done => _done.future;
  void cancel() {
    if (!cancelled) _done.complete();
  }
}

final class ProgressMediaHttpResponse {
  ProgressMediaHttpResponse({
    required this.status,
    required this.headers,
    required this.body,
  });
  final int status;
  final Map<String, String> headers;
  final Stream<List<int>> body;
  @override
  String toString() => 'ProgressMediaHttpResponse(redacted)';
}

abstract interface class ProgressMediaHttp {
  /// Must deny redirects, omit cookies/cache, honor cancellation and stream the
  /// body. Caller owns the port; this gateway never closes a shared SDK client.
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required String body,
    required ProgressMediaCancellation cancellation,
  });
}

/// No Auth/login/refresh or Storage client. Explicit caller-supplied ports only.
/// No retry, persistent cache, signed URL or alternate-origin fallback.
final class ProgressMediaTransport implements ProgressPrivateMediaGateway {
  ProgressMediaTransport({
    required SupabaseConfig config,
    required this.credentials,
    required this.grants,
    required this.http,
    String Function()? nonceFactory,
    this.timeout = const Duration(seconds: 15),
  }) : _key = config.normalizedPublishableKey,
       _nonce = nonceFactory ?? newProgressUuid {
    if (!config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        timeout <= Duration.zero ||
        timeout > const Duration(seconds: 15)) {
      throw const ProgressMediaFailure();
    }
  }
  final ProgressMediaCredentials credentials;
  final ProgressMediaGrantSource grants;
  final ProgressMediaHttp http;
  final String _key;
  final String Function() _nonce;
  final Duration timeout;
  bool _disposed = false;
  final _pending = <ProgressMediaCancellation>{};
  void dispose() {
    _disposed = true;
    for (final cancellation in _pending) {
      cancellation.cancel();
    }
  }

  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  ) async {
    final cancellation = ProgressMediaCancellation();
    _pending.add(cancellation);
    final owned = <Uint8List>[];
    final age = Stopwatch()..start();
    void current(ProgressMediaLease? lease) {
      if (_disposed ||
          age.elapsed >= timeout ||
          cancellation.cancelled ||
          !scope.isCurrent() ||
          (lease != null &&
              (!identical(lease.scope, scope) || !lease.isCurrent()))) {
        throw const ProgressMediaFailure();
      }
    }

    Future<ProgressMediaPayload> perform() async {
      current(null);
      if (!_uuid.hasMatch(scope.ownerId) ||
          !_uuid.hasMatch(photo.id) ||
          photo.ownerId != scope.ownerId ||
          photo.state != ProgressPhotoState.ready) {
        throw const ProgressMediaFailure();
      }
      final lease = credentials.capture(scope);
      current(lease);
      if (!RegExp(
        r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
      ).hasMatch(lease._bearer)) {
        throw const ProgressMediaFailure();
      }
      final grant = await grants.acquire(lease, photo);
      current(lease);
      if (grant.ownerId != scope.ownerId ||
          grant.photoId != photo.id ||
          grant.version != photo.version ||
          !_uuid.hasMatch(grant.id) ||
          !RegExp(r'^[0-9a-f]{64}$').hasMatch(grant._secret) ||
          grant.validFor <= age.elapsed ||
          grant.validFor > const Duration(seconds: 60)) {
        throw const ProgressMediaFailure();
      }
      final nonce = _nonce();
      if (!_uuid.hasMatch(nonce)) throw const ProgressMediaFailure();
      final response = await http.post(
        uri: Uri.parse('$progressMediaOrigin/functions/v1/progress-media/read'),
        headers: {
          'authorization': 'Bearer ${lease._bearer}',
          'apikey': _key,
          'content-type': 'application/json',
          'cache-control': 'no-store',
        },
        body: jsonEncode({
          'protocol': progressMediaProtocol,
          'photo_id': photo.id,
          'expected_version': photo.version,
          'grant_id': grant.id,
          'grant_secret': grant._secret,
          'request_nonce': nonce,
        }),
        cancellation: cancellation,
      );
      current(lease);
      final h = response.headers;
      if (response.status != 200 ||
          h['content-type'] != 'image/jpeg' ||
          h['cache-control'] != 'no-store, private, max-age=0' ||
          h['pragma'] != 'no-cache' ||
          h['expires'] != '0' ||
          h['vary'] != 'Authorization' ||
          h['x-content-type-options'] != 'nosniff' ||
          h['x-noura-media-protocol'] != progressMediaProtocol ||
          h['x-noura-request-nonce'] != nonce ||
          h['x-noura-photo-id'] != photo.id ||
          h['x-noura-photo-version'] != '${photo.version}' ||
          h.containsKey('location') ||
          h.containsKey('set-cookie') ||
          (h['content-encoding'] != null &&
              h['content-encoding'] != 'identity')) {
        throw const ProgressMediaFailure();
      }
      final rawBudget = h['x-noura-media-budget-ms'] ?? '';
      if (!RegExp(r'^[1-9][0-9]{0,4}$').hasMatch(rawBudget)) {
        throw const ProgressMediaFailure();
      }
      final ms = int.parse(rawBudget);
      if (ms > 60000) throw const ProgressMediaFailure();
      final budget = Duration(milliseconds: ms) < grant.validFor
          ? Duration(milliseconds: ms)
          : grant.validFor;
      final lengthText = h['content-length'];
      final length = lengthText == null ? null : int.tryParse(lengthText);
      if (lengthText != null &&
          (length == null ||
              '$length' != lengthText ||
              length < 4 ||
              length > 5 * 1024 * 1024)) {
        throw const ProgressMediaFailure();
      }
      var count = 0;
      await for (final chunk in response.body) {
        current(lease);
        if (chunk.length > 5 * 1024 * 1024 - count) {
          throw const ProgressMediaFailure();
        }
        count += chunk.length;
        owned.add(Uint8List.fromList(chunk));
      }
      current(lease);
      if (age.elapsed >= budget || (length != null && count != length)) {
        throw const ProgressMediaFailure();
      }
      final bytes = Uint8List(count);
      owned.add(bytes);
      var offset = 0;
      for (final part in owned.take(owned.length - 1)) {
        bytes.setRange(offset, offset + part.length, part);
        offset += part.length;
      }
      return ProgressMediaPayload(
        ownerId: scope.ownerId,
        photoId: photo.id,
        version: photo.version,
        jpegBytes: bytes,
        validFor: budget,
      );
    }

    try {
      return await perform().timeout(
        timeout,
        onTimeout: () {
          cancellation.cancel();
          throw const ProgressMediaFailure();
        },
      );
    } catch (_) {
      throw const ProgressMediaFailure();
    } finally {
      cancellation.cancel();
      _pending.remove(cancellation);
      age.stop();
      for (final bytes in owned) {
        bytes.fillRange(0, bytes.length, 0);
      }
    }
  }
}
