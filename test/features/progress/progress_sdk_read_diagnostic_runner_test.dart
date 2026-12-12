import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';

import '../../runtime/support/progress_r0_runner.dart'
    show R0Credential, r0Owners;
import '../../runtime/support/progress_sdk_read_runner.dart';
import '../../runtime/support/progress_sdk_read_diagnostic_runner.dart';

void main() {
  late HttpServer server;
  late SrScope scope;
  final tokens = <String, String>{};
  final received = <String>[];
  var variant = 'ok';
  void Function()? beforeContextResponse;
  const key = 'sb_publishable_synthetic_sr';
  const credentials = {
    'A': R0Credential('a@example.invalid', 'private-synthetic-A'),
    'B': R0Credential('b@example.invalid', 'private-synthetic-B'),
  };
  String b64(Object x) =>
      base64Url.encode(utf8.encode(jsonEncode(x))).replaceAll('=', '');
  setUp(() async {
    variant = 'ok';
    beforeContextResponse = null;
    tokens.clear();
    received.clear();
    scope = SrScope(
      jsonDecode(
            await File(
              'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_SCOPE_20261207.json',
            ).readAsString(),
          )
          as Map<String, dynamic>,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      received.add(r.uri.path);
      final text = await utf8.decoder.bind(r).join();
      final p = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      Object? response;
      final role = r.headers.value('authorization') == 'Bearer ${tokens['B']}'
          ? 'B'
          : 'A';
      if (r.uri.path == '/auth/v1/token') {
        if (variant == 'auth503') {
          r.response.statusCode = 503;
        }
        final who = p['email'] == credentials['A']!.email ? 'A' : 'B';
        final uid = r0Owners[who]!;
        final token =
            '${b64({'alg': 'ES256', 'typ': 'JWT'})}.${b64({'sub': uid, 'session_id': '11111111-1111-4111-8111-11111111111${who == 'A' ? '1' : '2'}', 'exp': DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600})}.synthetic';
        tokens[who] = token;
        response = {
          'access_token': token,
          'refresh_token': 'synthetic-refresh-$who',
          'token_type': 'bearer',
          'expires_in': 3600,
          'user': {
            'id': uid,
            'aud': 'authenticated',
            'created_at': '2026-12-06T00:00:00Z',
            'app_metadata': {},
            'user_metadata': {},
          },
        };
      } else if (r.uri.path == '/auth/v1/user') {
        response = {
          'id': variant == 'wrongUser' ? r0Owners['B'] : r0Owners[role],
          'aud': 'authenticated',
          'created_at': '2026-12-06T00:00:00Z',
          'app_metadata': {},
          'user_metadata': {},
        };
      } else if (r.uri.path == '/auth/v1/logout') {
        expect(r.uri.query, 'scope=local');
        r.response.statusCode = variant == 'cleanup503' ? 503 : 204;
      } else {
        final now = DateTime.now().toUtc();
        final c = {
          'timezone': 'UTC',
          'preference_version': 1,
          'calendar': {
            'today': now.toIso8601String().substring(0, 10),
            'issued_at': now.toIso8601String(),
            'valid_until': now
                .add(const Duration(minutes: 4))
                .toIso8601String(),
          },
        };
        final action = switch (r.uri.pathSegments.last) {
          'read_progress_context' => 'context',
          'read_progress_snapshot' => 'read',
          _ => 'lookup',
        };
        final phases =
            (scope.json['namespace']['phases'] as List)
                .where((x) => x['actor'] == role)
                .map((x) => x['row'])
                .toList()
              ..sort(
                (a, b) => '${a['start_date']}/${a['id']}'.compareTo(
                  '${b['start_date']}/${b['id']}',
                ),
              );
        final metrics = (scope.json['namespace']['metrics'] as List)
            .where(
              (x) =>
                  x['actor'] == role &&
                  (x['row']['date'] as String).compareTo(
                        p['p_from'] as String? ?? '',
                      ) >=
                      0 &&
                  (x['row']['date'] as String).compareTo(
                        p['p_to'] as String? ?? '9999',
                      ) <=
                      0,
            )
            .map((x) => x['row'])
            .toList();
        Object body;
        if (action == 'context') {
          body = c;
        } else if (action == 'read') {
          body = {
            'context': c,
            'snapshot': {
              'from': p['p_from'],
              'to': p['p_to'],
              'revision': 'a' * 64,
              'phases': phases,
              'metrics': metrics,
              'photos': [],
            },
          };
          if (variant == 'dropTombstones') {
            (body as Map)['snapshot']['metrics'] = [];
          }
        } else {
          final alias = (scope.json['commands'] as Map).keys.firstWhere(
            (a) => scope.json['commands'][a]['key'] == p['p_command_key'],
          );
          final found = role == alias.toString()[0] && alias != 'A_EXPIRED';
          body = found
              ? {
                  'outcome': 'applied',
                  'replayed': true,
                  'saved': scope.expectedSaved(alias as String),
                }
              : {'outcome': 'not_found', 'known_not_applied': false};
          if (variant == 'wrongReceipt' &&
              alias == 'A_METRIC_CREATE' &&
              found) {
            body = {
              'outcome': 'applied',
              'replayed': true,
              'saved': scope.expectedSaved('A_FINAL_DELETE'),
            };
          }
        }
        response = {
          'protocol': 'noura-progress-api-v1',
          'action': action,
          'owner_id': r0Owners[role],
          'request_nonce': variant == 'nonce'
              ? '22222222-2222-4222-8222-222222222222'
              : p['p_request_nonce'],
          'body': body,
          if (action == 'lookup') 'command_key': p['p_command_key'],
          if (action == 'lookup')
            'canonical_envelope': p['p_canonical_envelope'],
        };
        if (variant == 'redirect') {
          r.response.statusCode = 302;
          r.response.headers.set(
            'location',
            'http://127.0.0.1:${server.port}/forbidden',
          );
        }
      }
      if (r.uri.path == '/rest/v1/rpc/read_progress_context') {
        beforeContextResponse?.call();
        final j = response as Map<String, dynamic>,
            body = j['body'] as Map<String, dynamic>;
        if (variant == 'version2') body['preference_version'] = 2;
        if (variant == 'unconfigured') {
          j['body'] = <String, dynamic>{
            'preference_version': 0,
            'timezone': null,
            'calendar': null,
          };
        }
        if (variant == 'privateField') {
          body['private-health-key'] = 'private-context-sentinel';
        }
        if (variant == 'owner') j['owner_id'] = 'private-context-sentinel';
        if (variant == 'future') {
          body['calendar']['issued_at'] = DateTime.now()
              .toUtc()
              .add(const Duration(minutes: 1))
              .toIso8601String();
        }
        if (variant == 'expired') {
          body['calendar']['issued_at'] = DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 4))
              .toIso8601String();
          body['calendar']['valid_until'] = DateTime.now()
              .toUtc()
              .subtract(const Duration(minutes: 1))
              .toIso8601String();
        }
        if (variant == 'http500') r.response.statusCode = 500;
        if (variant == 'invalidJson') {
          r.response.write('private-context-sentinel');
          await r.response.close();
          return;
        }
      }
      r.response.headers.contentType = ContentType.json;
      if (response != null) r.response.write(jsonEncode(response));
      await r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
  });
  Future<Map<String, dynamic>> run({
    int limit = 4259840,
    DateTime Function()? runnerClock,
  }) async {
    final result = await ProgressSdkReadDiagnosticRunner.forTesting(
      scope: scope,
      config: SupabaseConfig(
        url: 'http://127.0.0.1:${server.port}',
        publishableKey: key,
      ),
      responseLimit: limit,
      runnerClock: runnerClock,
    ).run(credentials);
    final path = Platform.environment['NOURA_SRD_SYNTHETIC_EXPORT'];
    if (path != null) {
      final now = DateTime.now().toUtc().toIso8601String();
      final encoded = jsonEncode({
        ...result,
        'run_id': scope.json['run_id'],
        'wrapper_sha256': 'a' * 64,
        'started_at': now,
        'finished_at': now,
      });
      await File(
        path,
      ).writeAsString('$encoded\n', mode: FileMode.append, flush: true);
    }
    return result;
  }

  test(
    'real SDK loopback18 including nonempty tombstones historical receipts range and gate',
    () async {
      final result = await run();
      expect(
        result['status'],
        'AWAITING_ADMIN_POSTFLIGHT',
        reason: jsonEncode(result),
      );
      expect((result['cases'] as Map).values.toSet(), {'PASS'});
      expect(received.length, 18);
      expect(
        (result['request_trace'] as List).every(
          (t) => t['binding'] == 'VERIFIED',
        ),
        true,
      );
      expect(
        received.any(
          (p) =>
              p.contains('preview') ||
              p.contains('execute') ||
              p.contains('storage'),
        ),
        false,
      );
      final encoded = jsonEncode(result);
      expect(encoded.contains('private-synthetic'), false);
      expect(encoded.contains('synthetic-refresh'), false);
      expect(encoded.contains('access_token'), false);
      expect(result['old_expired_attempt_retired'], false);
    },
  );
  for (final bad in [
    'wrongUser',
    'dropTombstones',
    'wrongReceipt',
    'nonce',
    'redirect',
  ]) {
    test(
      '$bad stops without retry/write and preserves only sanitized result',
      () async {
        variant = bad;
        final result = await run();
        expect(result['status'], 'STOPPED_NOT_PASS_SDK_READ');
        expect(received.length, lessThan(19));
        expect(received.contains('/forbidden'), false);
        expect(
          received.any((p) => p.contains('preview') || p.contains('execute')),
          false,
        );
        expect(result['reason'], 'STOPPED_REDACTED');
      },
    );
  }
  test('cleanup503 never becomes logout proof or retry', () async {
    variant = 'cleanup503';
    final result = await run();
    expect((result['cleanup'] as Map).values.toSet(), {'NOT_CONFIRMED'});
    expect(received.where((p) => p.contains('logout')).length, 2);
  });
  test(
    'Auth503 sends one attempt only and never retries or logs response body',
    () async {
      variant = 'auth503';
      final result = await run();
      expect(result['status'], 'STOPPED_NOT_PASS_SDK_READ');
      expect(received.where((p) => p == '/auth/v1/token').length, 1);
      expect((result['request_trace'] as List).single['http_status'], 503);
    },
  );
  test(
    'wrong credential body and late unsent request are rejected before send',
    () async {
      final origin = Uri.parse('http://127.0.0.1:${server.port}');
      final g = SrGuard(scope, origin, key, credentials);
      final uri = origin.resolve('/auth/v1/token?grant_type=password');
      final call = g.reserve('POST', uri), client = HttpClient();
      try {
        final request = await client.postUrl(uri);
        request.headers.set('apikey', key);
        request.headers.set('authorization', 'Bearer $key');
        expect(
          () => g.validate(
            call,
            request.headers,
            utf8.encode(
              jsonEncode({
                'email': 'wrong@example.invalid',
                'password': 'other',
              }),
            ),
          ),
          throwsA(isA<SrFailure>()),
        );
        g.stopped = true;
        expect(
          () => g.validate(
            call,
            request.headers,
            utf8.encode(
              jsonEncode({
                'email': credentials['A']!.email,
                'password': credentials['A']!.password,
              }),
            ),
          ),
          throwsA(isA<SrFailure>()),
        );
        request.abort();
        expect(received, isEmpty);
      } finally {
        client.close(force: true);
      }
    },
  );
  test('test factory cannot proxy a remote DEV host', () {
    expect(
      () => ProgressSdkReadDiagnosticRunner.forTesting(
        scope: scope,
        config: SupabaseConfig(
          url: scope.json['target'] as String,
          publishableKey: key,
        ),
      ),
      throwsA(isA<SrFailure>()),
    );
  });
  test(
    'ordered route guard rejects mutation, storage, refresh and wrong order before sockets',
    () {
      final g = SrGuard(
        scope,
        Uri.parse(scope.json['target'] as String),
        key,
        credentials,
      );
      for (final route in [
        '/rest/v1/rpc/preview_progress_mutation',
        '/rest/v1/rpc/execute_progress_mutation',
        '/storage/v1/bucket',
        '/auth/v1/token?grant_type=refresh_token',
        '/auth/v1/user',
      ]) {
        expect(
          () => g.reserve('POST', Uri.parse('${scope.json['target']}$route')),
          throwsA(isA<SrFailure>()),
        );
      }
      expect(g.trace, isEmpty);
    },
  );
  test(
    'separate producer emits two bound observations and cannot run twice',
    () async {
      final runner = ProgressSdkReadDiagnosticRunner.forTesting(
        scope: scope,
        config: SupabaseConfig(
          url: 'http://127.0.0.1:${server.port}',
          publishableKey: key,
        ),
      );
      final result = await runner.run(credentials);
      final values = (result['context_diagnostics'] as List).cast<Map>();
      expect(values.map((v) => v['request_id']), ['SRQ05', 'SRQ07']);
      expect(values.map((v) => v['actor']), ['A', 'B']);
      for (final v in values) {
        expect(v.keys.toSet(), {
          'version',
          'evidence_kind',
          'request_id',
          'actor',
          'candidate',
          'sdk_outcome',
          'runner_policy',
          'scope_before',
          'scope_after',
          'dispose_failed',
          'http_status',
        });
        expect(v['evidence_kind'], 'SYNTHETIC_SDK_READ_CONTEXT_OBSERVATION_V1');
        expect(v['candidate'], 'configuredCandidate');
        expect(v['sdk_outcome'], 'accepted');
        expect(v['runner_policy'], 'candidate');
        expect(v['scope_before'], true);
        expect(v['scope_after'], true);
        expect(v['dispose_failed'], false);
        expect(v['http_status'], 200);
      }
      final count = received.length;
      await expectLater(runner.run(credentials), throwsA(isA<SrFailure>()));
      expect(received.length, count);
    },
  );
  for (final entry in <String, (String, String, String)>{
    'version2': ('configuredCandidate', 'accepted', 'utcVersionMismatch'),
    'unconfigured': ('unconfigured', 'nullCalendar', 'missingCalendar'),
    'privateField': ('contextFields', 'rejected', 'notReached'),
    'owner': ('ownerMismatch', 'rejected', 'notReached'),
    'future': ('issuedAfterObserverClock', 'rejected', 'notReached'),
    'expired': ('expiredAtObserverClock', 'rejected', 'notReached'),
    'http500': ('httpNon200', 'rejected', 'notReached'),
    'invalidJson': ('invalidJson', 'rejected', 'notReached'),
  }.entries) {
    test(
      'context diagnostic ${entry.key} stops at first context and retains only fixed codes',
      () async {
        variant = entry.key;
        final result = await run();
        expect(result['status'], 'STOPPED_NOT_PASS_SDK_READ');
        expect(result['stage'], 'SRQ05');
        expect(received.length, 7);
        final v = (result['context_diagnostics'] as List).single as Map;
        expect(v['candidate'], entry.value.$1);
        expect(v['sdk_outcome'], entry.value.$2);
        expect(v['runner_policy'], entry.value.$3);
        expect(
          received
              .where((p) => p == '/rest/v1/rpc/read_progress_context')
              .length,
          1,
        );
        expect(received.where((p) => p.contains('logout')).length, 2);
        expect(
          received.any(
            (p) =>
                p.contains('snapshot') ||
                p.contains('lookup') ||
                p.contains('storage'),
          ),
          false,
        );
        final encoded = jsonEncode(result);
        for (final sentinel in [
          'private-context-sentinel',
          'private-health-key',
          'private-synthetic',
          'synthetic-refresh',
          'access_token',
          'request_nonce',
          'FormatException',
        ]) {
          expect(encoded.contains(sentinel), false);
        }
      },
    );
  }
  test(
    'runner deadline diagnostic does not alter SDK clock or add request',
    () async {
      final result = await run(
        runnerClock: () => DateTime.now().toUtc().add(const Duration(hours: 1)),
      );
      final v = (result['context_diagnostics'] as List).single as Map;
      expect(result['status'], 'STOPPED_NOT_PASS_SDK_READ');
      expect(received.length, 7);
      expect(v['candidate'], 'configuredCandidate');
      expect(v['sdk_outcome'], 'accepted');
      expect(v['runner_policy'], 'expiredAtRunnerClock');
    },
  );
  test(
    'observer overflow remains observation and never adds a second SDK gate',
    () async {
      final result = await run(limit: 8);
      expect(result['status'], 'AWAITING_ADMIN_POSTFLIGHT');
      expect(received.length, 18);
      for (final v in result['context_diagnostics']) {
        expect(v['candidate'], 'observerLimit');
        expect(v['sdk_outcome'], 'accepted');
      }
    },
  );
  test(
    'observer clock failure remains sanitized and SDK authoritative',
    () async {
      final result = await ProgressSdkReadDiagnosticRunner.forTesting(
        scope: scope,
        config: SupabaseConfig(
          url: 'http://127.0.0.1:${server.port}',
          publishableKey: key,
        ),
        observerClock: () => throw StateError('private-context-sentinel'),
      ).run(credentials);
      expect(result['status'], 'AWAITING_ADMIN_POSTFLIGHT');
      expect(received.length, 18);
      for (final v in result['context_diagnostics']) {
        expect(v['candidate'], 'observerUnavailable');
      }
      expect(jsonEncode(result).contains('private-context-sentinel'), false);
    },
  );
  test(
    'final transport close failure preserves diagnostics and never awards success',
    () async {
      final runner = ProgressSdkReadDiagnosticRunner.forTesting(
        scope: scope,
        config: SupabaseConfig(
          url: 'http://127.0.0.1:${server.port}',
          publishableKey: key,
        ),
      );
      var injected = false;
      beforeContextResponse = () {
        if (!injected) {
          injected = true;
          runner.guard!.clients.add(_FailingFinalClose());
        }
      };
      final result = await runner.run(credentials);
      expect(result['status'], 'STOPPED_NOT_PASS_SDK_READ');
      expect(result['reason'], 'DISPOSE_FAILED');
      expect((result['request_trace'] as List).length, 18);
      expect((result['context_diagnostics'] as List).length, 2);
      expect(received.length, 18);
      expect(jsonEncode(result).contains('private-close-sentinel'), false);
    },
  );
}

final class _FailingFinalClose implements HttpClient {
  @override
  void close({bool force = false}) =>
      throw StateError('private-close-sentinel');
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}
