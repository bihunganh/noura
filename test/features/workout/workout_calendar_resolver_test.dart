import 'dart:async';
import 'dart:convert';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_calendar.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/workout_calendar_resolver.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_server_preview_test.dart' as protocol;
import 'workout_workspace_controller_test.dart' as harness;

class _Gateway implements WorkoutCalendarGateway {
  int calls = 0;
  String day = '2026-12-03';
  Duration lifetime = const Duration(minutes: 5);
  bool delayed = false, fail = false;
  final requests = <Completer<WorkoutCalendarSample>>[];
  WorkoutCalendarSample sample(WorkoutSessionLease lease, String zone) =>
      WorkoutCalendarSample(
        identity: lease.identity,
        timezoneIana: zone,
        today: WorkoutDate.parse(day),
        issuedAt: DateTime.utc(2026, 12, 3),
        validUntil: DateTime.utc(2026, 12, 3).add(lifetime),
      );
  @override
  Future<WorkoutCalendarSample> readCalendar(
    WorkoutSessionLease lease,
    String zone,
  ) async {
    calls++;
    if (fail) throw StateError('PRIVATE_NETWORK_ERROR');
    if (delayed) {
      final gate = Completer<WorkoutCalendarSample>();
      requests.add(gate);
      return gate.future;
    }
    return sample(lease, zone);
  }
}

class _Preferences implements WorkoutTimezoneGateway {
  int reads = 0;
  @override
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease) async {
    reads++;
    return WorkoutTimezoneBinding(
      identity: lease.identity,
      timezoneIana: 'UTC',
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError('read-only');
}

void main() {
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late _Gateway gateway;
  late WorkoutCalendarResolver resolver;
  late DateTime wall;
  late Duration tick;
  Future<void> install(String owner, String sid) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          owner,
          sid,
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
        'refresh_token': 'synthetic',
        'token_type': 'bearer',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  WorkoutSessionLease lease() => source.capture(source.identity!);
  void advance(Duration time) {
    tick += time;
    wall = wall.add(time);
  }

  setUp(() async {
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install('A', sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    gateway = _Gateway();
    tick = Duration.zero;
    wall = DateTime.utc(2030, 1, 1);
    resolver = WorkoutCalendarResolver(
      source: source,
      gateway: gateway,
      clock: () => wall,
      monotonicNow: () => tick,
    );
  });
  tearDown(() async {
    resolver.dispose();
    source.dispose();
    await client.dispose();
  });
  final failure = throwsA(isA<WorkoutCalendarFailure>());
  test(
    'startup siblings share one calendar, later load must read again',
    () async {
      final prefs = _Preferences();
      gateway.delayed = true;
      final a = resolver.initialBinding(lease(), prefs);
      final b = resolver.initialBinding(lease(), prefs);
      await sdk.drain();
      expect(prefs.reads, 1);
      expect(gateway.calls, 1);
      gateway.requests.single.complete(gateway.sample(lease(), 'UTC'));
      expect((await a).identity, same((await b).identity));
      gateway.delayed = false;
      await resolver.initialBinding(lease(), prefs);
      expect(prefs.reads, 2);
      expect(gateway.calls, 2);
    },
  );
  test(
    'no shared startup crosses account or revives invalidated witness',
    () async {
      final prefs = _Preferences();
      gateway.delayed = true;
      final old = lease();
      final a = expectLater(resolver.initialBinding(old, prefs), failure);
      final b = expectLater(resolver.initialBinding(lease(), prefs), failure);
      await sdk.drain();
      await install('B', sdk.sidB);
      final fresh = resolver.initialBinding(lease(), prefs);
      await sdk.drain();
      expect(gateway.calls, 2);
      gateway.requests.last.complete(gateway.sample(lease(), 'UTC'));
      expect((await fresh).identity, same(lease().identity));
      gateway.requests.first.complete(gateway.sample(old, 'UTC'));
      await Future.wait([a, b]);
      expect(resolver.todayForTimezone('UTC').value, gateway.day);
    },
  );

  test(
    'Expired relative date recovers, respects midnight, offline and late edits',
    () async {
      final saves = protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3));
      final workspace = WorkoutWorkspaceController(
        editor: WorkoutSessionController(
          gateway: saves,
          store: harness.Store(),
          newId: () => 'command',
          todayForTimezone: resolver.todayForTimezone,
          clock: () => DateTime.utc(2026, 12, 3),
        ),
        history: WorkoutHistoryController(gateway: harness.Reader()),
        refreshCalendar: resolver.refreshForIdentity,
      );
      addTearDown(workspace.dispose);
      await workspace.bindAuth(harness.auth('A'), source.identity);
      await workspace.begin(harness.draft());
      final original = workspace.state.editor.draft;
      gateway.day = original!.date.value;
      expect(await workspace.ensureDraftToday(), isTrue);
      advance(const Duration(minutes: 6));
      expect(workspace.draftIsToday, isFalse);
      gateway.fail = true;
      expect(await workspace.ensureDraftToday(), isFalse);
      gateway.fail = false;
      expect(await workspace.ensureDraftToday(), isTrue);
      advance(const Duration(minutes: 6));
      gateway.day = '2026-12-03';
      expect(await workspace.ensureDraftToday(), isFalse);
      expect(identical(original, workspace.state.editor.draft), isTrue);
      advance(const Duration(minutes: 6));
      gateway.delayed = true;
      gateway.day = original.date.value;
      final pending = workspace.ensureDraftToday();
      workspace.setTitle('Newer');
      gateway.requests.single.complete(
        gateway.sample(lease(), 'Asia/Ho_Chi_Minh'),
      );
      expect(await pending, isFalse);
      expect(workspace.state.editor.draft!.title, 'Newer');
      expect(saves.writes, 0);
      expect(saves.previews, 0);
    },
  );

  test(
    'calendar callback cannot resurrect an old draft after synchronous auth invalidation',
    () async {
      late WorkoutSessionController editor;
      editor = WorkoutSessionController(
        gateway: protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3)),
        store: harness.Store(),
        newId: () => 'command',
        clock: () => DateTime.utc(2026, 12, 3),
        todayForTimezone: (_) {
          unawaited(editor.activate(null));
          throw const WorkoutCalendarFailure();
        },
      );
      addTearDown(editor.dispose);
      await editor.activate(source.identity);
      editor.edit(harness.draft());
      expect(editor.preview(target: WorkoutStatus.completed), isNull);
      expect(editor.state.phase, WorkoutSessionPhase.locked);
      expect(editor.state.draft, isNull);
    },
  );

  test(
    'dispose rejects late samples and leaves shared SDK source alive',
    () async {
      gateway.delayed = true;
      final captured = lease();
      final checked = expectLater(resolver.refresh(captured, 'UTC'), failure);
      resolver.dispose();
      gateway.requests.single.complete(gateway.sample(captured, 'UTC'));
      await checked;
      expect(() => resolver.todayForTimezone('UTC'), failure);
      expect(source.identity, isNotNull);
    },
  );

  test(
    'no default clock/zone conversion: only server sample can supply today',
    () async {
      expect(() => resolver.todayForTimezone('Asia/Tokyo'), failure);
      await resolver.refresh(lease(), 'Asia/Tokyo');
      expect(resolver.todayForTimezone('Asia/Tokyo').value, '2026-12-03');
      expect(() => resolver.todayForTimezone('UTC'), failure);
      expect(
        wall.year,
        2030,
      ); // Device wall-date is never used as workout date.
    },
  );
  test(
    'expires exactly at conservative budget and refresh obtains new local date',
    () async {
      gateway.lifetime = const Duration(seconds: 2);
      await resolver.refresh(lease(), 'UTC');
      advance(const Duration(milliseconds: 1999));
      expect(resolver.todayForTimezone('UTC').value, '2026-12-03');
      advance(const Duration(milliseconds: 1));
      expect(() => resolver.todayForTimezone('UTC'), failure);
      gateway.day = '2026-12-04';
      await resolver.refresh(lease(), 'UTC');
      expect(resolver.todayForTimezone('UTC').value, '2026-12-04');
    },
  );
  test(
    'whole request round trip consumes validity budget, even before response arrives',
    () async {
      gateway.delayed = true;
      gateway.lifetime = const Duration(seconds: 1);
      final captured = lease();
      final checked = expectLater(resolver.refresh(captured, 'UTC'), failure);
      advance(const Duration(seconds: 1));
      gateway.requests.single.complete(gateway.sample(captured, 'UTC'));
      await checked;
      expect(() => resolver.todayForTimezone('UTC'), failure);
    },
  );
  for (final jump in ['backwards', 'forward', 'suspend', 'ticks-backwards']) {
    test(
      'clock anomaly $jump invalidates witness instead of guessing',
      () async {
        await resolver.refresh(lease(), 'UTC');
        if (jump == 'backwards') {
          wall = wall.subtract(const Duration(seconds: 1));
        }
        if (jump == 'forward') wall = wall.add(const Duration(hours: 1));
        if (jump == 'suspend') {
          wall = wall.add(const Duration(hours: 1));
          tick += const Duration(seconds: 1);
        }
        if (jump == 'ticks-backwards') tick -= const Duration(microseconds: 1);
        expect(() => resolver.todayForTimezone('UTC'), failure);
      },
    );
  }
  test(
    'older success and older failure cannot override or evict latest same-zone refresh',
    () async {
      gateway.delayed = true;
      final captured = lease();
      final old = expectLater(resolver.refresh(captured, 'UTC'), failure);
      final latest = resolver.refresh(captured, 'UTC');
      gateway.day = '2026-12-04';
      gateway.requests[1].complete(gateway.sample(captured, 'UTC'));
      await latest;
      gateway.day = '2026-12-03';
      gateway.requests[0].complete(gateway.sample(captured, 'UTC'));
      await old;
      expect(resolver.todayForTimezone('UTC').value, '2026-12-04');
      final failed = expectLater(resolver.refresh(captured, 'UTC'), failure);
      final newer = resolver.refresh(captured, 'UTC');
      gateway.day = '2026-12-05';
      gateway.requests[3].complete(gateway.sample(captured, 'UTC'));
      await newer;
      gateway.requests[2].completeError(StateError('PRIVATE_OLD'));
      await failed;
      expect(resolver.todayForTimezone('UTC').value, '2026-12-05');
    },
  );
  test('network failure removes old cache; no stale fallback', () async {
    await resolver.refresh(lease(), 'UTC');
    gateway.fail = true;
    await expectLater(resolver.refresh(lease(), 'UTC'), failure);
    expect(() => resolver.todayForTimezone('UTC'), failure);
  });
  test(
    'same-owner SDK rotation clears cache and discards in-flight previous lease',
    () async {
      await resolver.refresh(lease(), 'UTC');
      gateway.delayed = true;
      final captured = lease();
      final old = expectLater(resolver.refresh(captured, 'UTC'), failure);
      await install('A', sdk.sidB);
      gateway.requests.single.complete(gateway.sample(captured, 'UTC'));
      await old;
      expect(() => resolver.todayForTimezone('UTC'), failure);
    },
  );
  test('malformed lifetime or wrong zone fails before publishing', () async {
    for (final lifetime in [Duration.zero, const Duration(minutes: 6)]) {
      gateway.lifetime = lifetime;
      await expectLater(resolver.refresh(lease(), 'UTC'), failure);
      expect(() => resolver.todayForTimezone('UTC'), failure);
    }
  });
  test(
    'workspace preview refreshes calendar and keeps existing draft unchanged',
    () async {
      final saves = protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3));
      final editor = WorkoutSessionController(
        gateway: saves,
        store: harness.Store(),
        newId: () => 'command',
        todayForTimezone: resolver.todayForTimezone,
        clock: () => DateTime.utc(2026, 12, 3),
      );
      final workspace = WorkoutWorkspaceController(
        editor: editor,
        history: WorkoutHistoryController(gateway: harness.Reader()),
        refreshCalendar: resolver.refreshForIdentity,
      );
      addTearDown(workspace.dispose);
      await workspace.bindAuth(harness.auth('A'), source.identity);
      await workspace.begin(harness.draft());
      final draft = workspace.state.editor.draft;
      final preview = await workspace.prepareSave(
        target: WorkoutStatus.completed,
      );
      expect(preview, isNotNull);
      expect(gateway.calls, 1);
      expect(saves.writes, 0);
      expect(identical(draft, workspace.state.editor.draft), isTrue);
    },
  );
  test(
    'calendar failure or intervening edit prevents remote preview and preserves buffer',
    () async {
      final saves = protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3));
      final editor = WorkoutSessionController(
        gateway: saves,
        store: harness.Store(),
        newId: () => 'command',
        todayForTimezone: resolver.todayForTimezone,
        clock: () => DateTime.utc(2026, 12, 3),
      );
      final workspace = WorkoutWorkspaceController(
        editor: editor,
        history: WorkoutHistoryController(gateway: harness.Reader()),
        refreshCalendar: resolver.refreshForIdentity,
      );
      addTearDown(workspace.dispose);
      await workspace.bindAuth(harness.auth('A'), source.identity);
      await workspace.begin(harness.draft());
      gateway.fail = true;
      expect(
        await workspace.prepareSave(target: WorkoutStatus.completed),
        isNull,
      );
      expect(saves.previews, 0);
      gateway.fail = false;
      gateway.delayed = true;
      final captured = lease();
      final preparing = workspace.prepareSave(target: WorkoutStatus.completed);
      workspace.setTitle('Newer edit');
      gateway.requests.single.complete(
        gateway.sample(captured, 'Asia/Ho_Chi_Minh'),
      );
      expect(await preparing, isNull);
      expect(saves.previews, 0);
      expect(workspace.state.editor.draft!.title, 'Newer edit');
    },
  );
}
