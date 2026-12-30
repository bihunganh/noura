import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/config/supabase_config.dart';
import '../application/progress_controller.dart';
import '../application/progress_photo_deletion.dart';
import 'progress_media_transport.dart';
import 'progress_photo_upload_gateway.dart' show ProgressPhotoUploadHttp;
import 'supabase_progress_gateway.dart';
import 'supabase_progress_media_credentials.dart';

/// Candidate HTTP protocol only; no hosted endpoint exists/gets activated here.
/// Production gate closes before credential capture or HTTP. Loopback-only
/// test hook cannot enable noura-dev or another remote origin.
final class HttpProgressPhotoDeleteGateway
    implements ProgressPhotoDeleteGateway {
  HttpProgressPhotoDeleteGateway({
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
      throw const ProgressPhotoDeleteFailure();
    }
    _duration();
  }
  HttpProgressPhotoDeleteGateway.forTesting({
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
      throw const ProgressPhotoDeleteFailure();
    }
    _duration();
  }
  factory HttpProgressPhotoDeleteGateway.fromSdk({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    required ProgressPhotoUploadHttp http,
  }) => HttpProgressPhotoDeleteGateway(
    config: config,
    credentials: SupabaseProgressMediaCredentials(
      client: client,
      source: source,
    ),
    bearerFor: (lease) {
      if (!lease.isCurrent() || !identical(lease.scope, source.scope)) {
        throw const ProgressPhotoDeleteFailure();
      }
      final session = client.auth.currentSession;
      if (session == null || session.user.id != lease.scope.ownerId) {
        throw const ProgressPhotoDeleteFailure();
      }
      final value = session.accessToken;
      if (!lease.isCurrent()) throw const ProgressPhotoDeleteFailure();
      return value; // Already-existing SDK state only; no Auth/getUser/refresh.
    },
    http: http,
  );
  void _duration() {
    if (timeout <= Duration.zero || timeout > const Duration(seconds: 15)) {
      throw const ProgressPhotoDeleteFailure();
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
  Future<ProgressPhotoDeleteResult> request(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
  ) => _send(scope, intent, false);
  @override
  Future<ProgressPhotoDeleteResult> lookup(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
  ) => _send(scope, intent, true);

  Future<ProgressPhotoDeleteResult> _send(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
    bool lookup,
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
        throw const ProgressPhotoDeleteFailure();
      }
    }

    Future<ProgressPhotoDeleteResult> perform() async {
      current();
      owned = Uint8List(0);
      lease = credentials.capture(scope);
      current();
      final bearer = bearerFor(lease!);
      if (bearer.length > 16384 ||
          !RegExp(
            r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$',
          ).hasMatch(bearer)) {
        throw const ProgressPhotoDeleteFailure();
      }
      final nonce = _requestId();
      if (!RegExp(
        r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$',
      ).hasMatch(nonce)) {
        throw const ProgressPhotoDeleteFailure();
      }
      current();
      final pendingResponse = http.post(
        uri: Uri.parse(
          '$backend/functions/v1/progress-media/${lookup ? 'delete-status' : 'delete'}',
        ),
        headers: {
          'authorization': 'Bearer $bearer',
          'apikey': _key,
          'content-type': 'application/octet-stream',
          'cache-control': 'no-store',
          'x-noura-photo-protocol': progressPhotoDeleteProtocol,
          'x-noura-photo-id': intent.photoId,
          'x-noura-request-id': nonce,
          'x-noura-user-confirmed': 'true',
          'x-noura-command-id': intent.commandId,
          'x-noura-photo-version': '${intent.expectedVersion}',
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
        throw const ProgressPhotoDeleteFailure();
      }
      final done = Completer<void>();
      cancel.done.then((_) {
        if (!done.isCompleted) {
          done.completeError(const ProgressPhotoDeleteFailure());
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
              throw const ProgressPhotoDeleteFailure();
            }
            chunks.add(Uint8List.fromList(part));
            size += part.length;
          } catch (_) {
            done.completeError(const ProgressPhotoDeleteFailure());
          }
        },
        onError: (_) {
          if (!done.isCompleted) {
            done.completeError(const ProgressPhotoDeleteFailure());
          }
        },
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
      );
      await done.future;
      current();
      if (length != null && int.parse(length) != size) {
        throw const ProgressPhotoDeleteFailure();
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
        cancel.done.then<ProgressPhotoDeleteResult>(
          (_) => throw const ProgressPhotoDeleteFailure(),
        ),
      ]).timeout(timeout);
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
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

  ProgressPhotoDeleteResult _decode(
    String text,
    ProgressPhotoDeleteIntent intent,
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
        throw const ProgressPhotoDeleteFailure();
      }
    }

    final pair = RegExp(
      r'"([a-z_]+)"\s*:\s*("[^"\\\x00-\x1f]*"|[1-9][0-9]*|true|false)',
    );
    take('{');
    ws();
    while (at < text.length && text[at] != '}') {
      final match = pair.matchAsPrefix(text, at);
      if (match == null || out.containsKey(match[1])) {
        throw const ProgressPhotoDeleteFailure();
      }
      out[match[1]!] = jsonDecode(match[2]!) as Object;
      at = match.end;
      ws();
      if (at >= text.length || text[at] != ',') break;
      at++;
      ws();
      if (at >= text.length || text[at] == '}') {
        throw const ProgressPhotoDeleteFailure();
      }
    }
    take('}');
    ws();
    final name = out['outcome'];
    final expected = {
      'protocol',
      'owner_id',
      'photo_id',
      'command_id',
      'expected_version',
      'request_id',
      'outcome',
      'absence_verified',
      if (name != 'UNRESOLVED') 'version',
    };
    if (at != text.length ||
        out.length != expected.length ||
        !out.keys.every(expected.contains) ||
        out['protocol'] != progressPhotoDeleteProtocol ||
        out['owner_id'] != intent.ownerId ||
        out['photo_id'] != intent.photoId ||
        out['command_id'] != intent.commandId ||
        out['expected_version'] != intent.expectedVersion ||
        out['request_id'] != nonce ||
        !{'UNRESOLVED', 'DELETE_PENDING', 'DELETED'}.contains(name) ||
        out['absence_verified'] is! bool) {
      throw const ProgressPhotoDeleteFailure();
    }
    return ProgressPhotoDeleteResult(
      intent: intent,
      outcome: name == 'DELETED'
          ? ProgressPhotoDeleteOutcome.deleted
          : name == 'DELETE_PENDING'
          ? ProgressPhotoDeleteOutcome.pending
          : ProgressPhotoDeleteOutcome.unresolved,
      absenceVerified: out['absence_verified'] as bool,
      version: out['version'] as int?,
    );
  }

  void dispose() {
    _disposed = true;
    for (final cancel in _pending.toList()) {
      cancel.cancel();
    }
  }

  @override
  String toString() => 'HttpProgressPhotoDeleteGateway(redacted)';
}
