// Candidate-only leaf probes. Not mounted by a page, provider or launcher.
// No Auth call, admin credential, auto retry or result/body logging.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/supabase_config.dart';
import '../core/config/progress_candidate_qa_targets.dart';
import '../features/progress/application/progress_controller.dart';
import '../features/progress/application/progress_photo_submission.dart';
import '../features/progress/application/progress_runtime_policy.dart';
import '../features/progress/data/progress_direct_photo_gateway.dart';
import '../features/progress/data/supabase_progress_gateway.dart';
import '../features/progress/data/supabase_progress_media_credentials.dart';

const progressCandidateQaProbesApproved = bool.fromEnvironment(
  'NOURA_PROGRESS_CANDIDATE_QA_PROBES',
  defaultValue: false,
);

enum ProgressQaNegativeProbe {
  ownerRead,
  foreignRead,
  anonymousRead,
  canonicalRead,
  sign,
  upsert,
  copy,
  move,
  list,
}

enum ProgressQaProbeOutcome {
  verifiedOwnerRead,
  maskedNotFound,
  denied,
  authenticationRejected,
  unexpectedAllowed,
  unresolved,
}

enum ProgressQaActorBinding { owner, foreign, anonymous }

/// One explicitly bound negative operation. A real negative probe deliberately
/// bypasses the application's allowed-route guard to test backend enforcement.
/// Use only with a fresh owner-approved fixture/request manifest. Success may
/// create an object for mutation probes: stop QA, never automatically clean it.
enum ProgressQaTransportStage {
  notSent,
  sendStarted,
  sendFailed,
  headersReceived,
  completed,
}

final class ProgressCandidateQaProbe {
  ProgressCandidateQaProbe._(
    this._origin,
    this._key,
    this._token,
    this._actorId,
    this._current,
    this._inner,
  );

  factory ProgressCandidateQaProbe.fromCandidate({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    required ProgressRuntimePolicy policy,
    required bool anonymous,
  }) {
    if (!progressCandidateQaProbesApproved ||
        !policy.allowsQaProbe ||
        policy.backend != progressMediaOrigin ||
        !kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !config.isValid ||
        config.normalizedUrl != progressMediaOrigin ||
        client.rest.url != '$progressMediaOrigin/rest/v1') {
      throw StateError('Candidate QA probes closed.');
    }
    final scope = source.scope;
    if (anonymous) {
      if (scope != null || client.auth.currentSession != null) {
        throw StateError('Anonymous probe requires no user session.');
      }
      return ProgressCandidateQaProbe._(
        progressMediaOrigin,
        config.normalizedPublishableKey,
        null,
        null,
        () => source.scope == null && client.auth.currentSession == null,
        policy.newHttpClient() ??
            (throw StateError('Candidate budget missing.')),
      );
    }
    if (scope == null || !policy.allowsReadOwner(scope.ownerId)) {
      throw StateError('Candidate probe session unavailable.');
    }
    final lease = SupabaseProgressMediaCredentials(
      client: client,
      source: source,
    ).capture(scope);
    final token = client.auth.currentSession!.accessToken;
    return ProgressCandidateQaProbe._(
      progressMediaOrigin,
      config.normalizedPublishableKey,
      token,
      scope.ownerId,
      lease.isCurrent,
      policy.newHttpClient() ?? (throw StateError('Candidate budget missing.')),
    );
  }

  /// In-memory SDK tests only; the factory cannot target HTTPS or noura-dev.
  @visibleForTesting
  factory ProgressCandidateQaProbe.forSyntheticTests({
    required String origin,
    required http.Client inner,
    required String? token,
    required String? actorId,
    required bool Function() isCurrent,
  }) {
    _requireSyntheticOrigin(origin);
    return ProgressCandidateQaProbe._(
      origin,
      'sb_publishable_SYNTHETIC',
      token,
      actorId,
      isCurrent,
      inner,
    );
  }

  final String _origin, _key;
  final String? _token, _actorId;
  final bool Function() _current;
  final http.Client _inner;
  bool _used = false, _closed = false;
  int? _httpStatus;
  String? _semanticCode;
  ProgressQaTransportStage _transportStage = ProgressQaTransportStage.notSent;
  String _failureKind = 'none';
  ProgressQaTransportStage get transportStage => _transportStage;
  String get failureKind => _failureKind;
  int? get httpStatus => _httpStatus;
  String? get semanticCode => _semanticCode;
  bool _isCurrent() => !_closed && _current();

  /// UUID/path/actor bindings are metadata, never supplied credentials. The
  /// caller binds exact IDs/versions/dates in the later QA manifest first.
  Future<ProgressQaProbeOutcome> run({
    required ProgressQaNegativeProbe probe,
    required String ownerId,
    required String photoId,
    String? destinationId,
    Uint8List? jpeg,
    String? expectedSha256,
    ProgressQaActorBinding? actorBinding,
  }) async {
    final actorId = _actorId;
    final binding =
        actorBinding ??
        switch (probe) {
          ProgressQaNegativeProbe.foreignRead => ProgressQaActorBinding.foreign,
          ProgressQaNegativeProbe.anonymousRead =>
            ProgressQaActorBinding.anonymous,
          _ => ProgressQaActorBinding.owner,
        };
    final readOnly = {
      ProgressQaNegativeProbe.ownerRead,
      ProgressQaNegativeProbe.foreignRead,
      ProgressQaNegativeProbe.anonymousRead,
      ProgressQaNegativeProbe.canonicalRead,
    }.contains(probe);
    final actorMatches = switch (binding) {
      ProgressQaActorBinding.owner => actorId == ownerId,
      ProgressQaActorBinding.foreign => actorId != null && actorId != ownerId,
      ProgressQaActorBinding.anonymous => actorId == null,
    };
    final uuid = RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
    if (_used ||
        !_isCurrent() ||
        !uuid.hasMatch(ownerId) ||
        !uuid.hasMatch(photoId) ||
        (actorId == null) != (_token == null) ||
        (actorId != null && !uuid.hasMatch(actorId)) ||
        !actorMatches ||
        (!readOnly && photoId == progressQaProtectedPhoto) ||
        (probe == ProgressQaNegativeProbe.ownerRead &&
            binding != ProgressQaActorBinding.owner) ||
        (probe == ProgressQaNegativeProbe.foreignRead &&
            binding != ProgressQaActorBinding.foreign) ||
        (probe == ProgressQaNegativeProbe.anonymousRead &&
            binding != ProgressQaActorBinding.anonymous) ||
        ({
              ProgressQaNegativeProbe.copy,
              ProgressQaNegativeProbe.move,
            }.contains(probe) &&
            (destinationId == null ||
                !uuid.hasMatch(destinationId) ||
                destinationId == photoId ||
                destinationId == progressQaProtectedPhoto))) {
      throw StateError('Candidate probe binding unavailable.');
    }
    if (probe == ProgressQaNegativeProbe.upsert) {
      if (jpeg == null) throw StateError('Candidate probe JPEG unavailable.');
      progressClientJpegDescriptor(jpeg);
    }
    if (probe == ProgressQaNegativeProbe.ownerRead &&
        (expectedSha256 == null ||
            !RegExp(r'^[0-9a-f]{64}$').hasMatch(expectedSha256))) {
      throw StateError('Owner control requires a pinned JPEG hash.');
    }
    _used = true;
    final path = '$ownerId/$photoId.jpg';
    final transport = _OneRequestTransport(
      _inner,
      _origin,
      _key,
      _token,
      _isCurrent,
      readViaEdge: probe != ProgressQaNegativeProbe.canonicalRead,
    );
    final sdk = SupabaseClient(
      _origin,
      _key,
      httpClient: transport,
      accessToken: () async => _token,
    );
    Uint8List? downloaded;
    var abandoned = false, listExposedRows = false;
    try {
      final storage = sdk.storage.from('progress-private');
      await (() async {
        switch (probe) {
          case ProgressQaNegativeProbe.ownerRead:
          case ProgressQaNegativeProbe.foreignRead:
          case ProgressQaNegativeProbe.anonymousRead:
          case ProgressQaNegativeProbe.canonicalRead:
            downloaded = await storage.download(path).then((bytes) {
              if (abandoned) {
                bytes.fillRange(0, bytes.length, 0);
                throw StateError("Probe expired");
              }
              return bytes;
            });
          case ProgressQaNegativeProbe.sign:
            // Never follow, persist or return a signed capability, even if allowed.
            await storage.createSignedUrl(path, 60);
          case ProgressQaNegativeProbe.upsert:
            await storage.uploadBinary(
              path,
              jpeg!,
              fileOptions: const FileOptions(
                contentType: 'image/jpeg',
                upsert: true,
                cacheControl: '0',
              ),
              retryAttempts: 0,
            );
          case ProgressQaNegativeProbe.copy:
            await storage.copy(path, '$ownerId/$destinationId.jpg');
          case ProgressQaNegativeProbe.move:
            await storage.move(path, '$ownerId/$destinationId.jpg');
          case ProgressQaNegativeProbe.list:
            listExposedRows = (await storage.list(path: ownerId)).isNotEmpty;
        }
      })().timeout(const Duration(seconds: 15));
      if (!_isCurrent()) return ProgressQaProbeOutcome.unresolved;
      if (probe == ProgressQaNegativeProbe.ownerRead) {
        return progressClientJpegDescriptor(downloaded!)['p_sha256'] ==
                expectedSha256
            ? ProgressQaProbeOutcome.verifiedOwnerRead
            : ProgressQaProbeOutcome.unresolved;
      }
      // An empty list can be RLS filtering, not proof of denial or absence.
      return probe == ProgressQaNegativeProbe.list && !listExposedRows
          ? ProgressQaProbeOutcome.unresolved
          : ProgressQaProbeOutcome.unexpectedAllowed;
    } on StorageException {
      _failureKind = 'storageRejected';
      if (transport.signingAllowed) {
        return ProgressQaProbeOutcome.unexpectedAllowed;
      }
      if (!_isCurrent()) return ProgressQaProbeOutcome.unresolved;
      // Preserve HTTP-vs-semantic distinction; generic 400/404 is unresolved.
      final code = transport.semanticCode;
      if (transport.httpStatus == 401 || code == 'InvalidJWT') {
        return ProgressQaProbeOutcome.authenticationRejected;
      }
      final explicitDenial = {'AccessDenied', 'Unauthorized'}.contains(code);
      if ({'NoSuchKey', 'not_found'}.contains(code) &&
          {400, 404}.contains(transport.httpStatus)) {
        // Hosted RLS masks absence and denial alike. Requires an independently
        // verified ready object and a successful owner control on this APK.
        return ProgressQaProbeOutcome.maskedNotFound;
      }
      return transport.httpStatus == 403 || explicitDenial
          ? ProgressQaProbeOutcome.denied
          : ProgressQaProbeOutcome.unresolved;
    } catch (error) {
      _failureKind = error is TimeoutException
          ? 'timeout'
          : error is http.ClientException
          ? 'clientFailure'
          : error is StateError
          ? 'scopeOrTransportGuard'
          : 'otherFailure';
      if (transport.signingAllowed) {
        return ProgressQaProbeOutcome.unexpectedAllowed;
      }
      return ProgressQaProbeOutcome.unresolved;
    } finally {
      _httpStatus = transport.httpStatus;
      _semanticCode = transport.semanticCode;
      _transportStage = transport.stage;
      abandoned = true;
      downloaded?.fillRange(0, downloaded!.length, 0);
      transport.close();
      await sdk.dispose();
    }
  }

  void close() {
    _closed = true;
    _used = true;
    _inner.close();
  }

  @override
  String toString() => 'ProgressCandidateQaProbe(redacted)';
}

/// One old-session GET after normal app signout. The captured bearer never
/// leaves this object/SDK transport and is never persisted, refreshed or shown.
final class ProgressCandidateStaleSessionProbe {
  ProgressCandidateStaleSessionProbe._(
    this._captured,
    this._signedOut,
    this._clock,
    this._elapsed,
    this._expires,
    this._canonical,
  ) {
    _expiry = Timer(const Duration(minutes: 2), close);
  }

  factory ProgressCandidateStaleSessionProbe.captureFromCandidate({
    required SupabaseConfig config,
    required SupabaseClient client,
    required SupabaseProgressSessionSource source,
    required ProgressRuntimePolicy policy,
    bool canonical = false,
  }) {
    const owner = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
    if (!progressCandidateExtendedQaEnabled || source.scope?.ownerId != owner) {
      throw StateError('Stale-session QA closed');
    }
    final p = ProgressCandidateQaProbe.fromCandidate(
      config: config,
      client: client,
      source: source,
      policy: policy,
      anonymous: false,
    );
    try {
      final claims = jsonDecode(
        utf8.decode(
          base64Url.decode(base64Url.normalize(p._token!.split('.')[1])),
        ),
      );
      if (claims is! Map || claims['exp'] is! int) {
        throw StateError('Missing expiry');
      }
      final expiry = DateTime.fromMillisecondsSinceEpoch(
        (claims['exp'] as int) * 1000,
        isUtc: true,
      );
      if (expiry.difference(DateTime.now().toUtc()) <
          const Duration(seconds: 30)) {
        throw StateError('Session too short');
      }
      final watch = Stopwatch()..start();
      return ProgressCandidateStaleSessionProbe._(
        p,
        () => client.auth.currentSession == null && source.scope == null,
        () => DateTime.now().toUtc(),
        () => watch.elapsed,
        expiry,
        canonical,
      );
    } catch (_) {
      p.close();
      throw StateError('Stale-session QA unavailable');
    }
  }

  @visibleForTesting
  factory ProgressCandidateStaleSessionProbe.forSyntheticTests({
    required String origin,
    required http.Client inner,
    required String token,
    required String ownerId,
    required bool Function() capturedCurrent,
    required bool Function() signedOut,
    required DateTime Function() clock,
    required Duration Function() elapsed,
    required DateTime expires,
    bool canonical = false,
  }) => ProgressCandidateStaleSessionProbe._(
    ProgressCandidateQaProbe.forSyntheticTests(
      origin: origin,
      inner: inner,
      token: token,
      actorId: ownerId,
      isCurrent: capturedCurrent,
    ),
    signedOut,
    clock,
    elapsed,
    expires,
    canonical,
  );

  ProgressCandidateQaProbe? _captured;
  final bool Function() _signedOut;
  final DateTime Function() _clock;
  final Duration Function() _elapsed;
  final DateTime _expires;
  final bool _canonical;
  Timer? _expiry;
  bool _used = false;
  int? httpStatus;
  String? semanticCode;
  bool get available =>
      !_used &&
      _captured != null &&
      _elapsed() >= Duration.zero &&
      _elapsed() < const Duration(minutes: 2) &&
      _clock().isBefore(_expires);

  Future<ProgressQaProbeOutcome> sendAfterSignOut({
    required bool userConfirmed,
    required String ownerId,
    required String photoId,
    required String expectedSha256,
  }) async {
    final old = _captured;
    if (!userConfirmed ||
        !available ||
        old == null ||
        !_signedOut() ||
        old._current() ||
        old._actorId != ownerId ||
        photoId == progressQaProtectedPhoto) {
      throw StateError('Stale-session QA requires explicit signed-out binding');
    }
    _used = true;
    _captured = null;
    _expiry?.cancel();
    bool current() =>
        _signedOut() &&
        _elapsed() >= Duration.zero &&
        _elapsed() < const Duration(minutes: 2) &&
        _clock().isBefore(_expires);
    final probe = ProgressCandidateQaProbe._(
      old._origin,
      old._key,
      old._token,
      old._actorId,
      current,
      old._inner,
    );
    old._closed =
        true; // Transfer the borrowed transport; do not close it here.
    try {
      final outcome = await probe.run(
        probe: _canonical
            ? ProgressQaNegativeProbe.canonicalRead
            : ProgressQaNegativeProbe.ownerRead,
        ownerId: ownerId,
        photoId: photoId,
        expectedSha256: expectedSha256,
      );
      return outcome == ProgressQaProbeOutcome.verifiedOwnerRead
          ? ProgressQaProbeOutcome.unexpectedAllowed
          : outcome;
    } finally {
      httpStatus = probe.httpStatus;
      semanticCode = probe.semanticCode;
      probe.close();
    }
  }

  void close() {
    _used = true;
    _expiry?.cancel();
    _captured?.close();
    _captured = null;
  }

  @override
  String toString() => 'ProgressCandidateStaleSessionProbe(redacted)';
}

final class _OneRequestTransport extends http.BaseClient {
  _OneRequestTransport(
    this.inner,
    this.origin,
    this.key,
    this.token,
    this.current, {
    required this.readViaEdge,
  });
  final http.Client inner;
  final String origin, key;
  final String? token;
  final bool Function() current;
  final bool readViaEdge;
  bool sent = false, closed = false;
  ProgressQaTransportStage stage = ProgressQaTransportStage.notSent;
  int? httpStatus;
  String? semanticCode;
  bool signingAllowed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (closed ||
        sent ||
        !current() ||
        request.url.origin != origin ||
        request.url.userInfo.isNotEmpty ||
        request.url.hasFragment ||
        request.url.query.isNotEmpty ||
        !request.url.path.startsWith('/storage/v1/object/') ||
        request.headers['apikey'] != key ||
        request.headers['Authorization'] != 'Bearer ${token ?? key}') {
      throw StateError('Candidate probe transport closed.');
    }
    sent = true;
    final reading = request.method == 'GET';
    if (request.method == 'GET') {
      final parts = request.url.pathSegments;
      request =
          readViaEdge
                ? (http.Request(
                      'POST',
                      Uri.parse(
                        '$origin/functions/v1/noura-progress-photo-read',
                      ),
                    )
                    ..headers.addAll(request.headers)
                    ..headers['Content-Type'] = 'application/json'
                    ..body = jsonEncode({
                      'owner_id': parts[parts.length - 2],
                      'photo_id': parts.last.substring(
                        0,
                        parts.last.length - 4,
                      ),
                    }))
                : http.Request(
                    'GET',
                    request.url.replace(
                      path: request.url.path.replaceFirst(
                        '/storage/v1/object/',
                        '/storage/v1/object/authenticated/',
                      ),
                    ),
                  )
            ..headers.addAll(request.headers);
    }
    request.followRedirects = false;
    request.maxRedirects = 0;
    request.headers.remove('cookie');
    request.headers['Cache-Control'] = 'no-store';
    stage = ProgressQaTransportStage.sendStarted;
    final http.StreamedResponse response;
    try {
      response = await inner.send(request);
    } catch (_) {
      stage = ProgressQaTransportStage.sendFailed;
      rethrow;
    }
    stage = ProgressQaTransportStage.headersReceived;
    httpStatus = response.statusCode;
    if (closed ||
        !current() ||
        response.isRedirect ||
        response.headers.containsKey('location') ||
        response.headers.containsKey('set-cookie')) {
      await response.stream.listen((_) {}).cancel();
      throw StateError('Candidate probe response unavailable.');
    }
    httpStatus = response.statusCode;
    if (request.url.path.startsWith('/storage/v1/object/sign/') &&
        response.statusCode >= 200 &&
        response.statusCode < 300) {
      // The real capability response must never reach SDK parsing or logging.
      // Preserve the observed 2xx as unexpected allow, then discard its body.
      signingAllowed = true;
      var size = 0;
      await for (final chunk in response.stream) {
        size += chunk.length;
        if (size > 65536) {
          inner.close();
          break;
        }
      }
      throw StateError('Unexpected signing permission');
    }
    if (response.statusCode >= 400) {
      final bytes = <int>[];
      await for (final part in response.stream) {
        if (closed || !current() || bytes.length + part.length > 65536) {
          inner.close();
          throw StateError('Probe error unavailable');
        }
        bytes.addAll(part);
      }
      try {
        final body = jsonDecode(utf8.decode(bytes));
        if (body is Map &&
            {
              'AccessDenied',
              'Unauthorized',
              'InvalidJWT',
              'NoSuchKey',
              'not_found',
            }.contains(body['code'] ?? body['error'])) {
          semanticCode = (body['code'] ?? body['error']) as String;
        }
      } catch (_) {
        /* Missing/unrecognized semantics remain unresolved. */
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
      // Preserve real HTTP separately from semantic body fields. Do not give
      // the SDK raw error text that a configured SDK logger could print.
      final safe = utf8.encode(
        jsonEncode({
          'statusCode': response.statusCode,
          if (semanticCode != null) 'error': semanticCode,
          'message': 'QA request rejected',
        }),
      );
      stage = ProgressQaTransportStage.completed;
      return http.StreamedResponse(
        Stream.value(safe),
        response.statusCode,
        headers: const {'content-type': 'application/json'},
      );
    }
    var size = 0;
    return http.StreamedResponse(
      response.stream.map((part) {
        size += part.length;
        if (closed || !current() || size > (reading ? 5242880 : 65536)) {
          inner.close();
          throw StateError('Candidate probe response unavailable.');
        }
        return part;
      }),
      response.statusCode,
      headers: response.headers,
    );
  }

  @override
  void close() {
    closed = true;
    inner.close();
  }
}

/// Fault injection only AFTER the underlying operation returns. A lost ACK is
/// an exception, never a fabricated success. Existing journal/intent owns recovery.
final class ProgressQaLostAckIo implements ProgressDirectPhotoIo {
  ProgressQaLostAckIo.forSyntheticTests({
    required String backend,
    required this.inner,
    required this.afterUpload,
    required this.afterRemove,
  }) {
    _requireSyntheticOrigin(backend);
  }
  // Live installation is deliberately absent until the fault lane is approved.
  final ProgressDirectPhotoIo inner;
  final bool afterUpload, afterRemove;
  bool _uploadDropped = false, _removeDropped = false;
  @override
  Future<Map<String, dynamic>?> rpc(
    ProgressSessionScope s,
    String n,
    Map<String, dynamic> f,
  ) => inner.rpc(s, n, f);
  @override
  Future<Uint8List> download(ProgressSessionScope s, String path) =>
      inner.download(s, path);
  @override
  Future<void> upload(
    ProgressSessionScope s,
    String path,
    Uint8List jpeg,
  ) async {
    await inner.upload(s, path, jpeg);
    if (afterUpload && !_uploadDropped) {
      _uploadDropped = true;
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  @override
  Future<void> remove(ProgressSessionScope s, String path) async {
    await inner.remove(s, path);
    if (afterRemove && !_removeDropped) {
      _removeDropped = true;
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  @override
  void dispose() => inner.dispose();
}

void _requireSyntheticOrigin(String origin) {
  final u = Uri.parse(origin);
  if (!kDebugMode ||
      u.scheme != 'http' ||
      !{'127.0.0.1', '::1'}.contains(u.host) ||
      u.path.isNotEmpty ||
      u.userInfo.isNotEmpty ||
      u.hasQuery ||
      u.hasFragment) {
    throw StateError('Synthetic probe requires loopback.');
  }
}
