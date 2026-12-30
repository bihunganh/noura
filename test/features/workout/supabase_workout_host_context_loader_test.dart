import 'dart:async';
import 'package:noura/features/workout/application/workout_personal.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/foundation.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_host_controller.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_workspace_controller_test.dart' as harness;

const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
const otherOwner = 'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
const publicKey = 'sb_publishable_synthetic';

Map<String, Object?> profile({String id = owner}) => {
  'id': id,
  'onboarding_completed_at': '2026-12-03T00:00:00+00:00',
  'nickname': 'Noura',
  'updated_at': '2026-12-03T00:00:00+00:00',
};
Map<String, Object?> basis({
  String exerciseId = 'bench',
  String id = 'total',
}) => {
  'exercise_id': exerciseId,
  'id': id,
  'basis_label': 'Tổng tải',
  'load_mode': 'externalTotal',
  'allowed_sides': ['bilateral'],
  'retired': false,
  'exercise': {
    'id': exerciseId,
    'display_name': 'Đẩy ngực',
    'catalog_version': 'r1',
    'retired': false,
  },
};

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late DateTime now;
  late List<HttpRequest> requests;
  late FutureOr<void> Function(HttpRequest) respond;
  late Map<String, Object?> profileRow;
  late List<Map<String, Object?>> catalogRows;
  late int profileCalls;

  Future<void> install({
    String user = owner,
    String sid = sdk.sidA,
    int revision = 0,
  }) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          user,
          sid,
          now.add(const Duration(hours: 1)),
          revision: revision,
        ),
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'user': {'id': user},
      }),
    );
    await sdk.drain();
  }

  Future<void> reply(
    HttpRequest request,
    Object rows, {
    String? range,
    int status = 200,
  }) async {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    if (range != null) request.response.headers.set('content-range', range);
    request.response.write(jsonEncode(rows));
    await request.response.close();
  }

  Future<void> normal(HttpRequest request) async {
    if (request.uri.path == '/rest/v1/profiles') {
      profileCalls++;
      await reply(request, [profileRow], range: '0-0/1');
    } else {
      await reply(
        request,
        catalogRows,
        range: catalogRows.isEmpty
            ? '*/0'
            : '0-${catalogRows.length - 1}/${catalogRows.length}',
      );
    }
  }

  SupabaseConfig config() => SupabaseConfig(
    url: 'http://127.0.0.1:${server.port}',
    publishableKey: publicKey,
  );
  SupabaseWorkoutHostContextLoader loader({
    bool personal = false,
    WorkoutTimezoneBindingLoader? zone,
    WorkoutDate Function(String)? today,
    Duration timeout = const Duration(seconds: 5),
    Duration? readTimeout,
  }) => SupabaseWorkoutHostContextLoader.forTesting(
    config: config(),
    personalEnabled: personal,
    timezoneForLease:
        zone ??
        (lease) async => WorkoutTimezoneBinding(
          identity: lease.identity,
          timezoneIana: 'Asia/Ho_Chi_Minh',
        ),
    todayForTimezone:
        today ??
        (zone) {
          if (zone != 'Asia/Ho_Chi_Minh') throw StateError('unknown zone');
          return WorkoutDate.parse('2026-12-04');
        },
    requestTimeout: timeout,
    readTimeout: readTimeout,
  );
  WorkoutSessionLease lease() => source.capture(source.identity!);
  final failure = throwsA(isA<WorkoutContextReadFailure>());

  setUp(() async {
    requests = [];
    profileCalls = 0;
    profileRow = profile();
    catalogRows = [basis()];
    now = DateTime.now().toUtc();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    respond = normal;
    server.listen((request) async {
      requests.add(request);
      await respond(request);
    });
    client = SupabaseClient(
      config().url,
      publicKey,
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

  test(
    'only missing preferences require setup, not connection failures',
    () async {
      for (final reason in WorkoutTimezoneFailureReason.values) {
        final reader = loader(
          zone: (_) async => throw WorkoutTimezoneFailure(reason),
        );
        await expectLater(
          reader.loadInitial(lease()),
          reason == WorkoutTimezoneFailureReason.notConfigured
              ? throwsA(isA<WorkoutTimezoneRequired>())
              : failure,
        );
      }
      expect(requests, isEmpty);
    },
  );

  test(
    'Only simultaneous startup loads share reads, never manual refresh',
    () async {
      final reader = loader();
      final first = reader.loadInitial(lease());
      final second = reader.loadInitial(lease());
      final refresh = reader.load(lease());
      final results = await Future.wait([first, second, refresh]);
      expect(results[0], same(results[1]));
      expect(results[0], isNot(same(results[2])));
      expect(requests, hasLength(6));
      await reader.loadInitial(lease());
      expect(requests, hasLength(9));
    },
  );

  test(
    'Switching owners while starting discards both original reads',
    () async {
      final gate = Completer<void>();
      final reader = loader(
        zone: (active) async {
          await gate.future;
          return WorkoutTimezoneBinding(
            identity: active.identity,
            timezoneIana: 'Asia/Ho_Chi_Minh',
          );
        },
      );
      final old = [
        for (var i = 0; i < 2; i++)
          expectLater(reader.loadInitial(lease()), failure),
      ];
      await install(user: otherOwner, sid: sdk.sidB);
      profileRow = profile(id: otherOwner);
      final next = reader.loadInitial(lease());
      gate.complete();
      await Future.wait(old);
      expect((await next).profileOwnerId, otherOwner);
      expect(requests, hasLength(3));
    },
  );

  const privateId = 'noura-personal-11111111-1111-4111-8111-111111111111';
  final personal = WorkoutPersonalRequest(
    name: '  Đẩy thử  ',
    muscle: 'Ngực',
    basis: 'barbell-total-kg-v1',
  );
  Map<String, Object?> privateRow(String user) => {
    ...basis(exerciseId: privateId, id: personal.basis),
    'basis_label': 'Tổng thanh đòn và bánh tạ (kg)',
    'exercise': {
      'id': privateId,
      'display_name': personal.name,
      'catalog_version': 'noura-personal-v1.Ngực',
      'retired': false,
      'personal_owner': user,
    },
  };

  test(
    'personal catalog requires enabled client and exact profile owner',
    () async {
      catalogRows = [privateRow(owner)];
      await expectLater(loader().createPersonal(lease(), personal), failure);
      expect(requests, isEmpty);
      expect((await loader().load(lease())).catalog, isEmpty);
      final enabled = loader(personal: true);
      final loaded = await enabled.load(lease());
      expect(personal.matches(loaded.catalog.single), isTrue);
      expect(
        requests[4].uri.queryParameters['select'],
        contains('personal_owner'),
      );
      catalogRows = [privateRow(otherOwner)];
      await expectLater(enabled.load(lease()), failure);
      catalogRows = [
        privateRow(owner)..['allowed_sides'] = ['left'],
      ];
      await expectLater(enabled.load(lease()), failure);
    },
  );

  test(
    'one scoped create RPC without owner parameter, drops late account A response',
    () async {
      final captured = lease();
      final sent = Completer<String>();
      final release = Completer<void>();
      respond = (request) async {
        sent.complete(await utf8.decoder.bind(request).join());
        await release.future;
        await reply(request, privateId);
      };
      final result = loader(personal: true).createPersonal(captured, personal);
      final check = expectLater(result, failure);
      final body = await sent.future;
      await install(user: otherOwner, sid: sdk.sidB);
      release.complete();
      await check;
      expect(requests.single.method, 'POST');
      expect(
        requests.single.uri.path,
        '/rest/v1/rpc/m6_create_workout_exercise',
      );
      expect(jsonDecode(body), {
        'p_name': 'Đẩy thử',
        'p_group': 'Ngực',
        'p_basis': personal.basis,
      });
    },
  );

  test(
    'binding budget covers sequential preference and calendar reads',
    () async {
      // Observe the actual binding deadline. A busy host can delay timers
      // and local HTTP, so elapsed wall time cannot prove which budget ran.
      const request = Duration(milliseconds: 200);
      const read = Duration(seconds: 5);
      final bindingTimers = <Duration>[];
      var binding = false;
      final adapter = loader(
        timeout: request,
        readTimeout: read,
        zone: (captured) async {
          binding = true;
          await Future<void>.delayed(const Duration(milliseconds: 120));
          await Future<void>.delayed(const Duration(milliseconds: 120));
          binding = false;
          return WorkoutTimezoneBinding(
            identity: captured.identity,
            timezoneIana: 'Asia/Ho_Chi_Minh',
          );
        },
      );
      final loaded = await runZoned(
        () => adapter.load(lease()),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            if (binding) bindingTimers.add(duration);
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
      expect(bindingTimers, contains(read + request * 2));
      expect(loaded.profileOwnerId, owner);
    },
  );

  test(
    'pinned GET-only owner-filtered profile + one joined exact-count catalog + profile recheck',
    () async {
      final captured = lease();
      final token = captured.accessToken;
      final loaded = await loader().load(captured);
      expect(identical(loaded.identity, captured.identity), isTrue);
      expect(loaded.profileOwnerId, owner);
      expect(loaded.profileComplete, isTrue);
      expect(loaded.timezoneIana, 'Asia/Ho_Chi_Minh');
      expect(loaded.catalog.single.catalogVersion, 'r1');
      expect(loaded.catalog.single.allowedSides, {WorkoutSide.bilateral});
      expect(loaded.exerciseLabels, isEmpty); // No relabeling historical data.
      expect(() => loaded.catalog.clear(), throwsUnsupportedError);
      expect(requests, hasLength(3));
      for (final r in requests) {
        expect(r.method, 'GET');
        expect(r.headers.value('authorization'), 'Bearer $token');
        expect(r.headers.value('apikey'), publicKey);
        expect(r.headers.value('prefer'), contains('count=exact'));
      }
      expect(requests.first.uri.queryParameters['id'], 'eq.$owner');
      final query = requests[1].uri.queryParameters;
      expect(query['retired'], 'eq.false');
      expect(query['exercise.retired'], 'eq.false');
      expect(query['order'], 'exercise_id.asc.nullslast,id.asc.nullslast');
      expect(query['select'], contains('workout_exercises!inner'));
      expect(query['limit'], '1000');
      expect(profileCalls, 2);
    },
  );

  test('profile nickname follows existing normalization contract', () async {
    profileRow['nickname'] = '  Noura  ';
    final loaded = await loader().load(lease());
    expect(loaded.profileComplete, isTrue);
    expect(requests, hasLength(3));
  });

  test(
    'valid empty catalog is not fabricated and load does not cache profile or results',
    () async {
      catalogRows = [];
      final adapter = loader();
      final first = await adapter.load(lease());
      expect(first.catalog, isEmpty);
      catalogRows = [basis()];
      final second = await adapter.load(lease());
      expect(second.catalog, hasLength(1));
      expect(requests, hasLength(6));
    },
  );

  for (final scenario in [
    'missing-count',
    'unknown-count',
    'truncated',
    'over-cap',
  ]) {
    test('fails closed on catalog $scenario', () async {
      respond = (r) async {
        if (r.uri.path.endsWith('/profiles')) return normal(r);
        await reply(
          r,
          [basis()],
          range: switch (scenario) {
            'missing-count' => null,
            'unknown-count' => '0-0/*',
            'truncated' => '0-0/2',
            _ => '0-0/1001',
          },
        );
      };
      await expectLater(loader().load(lease()), failure);
    });
  }

  for (final scenario in [
    'wrong-owner',
    'incomplete',
    'nickname',
    'updated',
    'completed',
  ]) {
    test('rejects profile $scenario before reading catalog', () async {
      switch (scenario) {
        case 'wrong-owner':
          profileRow['id'] = otherOwner;
        case 'incomplete':
          profileRow['onboarding_completed_at'] = null;
        case 'nickname':
          profileRow['nickname'] = 'x';
        case 'updated':
          profileRow['updated_at'] = 'invalid';
        case 'completed':
          profileRow['onboarding_completed_at'] = 42;
      }
      await expectLater(loader().load(lease()), failure);
      expect(requests, hasLength(1));
    });
  }

  test('missing or multiple profile rows fail closed', () async {
    for (final rows in [
      <Object?>[],
      [profile(), profile()],
    ]) {
      respond = (r) => reply(r, rows, range: rows.isEmpty ? '*/0' : '0-1/2');
      await expectLater(loader().load(lease()), failure);
    }
  });

  for (final scenario in [
    'mode',
    'sides',
    'duplicate-side',
    'retired',
    'parent-retired',
    'parent-id',
    'parent-shape',
    'revision',
    'duplicate-basis',
  ]) {
    test(
      'rejects malformed catalog $scenario without partial options',
      () async {
        final row = basis();
        final parent = row['exercise']! as Map<String, Object?>;
        switch (scenario) {
          case 'mode':
            row['load_mode'] = 'unknown';
          case 'sides':
            row['allowed_sides'] = ['not-a-side'];
          case 'duplicate-side':
            row['allowed_sides'] = ['left', 'left'];
          case 'retired':
            row['retired'] = true;
          case 'parent-retired':
            parent['retired'] = true;
          case 'parent-id':
            parent['id'] = 'other-exercise';
          case 'parent-shape':
            row['exercise'] = [parent];
          case 'revision':
            parent['catalog_version'] = '';
          case 'duplicate-basis':
            break;
        }
        catalogRows = [row, if (scenario == 'duplicate-basis') basis()];
        await expectLater(loader().load(lease()), failure);
      },
    );
  }

  test(
    'same labels with different stable IDs/bases remain separate; reps-only maps strictly',
    () async {
      final reps = basis(exerciseId: 'pushup', id: 'floor');
      reps['load_mode'] = 'repsOnly';
      reps['allowed_sides'] = ['left', 'right'];
      catalogRows = [basis(), basis(id: 'machine'), reps];
      final loaded = await loader().load(lease());
      expect(loaded.catalog, hasLength(3));
      expect(loaded.catalog.last.mode, WorkoutLoadMode.repsOnly);
      expect(loaded.catalog.last.allowedSides, {
        WorkoutSide.left,
        WorkoutSide.right,
      });
    },
  );

  test(
    'profile changes during catalog response reject the combined context',
    () async {
      respond = (r) async {
        if (r.uri.path.endsWith('/workout_exercise_bases')) {
          profileRow['updated_at'] = '2026-12-04T00:00:00Z';
        }
        await normal(r);
      };
      await expectLater(loader().load(lease()), failure);
      expect(profileCalls, 2);
    },
  );

  test(
    'zone binding must be exact-session scoped and validated before any REST dispatch',
    () async {
      for (final zoneLoader in <WorkoutTimezoneBindingLoader>[
        (l) async => WorkoutTimezoneBinding(
          identity: WorkoutIdentity(owner, l.identity.sessionKey),
          timezoneIana: 'Asia/Ho_Chi_Minh',
        ),
        (l) async => WorkoutTimezoneBinding(
          identity: l.identity,
          timezoneIana: 'Unknown/Zone',
        ),
        (l) async =>
            WorkoutTimezoneBinding(identity: l.identity, timezoneIana: ' UTC '),
        (_) async => throw StateError('NO_ZONE_SECRET'),
      ]) {
        await expectLater(loader(zone: zoneLoader).load(lease()), failure);
      }
      expect(requests, isEmpty);
    },
  );

  for (final scenario in [
    'before-dispatch',
    'catalog-owner',
    'catalog-session',
    'lease-expiry',
  ]) {
    test('invalidates lease $scenario', () async {
      final captured = lease();
      if (scenario == 'before-dispatch') {
        now = now.add(const Duration(hours: 2));
        source.recheck();
        await expectLater(loader().load(captured), failure);
        expect(requests, isEmpty);
        return;
      }
      final started = Completer<void>(), release = Completer<void>();
      respond = (r) async {
        if (r.uri.path.endsWith('/workout_exercise_bases')) {
          started.complete();
          await release.future;
        }
        await normal(r);
      };
      final loading = loader().load(captured);
      final checked = expectLater(loading, failure);
      await started.future;
      if (scenario == 'catalog-owner') {
        await install(user: otherOwner, sid: sdk.sidB);
      } else if (scenario == 'catalog-session') {
        await install(sid: sdk.sidB);
      } else {
        now = now.add(const Duration(minutes: 30));
        await install(revision: 1);
        now = now.add(const Duration(minutes: 40));
        source.recheck();
      }
      release.complete();
      await checked;
      expect(profileCalls, 1);
    });
  }

  test(
    'same-session SDK refresh keeps one pinned token across all requests without mutating shared client',
    () async {
      final captured = lease();
      final initialToken = captured.accessToken;
      respond = (r) async {
        if (r.uri.path.endsWith('/workout_exercise_bases')) {
          await install(revision: 1);
        }
        await normal(r);
      };
      await loader().load(captured);
      expect(
        requests.every(
          (r) => r.headers.value('authorization') == 'Bearer $initialToken',
        ),
        isTrue,
      );
      final refreshed = client.auth.currentSession!.accessToken;
      expect(refreshed, isNot(initialToken));
      await client.from('profiles').select('id');
      expect(requests.last.headers.value('authorization'), 'Bearer $refreshed');
    },
  );

  test(
    'HTTP errors are redacted with no automatic retry or fallback',
    () async {
      respond = (r) => reply(r, {
        'message': 'PRIVATE_SECRET_ERROR',
        'code': '503',
      }, status: 503);
      try {
        await loader().load(lease());
        fail('Expected protected read failure');
      } catch (error) {
        expect(error, isA<WorkoutContextReadFailure>());
        expect(error.toString(), isNot(contains('PRIVATE_SECRET_ERROR')));
      }
      expect(requests, hasLength(1));
    },
  );

  test(
    'complete resource-bound catalog is accepted without pagination or partial result',
    () async {
      catalogRows = [
        for (
          var i = 0;
          i < SupabaseWorkoutHostContextLoader.maxCatalogRows;
          i++
        )
          basis(id: 'basis-$i'),
      ];
      final loaded = await loader().load(lease());
      expect(
        loaded.catalog,
        hasLength(SupabaseWorkoutHostContextLoader.maxCatalogRows),
      );
      expect(requests, hasLength(3));
    },
  );

  test('stalled GET times out with no retry or late publication', () async {
    final started = Completer<void>(),
        release = Completer<void>(),
        finished = Completer<void>();
    respond = (r) async {
      started.complete();
      await release.future;
      try {
        await normal(r);
      } catch (_) {
        /* aborted local HTTP response */
      }
      finished.complete();
    };
    final checked = expectLater(
      loader(timeout: const Duration(milliseconds: 200)).load(lease()),
      failure,
    );
    await started.future;
    await checked;
    expect(requests, hasLength(1));
    release.complete();
    await finished.future;
  });

  test(
    'Slow cold profile fits the read budget, personal create keeps its shorter limit',
    () async {
      final adapter = loader(
        personal: true,
        timeout: const Duration(milliseconds: 200),
        readTimeout: const Duration(seconds: 3),
      );
      respond = (r) async {
        if (requests.length == 1 || r.method == 'POST') {
          await Future<void>.delayed(const Duration(milliseconds: 400));
        }
        if (r.method == 'POST') {
          try {
            await reply(r, privateId);
          } catch (_) {
            /* timed out */
          }
        } else {
          await normal(r);
        }
      };
      final loaded = await adapter.load(lease());
      expect(loaded.catalog.single.exerciseId, 'bench');
      expect(profileCalls, 2);
      await expectLater(adapter.createPersonal(lease(), personal), failure);
      expect(requests.map((r) => r.method), ['GET', 'GET', 'GET', 'POST']);
    },
  );

  test(
    'real REST adapter can unlock host only after complete protected context read',
    () async {
      final rig = harness.Rig();
      final auth = ValueNotifier(harness.auth(owner));
      final host = SupabaseWorkoutHostController(
        workspace: rig.workspace,
        source: source,
        auth: auth,
        loader: loader(),
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
      );
      final settled = Completer<void>();
      void changed() {
        if ((host.phase == WorkoutHostPhase.ready ||
                host.phase == WorkoutHostPhase.unavailable) &&
            !settled.isCompleted) {
          settled.complete();
        }
      }

      host.addListener(changed);
      try {
        await settled.future.timeout(const Duration(seconds: 5));
        expect(host.phase, WorkoutHostPhase.ready);
        expect(host.context!.profileOwnerId, owner);
        expect(rig.workspace.state.canNavigate, isTrue);
        expect(requests, hasLength(3));
      } finally {
        host.removeListener(changed);
        host.dispose();
        auth.dispose();
        rig.workspace.dispose();
      }
    },
  );

  test(
    'production endpoint/key validation blocks non-HTTPS, unexpected paths and secret keys',
    () {
      for (final bad in [
        config(),
        const SupabaseConfig(
          url: 'https://example.com/query',
          publishableKey: publicKey,
        ),
        const SupabaseConfig(
          url: 'https://user:pass@example.com',
          publishableKey: publicKey,
        ),
        const SupabaseConfig(
          url: 'https://example.com',
          publishableKey: 'sb_secret_PRIVATE',
        ),
      ]) {
        expect(
          () => SupabaseWorkoutHostContextLoader(
            config: bad,
            timezoneForLease: (l) async => WorkoutTimezoneBinding(
              identity: l.identity,
              timezoneIana: 'UTC',
            ),
            todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
          ),
          failure,
        );
      }
    },
  );
}
