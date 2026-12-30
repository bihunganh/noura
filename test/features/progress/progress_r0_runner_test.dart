import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';

import '../../runtime/support/progress_r0_runner.dart';
import '../workout/supabase_workout_session_source_test.dart' as sdk;

void main() {
  test('Dart entry marker is exclusive across duplicate launches', () async {
    final directory = await Directory.systemTemp.createTemp('noura-r0-entry-');
    try {
      await claimR0Entry(directory, 'synthetic-run');
      await expectLater(
        claimR0Entry(directory, 'synthetic-run'),
        throwsA(isA<FileSystemException>()),
      );
      expect(
        jsonDecode(
          await File('${directory.path}/started.json').readAsString(),
        )['status'],
        'ENTRY_STARTED_DO_NOT_REPEAT',
      );
    } finally {
      await directory.delete(recursive: true);
    }
  });
  late HttpServer server;
  late R0Scope scope;
  late ProgressR0Runner runner;
  late List<String> received;
  late Map<String, String> tokens;
  late String? failAt;
  late String? responseVariant;
  late bool wrongOwner, redirect, wrongContext, cleanupFail;
  setUp(() async {
    scope = R0Scope(
      jsonDecode(
            File(
              'docs/m3/PROGRESS_M3_R0_ACCOUNT_SCOPE_20261206.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>,
    );
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    received = [];
    tokens = {};
    failAt = null;
    responseVariant = null;
    wrongOwner = false;
    redirect = false;
    wrongContext = false;
    cleanupFail = false;
    runner = ProgressR0Runner.forTesting(
      scope: scope,
      config: SupabaseConfig(
        url: 'http://127.0.0.1:${server.port}',
        publishableKey: 'sb_publishable_synthetic',
      ),
    );
    server.listen((r) async {
      received.add('${r.method} ${r.uri.path}');
      final text = await utf8.decoder.bind(r).join();
      final p = text.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(text) as Map<String, dynamic>;
      Object? response;
      if (r.uri.path == '/auth/v1/token') {
        final role = (p['email'] as String).startsWith('a') ? 'A' : 'B';
        if (failAt == 'login-$role') {
          r.response.statusCode = 400;
          response = {
            'code': 'invalid_credentials',
            'msg': 'synthetic-private-error',
          };
        } else {
          final owner = wrongOwner
              ? '00000000-0000-0000-0000-000000000009'
              : r0Owners[role]!;
          final claims = <String, Object?>{
            'sub': owner,
            'session_id': role == 'A' ? sdk.sidA : sdk.sidB,
            'exp':
                DateTime.now()
                    .toUtc()
                    .add(const Duration(hours: 1))
                    .millisecondsSinceEpoch ~/
                1000,
          };
          if (responseVariant == 'missingSid') claims.remove('session_id');
          if (responseVariant == 'wrongSub') claims['sub'] = r0Owners['B'];
          if (responseVariant == 'invalidExp') claims['exp'] = 'private-claim';
          if (responseVariant == 'expired') claims['exp'] = 1;
          var token = sdk.jwt(
            owner,
            role == 'A' ? sdk.sidA : sdk.sidB,
            DateTime.now().toUtc().add(const Duration(hours: 1)),
            claims: claims,
          );
          if (responseVariant == 'malformedJwt') token = 'private-invalid-jwt';
          if (responseVariant == 'invalidClaims') {
            token = 'header.%%%.signature';
          }
          if (responseVariant == 'fullV2Response') {
            claims.addAll({
              'iss': 'https://example.invalid/auth/v1',
              'aud': 'authenticated',
              'role': 'authenticated',
              'aal': 'aal1',
              'is_anonymous': false,
              'amr': [
                {'method': 'password', 'timestamp': 1796570000},
              ],
            });
            String encode(Object value) => base64Url
                .encode(utf8.encode(jsonEncode(value)))
                .replaceAll('=', '');
            token =
                '${encode({'alg': 'ES256', 'typ': 'JWT'})}.'
                '${encode(claims)}.synthetic-signature';
          }
          tokens[role] = token;
          response = {
            'access_token': token,
            'refresh_token': 'synthetic-refresh-$role',
            'token_type': 'bearer',
            'expires_in': 3600,
            'user': <String, dynamic>{
              'id': owner,
              'aud': 'authenticated',
              'app_metadata': {},
              'user_metadata': {},
              'created_at': '2026-12-06T00:00:00Z',
            },
          };
          if (responseVariant == 'missingSession') {
            (response as Map).remove('access_token');
          }
          if (responseVariant == 'invalidUser') {
            (response as Map)['user'] = 'synthetic-private-response';
          }
          if (responseVariant == 'fullV2Response') {
            final map = response as Map<String, dynamic>;
            map['expires_at'] = claims['exp'];
            (map['user'] as Map<String, dynamic>).addAll({
              'is_anonymous': false,
              'email': 'synthetic-private-response@example.invalid',
              'identities': [],
              'role': 'authenticated',
              'app_metadata': {
                'provider': 'email',
                'providers': ['email'],
              },
            });
          }
        }
      } else if (r.uri.path == '/auth/v1/user') {
        final role = r.headers.value('authorization') == 'Bearer ${tokens['A']}'
            ? 'A'
            : 'B';
        response = {
          'id': responseVariant == 'wrongVerifiedUser'
              ? r0Owners['B']
              : r0Owners[role],
          'aud': 'authenticated',
          'app_metadata': {},
          'user_metadata': {},
          'created_at': '2026-12-06T00:00:00Z',
        };
      } else if (r.uri.path == '/auth/v1/logout') {
        expect(r.uri.query, 'scope=local');
        r.response.statusCode = cleanupFail ? 503 : 204;
      } else if (r.method == 'GET') {
        if (failAt == 'table') {
          r.response.statusCode = 200;
          response = [];
        } else {
          r.response.statusCode = 406;
          response = {'code': 'PGRST106'};
        }
      } else {
        final bearer = r.headers.value('authorization');
        final role = bearer == 'Bearer ${tokens['A']}'
            ? 'A'
            : bearer == 'Bearer ${tokens['B']}'
            ? 'B'
            : null;
        if (role == null) {
          r.response.statusCode = failAt == 'denial-500' ? 500 : 401;
          response = {'code': '42501'};
        } else if (redirect) {
          r.response.statusCode = 302;
          r.response.headers.set(
            'location',
            'http://127.0.0.1:${server.port}/forbidden',
          );
        } else {
          final context = {
            'timezone': wrongContext ? 'UTC' : null,
            'preference_version': 0,
            'calendar': null,
          };
          final action = switch (r.uri.pathSegments.last) {
            'read_progress_context' => 'context',
            'read_progress_snapshot' => 'read',
            _ => 'lookup',
          };
          response = {
            'protocol': 'noura-progress-api-v1',
            'action': action,
            'owner_id': r0Owners[role],
            'request_nonce': p['p_request_nonce'],
            'body': switch (action) {
              'context' => context,
              'read' => {
                'context': context,
                'snapshot': {
                  'from': '2026-12-06',
                  'to': '2026-12-06',
                  'revision': 'a' * 64,
                  'phases': [],
                  'metrics': [],
                  'photos': [],
                },
              },
              _ => {'outcome': 'not_found', 'known_not_applied': false},
            },
            if (action == 'lookup') 'command_key': p['p_command_key'],
            if (action == 'lookup')
              'canonical_envelope': p['p_canonical_envelope'],
          };
        }
      }
      r.response.headers.contentType = ContentType.json;
      r.response.headers.set('x-supabase-api-version', '2024-01-01');
      if (response != null) r.response.write(jsonEncode(response));
      await r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
  });
  Future<Map<String, dynamic>> run() => runner.run({
    'A': const R0Credential(
      'a@example.invalid',
      'synthetic-private-password-A',
    ),
    'B': const R0Credential(
      'b@example.invalid',
      'synthetic-private-password-B',
    ),
  });
  test(
    'full offline7case flow counts39requests, R10 cannot self-pass',
    () async {
      final result = await run();
      expect(result['status'], 'AWAITING_ADMIN_POSTFLIGHT');
      expect(result['diagnostic'], {
        'version': 'noura-r0-diagnostic-v1',
        'actor': 'B',
        'stage': 'complete',
        'reason': 'none',
      });
      expect(result['cases'], {
        'R01': 'PASS',
        'R02': 'PASS',
        'R03': 'PASS',
        'R04': 'PASS',
        'R05': 'PASS',
        'R06': 'PASS',
        'R10': 'NOT_RUN',
      });
      final trace = result['request_trace'] as List;
      expect(trace.length, 39);
      expect(trace.where((t) => t['channel'] == 'auth').length, 6);
      expect(received.length, 39);
      expect(
        received.any(
          (r) =>
              r.contains('/rpc/preview_') ||
              r.contains('/rpc/execute_') ||
              r.contains('/storage'),
        ),
        false,
      );
      expect(
        (result['cleanup'] as Map).values.every(
          (s) => s == 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF',
        ),
        true,
      );
      final text = jsonEncode(result);
      for (final secret in [
        ...tokens.values,
        'synthetic-private-password-A',
        'synthetic-private-password-B',
        'synthetic-refresh-A',
      ]) {
        expect(text, isNot(contains(secret)));
      }
      expect(result['evidence_scope'], 'SYNTHETIC_LOOPBACK_NOT_LIVE_AUTH');
    },
  );
  test('A login failure stops before B, no retry or generic logout', () async {
    failAt = 'login-A';
    final result = await run();
    expect(result['status'], 'STOPPED_NOT_PASS_R0');
    expect(received, ['POST /auth/v1/token']);
    expect(result['diagnostic']['stage'], 'passwordLogin');
    expect(result['diagnostic']['reason'], 'invalidCredentials');
    expect(jsonEncode(result), isNot(contains('synthetic-private-error')));
  });
  test(
    'unexpected authenticated UID stops and does not revoke unknown session',
    () async {
      wrongOwner = true;
      final result = await run();
      expect(result['status'], 'STOPPED_NOT_PASS_R0');
      expect(received.length, 1);
      expect(received.any((r) => r.contains('logout')), false);
      expect(result['diagnostic']['stage'], 'sessionRegistration');
      expect(result['diagnostic']['reason'], 'sessionUserMismatch');
    },
  );
  for (final scenario in [
    ('missingSession', 'currentSession', 'sessionMissing'),
    ('invalidUser', 'passwordLogin', 'responseFormat'),
    ('missingSid', 'sessionRegistration', 'jwtSessionIdInvalid'),
    ('wrongSub', 'sessionRegistration', 'jwtSubjectMismatch'),
    ('invalidExp', 'sessionRegistration', 'jwtExpiryInvalid'),
    ('expired', 'sessionRegistration', 'jwtExpired'),
    ('malformedJwt', 'sessionRegistration', 'jwtShapeInvalid'),
    ('invalidClaims', 'sessionRegistration', 'jwtClaimsInvalid'),
  ]) {
    test('HTTP200 after-login diagnostic: ${scenario.$1}', () async {
      responseVariant = scenario.$1;
      final result = await run();
      expect(result['status'], 'STOPPED_NOT_PASS_R0');
      expect(received, ['POST /auth/v1/token']);
      expect(result['request_trace'][0]['http_status'], 200);
      expect(result['diagnostic'], {
        'version': 'noura-r0-diagnostic-v1',
        'actor': 'A',
        'stage': scenario.$2,
        'reason': scenario.$3,
      });
      expect(result['cleanup'], {'A': 'NOT_CONFIRMED'});
      expect((result['cases'] as Map).values.toSet(), {'NOT_RUN'});
      final output = jsonEncode(result);
      for (final secret in [
        ...tokens.values,
        'private-claim',
        'synthetic-private-response',
        'synthetic-private-password-A',
        'a@example.invalid',
        'synthetic-refresh-A',
        'private-invalid-jwt',
      ]) {
        expect(output, isNot(contains(secret)));
      }
    });
  }
  test(
    'normal synthetic v2 response with ES256 claims passes fixed guard',
    () async {
      responseVariant = 'fullV2Response';
      final result = await run();
      expect(result['status'], 'AWAITING_ADMIN_POSTFLIGHT');
      expect(received.length, 39);
      expect(result['diagnostic']['stage'], 'complete');
      expect(jsonEncode(result), isNot(contains('synthetic-private-response')));
    },
  );
  test(
    'getUser mismatch is separate and cannot enable cleanup or REST',
    () async {
      responseVariant = 'wrongVerifiedUser';
      final result = await run();
      expect(received, ['POST /auth/v1/token', 'GET /auth/v1/user']);
      expect(result['diagnostic']['stage'], 'verifyUser');
      expect(result['diagnostic']['reason'], 'verifiedUserMismatch');
      expect(result['cleanup'], {'A': 'NOT_CONFIRMED'});
    },
  );
  test('diagnostic classification never calls exception toString', () {
    final d = R0Diagnostic()..enter(R0Stage.passwordLogin);
    d.stop(_UnprintablePrivateError());
    expect(d.toJson()['reason'], 'unexpected');
    d.stop(const FormatException('synthetic-private-token'));
    expect(d.toJson()['reason'], 'responseFormat');
    d.stop(TimeoutException('synthetic-private-email'));
    expect(d.toJson()['reason'], 'timeout');
    expect(jsonEncode(d.toJson()), isNot(contains('synthetic-private')));
  });
  test('HTTP500 is not a JWT deny pass; cleanup remains local', () async {
    failAt = 'denial-500';
    final result = await run();
    expect(result['cases']['R02'], 'NOT_RUN');
    expect(result['status'], 'STOPPED_NOT_PASS_R0');
    expect(result['diagnostic']['stage'], 'negativeRpc');
    expect(received.where((r) => r.contains('logout')).length, 2);
  });
  test('unexpected private table success stops without more probes', () async {
    failAt = 'table';
    final result = await run();
    expect(result['cases']['R05'], 'NOT_RUN');
    expect(received.where((r) => r.startsWith('GET /rest')).length, 1);
    expect(result['diagnostic']['stage'], 'privateTable');
  });
  test('redirect never followed, result stops before B', () async {
    redirect = true;
    final result = await run();
    expect(result['status'], 'STOPPED_NOT_PASS_R0');
    expect(received.any((r) => r.contains('forbidden')), false);
    expect(received.where((r) => r == 'POST /auth/v1/token').length, 1);
  });
  test(
    'unexpected configured preference aborts instead of choosing fallback',
    () async {
      wrongContext = true;
      final result = await run();
      expect(result['status'], 'STOPPED_NOT_PASS_R0');
      expect(result['cases']['R03'], 'NOT_RUN');
      expect(result['diagnostic']['stage'], 'context');
    },
  );
  test('cleanup503 is NOT_CONFIRMED, never retry/global fallback', () async {
    cleanupFail = true;
    final result = await run();
    expect(
      (result['cleanup'] as Map).values.every((s) => s == 'NOT_CONFIRMED'),
      true,
    );
    expect(received.where((r) => r.contains('logout')).length, 2);
    expect(result['diagnostic']['stage'], 'complete');
    expect(result['diagnostic']['reason'], 'none');
  });
  test(
    'scope rejects alternate accounts/budgets/lookup mutation substitution',
    () {
      final j = jsonDecode(jsonEncode(scope.json)) as Map<String, dynamic>;
      j['accounts'][0]['owner_id'] = sdk.sidA;
      expect(() => R0Scope(j), throwsA(anything));
      j['accounts'][0]['owner_id'] = r0Owners['A'];
      j['postgrest_budget']['total_max'] = 34;
      expect(() => R0Scope(j), throwsA(anything));
    },
  );
  test('test factory refuses a DEV URL', () {
    expect(
      () => ProgressR0Runner.forTesting(
        scope: scope,
        config: const SupabaseConfig(
          url: 'https://wuhxwgbhioooibquvbrt.supabase.co',
          publishableKey: 'sb_publishable_synthetic',
        ),
      ),
      throwsA(isA<R0Failure>()),
    );
  });
  test(
    'network guard blocks unapproved hosts/methods/refresh/write/storage',
    () {
      final g = R0NetworkGuard(
        Uri.parse('https://$r0Project.supabase.co'),
        'sb_publishable_synthetic',
      );
      for (final uri in [
        'https://other.invalid/auth/v1/token?grant_type=password',
        'https://$r0Project.supabase.co/auth/v1/token?grant_type=refresh_token',
        'https://$r0Project.supabase.co/auth/v1/signup',
        'https://$r0Project.supabase.co/auth/v1/logout?scope=global',
        'https://$r0Project.supabase.co/rest/v1/rpc/preview_progress_mutation',
        'https://$r0Project.supabase.co/storage/v1/bucket',
      ]) {
        expect(
          () => g.permit('POST', Uri.parse(uri)),
          throwsA(isA<R0Failure>()),
        );
      }
      expect(g.trace, isEmpty);
      final uri = Uri.parse(
        'https://$r0Project.supabase.co/auth/v1/token?grant_type=password',
      );
      g.permit('POST', uri);
      expect(() => g.permit('POST', uri), throwsA(isA<R0Failure>()));
    },
  );
}

final class _UnprintablePrivateError implements Exception {
  @override
  String toString() => throw StateError('Do not format private exceptions');
}
