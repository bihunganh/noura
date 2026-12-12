import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'progress_context_diagnostics.dart';
import 'progress_issued_time_observation.dart';
import 'progress_r0_runner.dart' show R0Credential, R0NetworkGuard, r0Owners;

const issuedTimeAliasA = 'hunganh@example.com';

/// Negative-control entry. Real production construction requires the permit below.
Never issuedTimeB2ClosedEntry() => throw const IssuedTimeFailure();

/// Four slots counted before sockets. Exact DEV only with a production permit.
final class IssuedTimeB2Guard {
  IssuedTimeB2Guard(
    this.origin,
    this.key,
    this.credential, {
    this.elapsedOverride,
    this.offline = true,
  }) : tokens = R0NetworkGuard(origin, key) {
    issuedNeed(
      origin.userInfo.isEmpty &&
          !origin.hasQuery &&
          !origin.hasFragment &&
          (origin.path.isEmpty || origin.path == '/'),
    );
    issuedNeed(
      offline
          ? origin.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(origin.host)
          : origin == Uri.parse(issuedTimeB2Target),
    );
    issuedNeed(
      credential.email == issuedTimeAliasA &&
          credential.password.isNotEmpty &&
          credential.password.length <= 4096 &&
          (!offline || credential.password.startsWith('synthetic-')),
    );
  }
  final bool offline;
  final Uri origin;
  final String key;
  final R0Credential credential;
  final Duration Function()? elapsedOverride;
  Duration get elapsed => elapsedOverride?.call() ?? watch.elapsed;
  final R0NetworkGuard tokens;
  final clients = <HttpClient>[];
  final trace = <Map<String, dynamic>>[];
  final watch = Stopwatch()..start();
  int cursor = 0;
  bool stopped = false, unresolved = false, closed = false;
  bool simulateContextDisposeFailure = false;
  Session? session;
  Map<String, dynamic>? _pending;
  final nonces = <String>{};
  Map<String, dynamic> reserve(String method, Uri uri) {
    issuedNeed(
      !closed &&
          !unresolved &&
          _pending == null &&
          elapsed < const Duration(seconds: 120),
    );
    issuedNeed(
      uri.scheme == origin.scheme &&
          uri.host == origin.host &&
          uri.port == origin.port &&
          uri.userInfo.isEmpty &&
          !uri.hasFragment,
    );
    final cleanup =
        method == 'POST' &&
        uri.path == '/auth/v1/logout' &&
        uri.query == 'scope=local';
    if (cleanup) {
      issuedNeed(session != null && tokens.ownedCurrent('A', session));
      if (cursor < 3) {
        cursor = 3;
      }
    } else {
      issuedNeed(!stopped && elapsed < const Duration(seconds: 90));
    }
    const routes = [
      ('POST', '/auth/v1/token', 'grant_type=password'),
      ('GET', '/auth/v1/user', ''),
      ('POST', '/rest/v1/rpc/read_progress_context', ''),
      ('POST', '/auth/v1/logout', 'scope=local'),
    ];
    issuedNeed(cursor < 4 && routes[cursor] == (method, uri.path, uri.query));
    if (cursor > 0) {
      issuedNeed(session != null);
    }
    if (cursor > 1) {
      tokens.token('A');
    }
    final call = <String, dynamic>{
      'id': 'ITQ0${cursor + 1}',
      'entry': <String, dynamic>{
        'request_id': 'ITQ0${cursor + 1}',
        'http_status': null,
        'response_complete': false,
        'binding': 'NONE',
        'dispatched': false,
      },
    };
    cursor++;
    trace.add(call['entry'] as Map<String, dynamic>);
    _pending = call;
    return call;
  }

  void validate(
    Map<String, dynamic> call,
    HttpHeaders headers,
    List<int> bytes,
  ) {
    issuedNeed(
      identical(call, _pending) &&
          !unresolved &&
          elapsed < const Duration(seconds: 120),
    );
    issuedNeed(headers.value('apikey') == key);
    final first = call['id'] == 'ITQ01';
    issuedNeed(
      headers.value('authorization') ==
          'Bearer ${first ? key : session!.accessToken}',
    );
    final body = bytes.isEmpty
        ? <String, dynamic>{}
        : progressWireMap(progressDecodeJson(utf8.decode(bytes)));
    if (first) {
      progressWireKeys(
        body,
        ['email', 'password'],
        ['email', 'password', 'gotrue_meta_security'],
      );
      issuedNeed(
        body['email'] == credential.email &&
            body['password'] == credential.password,
      );
      if (body.containsKey('gotrue_meta_security')) {
        issuedNeed(
          {
            '{}',
            '{"captcha_token":null}',
          }.contains(progressCanonicalJson(body['gotrue_meta_security'])),
        );
      }
    } else if (call['id'] == 'ITQ03') {
      tokens.token('A');
      (call['entry'] as Map)['binding'] = 'VERIFIED';
      progressWireKeys(body, ['p_request_nonce']);
      issuedNeed(nonces.add(progressWireUuid(body['p_request_nonce'])));
    } else {
      issuedNeed(body.isEmpty);
      if (call['id'] == 'ITQ04') (call['entry'] as Map)['binding'] = 'VERIFIED';
    }
    call['validated'] = true;
  }

  void dispatched(Map<String, dynamic> call) {
    issuedNeed(
      identical(call, _pending) &&
          !unresolved &&
          call['validated'] == true &&
          (call['entry'] as Map)['dispatched'] == false,
    );
    (call['entry'] as Map)['dispatched'] = true;
  }

  void complete(Map<String, dynamic> call) {
    if (!identical(call, _pending) || unresolved) return;
    (call['entry'] as Map)['response_complete'] = true;
    _pending = null;
  }

  void failed(Map<String, dynamic> call) {
    if (identical(call, _pending)) {
      if ((call['entry'] as Map)['dispatched'] == true) unresolved = true;
      _pending = null;
    }
    stopped = true;
  }

  void stop() {
    stopped = true;
    if (_pending != null) failed(_pending!);
  }

  void register(Session value) {
    tokens.register('A', value);
    issuedNeed(
      value.expiresAt != null &&
          value.expiresAt! -
                  DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 >=
              720,
    );
    session = value;
    trace.last['binding'] = 'VERIFIED';
  }

  void verify(String owner) {
    tokens.verify('A', owner);
    trace.last['binding'] = 'VERIFIED';
  }

  void close() {
    closed = true;
    for (final c in clients) {
      c.close(force: true);
    }
    clients.clear();
  }
}

final class _IssuedTap {
  _IssuedTap(this.observation, this.scope);
  final IssuedTimeObservation observation;
  final ProgressSessionScope scope;
  final buffer = <int>[];
  String? nonce;
  bool ended = false, overflow = false;
  int? httpStatus;
  bool get disposeFailed => observation.disposeFailed;
  set disposeFailed(bool v) => observation.disposeFailed = v;
  void dispatch() => observation.dispatch();
  void request(List<int> bytes) => nonce = progressWireUuid(
    progressWireMap(progressDecodeJson(utf8.decode(bytes)))['p_request_nonce'],
  );
  void status(int code) {
    if (ended) return;
    httpStatus = observation.httpStatus = code;
    if (code != 200) observation.candidate = ContextCandidate.httpNon200;
  }

  void data(List<int> bytes) {
    if (ended || overflow || httpStatus != 200) return;
    if (buffer.length + bytes.length > 4259840) {
      overflow = true;
      buffer.clear();
      observation.candidate = ContextCandidate.observerLimit;
      return;
    }
    buffer.addAll(bytes);
  }

  void done() {
    if (ended || overflow || httpStatus != 200) return;
    Object? raw;
    try {
      raw = jsonDecode(utf8.decode(buffer));
    } catch (_) {
      observation.candidate = ContextCandidate.invalidJson;
      buffer.clear();
      return;
    }
    try {
      observation.observe(raw, owner: scope.ownerId, nonce: nonce!);
    } catch (_) {
      observation.candidate = ContextCandidate.observerUnavailable;
    } finally {
      buffer.clear();
    }
  }

  void error() {
    buffer.clear();
    if (!ended) observation.candidate = ContextCandidate.responseIncomplete;
  }

  void end() {
    ended = true;
    buffer.clear();
    nonce = null;
  }
}

final class _IssuedOverrides extends HttpOverrides {
  _IssuedOverrides(this.guard, this.active);
  final IssuedTimeB2Guard guard;
  final _IssuedTap? Function() active;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = (_) => 'DIRECT';
    guard.clients.add(client);
    return _IssuedClient(client, guard, active());
  }
}

final class _IssuedClient implements HttpClient {
  _IssuedClient(this.inner, this.guard, this.tap);
  final _IssuedTap? tap;
  final HttpClient inner;
  final IssuedTimeB2Guard guard;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) async {
    final call = guard.reserve(method, uri);
    final observed = call['id'] == 'ITQ03' ? tap : null;
    if (observed != null) {
      issuedNeed(call['id'] == 'ITQ03');
      observed.dispatch();
    }
    try {
      final request = await inner.openUrl(method, uri);
      return _IssuedRequest(request, guard, call, observed);
    } catch (_) {
      guard.failed(call);
      throw const IssuedTimeFailure();
    }
  }

  @override
  Future<HttpClientRequest> postUrl(Uri u) => openUrl('POST', u);
  @override
  Future<HttpClientRequest> getUrl(Uri u) => openUrl('GET', u);
  @override
  void close({bool force = false}) {
    try {
      inner.close(force: force);
      if (tap != null && !tap!.ended && guard.simulateContextDisposeFailure) {
        throw const IssuedTimeFailure();
      }
    } catch (_) {
      if (tap != null && !tap!.ended) tap!.disposeFailed = true;
      rethrow;
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw const IssuedTimeFailure();
}

final class _IssuedRequest implements HttpClientRequest {
  _IssuedRequest(this.inner, this.guard, this.call, this.tap) {
    inner.followRedirects = false;
    inner.maxRedirects = 0;
    inner.persistentConnection = false;
  }
  final HttpClientRequest inner;
  final IssuedTimeB2Guard guard;
  final Map<String, dynamic> call;
  final _IssuedTap? tap;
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
    issuedNeed(v == utf8);
  }

  @override
  void add(List<int> data) {
    issuedNeed(!sent && bytes.length + data.length <= 32768);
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
      issuedNeed(!sent);
      guard.validate(call, headers, bytes);
      sent = true;
      tap?.request(bytes);
      guard.dispatched(call);
      if (bytes.isNotEmpty) inner.add(bytes);
      bytes.clear();
      final response = await inner.close();
      issuedNeed(!guard.closed && !guard.unresolved);
      (call['entry'] as Map)['http_status'] = response.statusCode;
      tap?.status(response.statusCode);
      return _IssuedResponse(response, guard, call, tap);
    } catch (_) {
      guard.failed(call);
      inner.abort(const IssuedTimeFailure());
      throw const IssuedTimeFailure();
    }
  }

  @override
  Future<HttpClientResponse> get done => throw const IssuedTimeFailure();
  @override
  void abort([Object? error, StackTrace? stack]) =>
      inner.abort(const IssuedTimeFailure());
  @override
  void addError(Object error, [StackTrace? stack]) => abort();
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw const IssuedTimeFailure();
}

final class _IssuedResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _IssuedResponse(this.inner, this.guard, this.call, this.tap);
  final HttpClientResponse inner;
  final IssuedTimeB2Guard guard;
  final Map<String, dynamic> call;
  final _IssuedTap? tap;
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
              tap?.data(data);
              sink.add(data);
            },
            handleError: (Object error, StackTrace stack, sink) {
              tap?.error();
              guard.failed(call);
              sink.addError(error, stack);
            },
            handleDone: (sink) {
              tap?.done();
              guard.complete(call);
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
  dynamic noSuchMethod(Invocation invocation) =>
      throw const IssuedTimeFailure();
}

/// Offline constructor remains literal-loopback. Production requires a verified
/// own-PID permit; no testing hooks or endpoint override exist in production.
final class ProgressIssuedTimeB2Runner {
  ProgressIssuedTimeB2Runner.offline({
    required this.config,
    DateTime Function()? clock,
    DateTime Function()? policyClock,
    this.beforeContext,
    this.simulateContextDisposeFailure = false,
  }) : observation = IssuedTimeObservation(clock: clock),
       _policyClock = policyClock ?? _now,
       offline = true,
       _permit = null {
    final uri = Uri.parse(config.url);
    issuedNeed(
      uri.scheme == 'http' &&
          {'127.0.0.1', '::1'}.contains(uri.host) &&
          config.publishableKey.startsWith('sb_publishable_synthetic_'),
    );
  }
  ProgressIssuedTimeB2Runner.production({
    required IssuedTimeB2Permit permit,
    required String publicKey,
  }) : offline = false,
       _permit = permit,
       config = SupabaseConfig(
         url: issuedTimeB2Target,
         publishableKey: publicKey,
       ),
       observation = IssuedTimeObservation(),
       _policyClock = _now,
       beforeContext = null,
       simulateContextDisposeFailure = false {
    permit._consume();
    issuedNeed(config.isValid);
  }
  final bool offline;
  final IssuedTimeB2Permit? _permit;
  Map<String, Object?> _finishObservation() {
    final value = observation.finish();
    return offline
        ? value
        : Map<String, Object?>.unmodifiable({
            ...value,
            'evidence_kind': 'LIVE_ISSUED_TIME_CONTEXT_V1',
          });
  }

  static DateTime _now() => DateTime.now().toUtc();
  final SupabaseConfig config;
  final Future<void> Function(SupabaseClient)? beforeContext;
  final bool simulateContextDisposeFailure;
  final IssuedTimeObservation observation;
  final DateTime Function() _policyClock;
  IssuedTimeB2Guard? guard;
  _IssuedTap? _active;
  bool _used = false;
  Future<Map<String, Object?>> run(R0Credential credential) async {
    issuedNeed(!_used && !progressWritesEnabled);
    if (!offline) {
      _permit!.check();
    }
    _used = true;
    final g = guard = IssuedTimeB2Guard(
      Uri.parse(config.url),
      config.publishableKey,
      credential,
      offline: offline,
    );
    g.simulateContextDisposeFailure = simulateContextDisposeFailure;
    SupabaseClient? client;
    SupabaseProgressSessionSource? source;
    SupabaseProgressGateway? gateway;
    var stage = 'ENTRY', reason = 'NONE', cleanup = 'NOT_ATTEMPTED_UNVERIFIED';
    Map<String, Object?>? timing;
    return HttpOverrides.runWithHttpOverrides(() async {
      try {
        stage = 'LOGIN';
        client = SupabaseClient(
          config.url,
          config.publishableKey,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        await client!.auth
            .signInWithPassword(
              email: credential.email,
              password: credential.password,
            )
            .timeout(const Duration(seconds: 15));
        issuedNeed(
          g.trace.last['http_status'] == 200 &&
              g.trace.last['response_complete'] == true,
        );
        g.register(client!.auth.currentSession!);
        stage = 'GET_USER';
        final user = (await client!.auth.getUser().timeout(
          const Duration(seconds: 15),
        )).user;
        issuedNeed(g.trace.last['http_status'] == 200 && user != null);
        g.verify(user!.id);
        source = SupabaseProgressSessionSource(client!);
        final ready = Completer<void>();
        void changed() {
          if (source!.scope != null && !ready.isCompleted) ready.complete();
        }

        source!.addListener(changed);
        try {
          changed();
          await ready.future.timeout(const Duration(seconds: 2));
        } finally {
          source!.removeListener(changed);
        }
        final scope = source!.scope!;
        issuedNeed(scope.ownerId == r0Owners['A']);
        stage = 'CONTEXT';
        await beforeContext?.call(client!);
        final tap = _active = _IssuedTap(observation, scope);
        observation.scopeBefore = scope.isCurrent();
        // Same frozen SDK, no mutation flag. Production factory stays unchanged.
        gateway = offline
            ? SupabaseProgressGateway.forTesting(
                config: config,
                source: source!,
                clock: observation.sdkClock,
              )
            : SupabaseProgressGateway(
                config: config,
                source: source!,
                clock: observation.sdkClock,
              );
        try {
          final calendar = await gateway!
              .context(scope)
              .timeout(const Duration(seconds: 15));
          observation.outcome = calendar == null
              ? ContextSdkOutcome.nullCalendar
              : ContextSdkOutcome.accepted;
          observation.policy = calendar == null
              ? ContextRunnerPolicy.missingCalendar
              : calendar.timezone != 'UTC' || calendar.preferenceVersion != 1
              ? ContextRunnerPolicy.utcVersionMismatch
              : calendar.expiresAtUtc.isAfter(_policyClock())
              ? ContextRunnerPolicy.candidate
              : ContextRunnerPolicy.expiredAtRunnerClock;
          issuedNeed(observation.policy == ContextRunnerPolicy.candidate);
          stage = 'COMPLETE';
        } finally {
          observation.scopeAfter = scope.isCurrent();
          tap.end();
          _active = null;
          timing = _finishObservation();
        }
      } catch (_) {
        reason = 'STOPPED_REDACTED';
        g.stop();
      } finally {
        gateway?.dispose();
        source?.dispose();
        if (!g.unresolved &&
            client != null &&
            g.tokens.ownedCurrent('A', client!.auth.currentSession)) {
          try {
            await client!.auth
                .signOut(scope: SignOutScope.local)
                .timeout(const Duration(seconds: 15));
            issuedNeed(
              g.trace.last['request_id'] == 'ITQ04' &&
                  g.trace.last['http_status'] == 204 &&
                  g.trace.last['response_complete'] == true,
            );
            cleanup = 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF';
          } catch (_) {
            g.stop();
            cleanup = 'NOT_CONFIRMED';
          }
        }
        try {
          await client?.dispose();
        } catch (_) {
          reason = 'DISPOSE_FAILED';
        }
        try {
          g.close();
        } catch (_) {
          reason = 'DISPOSE_FAILED';
        }
      }
      timing ??= _finishObservation();
      return {
        'evidence_kind': offline
            ? 'SYNTHETIC_ISSUED_TIME_RUN_V1'
            : 'LIVE_ISSUED_TIME_RUN_V1',
        'status': offline ? 'OFFLINE_REVIEW_REQUIRED' : 'LIVE_REVIEW_REQUIRED',
        'stage': stage,
        'reason': reason,
        'timing': timing,
        'trace': List<Map<String, dynamic>>.unmodifiable(
          g.trace.map(
            (q) =>
                Map<String, dynamic>.unmodifiable(Map<String, dynamic>.of(q)),
          ),
        ),
        'cleanup': cleanup,
        'unresolved_call': g.unresolved,
        'flutter_write_gate': false,
        'fixture_writes': 0,
        'Storage_operations': 0,
        'M3': 'PARTIAL',
      };
    }, _IssuedOverrides(g, () => _active));
  }
}

const issuedTimeB2Target = 'https://wuhxwgbhioooibquvbrt.supabase.co';

/// Private constructor: a JSON map/bool cannot grant this capability.
final class IssuedTimeB2Permit {
  IssuedTimeB2Permit._(this.runId, this.packetSha256, this.processId);
  final String runId, packetSha256;
  final int processId;
  bool _claimed = false;
  void _consume() {
    check();
    issuedNeed(!_claimed);
    _claimed = true;
  }

  final _age = Stopwatch()..start();
  void check() => issuedNeed(
    processId == pid && _age.elapsed < const Duration(seconds: 120),
  );
}

/// Checks all authority and source/preflight/claim bindings before credentials,
/// exclusive own-PID marker, and checks again before returning a capability.
Future<IssuedTimeB2Permit> acquireIssuedTimeB2Permit({
  required String capsule,
  required String preflight,
  required String directory,
}) async {
  final args = [
    '-B',
    'tools/progress_runtime/issued_time_b2_retry1_runner.py',
    '--capsule',
    capsule,
    '--preflight',
    preflight,
    '--claim',
    '$directory/claim.json',
  ];
  Future<void> verify(String mode) async {
    final result = await Process.run('C:/Python314/python.exe', [
      ...args,
      mode,
      if (mode == '--child-check') ...['--child-pid', '$pid'],
    ]).timeout(const Duration(seconds: 15));
    issuedNeed(
      result.exitCode == 0 &&
          result.stdout.toString().trim() == 'B2_CHECK_PASS',
    );
  }

  await verify('--preauth-check');
  final claim = progressWireMap(
    progressDecodeJson(await File('$directory/claim.json').readAsString()),
  );
  final run = progressWireUuid(claim['run_id']);
  final sha = progressWireText(claim['packet_sha256']);
  issuedNeed(RegExp(r'^[0-9a-f]{64}$').hasMatch(sha));
  final marker = File('$directory/started.json');
  await marker.create(exclusive: true);
  await marker.writeAsString(
    jsonEncode({
      'run_id': run,
      'pid': pid,
      'status': 'B2_ENTRY_STARTED_DO_NOT_REPEAT',
    }),
    flush: true,
  );
  await verify('--child-check');
  return IssuedTimeB2Permit._(run, sha, pid);
}
