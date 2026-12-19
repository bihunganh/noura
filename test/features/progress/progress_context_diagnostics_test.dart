import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../runtime/support/progress_context_diagnostics.dart';
import '../workout/supabase_workout_session_source_test.dart' as sdk;
import 'progress_sdk_fixtures.dart';

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseProgressSessionSource source;
  late SupabaseProgressGateway gateway;
  late SupabaseConfig config;
  late DateTime now;
  late Map<String, dynamic> Function(Map<String, dynamic>) mutate;
  var requests = 0, status = 200, invalidJson = false, hold = false;
  Completer<void>? pending;
  Future<void> Function()? beforeResponse;
  Future<void> install(String owner, String sid) =>
      client.auth.setInitialSession(
        jsonEncode({
          'access_token': sdk.jwt(
            owner,
            sid,
            DateTime.now().toUtc().add(const Duration(hours: 1)),
          ),
          'refresh_token': 'synthetic-context-refresh',
          'token_type': 'bearer',
          'user': {'id': owner},
        }),
      );
  Map<String, dynamic> frame(String nonce) => {
    'protocol': 'noura-progress-api-v1',
    'action': 'context',
    'owner_id': sdkOwner,
    'request_nonce': nonce,
    'body': {
      'timezone': 'UTC',
      'preference_version': 1,
      'calendar': {
        'today': now.toIso8601String().substring(0, 10),
        'issued_at': now.subtract(const Duration(seconds: 2)).toIso8601String(),
        'valid_until': now.add(const Duration(minutes: 4)).toIso8601String(),
      },
    },
  };
  setUp(() async {
    now = DateTime.now().toUtc();
    requests = 0;
    status = 200;
    invalidJson = false;
    hold = false;
    pending = null;
    beforeResponse = null;
    mutate = (j) => j;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: 'sb_publishable_synthetic_context',
    );
    server.listen((r) async {
      requests++;
      expect(r.uri.path, '/rest/v1/rpc/read_progress_context');
      final p =
          jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>;
      if (beforeResponse != null) await beforeResponse!();
      if (hold) {
        pending = Completer<void>();
        await pending!.future;
      }
      r.response.statusCode = status;
      r.response.headers.contentType = ContentType.json;
      if (status == 302) {
        r.response.headers.set(
          'location',
          'https://wuhxwgbhioooibquvbrt.supabase.co/forbidden',
        );
      }
      r.response.write(
        invalidJson
            ? 'invalid-private-sentinel'
            : jsonEncode(mutate(frame(p['p_request_nonce'] as String))),
      );
      await r.response.close();
    });
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install(sdkOwner, sdk.sidA);
    source = SupabaseProgressSessionSource(client);
    await sdk.drain();
    gateway = SupabaseProgressGateway.forTesting(
      config: config,
      source: source,
      clock: () => now,
    );
  });
  tearDown(() async {
    if (pending != null && !pending!.isCompleted) pending!.complete();
    gateway.dispose();
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });
  Future<ContextDiagnosticReport> probe({
    bool disposeFailure = false,
    int limit = 4259840,
    DateTime Function()? runnerClock,
  }) => OfflineContextProbe(
    origin: Uri.parse(config.url),
    clock: () => now,
    runnerClock: runnerClock ?? () => now,
    maximumResponseBytes: limit,
    simulateDisposeFailure: disposeFailure,
  ).run(gateway, source.scope!);
  test(
    'ordinary SDK accepts configured PostgreSQL UTC wire, observer only reports candidate',
    () async {
      final j = frame('00000000-0000-0000-0000-000000000009');
      (j['body']['calendar'] as Map)['issued_at'] =
          '2026-12-06T10:43:51.611429+00:00';
      (j['body']['calendar'] as Map)['valid_until'] =
          '2026-12-06T10:48:51+00:00';
      expect(
        classifyContextCandidate(
          j,
          expectedOwner: sdkOwner,
          expectedNonce: j['request_nonce'] as String,
          receivedAtUtc: DateTime.utc(2026, 12, 6, 10, 43, 52),
          elapsed: const Duration(milliseconds: 100),
        ),
        ContextCandidate.configuredCandidate,
      );
      final result = await probe();
      expect(result.candidate, ContextCandidate.configuredCandidate);
      expect(result.sdkOutcome, ContextSdkOutcome.accepted);
      expect(result.runnerPolicy, ContextRunnerPolicy.candidate);
      expect(result.disposeFailed, false);
      expect(requests, 1);
    },
  );
  test('runner deadline is observed separately from SDK acceptance', () async {
    final result = await probe(
      runnerClock: () => now.add(const Duration(minutes: 10)),
    );
    expect(result.candidate, ContextCandidate.configuredCandidate);
    expect(result.sdkOutcome, ContextSdkOutcome.accepted);
    expect(result.runnerPolicy, ContextRunnerPolicy.expiredAtRunnerClock);
    expect(requests, 1);
  });
  test(
    'retained PG17 SQL context fixture passes unchanged SDK timestamp decoding',
    () async {
      final fixture =
          jsonDecode(
                await File(
                  'docs/m3/fixtures/progress_sdk_sql_read_v01.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final body = fixture['body']['context'] as Map<String, dynamic>;
      now = DateTime.parse(
        body['calendar']['issued_at'] as String,
      ).add(const Duration(seconds: 1));
      mutate = (j) => j..['body'] = body;
      final result = await probe();
      expect(result.candidate, ContextCandidate.configuredCandidate);
      expect(result.sdkOutcome, ContextSdkOutcome.accepted);
      expect(result.runnerPolicy, ContextRunnerPolicy.utcVersionMismatch);
    },
  );
  for (final field in ['protocol', 'action', 'owner_id', 'request_nonce']) {
    test(
      'actual SDK rejects $field binding mismatch with fixed enum only',
      () async {
        mutate = (j) => j..[field] = 'private-sentinel';
        final result = await probe();
        expect(result.candidate, switch (field) {
          'protocol' => ContextCandidate.protocolMismatch,
          'action' => ContextCandidate.actionMismatch,
          'owner_id' => ContextCandidate.ownerMismatch,
          _ => ContextCandidate.nonceMismatch,
        });
        expect(result.sdkOutcome, ContextSdkOutcome.rejected);
        expect(result.toString().contains('private-sentinel'), false);
      },
    );
  }
  final variants =
      <String, (ContextCandidate, void Function(Map<String, dynamic>))>{
        'extra envelope field': (
          ContextCandidate.envelopeFields,
          (j) {
            j['private-token-key'] = 'private-sentinel';
          },
        ),
        'context not map': (
          ContextCandidate.contextShape,
          (j) {
            j['body'] = 'private-sentinel';
          },
        ),
        'context extra field': (
          ContextCandidate.contextFields,
          (j) {
            j['body']['private-health'] = 'private-sentinel';
          },
        ),
        'boolean version': (
          ContextCandidate.preferenceVersion,
          (j) {
            j['body']['preference_version'] = true;
          },
        ),
        'bad timezone': (
          ContextCandidate.timezoneShape,
          (j) {
            j['body']['timezone'] = 'private sentinel';
          },
        ),
        'calendar missing field': (
          ContextCandidate.calendarFields,
          (j) {
            (j['body']['calendar'] as Map).remove('today');
          },
        ),
        'timestamp not UTC': (
          ContextCandidate.timestampShape,
          (j) {
            j['body']['calendar']['issued_at'] = '2026-12-06T10:00:00+07:00';
          },
        ),
        'nonpositive TTL': (
          ContextCandidate.ttlNonPositive,
          (j) {
            j['body']['calendar']['valid_until'] =
                j['body']['calendar']['issued_at'];
          },
        ),
        'oversized TTL': (
          ContextCandidate.ttlOverLimit,
          (j) {
            j['body']['calendar']['valid_until'] = now
                .add(const Duration(minutes: 6))
                .toIso8601String();
          },
        ),
        'future issued relative to client': (
          ContextCandidate.issuedAfterObserverClock,
          (j) {
            j['body']['calendar']['issued_at'] = now
                .add(const Duration(seconds: 1))
                .toIso8601String();
          },
        ),
        'expired at client': (
          ContextCandidate.expiredAtObserverClock,
          (j) {
            j['body']['calendar']['valid_until'] = now
                .subtract(const Duration(seconds: 1))
                .toIso8601String();
          },
        ),
        'invalid today': (
          ContextCandidate.dateShape,
          (j) {
            j['body']['calendar']['today'] = '2026-02-30';
          },
        ),
      };
  for (final entry in variants.entries) {
    test('actual SDK/context candidate distinguish ${entry.key}', () async {
      mutate = (j) {
        entry.value.$2(j);
        return j;
      };
      final result = await probe();
      expect(result.candidate, entry.value.$1);
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(result.toString().contains('private-sentinel'), false);
    });
  }
  test(
    'unconfigured SDK null differs from SR runner missing calendar',
    () async {
      mutate = (j) => j
        ..['body'] = {
          'timezone': null,
          'preference_version': 0,
          'calendar': null,
        };
      final result = await probe();
      expect(result.candidate, ContextCandidate.unconfigured);
      expect(result.sdkOutcome, ContextSdkOutcome.nullCalendar);
      expect(result.runnerPolicy, ContextRunnerPolicy.missingCalendar);
    },
  );
  test('valid SDK version2 differs from SR UTC/version1 policy', () async {
    mutate = (j) {
      j['body']['preference_version'] = 2;
      return j;
    };
    final result = await probe();
    expect(result.sdkOutcome, ContextSdkOutcome.accepted);
    expect(result.candidate, ContextCandidate.configuredCandidate);
    expect(result.runnerPolicy, ContextRunnerPolicy.utcVersionMismatch);
  });
  test(
    'observer RAM cap does not reject valid SDK response or log length/hash',
    () async {
      final result = await probe(limit: 16);
      expect(result.candidate, ContextCandidate.observerLimit);
      expect(result.sdkOutcome, ContextSdkOutcome.accepted);
      expect(
        result.toJson().keys.any(
          (k) =>
              k.contains('length') || k.contains('hash') || k.contains('size'),
        ),
        false,
      );
    },
  );
  test(
    'disposal failure distinguishable from valid envelope/calendar',
    () async {
      final result = await probe(disposeFailure: true);
      expect(result.candidate, ContextCandidate.configuredCandidate);
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(result.disposeFailed, true);
      expect(result.scopeAfter, true);
    },
  );
  test(
    'same-owner session replacement distinguishes public scope invalidation',
    () async {
      beforeResponse = () async {
        await install(sdkOwner, sdk.sidB);
        await sdk.drain();
      };
      final result = await probe();
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(result.scopeBefore, true);
      expect(result.scopeAfter, false);
    },
  );
  test(
    'stale scope before dispatch stays zero-request and notObserved',
    () async {
      final oldScope = source.scope!;
      await install(sdkOther, sdk.sidB);
      await sdk.drain();
      final result = await OfflineContextProbe(
        origin: Uri.parse(config.url),
        clock: () => now,
      ).run(gateway, oldScope);
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(result.scopeBefore, false);
      expect(result.scopeAfter, false);
      expect(result.candidate, ContextCandidate.notObserved);
      expect(requests, 0);
    },
  );
  test('malformed JSON is redacted with no raw FormatException', () async {
    invalidJson = true;
    final result = await probe();
    expect(result.candidate, ContextCandidate.invalidJson);
    expect(result.sdkOutcome, ContextSdkOutcome.rejected);
    expect(result.toString().contains('private-sentinel'), false);
  });
  test('HTTP500 body not retained or interpreted as clock failure', () async {
    status = 500;
    mutate = (_) => {
      'message': 'private-sentinel',
      'access_token': 'private-sentinel',
    };
    final result = await probe();
    expect(result.httpStatus, 500);
    expect(result.candidate, ContextCandidate.httpNon200);
    expect(result.sdkOutcome, ContextSdkOutcome.rejected);
    expect(result.toString().contains('private-sentinel'), false);
  });
  test(
    'redirect never reaches DEV and only one loopback request is seen',
    () async {
      status = 302;
      final result = await probe();
      expect(result.httpStatus, 302);
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(requests, 1);
    },
  );
  test(
    'deadline no response retains no raw exception and never retries',
    () async {
      // Only this case simulates a missed deadline. The response-shape
      // tests above use the gateway default so a slow loopback connection
      // cannot turn an expected HTTP status into an unrelated timeout.
      gateway.dispose();
      gateway = SupabaseProgressGateway.forTesting(
        config: config,
        source: source,
        clock: () => now,
        timeout: const Duration(milliseconds: 200),
      );
      hold = true;
      final result = await probe();
      expect(result.sdkOutcome, ContextSdkOutcome.rejected);
      expect(result.httpStatus, null);
      expect(requests, 1);
    },
  );
  test(
    'remote factory, different backend and reuse blocked before I/O',
    () async {
      expect(
        () => OfflineContextProbe(
          origin: Uri.parse('https://wuhxwgbhioooibquvbrt.supabase.co'),
        ),
        throwsA(anything),
      );
      expect(
        () => OfflineContextProbe(origin: Uri.parse('http://localhost:123')),
        throwsA(anything),
      );
      final wrong = OfflineContextProbe(
        origin: Uri.parse('http://127.0.0.1:1'),
      );
      await expectLater(wrong.run(gateway, source.scope!), throwsA(anything));
      expect(requests, 0);
      final p = OfflineContextProbe(
        origin: Uri.parse(config.url),
        clock: () => now,
      );
      await p.run(gateway, source.scope!);
      await expectLater(p.run(gateway, source.scope!), throwsA(anything));
      expect(requests, 1);
    },
  );
  test(
    'pure classifier rejects monotonic exhaustion without advancing real clock',
    () {
      final j = frame('00000000-0000-0000-0000-000000000009');
      expect(
        classifyContextCandidate(
          j,
          expectedOwner: sdkOwner,
          expectedNonce: j['request_nonce'] as String,
          receivedAtUtc: now,
          elapsed: const Duration(minutes: 5),
        ),
        ContextCandidate.monotonicBudgetExhausted,
      );
      expect(
        classifyContextCandidate(
          _Unprintable(),
          expectedOwner: sdkOwner,
          expectedNonce: 'nonce',
          receivedAtUtc: now,
          elapsed: Duration.zero,
        ),
        ContextCandidate.envelopeShape,
      );
    },
  );
}

final class _Unprintable {
  @override
  String toString() => throw StateError('Never format private values');
}
