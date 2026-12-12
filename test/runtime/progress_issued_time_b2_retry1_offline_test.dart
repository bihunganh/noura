import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../features/workout/supabase_workout_session_source_test.dart' as sdk;
import 'support/progress_context_diagnostics.dart';
import 'support/progress_issued_time_observation.dart';
import 'support/progress_issued_time_b2_retry1_runner.dart';
import 'support/progress_r0_runner.dart' show R0Credential, r0Owners;

const _credential = R0Credential(issuedTimeAliasA, 'synthetic-only-password');
final _origin = DateTime.parse('2026-12-07T10:00:00.000000Z');
DateTime _at(int us) => _origin.add(Duration(microseconds: us));

Map<String, dynamic> _frame(String nonce, Map<String, dynamic> c) => {
  'protocol': 'noura-progress-api-v1',
  'action': 'context',
  'owner_id': r0Owners['A'],
  'request_nonce': nonce,
  'body': c['unconfigured'] == true
      ? {'timezone': null, 'preference_version': 0, 'calendar': null}
      : {
          'timezone': 'UTC',
          'preference_version': 1,
          'calendar': {
            'today': c['invalid_today'] ?? '2026-12-07',
            'issued_at':
                c['invalid_issued_text'] ??
                _at(c['issued'] as int).toIso8601String(),
            'valid_until': _at(c['until'] as int).toIso8601String(),
          },
        },
};

final class _Fixture {
  _Fixture(this.server, this.variant)
    : config = SupabaseConfig(
        url: 'http://127.0.0.1:${server.port}',
        publishableKey: 'sb_publishable_synthetic_issued_time',
      );
  final HttpServer server;
  final SupabaseConfig config;
  final String variant;
  final received = <String>[];
  late Map<String, dynamic> c;
  static Future<_Fixture> create(String variant) async {
    final f = _Fixture(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      variant,
    );
    f.server.listen(f.respond);
    return f;
  }

  Future<void> respond(HttpRequest r) async {
    received.add(r.uri.path);
    final text = await utf8.decoder.bind(r).join();
    final p = text.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(text) as Map<String, dynamic>;
    r.response.headers.contentType = ContentType.json;
    Object? response;
    if (r.uri.path == '/auth/v1/token') {
      if (variant == 'login400') {
        r.response.statusCode = 400;
        response = {
          'code': 'invalid_credentials',
          'message': 'private-sentinel',
        };
      } else {
        final uid = r0Owners[variant == 'wrongLoginUid' ? 'B' : 'A']!;
        response = {
          'access_token': sdk.jwt(
            uid,
            sdk.sidA,
            DateTime.now().toUtc().add(
              Duration(seconds: variant == 'shortToken' ? 60 : 3600),
            ),
          ),
          'refresh_token': 'synthetic-refresh-private-sentinel',
          'token_type': 'bearer',
          'expires_in': variant == 'shortToken' ? 60 : 3600,
          'user': {
            'id': uid,
            'aud': 'authenticated',
            'created_at': '2026-12-06T00:00:00Z',
            'app_metadata': {},
            'user_metadata': {},
          },
        };
      }
    } else if (r.uri.path == '/auth/v1/user') {
      response = {
        'id': r0Owners[variant == 'wrongUser' ? 'B' : 'A'],
        'aud': 'authenticated',
        'created_at': '2026-12-06T00:00:00Z',
      };
    } else if (r.uri.path == '/auth/v1/logout') {
      expect(r.uri.query, 'scope=local');
      r.response.statusCode = 204;
      await r.response.close();
      return;
    } else if (r.uri.path == '/rest/v1/rpc/read_progress_context') {
      if (variant == 'disconnect') {
        final socket = await r.response.detachSocket(writeHeaders: false);
        socket.destroy();
        return;
      }
      if (variant == 'redirect') {
        r.response.statusCode = 302;
        r.response.headers.set(
          'location',
          'https://example.invalid/forbidden-private-sentinel',
        );
      }
      if (variant == 'malformed') {
        r.response.write('private-sentinel-not-json');
        await r.response.close();
        return;
      }
      response = _frame(p['p_request_nonce'] as String, c);
      if (variant == 'oversize') {
        (response as Map)['private-sentinel'] = 'x' * 4259841;
      }
      if (variant == 'wrongOwner') {
        (response as Map)['owner_id'] = r0Owners['B'];
      }
      if (variant == 'wrongNonce') {
        (response as Map)['request_nonce'] =
            '99999999-0000-4000-8000-000000000001';
      }
    } else {
      fail('Non-allowlisted loopback request');
    }
    r.response.write(jsonEncode(response));
    await r.response.close();
  }

  ProgressIssuedTimeB2Runner runner(
    Map<String, dynamic> value, {
    bool failDispose = false,
    Future<void> Function(SupabaseClient)? beforeContext,
  }) {
    c = value;
    var index = 0;
    final readings = [
      _at(value['observer'] as int),
      _at(value['observer'] as int),
      _at(value['sdk'] as int),
    ];
    return ProgressIssuedTimeB2Runner.offline(
      config: config,
      clock: () => readings[index++ < 2 ? index - 1 : 2],
      policyClock: () => _at(value['sdk'] as int),
      beforeContext: beforeContext,
      simulateContextDisposeFailure: failDispose,
    );
  }

  Future<void> close() => server.close(force: true);
}

void _safe(Map<String, Object?> result) {
  final text = jsonEncode(result);
  for (final secret in [
    'private-sentinel',
    'synthetic-refresh',
    'Bearer ',
    issuedTimeAliasA,
    r0Owners['A']!,
    r0Owners['B']!,
    'issued_at',
    '2026-12-07T',
  ]) {
    expect(text.contains(secret), false);
  }
  expect(result['flutter_write_gate'], false);
  expect(result['fixture_writes'], 0);
  expect(result['Storage_operations'], 0);
  expect(result['M3'], 'PARTIAL');
}

final class _Headers implements HttpHeaders {
  _Headers(this.values);
  final Map<String, String> values;
  @override
  String? value(String name) => values[name];
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw const IssuedTimeFailure();
}

void main() {
  final fixtures =
      jsonDecode(
            File(
              'docs/m3/PROGRESS_M3_ISSUED_TIME_FIXTURES_20261207.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final good = Map<String, dynamic>.from(
    (fixtures['cases'] as List).first as Map,
  );
  test(
    'attempt slots block wrong route, method, query, refresh and duplicate reserve',
    () {
      final origin = Uri.parse('http://127.0.0.1:8');
      for (final path in [
        '/auth/v1/token?grant_type=refresh_token',
        '/auth/v1/user',
        '/rest/v1/rpc/execute_progress_mutation',
        '/storage/v1/object',
        '/auth/v1/token?grant_type=password&extra=1',
      ]) {
        final g = IssuedTimeB2Guard(origin, 'key', _credential);
        expect(
          () => g.reserve('POST', origin.resolve(path)),
          throwsA(isA<IssuedTimeFailure>()),
        );
        expect(g.trace, isEmpty);
      }
      final g = IssuedTimeB2Guard(origin, 'key', _credential);
      g.reserve('POST', origin.resolve('/auth/v1/token?grant_type=password'));
      expect(
        () => g.reserve(
          'POST',
          origin.resolve('/auth/v1/token?grant_type=password'),
        ),
        throwsA(isA<IssuedTimeFailure>()),
      );
      expect(g.trace.length, 1);
    },
  );
  test('headers, credential body and validation ACK precede dispatch', () {
    for (final mode in [
      'apikey',
      'bearer',
      'email',
      'password',
      'extra',
      'security',
    ]) {
      final o = Uri.parse('http://127.0.0.1:8');
      final g = IssuedTimeB2Guard(o, 'key', _credential);
      final call = g.reserve(
        'POST',
        o.resolve('/auth/v1/token?grant_type=password'),
      );
      expect(() => g.dispatched(call), throwsA(isA<IssuedTimeFailure>()));
      final headers = {
        'apikey': mode == 'apikey' ? 'wrong' : 'key',
        'authorization': mode == 'bearer' ? 'Bearer wrong' : 'Bearer key',
      };
      final body = <String, dynamic>{
        'email': mode == 'email' ? 'dev-b@example.test' : issuedTimeAliasA,
        'password': mode == 'password' ? 'wrong' : _credential.password,
      };
      if (mode == 'extra') {
        body['fixture'] = true;
      }
      if (mode == 'security') {
        body['gotrue_meta_security'] = {'captcha_token': 'private-sentinel'};
      }
      expect(
        () =>
            g.validate(call, _Headers(headers), utf8.encode(jsonEncode(body))),
        throwsA(isA<Exception>()),
      );
      expect((call['entry'] as Map)['dispatched'], false);
    }
  });
  test('monotonic total/core watchdog blocks before socket creation', () {
    final o = Uri.parse('http://127.0.0.1:8');
    for (final seconds in [90, 120, 121]) {
      final g = IssuedTimeB2Guard(
        o,
        'key',
        _credential,
        elapsedOverride: () => Duration(seconds: seconds),
      );
      expect(
        () =>
            g.reserve('POST', o.resolve('/auth/v1/token?grant_type=password')),
        throwsA(isA<IssuedTimeFailure>()),
      );
      expect(g.trace, isEmpty);
    }
  });
  test(
    'returned trace is a snapshot even if later producer state changes',
    () async {
      final f = await _Fixture.create('ok');
      try {
        final runner = f.runner(good);
        final r = await runner.run(_credential);
        final text = jsonEncode(r);
        runner.guard!.trace.last['http_status'] = 400;
        expect(jsonEncode(r), text);
        expect(
          () => ((r['trace'] as List).last as Map)['http_status'] = 400,
          throwsUnsupportedError,
        );
      } finally {
        await f.close();
      }
    },
  );
  test(
    'B2 production permit denied before nonexistent claim or marker access',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'noura-b2-offline-',
      );
      try {
        await expectLater(
          acquireIssuedTimeB2Permit(
            capsule:
                'docs/m3/PROGRESS_M3_ISSUED_TIME_B2_RETRY1_PACKET_20261207.json',
            preflight: 'must-not-read',
            directory: directory.path,
          ),
          throwsA(isA<IssuedTimeFailure>()),
        );
        expect(await directory.list().isEmpty, true);
      } finally {
        await directory.delete();
      }
    },
  );
  for (final raw in fixtures['cases'] as List) {
    final c = raw as Map<String, dynamic>;
    test(
      '${c['id']} new four-slot runner / frozen gateway / exact SDK hook',
      () async {
        final f = await _Fixture.create('ok');
        try {
          final runner = f.runner(c);
          final result = await runner.run(_credential);
          final timing = result['timing'] as Map;
          expect(timing['candidate'], c['candidate']);
          expect(timing['sdk_outcome'], c['sdk_outcome']);
          expect(timing['sdk_clock_call_count'], c['sdk_clock_calls']);
          expect(timing['scope_before'], true);
          expect(timing['scope_after'], true);
          if (c['sdk_clock_calls'] == 1) {
            expect(timing['quality'], 'available');
            expect(
              timing['issued_minus_observer_us'],
              (c['issued'] as int) - (c['observer'] as int),
            );
            expect(
              timing['issued_minus_sdk_us'],
              (c['issued'] as int) - (c['sdk'] as int),
            );
            expect(
              timing['remaining_at_sdk_us'],
              (c['until'] as int) - (c['sdk'] as int),
            );
          } else {
            expect(timing['quality'], 'unavailable');
            expect(timing['field_availability'], isEmpty);
            expect(timing['issued_minus_sdk_us'], isNull);
          }
          expect(f.received, [
            '/auth/v1/token',
            '/auth/v1/user',
            '/rest/v1/rpc/read_progress_context',
            '/auth/v1/logout',
          ]);
          expect(result['cleanup'], 'LOCAL_REQUEST_ACCEPTED_NOT_REVOKE_PROOF');
          expect(result['unresolved_call'], false);
          _safe(result);
          await expectLater(
            runner.run(_credential),
            throwsA(isA<IssuedTimeFailure>()),
          );
          expect(f.received.length, 4);
          // The Python offline launcher alone supplies a new TEMP output path.
          final out = Platform.environment['NOURA_B2R1_OFFLINE_OUTPUT'];
          if (c['id'] == 'IT01' && out != null) {
            final file = File(out);
            final parent = file.parent.resolveSymbolicLinksSync();
            final temp = Directory.systemTemp.resolveSymbolicLinksSync();
            expect(parent.startsWith('$temp${Platform.pathSeparator}'), true);
            expect(
              file.parent.uri.pathSegments
                  .where((s) => s.isNotEmpty)
                  .last
                  .startsWith('noura-b2-offline-'),
              true,
            );
            expect(file.uri.pathSegments.last, 'result.json');
            await file.create(exclusive: true);
            await file.writeAsString(jsonEncode(result), flush: true);
          }
        } finally {
          await f.close();
        }
      },
    );
  }
  test(
    'observer clock failure is unavailable while unchanged SDK may still accept',
    () async {
      final f = await _Fixture.create('ok');
      f.c = good;
      var reads = 0;
      try {
        final runner = ProgressIssuedTimeB2Runner.offline(
          config: f.config,
          clock: () {
            if (reads++ == 1) {
              throw const FormatException('private-sentinel');
            }
            return _origin;
          },
          policyClock: () => _origin,
        );
        final result = await runner.run(_credential);
        final t = result['timing'] as Map;
        expect(t['candidate'], 'observerUnavailable');
        expect(t['sdk_outcome'], 'accepted');
        expect(t['quality'], 'unavailable');
        expect(t['issued_minus_sdk_us'], isNull);
        expect(result['reason'], 'NONE');
        expect(f.received.length, 4);
        _safe(result);
      } finally {
        await f.close();
      }
    },
  );
  for (final raw in fixtures['parser_cases'] as List) {
    final c = raw as Map<String, dynamic>;
    test('${c['id']} unchanged six-digit UTC parser', () {
      expect(
        progressWireTime(c['text']).difference(_origin).inMicroseconds,
        c['expected_fraction_us'],
      );
    });
  }
  for (final variant in [
    'login400',
    'wrongLoginUid',
    'shortToken',
    'wrongUser',
    'redirect',
    'malformed',
    'oversize',
    'wrongOwner',
    'wrongNonce',
    'disconnect',
  ]) {
    test('guarded $variant stops without refresh/retry/raw output', () async {
      final f = await _Fixture.create(variant);
      try {
        final r = await f.runner(good).run(_credential);
        _safe(r);
        expect(r['reason'], 'STOPPED_REDACTED');
        final expected = variant == 'wrongUser'
            ? 2
            : {'login400', 'wrongLoginUid', 'shortToken'}.contains(variant)
            ? 1
            : variant == 'disconnect'
            ? 3
            : 4;
        expect(f.received.length, expected);
        expect(r['unresolved_call'], variant == 'disconnect');
        if (variant == 'disconnect') {
          expect(r['cleanup'], 'NOT_ATTEMPTED_UNVERIFIED');
          expect((r['trace'] as List).last['response_complete'], false);
        }
        if (variant == 'oversize') {
          expect((r['timing'] as Map)['candidate'], 'observerLimit');
        }
      } finally {
        await f.close();
      }
    });
  }
  test('SDK disposal failure cannot become accepted timing evidence', () async {
    final f = await _Fixture.create('ok');
    try {
      final r = await f.runner(good, failDispose: true).run(_credential);
      final t = r['timing'] as Map;
      expect(t['dispose_failed'], true);
      expect(t['sdk_outcome'], 'rejected');
      expect(t['sdk_clock_call_count'], 0);
      expect(t['issued_minus_sdk_us'], isNull);
      expect(f.received.length, 4);
      _safe(r);
    } finally {
      await f.close();
    }
  });
  test(
    'rebound lease stops old scope before context and cannot logout replacement token',
    () async {
      final f = await _Fixture.create('ok');
      try {
        final r = await f
            .runner(
              good,
              beforeContext: (client) async {
                await client.auth.setInitialSession(
                  jsonEncode({
                    'access_token': sdk.jwt(
                      r0Owners['A']!,
                      sdk.sidB,
                      DateTime.now().toUtc().add(const Duration(hours: 1)),
                    ),
                    'refresh_token': 'synthetic-rebound',
                    'token_type': 'bearer',
                    'user': {'id': r0Owners['A']},
                  }),
                );
                await sdk.drain();
              },
            )
            .run(_credential);
        expect(f.received.length, 2);
        expect(r['cleanup'], 'NOT_ATTEMPTED_UNVERIFIED');
        expect((r['timing'] as Map)['scope_before'], false);
        expect((r['timing'] as Map)['sdk_clock_call_count'], 0);
        _safe(r);
      } finally {
        await f.close();
      }
    },
  );
  test(
    'wrong A alias and non-synthetic credential rejected before socket allocation',
    () async {
      final f = await _Fixture.create('ok');
      try {
        for (final c in [
          const R0Credential('dev-b@example.test', 'synthetic-password'),
          const R0Credential(issuedTimeAliasA, 'not-synthetic'),
        ]) {
          await expectLater(
            f.runner(good).run(c),
            throwsA(isA<IssuedTimeFailure>()),
          );
        }
        expect(f.received, isEmpty);
      } finally {
        await f.close();
      }
    },
  );
  test('live entry and foreign URL closed without credentials or network', () {
    expect(issuedTimeB2ClosedEntry, throwsA(isA<IssuedTimeFailure>()));
    for (final url in [
      'https://wuhxwgbhioooibquvbrt.supabase.co',
      'http://localhost:8',
      'http://127.0.0.1:8/other',
      'http://user@127.0.0.1:8',
    ]) {
      expect(
        () => IssuedTimeB2Guard(Uri.parse(url), 'synthetic', _credential),
        throwsA(isA<IssuedTimeFailure>()),
      );
    }
  });
  for (final variant in [
    'missing',
    'multiple',
    'beforeObserver',
    'overflow',
    'inconsistent',
  ]) {
    test(
      'hook $variant preserves returned value and never fabricates timing fields',
      () {
        var calls = 0;
        final values = [
          _origin,
          _origin,
          variant == 'overflow'
              ? _origin.add(const Duration(days: 2))
              : _origin,
        ];
        final rec = IssuedTimeObservation(
          clock: () => values[calls++ < 2 ? calls - 1 : 2],
        );
        rec.dispatch();
        const nonce = '66666666-0000-4000-8000-000000000001';
        if (variant == 'beforeObserver') {
          expect(rec.sdkClock(), same(_origin));
        }
        rec.observe(
          _frame(
            nonce,
            variant == 'inconsistent' ? {...good, 'issued': 1} : good,
          ),
          owner: r0Owners['A']!,
          nonce: nonce,
        );
        if (variant != 'missing') {
          final expected = variant == 'overflow' ? values[2] : _origin;
          expect(rec.sdkClock(), same(expected));
        }
        if (variant == 'multiple') {
          rec.sdkClock();
        }
        if (variant == 'inconsistent') {
          rec.outcome = ContextSdkOutcome.accepted;
        }
        final report = rec.finish();
        expect(
          report['quality'],
          variant == 'overflow'
              ? 'outOfRange'
              : variant == 'inconsistent'
              ? 'inconsistent'
              : 'unavailable',
        );
        expect(report['field_availability'], isEmpty);
        expect(report['issued_minus_sdk_us'], isNull);
        final before = jsonEncode(report);
        rec.sdkClock();
        expect(jsonEncode(report), before);
        expect(rec.finish, throwsA(isA<IssuedTimeFailure>()));
      },
    );
  }
}
