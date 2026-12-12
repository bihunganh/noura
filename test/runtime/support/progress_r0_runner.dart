import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const r0Project = 'wuhxwgbhioooibquvbrt';
const r0Owners = {
  'A': '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e',
  'B': '5effae06-c2c7-4d3a-b9fe-bec8f25ee050',
};
const r0Cases = ['R01', 'R02', 'R03', 'R04', 'R05', 'R06', 'R10'];
const r0Tables = [
  'account_preferences',
  'goal_phases',
  'daily_metrics',
  'photos',
  'previews',
  'mutation_receipts',
];
const r0Rpcs = [
  'read_progress_context',
  'read_progress_snapshot',
  'lookup_progress_receipt',
];

Future<void> claimR0Entry(Directory directory, String runId) async {
  final file = File('${directory.path}/started.json');
  await file.create(exclusive: true);
  final handle = await file.open(mode: FileMode.writeOnly);
  try {
    await handle.writeString(
      jsonEncode({'run_id': runId, 'status': 'ENTRY_STARTED_DO_NOT_REPEAT'}),
    );
    await handle.flush();
  } finally {
    await handle.close();
  }
}

enum R0Stage {
  entry,
  sdkClient,
  passwordLogin,
  currentSession,
  sessionRegistration,
  getUser,
  verifyUser,
  sessionLease,
  context,
  snapshot,
  lookup,
  negativeRpc,
  privateTable,
  complete,
}

enum R0Reason {
  none,
  guardRejected,
  timeout,
  sdkAuthFailure,
  invalidCredentials,
  responseFormat,
  unexpected,
  sessionMissing,
  sessionUserMismatch,
  jwtShapeInvalid,
  jwtClaimsInvalid,
  jwtSubjectMismatch,
  jwtExpiryInvalid,
  jwtExpired,
  jwtSessionIdInvalid,
  verifiedUserMismatch,
  userMissing,
  leaseUnavailable,
}

enum R0Actor { A, B }

/// Fixed enums only: no SDK messages, decoded claims, emails or token fragments.
/// Cleanup never overwrites the core failure stage/reason.
final class R0Diagnostic {
  R0Stage stage = R0Stage.entry;
  R0Actor actor = R0Actor.A;
  R0Reason reason = R0Reason.none;

  void enter(R0Stage next, [R0Actor? owner]) {
    stage = next;
    if (owner != null) actor = owner;
  }

  void stop(Object error) {
    reason = switch (error) {
      R0Failure() => error.reason,
      TimeoutException() => R0Reason.timeout,
      AuthException(code: 'invalid_credentials') => R0Reason.invalidCredentials,
      AuthException() => R0Reason.sdkAuthFailure,
      FormatException() || TypeError() => R0Reason.responseFormat,
      _ => R0Reason.unexpected,
    };
  }

  Map<String, String> toJson() => {
    'version': 'noura-r0-diagnostic-v1',
    'actor': actor.name,
    'stage': stage.name,
    'reason': reason.name,
  };
}

final class R0Failure implements Exception {
  const R0Failure([this.reason = R0Reason.guardRejected]);
  final R0Reason reason;
  @override
  String toString() => 'R0 stopped; inspect sanitized receipt.';
}

/// Credential fields have no JSON/log method. They exist only in process RAM.
final class R0Credential {
  const R0Credential(this.email, this.password);
  final String email, password;
  @override
  String toString() => 'R0Credential(redacted)';
}

final class R0Scope {
  R0Scope(this.json) {
    if (json['target']?['project_ref'] != r0Project ||
        json['target']?['url'] != 'https://$r0Project.supabase.co' ||
        progressCanonicalJson(
              (json['accounts'] as List)
                  .map((a) => {'role': a['role'], 'owner_id': a['owner_id']})
                  .toList(),
            ) !=
            progressCanonicalJson([
              for (final e in r0Owners.entries)
                {'role': e.key, 'owner_id': e.value},
            ]) ||
        (json['proposed_cases'] as List).map((c) => c['id']).join(',') !=
            r0Cases.join(',') ||
        json['auth_budget']?['auth_requests_max'] != 6 ||
        json['postgrest_budget']?['total_max'] != 33 ||
        json['read_range']?['from'] != '2026-12-06' ||
        json['read_range']?['to'] != '2026-12-06') {
      throw const R0Failure();
    }
    progressWireUuid(json['run_id']);
    if (command('A').key == command('B').key) throw const R0Failure();
  }
  final Map<String, dynamic> json;
  String get runId => json['run_id'] as String;
  ProgressCommand command(String role) {
    final c = json['lookup_only_commands'][role];
    final command = ProgressCommand.restore(
      c['key'] as String,
      c['canonical_envelope'] as String,
    );
    if (command.operation != 'preference_set' ||
        command.timezone != null ||
        command.preferenceVersion != 0 ||
        command.expectedVersion != 0 ||
        progressCanonicalJson(command.data) != '{"timezone":"UTC"}') {
      throw const R0Failure();
    }
    return command;
  }
}

final class _OwnedToken {
  _OwnedToken(this.token, this.sid, this.budget) : age = Stopwatch()..start();
  final String token, sid;
  final Duration budget;
  final Stopwatch age;
  bool verified = false;
  bool get fresh => age.elapsed < budget;
}

/// Counts attempts before opening sockets. Only the fixed DEV origin (or
/// explicit loopback offline origin), allowed read routes and local logout.
/// No refresh/admin/write/storage routes, redirects, proxy or certificate bypass.
final class R0NetworkGuard {
  R0NetworkGuard(
    this.origin,
    this.key, {
    this.timebox = const Duration(minutes: 20),
  });
  final Uri origin;
  final String key;
  final Duration timebox;
  final watch = Stopwatch()..start();
  final attempts = <String, int>{};
  final trace = <Map<String, dynamic>>[];
  final _tokens = <String, _OwnedToken>{};
  final _clients = <HttpClient>[];
  String actor = 'A', mode = 'positive';
  bool coreStopped = false;
  void register(String role, Session session) {
    final parts = session.accessToken.split('.');
    if (session.user.id != r0Owners[role]) {
      throw const R0Failure(R0Reason.sessionUserMismatch);
    }
    if (parts.length != 3 || parts.any((s) => s.isEmpty)) {
      throw const R0Failure(R0Reason.jwtShapeInvalid);
    }
    final Map<String, dynamic> c;
    try {
      c = progressWireMap(
        progressDecodeJson(
          utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
        ),
      );
    } catch (_) {
      throw const R0Failure(R0Reason.jwtClaimsInvalid);
    }
    if (c['sub'] != r0Owners[role]) {
      throw const R0Failure(R0Reason.jwtSubjectMismatch);
    }
    final Duration budget;
    try {
      if (c['exp'] is! int) throw const R0Failure();
      budget = DateTime.fromMillisecondsSinceEpoch(
        (c['exp'] as int) * 1000,
        isUtc: true,
      ).difference(DateTime.now().toUtc());
    } catch (_) {
      throw const R0Failure(R0Reason.jwtExpiryInvalid);
    }
    if (budget <= Duration.zero) {
      throw const R0Failure(R0Reason.jwtExpired);
    }
    final String sid;
    try {
      sid = progressWireUuid(c['session_id']);
    } catch (_) {
      throw const R0Failure(R0Reason.jwtSessionIdInvalid);
    }
    _tokens[role] = _OwnedToken(session.accessToken, sid, budget);
  }

  void verify(String role, String owner) {
    if (owner != r0Owners[role] || _tokens[role] == null) {
      throw const R0Failure(R0Reason.verifiedUserMismatch);
    }
    _tokens[role]!.verified = true;
  }

  String token(String role) {
    final t = _tokens[role];
    if (t == null || !t.verified || !t.fresh) throw const R0Failure();
    return t.token;
  }

  String tampered() {
    final p = token('A').split('.');
    p[2] = '${p[2][0] == 'A' ? 'B' : 'A'}${p[2].substring(1)}';
    return p.join('.');
  }

  bool ownedCurrent(String role, Session? current) {
    final t = _tokens[role];
    return t != null &&
        t.verified &&
        current?.user.id == r0Owners[role] &&
        current?.accessToken == t.token;
  }

  ({String channel, String operation, String actor}) permit(
    String method,
    Uri uri,
  ) {
    if (uri.scheme != origin.scheme ||
        uri.host != origin.host ||
        uri.port != origin.port ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        watch.elapsed >= timebox) {
      throw const R0Failure();
    }
    final cleanup =
        method == 'POST' &&
        uri.path == '/auth/v1/logout' &&
        uri.query == 'scope=local';
    if (!cleanup &&
        (coreStopped ||
            watch.elapsed >= timebox - const Duration(seconds: 30) ||
            _tokens.values.any((t) => !t.fresh))) {
      throw const R0Failure();
    }
    String channel, operation;
    var cap = 1;
    if (method == 'POST' &&
        uri.path == '/auth/v1/token' &&
        uri.query == 'grant_type=password' &&
        mode == 'positive') {
      channel = 'auth';
      operation = 'password';
    } else if (method == 'GET' &&
        uri.path == '/auth/v1/user' &&
        uri.query.isEmpty &&
        mode == 'positive' &&
        _tokens[actor] != null) {
      channel = 'auth';
      operation = 'getUser';
    } else if (cleanup &&
        mode == 'cleanup' &&
        _tokens[actor]?.verified == true) {
      channel = 'auth';
      operation = 'logout_local';
    } else if (method == 'POST' &&
        uri.path.startsWith('/rest/v1/rpc/') &&
        uri.query.isEmpty &&
        r0Rpcs.contains(uri.path.substring('/rest/v1/rpc/'.length)) &&
        ['positive', 'none', 'malformed', 'tampered'].contains(mode)) {
      channel = 'rpc';
      operation = uri.path.substring('/rest/v1/rpc/'.length);
      if (mode == 'positive' && _tokens[actor]?.verified != true) {
        throw const R0Failure();
      }
    } else if (method == 'GET' &&
        uri.path.startsWith('/rest/v1/') &&
        r0Tables.contains(uri.path.substring('/rest/v1/'.length)) &&
        uri.queryParametersAll.length == 2 &&
        uri.queryParametersAll['select']?.join(',') == 'id' &&
        uri.queryParametersAll['limit']?.join(',') == '0' &&
        mode == 'table') {
      channel = 'table';
      operation = uri.path.substring('/rest/v1/'.length);
      if (actor != 'anon' && _tokens[actor]?.verified != true) {
        throw const R0Failure();
      }
    } else {
      throw const R0Failure();
    }
    if (!['A', 'B', 'anon'].contains(actor) ||
        (channel == 'auth' && actor == 'anon')) {
      throw const R0Failure();
    }
    final counter = '$channel/$actor/$mode/$operation';
    if ((attempts[counter] ?? 0) >= cap) throw const R0Failure();
    final auth = trace.where((t) => t['channel'] == 'auth').length;
    final rest = trace.length - auth;
    if ((channel == 'auth' && auth >= 6) || (channel != 'auth' && rest >= 33)) {
      throw const R0Failure();
    }
    attempts[counter] = (attempts[counter] ?? 0) + 1;
    trace.add({
      'channel': channel,
      'operation': operation,
      'actor': actor,
      'mode': mode,
      'http_status': null,
    });
    return (channel: channel, operation: operation, actor: actor);
  }

  void headers(
    HttpHeaders headers,
    ({String channel, String operation, String actor}) call,
    String mode,
  ) {
    if (headers.value('apikey') != key) throw const R0Failure();
    final bearer = headers.value('authorization');
    if (call.channel == 'auth') {
      if (call.operation != 'password' &&
          bearer != 'Bearer ${_tokens[call.actor]?.token}') {
        throw const R0Failure();
      }
    } else if (mode == 'positive') {
      if (bearer != 'Bearer ${token(call.actor)}') throw const R0Failure();
    } else if (mode == 'none' || (mode == 'table' && call.actor == 'anon')) {
      if (bearer != null) throw const R0Failure();
    } else if (mode == 'malformed') {
      if (bearer != 'Bearer malformed-r0') throw const R0Failure();
    } else if (mode == 'tampered') {
      if (bearer != 'Bearer ${tampered()}') throw const R0Failure();
    } else if (mode == 'table') {
      if (bearer != 'Bearer ${token(call.actor)}') throw const R0Failure();
    }
    if (call.channel == 'table' &&
        headers.value('accept-profile') != 'noura_progress_private') {
      throw const R0Failure();
    }
  }

  void closeAll() {
    for (final c in _clients) {
      c.close(force: true);
    }
    _clients.clear();
  }
}

final class _R0Overrides extends HttpOverrides {
  _R0Overrides(this.guard);
  final R0NetworkGuard guard;
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final inner = super.createHttpClient(context)
      ..connectionTimeout = const Duration(seconds: 15)
      ..findProxy = (_) => 'DIRECT';
    guard._clients.add(inner);
    return _GuardedClient(inner, guard);
  }
}

final class _GuardedClient implements HttpClient {
  _GuardedClient(this.inner, this.guard);
  final HttpClient inner;
  final R0NetworkGuard guard;
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final call = guard.permit(method, url),
        mode = guard.mode,
        index = guard.trace.length - 1;
    final req = await inner.openUrl(method, url);
    return _GuardedRequest(req, guard, call, mode, index);
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);
  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);
  @override
  void close({bool force = false}) => inner.close(force: force);
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const R0Failure();
}

final class _GuardedRequest implements HttpClientRequest {
  _GuardedRequest(this.inner, this.guard, this.call, this.mode, this.index) {
    inner.followRedirects = false;
    inner.maxRedirects = 0;
  }
  final HttpClientRequest inner;
  final R0NetworkGuard guard;
  final ({String channel, String operation, String actor}) call;
  final String mode;
  final int index;
  bool checked = false;
  void _check() {
    if (checked) return;
    try {
      guard.headers(inner.headers, call, mode);
      checked = true;
    } catch (_) {
      inner.abort(const R0Failure());
      rethrow;
    }
  }

  @override
  HttpHeaders get headers => inner.headers;
  @override
  set followRedirects(bool value) => inner.followRedirects = false;
  @override
  bool get followRedirects => false;
  @override
  set maxRedirects(int value) => inner.maxRedirects = 0;
  @override
  int get maxRedirects => 0;
  @override
  set contentLength(int value) => inner.contentLength = value;
  @override
  int get contentLength => inner.contentLength;
  @override
  set persistentConnection(bool value) => inner.persistentConnection = value;
  @override
  bool get persistentConnection => inner.persistentConnection;
  @override
  Encoding get encoding => inner.encoding;
  @override
  set encoding(Encoding value) => inner.encoding = value;
  @override
  void add(List<int> data) {
    _check();
    inner.add(data);
  }

  @override
  Future<void> addStream(Stream<List<int>> stream) {
    _check();
    return inner.addStream(stream);
  }

  @override
  void write(Object? object) {
    _check();
    inner.write(object);
  }

  @override
  void writeln([Object? object = '']) {
    _check();
    inner.writeln(object);
  }

  @override
  void writeAll(Iterable objects, [String separator = '']) {
    _check();
    inner.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    _check();
    inner.writeCharCode(charCode);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      inner.addError(const R0Failure());
  @override
  Future<void> flush() => inner.flush();
  @override
  Future<HttpClientResponse> get done => inner.done;
  @override
  Future<HttpClientResponse> close() async {
    _check();
    final response = await inner.close();
    guard.trace[index]['http_status'] = response.statusCode;
    return response;
  }

  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      inner.abort(const R0Failure());
  @override
  dynamic noSuchMethod(Invocation invocation) => throw const R0Failure();
}

/// A fixed read-only diagnostic, not app activation. R10 is finalized only with
/// independent fresh admin metadata afterwards; no empty-snapshot shortcut.
final class ProgressR0Runner {
  ProgressR0Runner({required this.scope, required String publishableKey})
    : config = SupabaseConfig(
        url: 'https://$r0Project.supabase.co',
        publishableKey: publishableKey,
      ),
      offline = false;
  ProgressR0Runner.forTesting({required this.scope, required this.config})
    : offline = true {
    final u = Uri.parse(config.url);
    if (u.scheme != 'http' || !{'127.0.0.1', '::1'}.contains(u.host)) {
      throw const R0Failure();
    }
  }
  final R0Scope scope;
  final SupabaseConfig config;
  final bool offline;
  R0NetworkGuard? guard;
  Future<Map<String, dynamic>> run(
    Map<String, R0Credential> credentials,
  ) async {
    if (progressWritesEnabled ||
        !SupabaseConfig(
          url: 'https://validation.invalid',
          publishableKey: config.publishableKey,
        ).isValid ||
        credentials.keys.join(',') != 'A,B') {
      throw const R0Failure();
    }
    final g = R0NetworkGuard(Uri.parse(config.url), config.publishableKey);
    guard = g;
    final clients = <String, SupabaseClient>{},
        sources = <SupabaseProgressSessionSource>[],
        gateways = <SupabaseProgressGateway>[];
    final cases = {for (final c in r0Cases) c: 'NOT_RUN'};
    final cleanup = <String, String>{};
    final diagnostic = R0Diagnostic();
    var corePassed = false;
    return HttpOverrides.runWithHttpOverrides(() async {
      try {
        for (final role in r0Owners.keys) {
          g.actor = role;
          g.mode = 'positive';
          diagnostic.enter(R0Stage.sdkClient, R0Actor.values.byName(role));
          final c = SupabaseClient(
            config.url,
            config.publishableKey,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          clients[role] = c;
          final cred = credentials[role]!;
          diagnostic.enter(R0Stage.passwordLogin);
          await c.auth
              .signInWithPassword(email: cred.email, password: cred.password)
              .timeout(const Duration(seconds: 15));
          diagnostic.enter(R0Stage.currentSession);
          final session = c.auth.currentSession;
          if (session == null) {
            throw const R0Failure(R0Reason.sessionMissing);
          }
          diagnostic.enter(R0Stage.sessionRegistration);
          g.register(role, session);
          diagnostic.enter(R0Stage.getUser);
          final user = (await c.auth.getUser().timeout(
            const Duration(seconds: 15),
          )).user;
          if (user == null) throw const R0Failure(R0Reason.userMissing);
          diagnostic.enter(R0Stage.verifyUser);
          g.verify(role, user.id);
          diagnostic.enter(R0Stage.sessionLease);
          final source = SupabaseProgressSessionSource(c);
          sources.add(source);
          for (var i = 0; i < 8; i++) {
            await Future<void>.delayed(Duration.zero);
          }
          final s = source.scope;
          if (s == null) throw const R0Failure(R0Reason.leaseUnavailable);
          final gateway = offline
              ? SupabaseProgressGateway.forTesting(
                  config: config,
                  source: source,
                )
              : SupabaseProgressGateway(config: config, source: source);
          gateways.add(gateway);
          diagnostic.enter(R0Stage.context);
          if (await gateway.context(s) != null) throw const R0Failure();
          final range = ProgressRange(
            ProgressDate.parse('2026-12-06'),
            ProgressDate.parse('2026-12-06'),
          );
          diagnostic.enter(R0Stage.snapshot);
          final read = await gateway.read(s, range);
          if (read.calendar != null ||
              read.snapshot.phases.isNotEmpty ||
              read.snapshot.metrics.isNotEmpty ||
              read.snapshot.photos.isNotEmpty) {
            throw const R0Failure();
          }
          diagnostic.enter(R0Stage.lookup);
          final lookup = await gateway.lookup(s, scope.command(role));
          if (lookup.outcome != ProgressOutcome.notFound) {
            throw const R0Failure();
          }
          cases[role == 'A' ? 'R03' : 'R04'] = 'PASS';
        }
        cases['R01'] = 'PASS';
        cases['R06'] = 'PASS';
        g.actor = 'A';
        diagnostic.enter(R0Stage.negativeRpc, R0Actor.A);
        for (final mode in ['none', 'malformed', 'tampered']) {
          g.mode = mode;
          for (final rpc in r0Rpcs) {
            final params = <String, dynamic>{
              'p_request_nonce': newProgressUuid(),
            };
            if (rpc == 'read_progress_snapshot') {
              params.addAll({'p_from': '2026-12-06', 'p_to': '2026-12-06'});
            }
            if (rpc == 'lookup_progress_receipt') {
              final c = scope.command('A');
              params.addAll({
                'p_command_key': c.key,
                'p_canonical_envelope': c.canonicalEnvelope,
              });
            }
            final denied = await _raw(
              g,
              'POST',
              '/rest/v1/rpc/$rpc',
              params: params,
            );
            if (![401, 403].contains(denied.$1)) throw const R0Failure();
          }
        }
        cases['R02'] = 'PASS';
        g.mode = 'table';
        for (final role in ['anon', 'A', 'B']) {
          g.actor = role;
          // Anonymous probes still belong to the A/B BASIC scope, never an ID.
          diagnostic.enter(
            R0Stage.privateTable,
            role == 'B' ? R0Actor.B : R0Actor.A,
          );
          for (final table in r0Tables) {
            final denied = await _raw(
              g,
              'GET',
              '/rest/v1/$table',
              query: {'select': 'id', 'limit': '0'},
            );
            if (!([401, 403].contains(denied.$1) ||
                (denied.$1 == 406 && denied.$2 == 'PGRST106'))) {
              throw const R0Failure();
            }
          }
        }
        cases['R05'] = 'PASS';
        diagnostic.enter(R0Stage.complete, R0Actor.B);
        corePassed = true;
      } catch (error) {
        diagnostic.stop(error);
        g.coreStopped = true;
      } finally {
        g.coreStopped = true;
        g.mode = 'cleanup';
        for (final gateway in gateways) {
          gateway.dispose();
        }
        for (final source in sources) {
          source.dispose();
        }
        for (final entry in clients.entries) {
          g.actor = entry.key;
          cleanup[entry.key] = 'NOT_CONFIRMED';
          if (g.ownedCurrent(entry.key, entry.value.auth.currentSession)) {
            try {
              await entry.value.auth
                  .signOut(scope: SignOutScope.local)
                  .timeout(const Duration(seconds: 15));
              final statuses = g.trace
                  .where(
                    (t) =>
                        t['actor'] == entry.key &&
                        t['operation'] == 'logout_local',
                  )
                  .map((t) => t['http_status'])
                  .toList();
              if (statuses.length == 1 &&
                  [200, 204].contains(statuses.single)) {
                cleanup[entry.key] = 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF';
              }
            } catch (_) {
              /* Never print credential-bearing SDK errors. */
            }
          }
          try {
            await entry.value.dispose();
          } catch (_) {
            /* Diagnostic only. */
          }
        }
        g.closeAll();
      }
      return {
        'status': corePassed
            ? 'AWAITING_ADMIN_POSTFLIGHT'
            : 'STOPPED_NOT_PASS_R0',
        'evidence_scope': offline
            ? 'SYNTHETIC_LOOPBACK_NOT_LIVE_AUTH'
            : 'LIVE_JWT_POSTGREST_R0_BASIC',
        'run_id': scope.runId,
        'cases': cases,
        'deferred': {'R07': 'NOT_RUN', 'R08': 'NOT_RUN', 'R09': 'NOT_RUN'},
        'cleanup': cleanup,
        'diagnostic': diagnostic.toJson(),
        'request_trace': g.trace,
        'fixture_writes': 0,
        'storage_operations': 0,
        'flutter_write_gate': false,
        'session_revocation_proven': false,
        'full_owner_isolation_with_nonempty_data_proven': false,
      };
    }, _R0Overrides(g));
  }

  Future<(int, String?)> _raw(
    R0NetworkGuard g,
    String method,
    String path, {
    Map<String, dynamic>? params,
    Map<String, String>? query,
  }) async {
    final client = HttpClient();
    try {
      final request = await client.openUrl(
        method,
        g.origin.replace(path: path, queryParameters: query),
      );
      request.followRedirects = false;
      request.headers.set('apikey', config.publishableKey);
      final bearer = switch (g.mode) {
        'malformed' => 'malformed-r0',
        'tampered' => g.tampered(),
        'table' when g.actor != 'anon' => g.token(g.actor),
        _ => null,
      };
      if (bearer != null) {
        request.headers.set('authorization', 'Bearer $bearer');
      }
      if (g.mode == 'table') {
        request.headers.set('accept-profile', 'noura_progress_private');
      }
      if (params != null) {
        request.headers.contentType = ContentType.json;
        request.add(utf8.encode(jsonEncode(params)));
      }
      final response = await request.close().timeout(
        const Duration(seconds: 15),
      );
      final bytes = <int>[];
      await for (final b in response.timeout(const Duration(seconds: 15))) {
        if (bytes.length + b.length > 8192) throw const R0Failure();
        bytes.addAll(b);
      }
      String? code;
      try {
        final body = progressWireMap(progressDecodeJson(utf8.decode(bytes)));
        final c = body['code'];
        if (c is String && RegExp(r'^[a-zA-Z0-9_]{1,80}$').hasMatch(c)) {
          code = c;
        }
      } catch (_) {
        /* HTTP deny status suffices for auth probes. */
      }
      return (response.statusCode, code);
    } finally {
      client.close(force: true);
    }
  }
}
