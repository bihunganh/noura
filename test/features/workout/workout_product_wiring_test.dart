import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/data/sqlite_workout_command_store.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:noura/features/workout/application/workout_calendar.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/workout_calendar_resolver.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';
import 'package:noura/features/workout/presentation/widgets/workout_host_panel.dart';

import 'workout_workspace_controller_test.dart' as harness;
import 'supabase_workout_session_source_test.dart' as sdk;

class _Calendar implements WorkoutCalendarGateway {
  final zones = <String>[];
  Completer<void>? gate;
  @override
  Future<WorkoutCalendarSample> readCalendar(
    WorkoutSessionLease lease,
    String zone,
  ) async {
    zones.add(zone);
    await gate?.future;
    return WorkoutCalendarSample(
      identity: lease.identity,
      timezoneIana: zone,
      today: WorkoutDate.parse('2026-12-03'),
      issuedAt: DateTime.utc(2026, 12, 3),
      validUntil: DateTime.utc(2026, 12, 3, 0, 5),
    );
  }
}

void main() {
  for (final action in ['cancel', 'choose', 'edit while refreshing']) {
    testWidgets(
      'product date picker: $action preserves stored timezone and guards late results',
      (tester) async {
        late SupabaseClient client;
        late SupabaseWorkoutSessionSource source;
        late WorkoutCalendarResolver resolver;
        late harness.Rig rig;
        final gateway = _Calendar();
        await tester.runAsync(() async {
          client = SupabaseClient(
            'http://127.0.0.1:9',
            'synthetic',
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          await client.auth.setInitialSession(
            jsonEncode({
              'access_token': sdk.jwt(
                'A',
                sdk.sidA,
                DateTime.now().toUtc().add(const Duration(hours: 1)),
              ),
              'token_type': 'bearer',
              'refresh_token': 'synthetic',
              'user': {'id': 'A'},
            }),
          );
          source = SupabaseWorkoutSessionSource(client);
          await sdk.drain();
          resolver = WorkoutCalendarResolver(source: source, gateway: gateway);
          rig = harness.Rig();
          await rig.workspace.bindAuth(harness.auth('A'), source.identity);
          await rig.workspace.begin(harness.draft());
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              workoutWorkspaceProvider.overrideWithValue(rig.workspace),
              workoutHostControllerProvider.overrideWithValue(null),
              workoutSdkSessionSourceProvider.overrideWithValue(source),
              workoutCalendarResolverProvider.overrideWithValue(resolver),
            ],
            child: const MaterialApp(home: WorkoutPage()),
          ),
        );
        final choose = tester
            .widget<WorkoutConnectedHostPanel>(
              find.byType(WorkoutConnectedHostPanel),
            )
            .chooseDate;
        if (action == 'edit while refreshing') gateway.gate = Completer<void>();
        late Future<WorkoutDate?> result;
        await tester.runAsync(() async {
          result = choose(harness.draft().date);
          await Future<void>.delayed(Duration.zero);
        });
        if (action == 'edit while refreshing') {
          rig.workspace.setTitle('New edit');
          gateway.gate!.complete();
        } else {
          await tester.pumpAndSettle();
          expect(find.byType(DatePickerDialog), findsOneWidget);
          await tester.tap(find.text(action == 'cancel' ? 'Cancel' : 'OK'));
          await tester.pumpAndSettle();
        }
        final selected = await tester.runAsync(() => result);
        expect(selected?.value, action == 'choose' ? '2026-12-02' : null);
        expect(
          gateway.zones,
          List.filled(action == 'choose' ? 2 : 1, harness.draft().timezoneIana),
        );
        expect(rig.gateway.previews, 0);
        expect(find.byType(DatePickerDialog), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        rig.workspace.dispose();
        resolver.dispose();
        source.dispose();
        await tester.runAsync(client.dispose);
      },
    );
  }
  test(
    'missing runtime config never initializes SDK or installs fake storage',
    () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      expect(container.read(workoutWorkspaceProvider), isNull);
      expect(container.read(workoutHostContextLoaderProvider), isNull);
      expect(container.read(workoutTimezoneGatewayProvider), isNull);
      expect(
        await container.read(workoutTimezoneOptionsProvider.future),
        isEmpty,
      );
    },
  );
  test(
    'configured factory joins read adapter, actual SDK source, calendar and durable queue',
    () async {
      final client = SupabaseClient(
        'https://synthetic.invalid',
        'sb_publishable_synthetic',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          workoutRuntimeConfigProvider.overrideWithValue(
            const SupabaseConfig(
              url: 'https://synthetic.invalid',
              publishableKey: 'sb_publishable_synthetic',
            ),
          ),
        ],
      );
      final keep = container.listen(workoutWorkspaceProvider, (_, _) {});
      final hostKeep = container.listen(
        workoutHostControllerProvider,
        (_, _) {},
      );
      expect(keep.read(), isNotNull);
      expect(hostKeep.read(), isNotNull);
      expect(
        container.read(workoutReadGatewayProvider),
        isA<SupabaseWorkoutReadGateway>(),
      );
      expect(
        container.read(workoutTimezoneGatewayProvider),
        isA<SupabaseWorkoutTimezoneGateway>(),
      );
      expect(
        container.read(workoutCommandStoreProvider),
        isA<SqliteWorkoutCommandStore>(),
      );
      expect(container.read(workoutHostContextLoaderProvider), isNotNull);
      final context =
          container.read(workoutHostContextLoaderProvider)
              as SupabaseWorkoutHostContextLoader;
      final timezone =
          container.read(workoutTimezoneGatewayProvider)
              as SupabaseWorkoutTimezoneGateway;
      expect(context.readTimeout, const Duration(seconds: 10));
      expect(context.requestTimeout, const Duration(seconds: 5));
      expect(timezone.readTimeout, const Duration(seconds: 10));
      expect(timezone.requestTimeout, const Duration(seconds: 5));
      expect(hostKeep.read()!.timeout, const Duration(seconds: 15));
      expect(hostKeep.read()!.contextTimeout, const Duration(seconds: 25));
      expect(hostKeep.read()!.restoreTimeout, const Duration(seconds: 20));
      expect(keep.read()!.state.editor.phase, WorkoutSessionPhase.locked);
      hostKeep.close();
      keep.close();
      container.dispose();
      await client.dispose();
    },
  );
  testWidgets(
    'product save gate disables both saves but permits local edits and discard',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(harness.draft());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WorkoutWorkspaceView(
              controller: rig.workspace,
              catalog: const [],
              exerciseLabels: const {},
              saveAvailable: false,
              newSessionDefaults: () => WorkoutNewSessionDefaults(
                date: harness.draft().date,
                timezoneIana: 'UTC',
              ),
              chooseDate: (_) async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NouraOutlinedButton>(
              find.byKey(WorkoutSessionEditorPanel.completeSessionButtonKey),
            )
            .onPressed,
        isNull,
      );
      final more = find.byKey(WorkoutSessionEditorPanel.moreActionsKey);
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<NouraOutlinedButton>(
              find.byKey(WorkoutSessionEditorPanel.saveDraftButtonKey),
            )
            .onPressed,
        isNull,
      );
      expect(
        tester
            .widget<NouraOutlinedButton>(
              find.byKey(WorkoutSessionEditorPanel.discardEditsButtonKey),
            )
            .onPressed,
        isNotNull,
      );
      expect(rig.gateway.previews, 0);
      expect(rig.gateway.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );
}
