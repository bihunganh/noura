// NEW prepared SDK SR2v2 revision. No start authorization ships with this code.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_sr2_journal_v02.dart';

import 'progress_r0_runner.dart' show R0Credential, R0NetworkGuard, r0Owners;

const srCases = [
  'SR01',
  'SR02',
  'SR03',
  'SR04',
  'SR05',
  'SR06',
  'SR07',
  'SR08',
];
const srActions = [
  'password_login',
  'getUser',
  'password_login',
  'getUser',
  'context',
  'read',
  'context',
  'read',
  'lookup',
  'lookup',
  'lookup',
  'lookup',
  'lookup',
  'read',
  'read',
  'read',
  'logout_local_verified_owned_session_only',
  'logout_local_verified_owned_session_only',
];
const srActors = [
  'A',
  'A',
  'B',
  'B',
  'A',
  'A',
  'B',
  'B',
  'A',
  'B',
  'A',
  'B',
  'A',
  'A',
  'A',
  'B',
  'A',
  'B',
];

final class SrFailure implements Exception {
  const SrFailure();
  @override
  String toString() => 'SDK read diagnostic stopped; preserve evidence.';
}

void srCheck(bool condition) {
  if (!condition) throw const SrFailure();
}

final class SrScope {
  SrScope(this.json) {
    srCheck(json['target'] == 'https://wuhxwgbhioooibquvbrt.supabase.co');
    srCheck(
      progressCanonicalJson(json['owners']) == progressCanonicalJson(r0Owners),
    );
    srCheck(
      progressCanonicalJson(json['case_ids']) == progressCanonicalJson(srCases),
    );
    srCheck(steps.length == 18);
    for (var i = 0; i < 18; i++) {
      srCheck(
        steps[i]['id'] == 'SRQ${(i + 1).toString().padLeft(2, '0')}' &&
            steps[i]['action'] == srActions[i] &&
            steps[i]['actor'] == srActors[i],
      );
    }
    for (final alias in [
      'A_FINAL_DELETE',
      'B_FINAL_DELETE',
      'A_METRIC_CREATE',
      'A_EXPIRED',
    ]) {
      final c = command(alias);
      srCheck(c.timezone == 'UTC' && c.preferenceVersion == 1);
    }
  }
  final Map<String, dynamic> json;
  List<Map<String, dynamic>> get steps =>
      (json['schedule'] as List).cast<Map<String, dynamic>>();
  ProgressCommand command(String alias) {
    final c = json['commands'][alias];
    return ProgressCommand.restore(
      c['key'] as String,
      c['canonical_envelope'] as String,
    );
  }

  Map<String, dynamic> expectedSaved(String alias) =>
      progressWireMap(json['saved'][alias]);
}

/// Independent, ordered route/body/credential guard. No preview/execute routes.
/// Attempts reserve a slot once, before sockets; body buffered and verified before send.
final class SrGuard {
  SrGuard(this.scope, this.origin, this.key, this.credentials, this.journal)
    : tokens = R0NetworkGuard(origin, key) {
    srCheck(journal.admission.allows(origin));
  }
  final SrScope scope;
  final Sr2SdkJournal journal;
  final Uri origin;
  final String key;
  final Map<String, R0Credential> credentials;
  final R0NetworkGuard tokens;
  final sessions = <String, Session>{};
  final trace = <Map<String, dynamic>>[];
  final clients = <HttpClient>[];
  final nonces = <String>{};
  final watch = Stopwatch()..start();
  int cursor = 0;
  bool stopped = false;
  Map<String, dynamic> reserve(String method, Uri uri) {
    journal.admission.assertCurrent();
    srCheck(
      uri.scheme == origin.scheme &&
          uri.host == origin.host &&
          uri.port == origin.port &&
          uri.userInfo.isEmpty &&
          !uri.hasFragment &&
          watch.elapsed < const Duration(minutes: 11),
    );
    final cleanup =
        uri.path == '/auth/v1/logout' &&
        uri.query == 'scope=local' &&
        method == 'POST';
    if (cleanup && cursor < 16) cursor = 16;
    srCheck(
      cursor < 18 &&
          (cleanup ||
              (!stopped && watch.elapsed < const Duration(minutes: 10))),
    );
    final step = scope.steps[cursor];
    final action = step['action'];
    final expected = switch (action) {
      'password_login' => ('POST', '/auth/v1/token', 'grant_type=password'),
      'getUser' => ('GET', '/auth/v1/user', ''),
      'context' => ('POST', '/rest/v1/rpc/read_progress_context', ''),
      'read' => ('POST', '/rest/v1/rpc/read_progress_snapshot', ''),
      'lookup' => ('POST', '/rest/v1/rpc/lookup_progress_receipt', ''),
      _ => ('POST', '/auth/v1/logout', 'scope=local'),
    };
    srCheck((method, uri.path, uri.query) == expected);
    final role = step['actor'] as String;
    if (action != 'password_login') {
      srCheck(sessions[role] != null);
      if (action != 'getUser') tokens.token(role);
    }
    journal.reserve(step['id'] as String, cleanup: cleanup);
    cursor++;
    final entry = <String, dynamic>{
      'request_id': step['id'],
      'actor': role,
      'channel': step['channel'],
      'http_status': null,
      'binding': 'NONE',
    };
    trace.add(entry);
    return {...step, 'entry': entry};
  }

  void validate(
    Map<String, dynamic> call,
    HttpHeaders headers,
    List<int> bytes,
  ) {
    srCheck(watch.elapsed < const Duration(minutes: 11));
    srCheck(headers.value('apikey') == key);
    final role = call['actor'] as String, action = call['action'];
    srCheck(
      action.toString().startsWith('logout') ||
          (!stopped && watch.elapsed < const Duration(minutes: 10)),
    );
    final expectedBearer = action == 'password_login'
        ? key
        : sessions[role]!.accessToken;
    srCheck(headers.value('authorization') == 'Bearer $expectedBearer');
    if (action != 'password_login' && action != 'getUser') tokens.token(role);
    final Map<String, dynamic> body = bytes.isEmpty
        ? {}
        : progressWireMap(progressDecodeJson(utf8.decode(bytes)));
    if (action == 'password_login') {
      srCheck(
        body['email'] == credentials[role]!.email &&
            body['password'] == credentials[role]!.password &&
            body.keys.every(
              {'email', 'password', 'gotrue_meta_security'}.contains,
            ),
      );
      if (body.containsKey('gotrue_meta_security')) {
        srCheck(
          progressCanonicalJson(body['gotrue_meta_security']) == '{}' ||
              progressCanonicalJson(body['gotrue_meta_security']) ==
                  '{"captcha_token":null}',
        );
      }
    } else if (action == 'getUser' || action.toString().startsWith('logout')) {
      srCheck(body.isEmpty);
    } else {
      final nonce = progressWireUuid(body['p_request_nonce']);
      srCheck(nonces.add(nonce));
      final expected = <String, dynamic>{'p_request_nonce': nonce};
      if (action == 'read') {
        expected.addAll({
          'p_from': call['date_range'][0],
          'p_to': call['date_range'][1],
        });
      } else if (action == 'lookup') {
        final c = scope.command(call['command_reference']['alias'] as String);
        expected.addAll({
          'p_command_key': c.key,
          'p_canonical_envelope': c.canonicalEnvelope,
        });
      }
      srCheck(progressCanonicalJson(body) == progressCanonicalJson(expected));
    }
  }

  void register(String role, Session session) {
    tokens.register(role, session);
    srCheck(
      session.expiresAt != null &&
          session.expiresAt! -
                  DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 >=
              720,
    );
    sessions[role] = session;
  }

  void close() {
    for (final c in clients) {
      c.close(force: true);
    }
    clients.clear();
  }
}

final class _SrOverrides extends HttpOverrides {
  _SrOverrides(this.guard);
  final SrGuard guard;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = (_) => 'DIRECT';
    guard.clients.add(client);
    return _SrClient(client, guard);
  }
}

final class _SrClient implements HttpClient {
  _SrClient(this.inner, this.guard);
  final HttpClient inner;
  final SrGuard guard;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri uri) async {
    final call = guard.reserve(method, uri);
    guard.journal.dispatch(call['id'] as String);
    final request = await inner.openUrl(method, uri);
    return _SrRequest(request, guard, call);
  }

  @override
  Future<HttpClientRequest> postUrl(Uri u) => openUrl('POST', u);
  @override
  Future<HttpClientRequest> getUrl(Uri u) => openUrl('GET', u);
  @override
  void close({bool force = false}) => inner.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const SrFailure();
}

final class _SrRequest implements HttpClientRequest {
  _SrRequest(this.inner, this.guard, this.call) {
    inner.followRedirects = false;
    inner.maxRedirects = 0;
    inner.persistentConnection = false;
  }
  final HttpClientRequest inner;
  final SrGuard guard;
  final Map<String, dynamic> call;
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
      if (bytes.isNotEmpty) inner.add(bytes);
      bytes.clear();
      final response = await inner.close();
      guard.journal.response(call['id'] as String, response.statusCode);
      (call['entry'] as Map)['http_status'] = response.statusCode;
      srCheck(response.statusCode == call['expected_http']);
      return response;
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

final class ProgressSdkSr2Runner {
  ProgressSdkSr2Runner.forTesting({
    required this.scope,
    required this.config,
    required this.journal,
  }) {
    final endpoint = Uri.parse(config.url);
    srCheck(
      endpoint.scheme == 'http' &&
          {'127.0.0.1', '::1'}.contains(endpoint.host) &&
          endpoint.userInfo.isEmpty &&
          !endpoint.hasQuery &&
          !endpoint.hasFragment,
    );
  }
  ProgressSdkSr2Runner.fromBroker({
    required this.scope,
    required this.config,
    required this.journal,
  }) {
    srCheck(
      !journal.admission.synthetic &&
          journal.admission.allows(Uri.parse(config.url)),
    );
  }
  final Sr2SdkJournal journal;
  bool get offline => journal.admission.synthetic;
  final SrScope scope;
  final SupabaseConfig config;
  SrGuard? guard;
  Future<Map<String, dynamic>> run(
    Map<String, R0Credential> credentials,
  ) async {
    final endpoint = Uri.parse(config.url);
    srCheck(journal.admission.allows(endpoint));
    srCheck(!progressWritesEnabled && credentials.keys.join(',') == 'A,B');
    final g = guard = SrGuard(
      scope,
      Uri.parse(config.url),
      config.publishableKey,
      credentials,
      journal,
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
          journal.verified(g.trace.last['request_id'] as String);
          g.trace.last['binding'] = 'VERIFIED';
          stage = 'GET_USER_$role';
          final user = (await c.auth.getUser().timeout(
            const Duration(seconds: 15),
          )).user!;
          g.tokens.verify(role, user.id);
          journal.verified(g.trace.last['request_id'] as String);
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
              _calendar(await gateway.context(s));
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
          journal.verified(g.trace.last['request_id'] as String);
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
        journal.failOutstanding();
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
              journal.verified(g.trace.last['request_id'] as String);
              g.trace.last['binding'] = 'VERIFIED';
              cleanup[role] = 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF';
            } catch (_) {
              journal.failOutstanding();
              cleanup[role] = 'NOT_CONFIRMED';
            }
          }
          try {
            await c?.dispose();
          } catch (_) {
            reason = 'DISPOSE_FAILED';
          }
        }
        g.close();
      }
      if (core &&
          reason == 'NONE' &&
          cleanup.values.any(
            (v) => v != 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF',
          )) {
        reason = 'CLEANUP_NOT_CONFIRMED';
      }
      return {
        'status':
            core &&
                reason == 'NONE' &&
                cleanup.values.every(
                  (v) => v == 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF',
                )
            ? 'AWAITING_ADMIN_POSTFLIGHT'
            : 'STOPPED_NOT_PASS_SDK_READ',
        'evidence_kind': offline
            ? 'SYNTHETIC_SDK_READ_LOOPBACK'
            : 'LIVE_SDK_READ_HTTP',
        'cases': cases,
        'request_trace': g.trace,
        'cleanup': cleanup,
        'stage': stage,
        'reason': reason,
        'flutter_write_gate': false,
        'pending_writes': 0,
        'storage_operations': 0,
        'old_expired_attempt_retired': false,
      };
    }, _SrOverrides(g));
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
