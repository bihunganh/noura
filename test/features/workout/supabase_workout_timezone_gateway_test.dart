import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/application/workout_calendar.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_host_context_loader_test.dart' as context_fixtures;
import 'supabase_workout_session_source_test.dart' as sdk;

const owner = context_fixtures.owner;
Map<String, Object?> preference({
  String? zone = 'Asia/Ho_Chi_Minh',
  int version = 1,
  String user = owner,
}) => {
  'owner_id': user,
  'timezone_iana': zone,
  'version': version,
  'updated_at': version == 0 ? null : '2026-12-04T00:00:00Z',
};

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late List<HttpRequest> requests;
  late List<Object?> bodies;
  late FutureOr<void> Function(HttpRequest) respond;
  late SupabaseConfig config;
  late DateTime now;
  Future<void> install({String user = owner, String sid = sdk.sidA}) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(user, sid, now.add(const Duration(hours: 1))),
        'token_type': 'bearer',
        'refresh_token': 'synthetic-refresh',
        'user': {'id': user},
      }),
    );
    await sdk.drain();
  }

  Future<void> reply(
    HttpRequest r,
    Object? value, {
    int status = 200,
    String? range,
  }) async {
    r.response.statusCode = status;
    r.response.headers.contentType = ContentType.json;
    if (range != null) r.response.headers.set('content-range', range);
    r.response.write(jsonEncode(value));
    await r.response.close();
  }

  SupabaseWorkoutTimezoneGateway gateway({
    Duration timeout = const Duration(seconds: 5),
  }) => SupabaseWorkoutTimezoneGateway.forTesting(
    config: config,
    requestTimeout: timeout,
  );
  WorkoutSessionLease lease() => source.capture(source.identity!);
  Matcher rejected(
    WorkoutTimezoneFailureReason reason, {
    bool written = false,
  }) => throwsA(
    isA<WorkoutTimezoneFailure>()
        .having((e) => e.reason, 'reason', reason)
        .having((e) => e.mayHaveWritten, 'mayHaveWritten', written),
  );
  WorkoutTimezonePreference before({int version = 0, String? zone}) =>
      WorkoutTimezonePreference(
        identity: source.identity!,
        timezoneIana: zone,
        version: version,
        updatedAt: version == 0 ? null : now,
      );

  setUp(() async {
    now = DateTime.now().toUtc();
    requests = [];
    bodies = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: 'sb_publishable_synthetic',
    );
    respond = (r) => reply(r, preference());
    server.listen((r) async {
      requests.add(r);
      final body = await utf8.decoder.bind(r).join();
      bodies.add(body.isEmpty ? null : jsonDecode(body));
      await respond(r);
    });
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install();
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await sdk.drain();
  });
  tearDown(() async {
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });

  Map<String, Object?> calendarReply() => {
    'protocol_version': 'noura-workout-calendar-v1',
    'owner_id': owner,
    'timezone_iana': 'Asia/Tokyo',
    'today': '2026-12-04',
    'issued_at': '2026-12-03T15:00:00Z',
    'valid_until': '2026-12-03T15:05:00Z',
    'request_nonce': (bodies.last as Map)['p_request_nonce'],
  };
  test(
    'calendar RPC pins lease, carries fresh nonce and has no owner or client time input',
    () async {
      respond = (r) => reply(r, calendarReply());
      final first = await gateway().readCalendar(lease(), 'Asia/Tokyo');
      expect(first.today.value, '2026-12-04');
      expect(first.timezoneIana, 'Asia/Tokyo');
      final firstNonce = (bodies.single as Map)['p_request_nonce'];
      expect(
        firstNonce,
        matches(
          r'^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$',
        ),
      );
      await gateway().readCalendar(lease(), 'Asia/Tokyo');
      expect((bodies.last as Map)['p_request_nonce'], isNot(firstNonce));
      expect((bodies.last as Map).keys.toSet(), {
        'p_timezone_iana',
        'p_request_nonce',
      });
      expect(
        requests.every(
          (r) =>
              r.method == 'POST' &&
              r.uri.path == '/rest/v1/rpc/read_workout_calendar',
        ),
        isTrue,
      );
    },
  );
  for (final change in [
    'nonce',
    'owner',
    'zone',
    'version',
    'date',
    'too-long',
    'zero',
    'naive-time',
  ]) {
    test('calendar rejects malformed/replayed $change response', () async {
      respond = (r) {
        final data = calendarReply();
        switch (change) {
          case 'nonce':
            data['request_nonce'] = 'old-nonce';
          case 'owner':
            data['owner_id'] = context_fixtures.otherOwner;
          case 'zone':
            data['timezone_iana'] = 'UTC';
          case 'version':
            data['protocol_version'] = 'unknown';
          case 'date':
            data['today'] = '2026-02-30';
          case 'too-long':
            data['valid_until'] = '2026-12-03T15:05:01Z';
          case 'zero':
            data['valid_until'] = data['issued_at'];
          case 'naive-time':
            data['issued_at'] = '2026-12-03T15:00:00';
        }
        return reply(r, data);
      };
      await expectLater(
        gateway().readCalendar(lease(), 'Asia/Tokyo'),
        throwsA(isA<WorkoutCalendarFailure>()),
      );
    });
  }
  test('calendar retries one timed out read with a fresh nonce', () async {
    respond = (r) {
      if (requests.length == 1) return Completer<void>().future;
      return reply(r, calendarReply());
    };
    final result = await gateway(
      timeout: const Duration(milliseconds: 200),
    ).readCalendar(lease(), 'Asia/Tokyo');
    expect(result.timezoneIana, 'Asia/Tokyo');
    expect(requests, hasLength(2));
    expect(
      (bodies[0] as Map)['p_request_nonce'],
      isNot((bodies[1] as Map)['p_request_nonce']),
    );
    expect(
      requests.every((r) => r.uri.path == '/rest/v1/rpc/read_workout_calendar'),
      isTrue,
    );
  });

  test(
    'calendar read retry is bounded and does not retry after account change',
    () async {
      respond = (_) => Completer<void>().future;
      await expectLater(
        gateway(
          timeout: const Duration(milliseconds: 100),
        ).readCalendar(lease(), 'Asia/Tokyo'),
        throwsA(isA<WorkoutCalendarFailure>()),
      );
      expect(requests, hasLength(2));
      requests.clear();
      bodies.clear();
      final pending = gateway(
        timeout: const Duration(milliseconds: 200),
      ).readCalendar(lease(), 'Asia/Tokyo');
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await install(user: context_fixtures.otherOwner, sid: sdk.sidB);
      await expectLater(pending, throwsA(isA<WorkoutCalendarFailure>()));
      expect(requests, hasLength(1));
    },
  );

  test('calendar errors are static, no retry or default fallback', () async {
    respond = (r) =>
        reply(r, {'message': 'PRIVATE_TOKEN', 'code': 'XX000'}, status: 503);
    await expectLater(
      gateway().readCalendar(lease(), 'Asia/Tokyo'),
      throwsA(isA<WorkoutCalendarFailure>()),
    );
    expect(requests, hasLength(1));
  });

  test('missing default stays unconfigured and never invents a zone', () async {
    respond = (r) => reply(r, preference(zone: null, version: 0));
    final pref = await gateway().read(lease());
    expect(pref.configured, isFalse);
    expect(pref.version, 0);
    await expectLater(
      gateway().readBinding(lease()),
      rejected(WorkoutTimezoneFailureReason.notConfigured),
    );
    expect(
      requests.every((r) => r.uri.path == '/rest/v1/rpc/read_workout_timezone'),
      isTrue,
    );
  });
  test(
    'account readBinding feeds context loader with the exact session and no device fallback',
    () async {
      respond = (r) async {
        if (r.uri.path.endsWith('/read_workout_timezone')) {
          return reply(r, preference());
        }
        if (r.uri.path.endsWith('/profiles')) {
          return reply(r, [context_fixtures.profile()], range: '0-0/1');
        }
        return reply(r, [context_fixtures.basis()], range: '0-0/1');
      };
      final captured = lease();
      final adapter = SupabaseWorkoutHostContextLoader.forTesting(
        config: config,
        timezoneForLease: gateway().readBinding,
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
      );
      final loaded = await adapter.load(captured);
      expect(loaded.timezoneIana, 'Asia/Ho_Chi_Minh');
      expect(identical(loaded.identity, captured.identity), isTrue);
      expect(requests, hasLength(4));
      expect(
        requests.every(
          (r) =>
              r.headers.value('authorization') ==
              'Bearer ${captured.accessToken}',
        ),
        isTrue,
      );
    },
  );
  test(
    'save emits only explicit zone and expected version; no owner parameter',
    () async {
      final captured = lease();
      final saved = await gateway().save(
        captured,
        previous: before(),
        timezoneIana: 'Asia/Ho_Chi_Minh',
      );
      expect(saved.version, 1);
      expect(saved.timezoneIana, 'Asia/Ho_Chi_Minh');
      expect(requests.single.method, 'POST');
      expect(requests.single.uri.path, '/rest/v1/rpc/set_workout_timezone');
      expect(bodies.single, {
        'p_timezone_iana': 'Asia/Ho_Chi_Minh',
        'p_expected_version': 0,
      });
    },
  );
  test(
    'no-op keeps version; changed default advances exactly one version',
    () async {
      final old = before(version: 1, zone: 'Asia/Ho_Chi_Minh');
      final same = await gateway().save(
        lease(),
        previous: old,
        timezoneIana: 'Asia/Ho_Chi_Minh',
      );
      expect(same.version, 1);
      respond = (r) => reply(r, preference(zone: 'Asia/Tokyo', version: 2));
      final changed = await gateway().save(
        lease(),
        previous: old,
        timezoneIana: 'Asia/Tokyo',
      );
      expect(changed.version, 2);
    },
  );
  for (final code in ['40001', '22023', '42501', '28000', 'PGRST202']) {
    test(
      'known server rejection $code does not report success or blindly retry',
      () async {
        respond = (r) =>
            reply(r, {'code': code, 'message': 'PRIVATE_ERROR'}, status: 400);
        await expectLater(
          gateway().save(lease(), previous: before(), timezoneIana: 'UTC'),
          rejected(
            code == '40001'
                ? WorkoutTimezoneFailureReason.conflict
                : WorkoutTimezoneFailureReason.rejected,
          ),
        );
        expect(requests, hasLength(1));
      },
    );
  }
  test(
    'unknown server failure is uncertain; read is required before another explicit save',
    () async {
      respond = (r) =>
          reply(r, {'code': 'XX000', 'message': 'PRIVATE_TOKEN'}, status: 500);
      await expectLater(
        gateway().save(lease(), previous: before(), timezoneIana: 'UTC'),
        rejected(WorkoutTimezoneFailureReason.uncertain, written: true),
      );
      expect(requests, hasLength(1));
      respond = (r) => reply(r, preference(zone: 'UTC', version: 1));
      expect((await gateway().read(lease())).timezoneIana, 'UTC');
      expect(requests, hasLength(2)); // Reconciliation is read-only.
    },
  );
  for (final mode in ['owner', 'version', 'zone', 'shape']) {
    test(
      'malformed write response $mode is uncertain, never a confirmed save',
      () async {
        final data = preference();
        if (mode == 'owner') data['owner_id'] = context_fixtures.otherOwner;
        if (mode == 'version') data['version'] = 2;
        if (mode == 'zone') data['timezone_iana'] = 'Asia/Tokyo';
        respond = (r) => reply(r, mode == 'shape' ? [data] : data);
        await expectLater(
          gateway().save(
            lease(),
            previous: before(),
            timezoneIana: 'Asia/Ho_Chi_Minh',
          ),
          rejected(WorkoutTimezoneFailureReason.uncertain, written: true),
        );
      },
    );
  }
  test(
    'wrong session snapshot and invalid zone fail before dispatch',
    () async {
      final previous = before();
      final old = lease();
      await install(sid: sdk.sidB);
      await expectLater(
        gateway().save(lease(), previous: previous, timezoneIana: 'UTC'),
        rejected(WorkoutTimezoneFailureReason.rejected),
      );
      await expectLater(
        gateway().read(old),
        rejected(WorkoutTimezoneFailureReason.sessionChanged),
      );
      for (final zone in ['UTC ', 'EST', '+07:00', 'posix/Asia/Tokyo']) {
        await expectLater(
          gateway().save(lease(), previous: before(), timezoneIana: zone),
          rejected(WorkoutTimezoneFailureReason.rejected),
        );
      }
      expect(requests, isEmpty);
    },
  );
  test(
    'account switch after dispatch hides old receipt and flags possible write',
    () async {
      final started = Completer<void>(), release = Completer<void>();
      respond = (r) async {
        started.complete();
        await release.future;
        await reply(r, preference());
      };
      final checked = expectLater(
        gateway().save(
          lease(),
          previous: before(),
          timezoneIana: 'Asia/Ho_Chi_Minh',
        ),
        rejected(WorkoutTimezoneFailureReason.sessionChanged, written: true),
      );
      await started.future;
      await install(user: context_fixtures.otherOwner, sid: sdk.sidB);
      release.complete();
      await checked;
      expect(requests, hasLength(1));
    },
  );
  test('timed-out write is uncertain with no retry', () async {
    final started = Completer<void>(),
        release = Completer<void>(),
        finished = Completer<void>();
    respond = (r) async {
      started.complete();
      await release.future;
      try {
        await reply(r, preference());
      } catch (_) {}
      finished.complete();
    };
    final checked = expectLater(
      gateway(
        timeout: const Duration(milliseconds: 200),
      ).save(lease(), previous: before(), timezoneIana: 'Asia/Ho_Chi_Minh'),
      rejected(WorkoutTimezoneFailureReason.uncertain, written: true),
    );
    await started.future;
    await checked;
    release.complete();
    await finished.future;
    expect(requests, hasLength(1));
  });

  test(
    'Slow preference read fits the startup budget without extending settings save',
    () async {
      final adapter = SupabaseWorkoutTimezoneGateway.forTesting(
        config: config,
        requestTimeout: const Duration(milliseconds: 200),
        readTimeout: const Duration(seconds: 3),
      );
      respond = (r) async {
        await Future<void>.delayed(const Duration(milliseconds: 400));
        try {
          await reply(r, preference());
        } catch (_) {
          /* timed out */
        }
      };
      final binding = await adapter.readBinding(lease());
      expect(binding.timezoneIana, 'Asia/Ho_Chi_Minh');
      await expectLater(
        adapter.save(
          lease(),
          previous: before(),
          timezoneIana: 'Asia/Ho_Chi_Minh',
        ),
        rejected(WorkoutTimezoneFailureReason.uncertain, written: true),
      );
      expect(requests.map((r) => r.uri.path), [
        '/rest/v1/rpc/read_workout_timezone',
        '/rest/v1/rpc/set_workout_timezone',
      ]);
    },
  );
  test(
    'read enforces owner/version/null shape and never exposes raw details',
    () async {
      for (final data in [
        preference(user: context_fixtures.otherOwner),
        preference(zone: 'UTC', version: 0),
        preference(zone: null, version: 1),
        preference(version: -1),
        {'message': 'PRIVATE_ERROR'},
      ]) {
        respond = (r) => reply(r, data);
        await expectLater(
          gateway().read(lease()),
          rejected(WorkoutTimezoneFailureReason.unavailable),
        );
      }
    },
  );
}
