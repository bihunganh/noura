import 'package:flutter/foundation.dart';
import 'progress_candidate_faults.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart'
    show PostgrestClientOptions;

import '../../../core/config/progress_dev_origin.dart';

const progressCandidatePostgrestOptions = PostgrestClientOptions(
  retryEnabled: false,
);

/// One candidate process: all SDK/RPC/Storage clients borrow the same budget.
/// No credentials, URLs, bodies or durable audit state. Not a backend authority.
/// Restarts reset RAM, so the later QA manifest must separately bound starts.
final class ProgressCandidateRequestBudget {
  ProgressCandidateRequestBudget._(
    this.origin,
    this._elapsed,
    this._qaProbes, [
    this.qaFaults,
  ]);

  factory ProgressCandidateRequestBudget.forCandidate() {
    if (!kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !const bool.fromEnvironment('NOURA_PROGRESS_CANDIDATE_START_AUTH')) {
      throw StateError('Candidate HTTP budget closed.');
    }
    final watch = Stopwatch()..start();
    return ProgressCandidateRequestBudget._(
      progressMediaOrigin,
      () => watch.elapsed,
      const bool.fromEnvironment('NOURA_PROGRESS_CANDIDATE_QA_PROBES'),
      progressCandidateQaLauncherEnabled
          ? ProgressCandidateFaults.forCandidate()
          : null,
    );
  }

  @visibleForTesting
  factory ProgressCandidateRequestBudget.forSyntheticTests({
    required String origin,
    required Duration Function() elapsed,
    bool qaProbes = false,
  }) {
    final u = Uri.parse(origin);
    if (u.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(u.host) ||
        u.path.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty) {
      throw StateError('Synthetic budget requires loopback.');
    }
    return ProgressCandidateRequestBudget._(origin, elapsed, qaProbes);
  }

  static const maxRequests = 120;
  static const maxLogins = 3;
  static const maxLogouts = 3;
  static const activeDuration = Duration(minutes: 45);
  final String origin;
  final Duration Function() _elapsed;
  final bool _qaProbes;
  final ProgressCandidateFaults? qaFaults;
  int _forwarded = 0, _logins = 0, _logouts = 0;
  bool _workStopped = false;
  int get forwarded => _forwarded;
  int get logins => _logins;
  int get logouts => _logouts;
  bool get workStopped => _workStopped;

  /// Closing a borrowed HTTP client never resets the shared process budget.
  http.Client wrap(http.Client inner) =>
      _CandidateHttp(qaFaults?.wrap(inner) ?? inner, this);

  void _admit(http.BaseRequest r) {
    final u = r.url;
    final clean = u.origin == origin && u.userInfo.isEmpty && !u.hasFragment;
    final q = u.queryParametersAll;
    bool exactQuery(String key, String value) =>
        q.length == 1 && q[key]?.length == 1 && q[key]!.single == value;
    final logout =
        clean &&
        r.method == 'POST' &&
        u.path == '/auth/v1/logout' &&
        exactQuery('scope', 'local');
    // Reserve cleanup capacity, including after expiry or an unexpected route.
    // Logout revokes this session only; it never deletes Progress journals.
    if (logout && _logouts < maxLogouts && _forwarded < maxRequests) {
      _logouts++;
      _forwarded++;
      return;
    }
    final age = _elapsed();
    if (!clean ||
        _workStopped ||
        age < Duration.zero ||
        age >= activeDuration ||
        _forwarded - _logouts >= maxRequests - maxLogouts) {
      _workStopped = true;
      throw StateError('Candidate request scope exhausted.');
    }
    final login =
        r.method == 'POST' &&
        u.path == '/auth/v1/token' &&
        exactQuery('grant_type', 'password') &&
        _logins < maxLogins;
    final profile =
        r.method == 'GET' &&
        u.path == '/rest/v1/profiles' &&
        exactQuery('select', 'onboarding_completed_at,nickname');
    final rpc =
        r.method == 'POST' &&
        u.query.isEmpty &&
        {
          '/rest/v1/rpc/read_progress_context',
          '/rest/v1/rpc/read_progress_snapshot',
          '/rest/v1/rpc/preview_progress_mutation',
          '/rest/v1/rpc/execute_progress_mutation',
          '/rest/v1/rpc/lookup_progress_receipt',
          '/rest/v1/rpc/sdk_photo_reserve',
          '/rest/v1/rpc/sdk_photo_begin',
          '/rest/v1/rpc/sdk_photo_inspect',
          '/rest/v1/rpc/sdk_photo_delete',
        }.contains(u.path);
    final objectPath = RegExp(
      r'^/storage/v1/object/progress-private/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}/[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\.jpg$',
    );
    final objectAccess =
        objectPath.hasMatch(u.path) &&
        (r.method == 'GET' ||
            (r.method == 'POST' &&
                (r.headers['x-upsert'] == 'false' ||
                    (_qaProbes && r.headers['x-upsert'] == 'true'))));
    final authenticatedRead =
        r.method == 'GET' &&
        u.path.startsWith('/storage/v1/object/authenticated/') &&
        objectPath.hasMatch(u.path.replaceFirst('/authenticated/', '/'));
    final probeAccess =
        _qaProbes &&
        r.method == 'POST' &&
        (u.path == '/storage/v1/object/list/progress-private' ||
            u.path == '/storage/v1/object/copy' ||
            u.path == '/storage/v1/object/move' ||
            RegExp(
              r'^/storage/v1/object/sign/progress-private/[0-9a-f-]{36}/[0-9a-f-]{36}\.jpg$',
            ).hasMatch(u.path));
    final storage =
        u.query.isEmpty &&
        (objectAccess ||
            authenticatedRead ||
            probeAccess ||
            (r.method == 'DELETE' &&
                u.path == '/storage/v1/object/progress-private'));
    final edgeRead =
        r.method == 'POST' &&
        u.query.isEmpty &&
        u.path == '/functions/v1/noura-progress-photo-read';
    if (!(login || profile || rpc || storage || edgeRead)) {
      _workStopped = true;
      throw StateError('Candidate request outside scope.');
    }
    if (login) _logins++;
    _forwarded++;
  }
}

final class _CandidateHttp extends http.BaseClient {
  _CandidateHttp(this._inner, this._budget);
  final http.Client _inner;
  final ProgressCandidateRequestBudget _budget;
  bool _closed = false;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (_closed) throw StateError('Candidate HTTP client closed.');
    _budget._admit(request);
    request.followRedirects = false;
    request.maxRedirects = 0;
    request.headers.remove('cookie');
    request.headers['Cache-Control'] = 'no-store';
    final http.StreamedResponse response;
    try {
      response = await _inner.send(request);
    } catch (_) {
      if (request.url.path.startsWith('/auth/v1/')) _budget._workStopped = true;
      rethrow;
    }
    if (request.url.path.startsWith('/auth/v1/') &&
        response.statusCode >= 400) {
      _budget._workStopped = true;
    }
    // Do not discard a valid in-flight ACK because admission expired later.
    if (response.isRedirect || response.headers.containsKey('location')) {
      await response.stream.listen((_) {}).cancel();
      throw StateError('Candidate redirect denied.');
    }
    // Auth uses bearer tokens from the response body. Discard infrastructure
    // cookies without rejecting the token response or allowing cookie replay.
    final headers = Map<String, String>.of(response.headers)
      ..removeWhere((name, _) => name.toLowerCase() == 'set-cookie');
    return http.StreamedResponse(
      response.stream,
      response.statusCode,
      headers: headers,
      contentLength: response.contentLength,
      reasonPhrase: response.reasonPhrase,
      request: response.request ?? request,
      persistentConnection: response.persistentConnection,
    );
  }

  @override
  void close() {
    if (!_closed) {
      _closed = true;
      _inner.close();
    }
  }
}
