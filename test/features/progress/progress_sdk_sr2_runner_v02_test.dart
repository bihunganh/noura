import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';

import '../../runtime/support/progress_r0_runner.dart'
    show R0Credential, r0Owners;
import '../../runtime/support/progress_sdk_sr2_runner_v02.dart';
import '../../runtime/support/progress_sr2_journal_v02.dart';
import '../../runtime/support/progress_sr2_admission_v02.dart';

void main() {
  test('synthetic admission cannot authorize production or arbitrary URLs', () {
    for (final url in [
      'https://wuhxwgbhioooibquvbrt.supabase.co',
      'http://localhost:9090',
      'http://127.0.0.1:9090?secret=1',
    ]) {
      expect(
        () => Sr2Admission.synthetic(Uri.parse(url)),
        throwsFormatException,
      );
    }
  });
  test('missing broker admission cannot construct a real SDK run', () {
    expect(() => Sr2Admission.fromBroker({}), throwsA(anything));
  });
  late HttpServer server;
  late SrScope scope;
  late Directory temp;
  Sr2SdkJournal? journal;
  final tokens = <String, String>{};
  final received = <String>[];
  var variant = 'ok';
  const key = 'sb_publishable_synthetic_sr';
  const credentials = {
    'A': R0Credential('a@example.invalid', 'private-synthetic-A'),
    'B': R0Credential('b@example.invalid', 'private-synthetic-B'),
  };
  String b64(Object x) =>
      base64Url.encode(utf8.encode(jsonEncode(x))).replaceAll('=', '');
  setUp(() async {
    variant = 'ok';
    temp = await Directory.systemTemp.createTemp('noura-sr2-sdk-');
    tokens.clear();
    received.clear();
    scope = SrScope(
      jsonDecode(
            await File(
              'docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json',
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
      r.response.headers.contentType = ContentType.json;
      if (response != null) r.response.write(jsonEncode(response));
      await r.response.close();
    });
  });
  tearDown(() async {
    await server.close(force: true);
    final resolved = temp.resolveSymbolicLinksSync();
    expect(
      FileSystemEntity.parentOf(resolved),
      Directory.systemTemp.resolveSymbolicLinksSync(),
    );
    expect(
      resolved.split(Platform.pathSeparator).last.startsWith('noura-sr2-sdk-'),
      isTrue,
    );
    await Directory(resolved).delete(recursive: true);
  });
  Future<Map<String, dynamic>> run() async {
    final config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: key,
    );
    final j = journal = Sr2SdkJournal.create(
      temp,
      Uri.parse(config.url),
      scope.json['namespace'] as Object,
      scope.json['owners'] as Object,
    );
    final proof = Sr2SyntheticAdminProof(
      namespace: scope.json['namespace'] as Object,
      owners: scope.json['owners'] as Object,
    );
    j.preflight(proof);
    final result = await ProgressSdkSr2Runner.forTesting(
      scope: scope,
      config: config,
      journal: j,
    ).run(credentials);
    final complete = j.postflight(proof);
    return {...result, 'journal_complete': complete, 'journal': j.summary};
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
      expect(result['journal_complete'], isTrue);
      expect((journal!.summary['states'] as Map).length, 22);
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
      final j = Sr2SdkJournal.create(
        temp,
        origin,
        scope.json['namespace'] as Object,
        scope.json['owners'] as Object,
      );
      j.preflight(
        Sr2SyntheticAdminProof(
          namespace: scope.json['namespace'] as Object,
          owners: scope.json['owners'] as Object,
        ),
      );
      final g = SrGuard(scope, origin, key, credentials, j);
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
    final j = Sr2SdkJournal.create(
      temp,
      Uri.parse('http://127.0.0.1:${server.port}'),
      scope.json['namespace'] as Object,
      scope.json['owners'] as Object,
    );
    expect(
      () => ProgressSdkSr2Runner.forTesting(
        scope: scope,
        journal: j,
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
      final origin = Uri.parse('http://127.0.0.1:${server.port}');
      final j = Sr2SdkJournal.create(
        temp,
        origin,
        scope.json['namespace'] as Object,
        scope.json['owners'] as Object,
      );
      j.preflight(
        Sr2SyntheticAdminProof(
          namespace: scope.json['namespace'] as Object,
          owners: scope.json['owners'] as Object,
        ),
      );
      final g = SrGuard(scope, origin, key, credentials, j);
      for (final route in [
        '/rest/v1/rpc/preview_progress_mutation',
        '/rest/v1/rpc/execute_progress_mutation',
        '/storage/v1/bucket',
        '/auth/v1/token?grant_type=refresh_token',
        '/auth/v1/user',
      ]) {
        expect(
          () => g.reserve('POST', origin.resolve(route)),
          throwsA(isA<SrFailure>()),
        );
      }
      expect(g.trace, isEmpty);
    },
  );
}
