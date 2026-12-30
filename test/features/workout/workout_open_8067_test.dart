import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show SupabaseClient, AuthClientOptions;
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/domain/workout.dart' show WorkoutDate;
import 'supabase_workout_session_source_test.dart' as sdk;
import 'supabase_workout_host_context_loader_test.dart' as fixture;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/analytics.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';
import 'package:noura/features/workout/presentation/widgets/workout_beginner_guide.dart';
import 'workout_workspace_controller_test.dart' as harness;
import 'workout_workspace_view_test.dart' as host;
import 'workout_domain_test.dart' as sample;
import 'workout_library_8007_test.dart';

void main() {
  test(
    'one isolated HTTP transport per load, both profile gates intact',
    () async {
      const config = SupabaseConfig(
        url: 'https://fixture.invalid',
        publishableKey: fixture.publicKey,
      );
      final client = SupabaseClient(
        config.url,
        fixture.publicKey,
        httpClient: MockClient(
          (_) async => throw StateError('Unexpected SDK request'),
        ),
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      addTearDown(client.dispose);
      final now = DateTime.now().toUtc();
      await client.auth.setInitialSession(
        jsonEncode({
          'access_token': sdk.jwt(
            fixture.owner,
            sdk.sidA,
            now.add(const Duration(hours: 1)),
          ),
          'refresh_token': 'synthetic-refresh',
          'token_type': 'bearer',
          'user': {'id': fixture.owner},
        }),
      );
      final source = SupabaseWorkoutSessionSource(client, clock: () => now);
      addTearDown(source.dispose);
      await sdk.drain();
      final lease = source.capture(source.identity!);
      final binding = SupabaseWorkoutTimezoneGateway.forTesting(config: config);
      final loader = SupabaseWorkoutHostContextLoader.forTesting(
        config: config,
        timezoneForLease: (l) async {
          final pref = await binding.readBinding(l);
          await binding.readCalendar(l, pref.timezoneIana);
          return pref;
        },
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
      );
      final requests = <List<String>>[];
      await http.runWithClient(
        () async {
          for (var i = 0; i < 2; i++) {
            final context = await loader.loadInitial(lease);
            expect(context.catalog.single.exerciseId, 'bench');
          }
        },
        () {
          final paths = <String>[];
          requests.add(paths);
          return MockClient((request) async {
            expect(
              request.headers['authorization'],
              'Bearer ${lease.accessToken}',
            );
            final table = request.url.pathSegments.last;
            paths.add(table);
            if (table.startsWith('read_workout_')) {
              expect(request.method, 'POST');
              final result = table == 'read_workout_timezone'
                  ? {
                      'owner_id': fixture.owner,
                      'version': 1,
                      'timezone_iana': 'Asia/Tokyo',
                      'updated_at': '2026-12-03T15:00:00Z',
                    }
                  : {
                      'protocol_version': 'noura-workout-calendar-v1',
                      'owner_id': fixture.owner,
                      'timezone_iana': 'Asia/Tokyo',
                      'today': '2026-12-04',
                      'issued_at': '2026-12-03T15:00:00Z',
                      'valid_until': '2026-12-03T15:05:00Z',
                      'request_nonce': jsonDecode(
                        request.body,
                      )['p_request_nonce'],
                    };
              return http.Response.bytes(
                utf8.encode(jsonEncode(result)),
                200,
                request: request,
                headers: {'content-type': 'application/json'},
              );
            }
            expect(request.method, 'GET');
            final row = table == 'profiles'
                ? fixture.profile()
                : fixture.basis();
            return http.Response.bytes(
              utf8.encode(jsonEncode([row])),
              200,
              request: request,
              headers: {
                'content-type': 'application/json',
                'content-range': '0-0/1',
              },
            );
          });
        },
      );
      expect(requests, hasLength(2));
      for (final paths in requests) {
        expect(paths, [
          'read_workout_timezone',
          'read_workout_calendar',
          'profiles',
          'workout_exercise_bases',
          'profiles',
        ]);
      }
    },
  );
  test(
    'covered range joins only the active startup read and filters exact dates',
    () async {
      final rig = harness.Rig(recentOnly: true);
      addTearDown(rig.workspace.dispose);
      final held = Completer<void>();
      rig.reader.wait['A'] = held;
      final scope = rig.workspace.recentScope!;
      for (final date in [scope.to!, scope.from!]) {
        rig.reader.rows.add(
          sample.session(
            [
              sample.exercise('exercise', [sample.row('set', '30', 5)]),
            ],
            id: date.value,
            date: date.value,
          ),
        );
      }
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final day = scope.from!.calendar;
      final rows = rig.workspace.readRange(day, day);
      expect(rig.reader.calls, 1);
      held.complete();
      expect((await rows).single.date.value, scope.from!.value);
      expect(rig.reader.calls, 1);
      await rig.workspace.readRange(day, day);
      expect(rig.reader.calls, 2);
    },
  );

  test(
    'recent history never blocks a restored planner or survives an owner switch',
    () async {
      final rig = harness.Rig(recentOnly: true);
      addTearDown(rig.workspace.dispose);
      final held = Completer<void>();
      rig.reader.wait['A'] = held;
      final scope = rig.workspace.recentScope!;
      rig.reader.rows.add(
        sample.session([
          sample.exercise('exercise', [sample.row('set', '30', 5)]),
        ], date: scope.from!.value),
      );
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      expect(rig.workspace.state.canNavigate, isTrue);
      expect(rig.workspace.state.history.phase, WorkoutHistoryPhase.loading);
      expect(rig.reader.calls, 1);
      final day = scope.from!.calendar;
      final switched = expectLater(
        rig.workspace.readRange(day, day),
        throwsStateError,
      );
      await rig.workspace.bindAuth(harness.auth('B'), harness.b);
      held.complete();
      await switched;
      expect(rig.workspace.signedOwner, 'B');
      expect(rig.workspace.state.history.phase, WorkoutHistoryPhase.ready);
      expect(rig.workspace.state.history.sessions, isEmpty);
      expect(rig.reader.calls, 2);
    },
  );
  testWidgets(
    'recent history arriving during a click does not cancel fresh creation',
    (tester) async {
      final rig = harness.Rig(recentOnly: true);
      addTearDown(rig.workspace.dispose);
      final book = PlanBook('A')..ready = true;
      addTearDown(book.dispose);
      final held = Completer<void>();
      rig.reader.wait['A'] = held;
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final fresh = Completer<WorkoutNewSessionDefaults>();
      await tester.pumpWidget(
        BookScope(
          book: book,
          child: host.view(rig, fresh: () => fresh.future),
        ),
      );
      final start = find.byKey(const Key('planner-free'));
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pump();
      held.complete();
      await tester.pump();
      fresh.complete(host.defaults());
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft?.date.value, '2026-12-02');
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    '70 library entries mount six at a time and search resets the page',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final catalog = catalogFixture();
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: WorkoutWorkspaceView(
                controller: rig.workspace,
                catalog: catalog,
                exerciseLabels: const {},
                newSessionDefaults: host.defaults,
                chooseDate: (_) async => null,
                openExercises: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutLibraryPager), findsOneWidget);
      expect(find.text('Trang 1/12'), findsOneWidget);
      Finder entry(int index) => find.byKey(
        WorkoutSessionEditorPanel.catalogOptionKey(catalog[index]),
      );
      expect(entry(0), findsOneWidget);
      expect(entry(6), findsNothing);
      final next = find.byTooltip('Trang bài tập sau');
      await tester.ensureVisible(next);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(entry(0), findsNothing);
      expect(entry(6), findsOneWidget);
      await tester.enterText(
        find.byKey(WorkoutSessionEditorPanel.searchKey),
        catalog.first.displayName,
      );
      await tester.pumpAndSettle();
      expect(entry(0), findsOneWidget);
      expect(rig.workspace.state.editor.draft, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'exercise charts retain the same scale after six entries and large labels wrap',
    (tester) async {
      final book = PlanBook('A', clock: DateTime(2026, 12, 10))..ready = true;
      addTearDown(book.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 740);
      tester.platformDispatcher.textScaleFactorTestValue = 1.8;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final sessions = [
        for (var i = 7; i >= 1; i--)
          sample.session(
            [
              sample.exercise('exercise', [
                sample.row('set-$i', i == 1 ? '20' : '40', i == 1 ? 2 : 8),
              ], entryId: 'entry-$i'),
            ],
            id: 'session-$i',
            date: '2026-12-0$i',
          ),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TrainingAnalytics(
                book: book,
                sessions: sessions,
                previous: null,
                start: DateTime.utc(2026, 12, 1),
                end: DateTime.utc(2026, 12, 31),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Thành tích từng bài'));
      await tap(find.byTooltip('Buổi cũ hơn'));
      final bars = tester.widgetList<LinearProgressIndicator>(
        find.byType(LinearProgressIndicator),
      );
      expect(bars.map((bar) => bar.value), [.5, .25]);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
