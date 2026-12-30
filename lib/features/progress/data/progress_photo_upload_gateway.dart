import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_photo_submission.dart';
import 'progress_media_transport.dart';
import 'supabase_progress_gateway.dart';
import 'supabase_progress_media_credentials.dart';

abstract interface class ProgressPhotoUploadHttp {
  Future<ProgressMediaHttpResponse> post({
    required Uri uri,
    required Map<String, String> headers,
    required Uint8List body,
    required ProgressMediaCancellation cancellation,
  });
}

/// Candidate HTTP protocol only; no hosted endpoint exists/gets activated here.
/// Production gate closes before credential capture or HTTP. Loopback-only
/// test hook cannot enable noura-dev or another remote origin.
final class HttpProgressPhotoUploadGateway
    implements ProgressPhotoUploadGateway {
  HttpProgressPhotoUploadGateway({
    required SupabaseConfig config,
    required this.credentials,
    required this.bearerFor,
    required this.http,
    String Function()? requestId,
    this.timeout = const Duration(seconds: 15),
  }) : backend = config.normalizedUrl,
       _key = config.normalizedPublishableKey,
       _requestId = requestId ?? newProgressUuid,
       _testOnly = false {
    if (!config.isValid || backend != progressMediaOrigin) {
      throw const ProgressPhotoSubmissionFailure();
    }
    _duration();
  }
  HttpProgressPhotoUploadGateway.forTesting({
    required this.backend,
    required this.credentials,
    required this.bearerFor,
    required this.http,
    String Function()? requestId,
    this.timeout = const Duration(seconds: 15),
  }) : _key = 'sb_publishable_SYNTHETIC',
       _requestId = requestId ?? newProgressUuid,
       _testOnly = true {
    final uri = Uri.tryParse(backend);
    if (uri?.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(uri?.host) ||
        uri!.userInfo.isNotEmpty ||
        uri.path.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const ProgressPhotoSubmissionFailure();
    }
    _duration();
  }
  factory HttpProgressPhotoUploadGateway.fromSdk({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    required ProgressPhotoUploadHttp http,
  }) => HttpProgressPhotoUploadGateway(
    config: config,
    credentials: SupabaseProgressMediaCredentials(
      client: client,
      source: source,
    ),
    bearerFor: (lease) {
      if (!lease.isCurrent() || !identical(lease.scope, source.scope)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final session = client.auth.currentSession;
      if (session == null || session.user.id != lease.scope.ownerId) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final value = session.accessToken;
      if (!lease.isCurrent()) throw const ProgressPhotoSubmissionFailure();
      return value; // Already-existing SDK state only; no Auth/getUser/refresh.
    },
    http: http,
  );
  void _duration() {
    if (timeout <= Duration.zero || timeout > const Duration(seconds: 15)) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  @override
  final String backend;
  final String _key;
  final bool _testOnly;
  final ProgressMediaCredentials credentials;
  final String Function(ProgressMediaLease) bearerFor;
  final ProgressPhotoUploadHttp http;
  final String Function() _requestId;
  final Duration timeout;
  final _pending = <ProgressMediaCancellation>{};
  bool _disposed = false;
  @override
  bool get isEnabled => !_disposed && (progressWritesEnabled || _testOnly);

  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    Uint8List original,
  ) => _send(scope, intent, original);
  @override
  Future<ProgressPhotoUploadResult> reconcile(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
  ) => _send(scope, intent, null);

  Future<ProgressPhotoUploadResult> _send(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    Uint8List? original,
  ) async {
    final cancel = ProgressMediaCancellation(), age = Stopwatch()..start();
    _pending.add(cancel);
    Uint8List? owned;
    StreamSubscription<List<int>>? subscription;
    ProgressMediaHttpResponse? received;
    var bodyClaimed = false;
    final chunks = <Uint8List>[];
    ProgressMediaLease? lease;
    void current() {
      if (!isEnabled ||
          cancel.cancelled ||
          age.elapsed >= timeout ||
          !scope.isCurrent() ||
          scope.ownerId != intent.ownerId ||
          intent.backend != backend ||
          (lease != null &&
              (!identical(lease!.scope, scope) || !lease!.isCurrent()))) {
        throw const ProgressPhotoSubmissionFailure();
      }
    }

    Future<ProgressPhotoUploadResult> perform() async {
      current();
      if (original != null &&
          (original.isEmpty || original.length > 10485760)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      owned = original == null ? Uint8List(0) : Uint8List.fromList(original);
      lease = credentials.capture(scope);
      current();
      final bearer = bearerFor(lease!);
      if (bearer.length > 16384 ||
          !RegExp(
            r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
          ).hasMatch(bearer)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final nonce = _requestId();
      if (!RegExp(
        r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
      ).hasMatch(nonce)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      current();
      final pendingResponse = http.post(
        uri: Uri.parse(
          '$backend/functions/v1/progress-media/${original == null ? 'reconcile' : 'upload'}',
        ),
        headers: {
          'authorization': 'Bearer $bearer',
          'apikey': _key,
          'content-type': 'application/octet-stream',
          'cache-control': 'no-store',
          'x-noura-photo-protocol': progressPhotoUploadProtocol,
          'x-noura-photo-id': intent.photoId,
          'x-noura-request-id': nonce,
          'x-noura-user-confirmed': 'true',
          if (original != null) ...{
            'x-noura-photo-date': intent.date.value,
            'x-noura-timezone': intent.timezone,
            'x-noura-preference-version': '${intent.preferenceVersion}',
          },
        },
        body: owned!,
        cancellation: cancel,
      );
      // A transport settling after cancellation must not leave an unread body.
      unawaited(
        pendingResponse.then<void>((response) async {
          if (cancel.cancelled && !bodyClaimed) {
            bodyClaimed = true;
            try {
              await response.body.listen((_) {}).cancel();
            } catch (_) {
              /* Closed. */
            }
          }
        }, onError: (_) {}),
      );
      final response = await pendingResponse;
      received = response;
      current();
      final headers = response.headers;
      final length = headers['content-length'];
      if (response.status != 200 ||
          headers['content-type'] != 'application/json' ||
          headers.containsKey('location') ||
          headers.containsKey('set-cookie') ||
          (headers['content-encoding'] != null &&
              headers['content-encoding'] != 'identity') ||
          !(headers['cache-control']
                  ?.split(',')
                  .map((s) => s.trim().toLowerCase())
                  .contains('no-store') ??
              false) ||
          (length != null &&
              (!RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(length) ||
                  int.parse(length) > 4096))) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final done = Completer<void>();
      cancel.done.then((_) {
        if (!done.isCompleted) {
          done.completeError(const ProgressPhotoSubmissionFailure());
        }
      });
      var size = 0;
      bodyClaimed = true;
      subscription = response.body.listen(
        (part) {
          if (done.isCompleted) return;
          try {
            current();
            if (part.length > 4096 - size) {
              throw const ProgressPhotoSubmissionFailure();
            }
            chunks.add(Uint8List.fromList(part));
            size += part.length;
          } catch (_) {
            done.completeError(const ProgressPhotoSubmissionFailure());
          }
        },
        onError: (_) {
          if (!done.isCompleted) {
            done.completeError(const ProgressPhotoSubmissionFailure());
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
      current();
      if (length != null && int.parse(length) != size) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final bytes = Uint8List(size);
      var at = 0;
      for (final chunk in chunks) {
        bytes.setRange(at, at + chunk.length, chunk);
        at += chunk.length;
      }
      try {
        return _decode(
          utf8.decode(bytes, allowMalformed: false),
          intent,
          nonce,
        );
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
    }

    try {
      return await Future.any([
        perform(),
        cancel.done.then<ProgressPhotoUploadResult>(
          (_) => throw const ProgressPhotoSubmissionFailure(),
        ),
      ]).timeout(timeout);
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      cancel.cancel();
      final sub = subscription;
      if (sub != null) {
        unawaited(sub.cancel().catchError((_) {}));
      } else if (received != null && !bodyClaimed) {
        bodyClaimed = true;
        try {
          unawaited(received!.body.listen((_) {}).cancel().catchError((_) {}));
        } catch (_) {
          /* Closed. */
        }
      }
      owned?.fillRange(0, owned!.length, 0);
      for (final chunk in chunks) {
        chunk.fillRange(0, chunk.length, 0);
      }
      _pending.remove(cancel);
    }
  }

  ProgressPhotoUploadResult _decode(
    String text,
    ProgressPhotoIntent intent,
    String nonce,
  ) {
    // Flat fixed envelope: duplicate/escaped keys and nested/unused values deny.
    final out = <String, Object>{};
    var at = 0;
    void ws() {
      while (at < text.length && ' \r\n\t'.contains(text[at])) {
        at++;
      }
    }

    void take(String char) {
      ws();
      if (at >= text.length || text[at++] != char) {
        throw const ProgressPhotoSubmissionFailure();
      }
    }

    final pair = RegExp(r'"([a-z_]+)"\s*:\s*("[^"\\\x00-\x1f]*"|[1-9][0-9]*)');
    take('{');
    ws();
    while (at < text.length && text[at] != '}') {
      final match = pair.matchAsPrefix(text, at);
      if (match == null || out.containsKey(match[1])) {
        throw const ProgressPhotoSubmissionFailure();
      }
      out[match[1]!] = jsonDecode(match[2]!) as Object;
      at = match.end;
      ws();
      if (at >= text.length || text[at] != ',') break;
      at++;
      ws();
      if (at >= text.length || text[at] == '}') {
        throw const ProgressPhotoSubmissionFailure();
      }
    }
    take('}');
    ws();
    final applied = out['outcome'] == 'APPLIED';
    final expected = {
      'protocol',
      'owner_id',
      'photo_id',
      'request_id',
      'outcome',
      if (applied) 'version',
    };
    if (at != text.length ||
        out.length != expected.length ||
        !out.keys.every(expected.contains) ||
        out['protocol'] != progressPhotoUploadProtocol ||
        out['owner_id'] != intent.ownerId ||
        out['photo_id'] != intent.photoId ||
        out['request_id'] != nonce ||
        !{'APPLIED', 'UNRESOLVED', 'REJECTED'}.contains(out['outcome'])) {
      throw const ProgressPhotoSubmissionFailure();
    }
    return ProgressPhotoUploadResult(
      backend: backend,
      ownerId: intent.ownerId,
      photoId: intent.photoId,
      outcome: applied
          ? ProgressPhotoUploadOutcome.applied
          : out['outcome'] == 'REJECTED'
          ? ProgressPhotoUploadOutcome.rejected
          : ProgressPhotoUploadOutcome.unresolved,
      version: applied ? out['version'] as int : null,
    );
  }

  void dispose() {
    _disposed = true;
    for (final cancel in _pending.toList()) {
      cancel.cancel();
    }
  }

  @override
  String toString() => 'HttpProgressPhotoUploadGateway(redacted)';
}
