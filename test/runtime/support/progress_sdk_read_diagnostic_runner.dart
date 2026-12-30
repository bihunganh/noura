import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_r0_runner.dart' show R0Credential, r0Owners;
import 'progress_sdk_read_runner.dart'
    show SrScope, SrGuard, srCases, srCheck, SrFailure;
import 'progress_context_diagnostics.dart'
    show
        ContextCandidate,
        ContextSdkOutcome,
        ContextRunnerPolicy,
        classifyContextCandidate;

/// Separate producer: observes genuine SDK bytes without replacing its result.
/// No diagnostic RPC, proxy, mutation hook or raw response/error serialization.
final class _ContextTap {
  _ContextTap(
    this.requestId,
    this.actor,
    this.scope, {
    required this.offline,
    required this.clock,
    required this.limit,
  }) {
    scopeBefore = current();
  }
  final String requestId, actor;
  final ProgressSessionScope scope;
  final bool offline;
  final DateTime Function() clock;
  final int limit;
  final buffer = <int>[];
  final watch = Stopwatch();
  String? nonce;
  int? httpStatus;
  bool ended = false, overflow = false, disposeFailed = false;
  late final bool scopeBefore;
  ContextCandidate candidate = ContextCandidate.notObserved;
  ContextSdkOutcome outcome = ContextSdkOutcome.rejected;
  ContextRunnerPolicy policy = ContextRunnerPolicy.notReached;
  bool current() {
    try {
      return scope.isCurrent();
    } catch (_) {
      return false;
    }
  }

  void dispatch() {
    watch.start();
    candidate = ContextCandidate.responseIncomplete;
  }

  void request(List<int> bytes) {
    // The independent SrGuard has already checked the complete request body.
    final map = progressWireMap(progressDecodeJson(utf8.decode(bytes)));
    nonce = progressWireUuid(map['p_request_nonce']);
  }

  void status(int value) {
    httpStatus = value;
    if (value != 200) candidate = ContextCandidate.httpNon200;
  }

  void data(List<int> bytes) {
    if (ended || overflow || httpStatus != 200) return;
    if (buffer.length + bytes.length > limit) {
      buffer.clear();
      overflow = true;
      candidate = ContextCandidate.observerLimit;
      return;
    }
    buffer.addAll(bytes);
  }

  void done() {
    if (ended || overflow || httpStatus != 200) return;
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(buffer));
    } catch (_) {
      candidate = ContextCandidate.invalidJson;
      buffer.clear();
      return;
    }
    try {
      candidate = classifyContextCandidate(
        decoded,
        expectedOwner: scope.ownerId,
        expectedNonce: nonce!,
        receivedAtUtc: clock().toUtc(),
        elapsed: watch.elapsed,
      );
    } catch (_) {
      candidate = ContextCandidate.observerUnavailable;
    } finally {
      buffer.clear();
    }
  }

  void error() {
    if (!ended) {
      buffer.clear();
      candidate = ContextCandidate.responseIncomplete;
    }
  }

  Map<String, Object?> finish() {
    ended = true;
    buffer.clear();
    nonce = null;
    watch.stop();
    return {
      'version': 'noura-sr-context-observation-v1',
      'evidence_kind': offline
          ? 'SYNTHETIC_SDK_READ_CONTEXT_OBSERVATION_V1'
          : 'LIVE_SDK_READ_CONTEXT_OBSERVATION_V1',
      'request_id': requestId,
      'actor': actor,
      'candidate': candidate.name,
      'sdk_outcome': outcome.name,
      'runner_policy': policy.name,
      'scope_before': scopeBefore,
      'scope_after': current(),
      'dispose_failed': disposeFailed,
      'http_status': httpStatus,
    };
  }
}

final class _DiagOverrides extends HttpOverrides {
  _DiagOverrides(this.guard, this.active);
  final _ContextTap? Function() active;
  final SrGuard guard;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = (_) => 'DIRECT';
    guard.clients.add(client);
    return _DiagClient(client, guard, active());
  }
}

final class _DiagClient implements HttpClient {
  _DiagClient(this.inner, this.guard, this.tap);
  final _ContextTap? tap;
  final HttpClient inner;
  final SrGuard guard;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) async {
    final call = guard.reserve(method, uri);
    final observed = call['action'] == 'context' ? tap : null;
    if (observed != null) {
      srCheck(observed.requestId == call['id']);
      observed.dispatch();
    }
    final request = await inner.openUrl(method, uri);
    return _DiagRequest(request, guard, call, observed);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri u) => openUrl('POST', u);
  @override
  Future<HttpClientRequest> getUrl(Uri u) => openUrl('GET', u);
  @override
  void close({bool force = false}) {
    try {
      inner.close(force: force);
    } catch (_) {
      if (tap != null && !tap!.ended) tap!.disposeFailed = true;
      rethrow;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw const SrFailure();
}

final class _DiagRequest implements HttpClientRequest {
  _DiagRequest(this.inner, this.guard, this.call, this.tap) {
    inner.followRedirects = false;
    inner.maxRedirects = 0;
    inner.persistentConnection = false;
  }
  final HttpClientRequest inner;
  final SrGuard guard;
  final Map<String, dynamic> call;
  final _ContextTap? tap;
  final bytes = <int>[];
  bool sent = false;
  @override
  HttpHeaders get headers => inner.headers;
  @override
  bool get followRedirects => false;
  @override
  set followRedirects(bool v) => inner.followRedirects = false;
  @override
  int get maxRedirects => 0;
  @override
  set maxRedirects(int v) => inner.maxRedirects = 0;
  @override
  int get contentLength => inner.contentLength;
  @override
  set contentLength(int v) => inner.contentLength = v;
  @override
  bool get persistentConnection => false;
  @override
  set persistentConnection(bool v) => inner.persistentConnection = false;
  @override
  Encoding get encoding => utf8;
  @override
  set encoding(Encoding v) {
    srCheck(v == utf8);
  }

  @override
  void add(List<int> data) {
    srCheck(!sent && bytes.length + data.length <= 32768);
    bytes.addAll(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final data in stream.timeout(const Duration(seconds: 15))) {
      add(data);
    }
  }

  @override
  void write(Object? value) => add(utf8.encode('$value'));
  @override
  void writeln([Object? value = '']) => write('$value\n');
  @override
  void writeAll(Iterable objects, [String separator = '']) =>
      write(objects.join(separator));
  @override
  void writeCharCode(int value) => write(String.fromCharCode(value));
  @override
  Future<void> flush() async {}
  @override
  Future<HttpClientResponse> close() async {
    try {
      srCheck(!sent);
      guard.validate(call, headers, bytes);
      sent = true;
      tap?.request(bytes);
      if (bytes.isNotEmpty) inner.add(bytes);
      bytes.clear();
      final response = await inner.close();
      (call['entry'] as Map)['http_status'] = response.statusCode;
      tap?.status(response.statusCode);
      srCheck(response.statusCode == call['expected_http']);
      return tap == null ? response : _DiagResponse(response, tap!);
    } catch (_) {
      inner.abort(const SrFailure());
      rethrow;
    }
  }

  @override
  Future<HttpClientResponse> get done => inner.done;
  @override
  void abort([Object? error, StackTrace? stack]) =>
      inner.abort(const SrFailure());
  @override
  void addError(Object error, [StackTrace? stack]) => abort();
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const SrFailure();
}

final class _DiagResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _DiagResponse(this.inner, this.tap);
  final HttpClientResponse inner;
  final _ContextTap tap;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    return inner
        .transform(
          StreamTransformer<List<int>, List<int>>.fromHandlers(
            handleData: (data, sink) {
              tap.data(data);
              sink.add(data);
            },
            handleError: (Object error, StackTrace stack, sink) {
              tap.error();
              sink.addError(error, stack);
            },
            handleDone: (sink) {
              tap.done();
              sink.close();
            },
          ),
        )
        .listen(
          onData,
          onError: onError,
          onDone: onDone,
          cancelOnError: cancelOnError,
        );
  }

  @override
  int get statusCode => inner.statusCode;
  @override
  String get reasonPhrase => inner.reasonPhrase;
  @override
  int get contentLength => inner.contentLength;
  @override
  HttpHeaders get headers => inner.headers;
  @override
  bool get persistentConnection => inner.persistentConnection;
  @override
  bool get isRedirect => inner.isRedirect;
  @override
  List<RedirectInfo> get redirects => inner.redirects;
  @override
  HttpClientResponseCompressionState get compressionState =>
      inner.compressionState;
  @override
  HttpConnectionInfo? get connectionInfo => inner.connectionInfo;
  @override
  List<Cookie> get cookies => inner.cookies;
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const SrFailure();
}

final class ProgressSdkReadDiagnosticRunner {
  ProgressSdkReadDiagnosticRunner({
    required this.scope,
    required String publicKey,
  }) : config = SupabaseConfig(
         url: scope.json['target'] as String,
         publishableKey: publicKey,
       ),
       offline = false,
       observerClock = _utcNow,
       runnerClock = _utcNow,
       responseLimit = 4259840;
  ProgressSdkReadDiagnosticRunner.forTesting({
    required this.scope,
    required this.config,
    DateTime Function()? observerClock,
    DateTime Function()? runnerClock,
    this.responseLimit = 4259840,
  }) : offline = true,
       observerClock = observerClock ?? _utcNow,
       runnerClock = runnerClock ?? _utcNow {
    final u = Uri.parse(config.url);
    srCheck(
      u.scheme == 'http' &&
          {'127.0.0.1', '::1'}.contains(u.host) &&
          u.userInfo.isEmpty &&
          !u.hasQuery &&
          !u.hasFragment &&
          u.path.isEmpty &&
          responseLimit > 0 &&
          responseLimit <= 4259840,
    );
  }
  final SrScope scope;
  final SupabaseConfig config;
  static DateTime _utcNow() => DateTime.now().toUtc();
  final bool offline;
  final DateTime Function() observerClock, runnerClock;
  final int responseLimit;
  bool _used = false;
  _ContextTap? _active;
  final _diagnostics = <Map<String, Object?>>[];
  SrGuard? guard;
  Future<Map<String, dynamic>> run(
    Map<String, R0Credential> credentials,
  ) async {
    srCheck(
      !_used && !progressWritesEnabled && credentials.keys.join(',') == 'A,B',
    );
    _used = true;
    final g = guard = SrGuard(
      scope,
      Uri.parse(config.url),
      config.publishableKey,
      credentials,
    );
    final clients = <String, SupabaseClient>{},
        sources = <String, SupabaseProgressSessionSource>{},
        gateways = <String, SupabaseProgressGateway>{};
    final cases = {for (final c in srCases) c: 'NOT_RUN'};
    final cleanup = {
      for (final r in r0Owners.keys) r: 'NOT_ATTEMPTED_UNVERIFIED',
    };
    var stage = 'ENTRY', reason = 'NONE', core = false;
    return HttpOverrides.runWithHttpOverrides(() async {
      try {
        for (final role in r0Owners.keys) {
          stage = 'LOGIN_$role';
          final c = SupabaseClient(
            config.url,
            config.publishableKey,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          clients[role] = c;
          final cred = credentials[role]!;
          await c.auth
              .signInWithPassword(email: cred.email, password: cred.password)
              .timeout(const Duration(seconds: 15));
          g.register(role, c.auth.currentSession!);
          g.trace.last['binding'] = 'VERIFIED';
          stage = 'GET_USER_$role';
          final user = (await c.auth.getUser().timeout(
            const Duration(seconds: 15),
          )).user!;
          g.tokens.verify(role, user.id);
          g.trace.last['binding'] = 'VERIFIED';
          final source = SupabaseProgressSessionSource(c);
          sources[role] = source;
          stage = 'LEASE_$role';
          final ready = Completer<void>();
          void changed() {
            if (source.scope != null && !ready.isCompleted) {
              ready.complete();
            }
          }

          source.addListener(changed);
          try {
            changed();
            await ready.future.timeout(const Duration(seconds: 2));
          } finally {
            source.removeListener(changed);
          }
          final s = source.scope;
          srCheck(s != null && s.ownerId == r0Owners[role]);
          gateways[role] = offline
              ? SupabaseProgressGateway.forTesting(
                  config: config,
                  source: source,
                )
              : SupabaseProgressGateway(config: config, source: source);
        }
        cases['SR01'] = 'PASS';
        for (final step in scope.steps.sublist(4, 16)) {
          stage = step['id'] as String;
          final role = step['actor'] as String,
              gateway = gateways[role]!,
              s = sources[role]!.scope!;
          switch (step['action']) {
            case 'context':
              await _context(step, gateway, s);
            case 'read':
              final range = ProgressRange(
                ProgressDate.parse(step['date_range'][0] as String),
                ProgressDate.parse(step['date_range'][1] as String),
              );
              final read = await gateway.read(s, range);
              _calendar(read.calendar);
              _snapshot(read.snapshot, role, range);
            case 'lookup':
              final alias = step['command_reference']['alias'] as String;
              final result = await gateway.lookup(s, scope.command(alias));
              if (step['expected_outcome'] == 'not_found') {
                srCheck(
                  result.outcome == ProgressOutcome.notFound &&
                      result.saved == null,
                );
              } else {
                srCheck(
                  result.outcome == ProgressOutcome.applied &&
                      result.replayed &&
                      progressCanonicalJson(result.saved) ==
                          progressCanonicalJson(scope.expectedSaved(alias)),
                );
              }
          }
          g.trace.last['binding'] = 'VERIFIED';
        }
        stage = 'GATE_CHECK';
        for (final role in r0Owners.keys) {
          final gateway = gateways[role]!,
              s = sources[role]!.scope!,
              c = scope.command('A_METRIC_CREATE');
          final count = g.trace.length;
          var blocked = false;
          try {
            await gateway.preview(s, c);
          } catch (_) {
            blocked = true;
          }
          srCheck(blocked && count == g.trace.length);
          // Synthetic proof is deliberately ineligible; ordinary gate runs first.
          final p = ProgressServerPreview(
            command: c,
            ownerId: r0Owners['A']!,
            target: scope.expectedSaved('A_METRIC_CREATE'),
            warnings: [],
            previewId: '00000000-0000-0000-0000-000000000003',
            secret: '00000000-0000-0000-0000-000000000004',
            issuedAt: DateTime.now().toUtc(),
            expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 1)),
          );
          blocked = false;
          try {
            await gateway.execute(s, c, p);
          } catch (_) {
            blocked = true;
          }
          srCheck(blocked && count == g.trace.length);
        }
        for (final c in srCases) {
          cases[c] = 'PASS';
        }
        core = true;
        stage = 'COMPLETE';
      } catch (_) {
        reason = 'STOPPED_REDACTED';
        g.stopped = true;
      } finally {
        for (final gateway in gateways.values) {
          gateway.dispose();
        }
        for (final source in sources.values) {
          source.dispose();
        }
        for (final role in r0Owners.keys) {
          final c = clients[role];
          if (c != null && g.tokens.ownedCurrent(role, c.auth.currentSession)) {
            try {
              // Skip the unverified A/B cleanup slot without ever dispatching it.
              if (role == 'B' && g.cursor < 17) g.cursor = 17;
              await c.auth
                  .signOut(scope: SignOutScope.local)
                  .timeout(const Duration(seconds: 15));
              srCheck(
                g.trace.last['actor'] == role &&
                    g.trace.last['http_status'] == 204,
              );
              g.trace.last['binding'] = 'VERIFIED';
              cleanup[role] = 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF';
            } catch (_) {
              cleanup[role] = 'NOT_CONFIRMED';
            }
          }
          try {
            await c?.dispose();
          } catch (_) {
            reason = 'DISPOSE_FAILED';
          }
        }
        try {
          g.close();
        } catch (_) {
          // Preserve the collected trace/observations even if final transport close fails.
          reason = 'DISPOSE_FAILED';
        }
      }
      return {
        'status': core && reason == 'NONE'
            ? 'AWAITING_ADMIN_POSTFLIGHT'
            : 'STOPPED_NOT_PASS_SDK_READ',
        'evidence_kind': offline
            ? 'SYNTHETIC_SDK_READ_DIAGNOSTIC_LOOPBACK'
            : 'LIVE_SDK_READ_DIAGNOSTIC_HTTP',
        'cases': cases,
        'context_diagnostics': _diagnostics,
        'request_trace': g.trace,
        'cleanup': cleanup,
        'stage': stage,
        'reason': reason,
        'flutter_write_gate': false,
        'pending_writes': 0,
        'storage_operations': 0,
        'old_expired_attempt_retired': false,
      };
    }, _DiagOverrides(g, () => _active));
  }

  Future<void> _context(
    Map<String, dynamic> step,
    SupabaseProgressGateway gateway,
    ProgressSessionScope scope,
  ) async {
    final tap = _active = _ContextTap(
      step['id'] as String,
      step['actor'] as String,
      scope,
      offline: offline,
      clock: observerClock,
      limit: responseLimit,
    );
    try {
      final calendar = await gateway.context(scope);
      tap.outcome = calendar == null
          ? ContextSdkOutcome.nullCalendar
          : ContextSdkOutcome.accepted;
      if (calendar == null) {
        tap.policy = ContextRunnerPolicy.missingCalendar;
      } else if (calendar.timezone != 'UTC' ||
          calendar.preferenceVersion != 1) {
        tap.policy = ContextRunnerPolicy.utcVersionMismatch;
      } else {
        tap.policy = calendar.expiresAtUtc.isAfter(runnerClock().toUtc())
            ? ContextRunnerPolicy.candidate
            : ContextRunnerPolicy.expiredAtRunnerClock;
      }
      srCheck(tap.policy == ContextRunnerPolicy.candidate);
    } finally {
      _active = null;
      _diagnostics.add(tap.finish());
    }
  }

  void _calendar(ProgressCalendar? c) {
    srCheck(
      c != null &&
          c.timezone == 'UTC' &&
          c.preferenceVersion == 1 &&
          c.expiresAtUtc.isAfter(DateTime.now().toUtc()),
    );
  }

  void _snapshot(ProgressSnapshot s, String role, ProgressRange range) {
    final expected = scope.json['namespace'];
    final phases =
        (expected['phases'] as List)
            .where((p) => p['actor'] == role)
            .map((p) => p['row'])
            .toList()
          ..sort(
            (a, b) => '${a['start_date']}/${a['id']}'.compareTo(
              '${b['start_date']}/${b['id']}',
            ),
          );
    final metrics = (expected['metrics'] as List)
        .where(
          (p) =>
              p['actor'] == role &&
              range.contains(ProgressDate.parse(p['row']['date'] as String)),
        )
        .map((p) => p['row'])
        .toList();
    srCheck(
      s.ownerId == r0Owners[role] &&
          s.phases.length == phases.length &&
          s.metrics.length == metrics.length &&
          s.photos.isEmpty,
    );
    for (var i = 0; i < phases.length; i++) {
      final a = s.phases[i], b = phases[i];
      srCheck(
        a.id == b['id'] &&
            a.ownerId == b['owner_id'] &&
            a.version == b['version'] &&
            a.deleted == b['deleted'] &&
            a.range.start.value == b['start_date'] &&
            a.range.end.value == b['end_date'] &&
            a.name == b['name'] &&
            a.objective == b['objective'] &&
            a.note == b['note'],
      );
    }
    for (var i = 0; i < metrics.length; i++) {
      final a = s.metrics[i], b = metrics[i];
      srCheck(
        a.id == b['id'] &&
            a.ownerId == b['owner_id'] &&
            a.version == b['version'] &&
            a.deleted &&
            a.date.value == b['date'] &&
            a.timezoneSnapshot == b['timezone_snapshot'] &&
            a.weight == null &&
            a.waist == null,
      );
    }
  }
}
