import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/presentation/widgets/workout_host_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/application/workout_calendar.dart';
import 'package:noura/features/workout/application/workout_timezone_settings_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_host_context_loader.dart';
import 'package:noura/features/workout/data/supabase_workout_host_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/data/supabase_workout_timezone_gateway.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_workspace_controller_test.dart' as harness;

class _Gateway implements WorkoutTimezoneGateway, WorkoutCalendarGateway {
  @override
  Future<WorkoutCalendarSample> readCalendar(
    WorkoutSessionLease lease,
    String zone,
  ) async {
    final now = DateTime.now().toUtc();
    return WorkoutCalendarSample(
      identity: lease.identity,
      timezoneIana: zone,
      today: WorkoutDate.parse('2026-12-03'),
      issuedAt: now,
      validUntil: now.add(const Duration(minutes: 5)),
    );
  }

  String? zone;
  int version = 0, reads = 0, writes = 0;
  Completer<void>? readGate, writeGate;
  WorkoutTimezoneFailure? writeError;
  bool applyBeforeError = false;
  Object? readError;
  @override
  Future<WorkoutTimezonePreference> read(WorkoutSessionLease lease) async {
    reads++;
    final result = WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: zone,
      version: version,
      updatedAt: version == 0 ? null : DateTime.utc(2026, 12, 4),
    );
    final gate = readGate;
    readGate = null;
    if (gate != null) await gate.future;
    final error = readError;
    readError = null;
    if (error != null) throw error;
    return result;
  }

  @override
  Future<WorkoutTimezoneBinding> readBinding(WorkoutSessionLease lease) async {
    final pref = await read(lease);
    if (!pref.configured) {
      throw const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.notConfigured,
      );
    }
    return WorkoutTimezoneBinding(
      identity: lease.identity,
      timezoneIana: pref.timezoneIana!,
    );
  }

  @override
  Future<WorkoutTimezonePreference> save(
    WorkoutSessionLease lease, {
    required WorkoutTimezonePreference previous,
    required String timezoneIana,
  }) async {
    writes++;
    final gate = writeGate;
    writeGate = null;
    if (gate != null) await gate.future;
    final error = writeError;
    writeError = null;
    if (error != null && !applyBeforeError) throw error;
    zone = timezoneIana;
    version = previous.version + 1;
    if (error != null) throw error;
    return WorkoutTimezonePreference(
      identity: lease.identity,
      timezoneIana: zone,
      version: version,
      updatedAt: DateTime.utc(2026, 12, 4),
    );
  }
}

class _Auth extends AuthController {
  @override
  AuthViewState build() => AuthViewState(session: harness.auth('A'));
  void incomplete() {
    state = AuthViewState(
      session: harness.auth('A', status: AuthStatus.signedInIncomplete),
    );
  }
}

class _Context implements WorkoutHostContextLoader {
  @override
  Future<WorkoutHostContext> load(WorkoutSessionLease lease) async =>
      WorkoutHostContext(
        identity: lease.identity,
        profileOwnerId: lease.identity.ownerId,
        profileComplete: true,
        timezoneIana: 'Asia/Ho_Chi_Minh',
        catalog: const [],
        exerciseLabels: const {},
      );
}

void main() {
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late ValueNotifier<AuthSessionState> auth;
  late _Gateway gateway;
  WorkoutTimezoneSettingsController? settings;
  Future<void> install(String owner, String sid) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          owner,
          sid,
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
        'token_type': 'bearer',
        'refresh_token': 'synthetic',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  Future<WorkoutTimezoneSettingsController> attach() async {
    settings = WorkoutTimezoneSettingsController(
      source: source,
      auth: auth,
      gateway: gateway,
    );
    await sdk.drain();
    return settings!;
  }

  setUp(() async {
    settings = null;
    gateway = _Gateway();
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install('A', sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    auth = ValueNotifier(harness.auth('A'));
  });
  tearDown(() async {
    settings?.dispose();
    source.dispose();
    auth.dispose();
    await client.dispose();
  });

  testWidgets(
    'connected host uses fresh account zone and fails closed when gateway removed, preserving editor',
    (tester) async {
      late ProviderContainer container;
      late ProviderSubscription<SupabaseWorkoutHostController?> keep;
      late harness.Rig rig;
      var enabled = true;
      await tester.runAsync(() async {
        rig = harness.Rig();
        gateway.zone = 'Asia/Tokyo';
        gateway.version = 1;
        container = ProviderContainer(
          overrides: [
            workoutWorkspaceProvider.overrideWithValue(rig.workspace),
            workoutSdkSessionSourceProvider.overrideWithValue(source),
            workoutHostContextLoaderProvider.overrideWithValue(_Context()),
            workoutTodayResolverProvider.overrideWithValue(
              (_) => WorkoutDate.parse('2026-12-03'),
            ),
            workoutTimezoneGatewayProvider.overrideWith(
              (ref) => enabled ? gateway : null,
            ),
            authControllerProvider.overrideWith(_Auth.new),
          ],
        );
        keep = container.listen(workoutHostControllerProvider, (_, _) {});
        await sdk.drain();
      });
      try {
        final host = keep.read()!;
        expect(host.context!.timezoneIana, 'Asia/Ho_Chi_Minh');
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: WorkoutConnectedHostPanel(chooseDate: (_) async => null),
              ),
            ),
          ),
        );
        final button = find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey);
        await tester.runAsync(() async {
          await tester.tap(button);
          await sdk.drain();
        });
        await tester.pumpAndSettle();
        final draft = rig.workspace.state.editor.draft!;
        expect(draft.timezoneIana, 'Asia/Tokyo');
        expect(gateway.reads, 1);
        expect(gateway.writes, 0);
        enabled = false;
        container.invalidate(workoutTimezoneGatewayProvider);
        await tester.pumpAndSettle();
        expect(identical(draft, rig.workspace.state.editor.draft), isTrue);
        expect(identical(host, keep.read()), isTrue);
        rig.workspace.discardEditorChanges();
        await tester.pump();
        await tester.ensureVisible(button);
        await tester.runAsync(() async {
          await tester.tap(button);
          await sdk.drain();
        });
        await tester.pumpAndSettle();
        expect(rig.workspace.state.editor.draft, isNull);
        expect(
          find.byKey(WorkoutWorkspaceView.creationErrorKey),
          findsOneWidget,
        );
        expect(gateway.reads, 1);
      } finally {
        await tester.pumpWidget(const SizedBox());
        keep.close();
        container.dispose();
        rig.workspace.dispose();
      }
    },
  );

  test(
    'profile change during reload notification blocks stale read dispatch',
    () async {
      final c = await attach();
      void invalidate() {
        if (c.state.phase == WorkoutTimezoneSettingsPhase.loading) {
          auth.value = harness.auth('A', status: AuthStatus.failure);
        }
      }

      c.addListener(invalidate);
      try {
        await c.reload();
        expect(gateway.reads, 1);
        expect(c.state.phase, WorkoutTimezoneSettingsPhase.locked);
        expect(c.state.preference, isNull);
      } finally {
        c.removeListener(invalidate);
      }
    },
  );

  test(
    'profile change during saving notification blocks dispatch before gateway call',
    () async {
      final c = await attach();
      c.select('UTC');
      void invalidate() {
        if (c.state.phase == WorkoutTimezoneSettingsPhase.saving) {
          auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
        }
      }

      c.addListener(invalidate);
      try {
        expect(await c.saveSelection(), isFalse);
        expect(gateway.writes, 0);
        expect(c.state.phase, WorkoutTimezoneSettingsPhase.locked);
      } finally {
        c.removeListener(invalidate);
      }
    },
  );

  test(
    'failed read stays disabled until explicit reload, without guessing a default',
    () async {
      gateway.readError = StateError('PRIVATE_READ');
      final c = await attach();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.failed);
      expect(c.state.canSelect, isFalse);
      expect(await c.saveSelection(), isFalse);
      expect(c.state.message, isNot(contains('PRIVATE_READ')));
      await c.reload();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.missing);
      expect(c.state.selection, isNull);
      expect(gateway.writes, 0);
    },
  );

  test(
    'missing default needs explicit selection and save, no initial write or guessed zone',
    () async {
      final c = await attach();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.missing);
      expect(c.state.selection, isNull);
      expect(gateway.writes, 0);
      expect(await c.saveSelection(), isFalse);
      expect(c.select(' UTC '), isFalse);
      expect(c.select('Asia/Tokyo'), isTrue);
      expect(gateway.writes, 0);
      expect(await c.saveSelection(), isTrue);
      expect(gateway.writes, 1);
      expect(c.state.preference!.version, 1);
      expect(c.state.canSave, isFalse);
    },
  );
  test(
    'coalesces saving; blocks reload/selection and never resets another editor',
    () async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(auth.value, source.identity);
      await rig.workspace.begin(harness.draft());
      final draft = rig.workspace.state.editor.draft;
      final c = await attach();
      c.select('Asia/Tokyo');
      final gate = Completer<void>();
      gateway.writeGate = gate;
      final saving = c.saveSelection();
      expect(await c.saveSelection(), isFalse);
      expect(c.select('UTC'), isFalse);
      await c.reload();
      expect(gateway.reads, 1);
      expect(gateway.writes, 1);
      gate.complete();
      expect(await saving, isTrue);
      expect(identical(draft, rig.workspace.state.editor.draft), isTrue);
    },
  );
  test(
    'uncertain applied save requires read-only reconciliation, not a resend',
    () async {
      final c = await attach();
      c.select('UTC');
      gateway.applyBeforeError = true;
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.uncertain,
        mayHaveWritten: true,
      );
      expect(await c.saveSelection(), isFalse);
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.uncertain);
      expect(await c.saveSelection(), isFalse);
      expect(c.select('Asia/Tokyo'), isFalse);
      await c.reload();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.ready);
      expect(c.state.preference!.timezoneIana, 'UTC');
      expect(gateway.writes, 1);
      expect(c.state.canSave, isFalse);
    },
  );
  test(
    'conflict forces fresh snapshot and new explicit selection; known rejection can be corrected',
    () async {
      final c = await attach();
      c.select('UTC');
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.conflict,
      );
      expect(await c.saveSelection(), isFalse);
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.conflict);
      gateway.zone = 'Asia/Tokyo';
      gateway.version = 2;
      await c.reload();
      expect(c.state.preference!.version, 2);
      expect(c.state.selection, 'Asia/Tokyo');
      c.select('UTC');
      gateway.writeError = const WorkoutTimezoneFailure(
        WorkoutTimezoneFailureReason.rejected,
      );
      expect(await c.saveSelection(), isFalse);
      expect(c.state.canSelect, isTrue);
      c.select('Europe/Berlin');
      expect(await c.saveSelection(), isTrue);
      expect(c.state.preference!.version, 3);
    },
  );
  test(
    'auth/profile changes mask snapshots and old save reply cannot publish into another owner',
    () async {
      final c = await attach();
      c.select('UTC');
      final gate = Completer<void>();
      gateway.writeGate = gate;
      final save = c.saveSelection();
      auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.locked);
      expect(c.state.preference, isNull);
      expect(c.state.selection, isNull);
      await install('B', sdk.sidB);
      auth.value = harness.auth('B');
      await sdk.drain();
      gate.complete();
      expect(await save, isFalse);
      expect(c.state.preference!.identity.ownerId, 'B');
      expect(c.state.preference!.timezoneIana, isNull);
    },
  );
  test(
    'late old reads and disposed controllers cannot restore private settings',
    () async {
      final gate = Completer<void>();
      gateway.readGate = gate;
      final c = WorkoutTimezoneSettingsController(
        source: source,
        auth: auth,
        gateway: gateway,
      );
      settings = c;
      await install('A', sdk.sidB);
      await sdk.drain();
      final identity = source.identity;
      gate.complete();
      await sdk.drain();
      expect(identical(c.state.preference!.identity, identity), isTrue);
      c.dispose();
      settings = null;
      auth.value = harness.auth('A', status: AuthStatus.failure);
      expect(c.state.preference, isNull);
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.locked);
      expect(source.identity, isNotNull);
    },
  );
  test(
    'Riverpod settings follows actual auth provider independently of a workspace',
    () async {
      final container = ProviderContainer(
        overrides: [
          workoutTimezoneGatewayProvider.overrideWithValue(gateway),
          workoutSdkSessionSourceProvider.overrideWithValue(source),
          authControllerProvider.overrideWith(_Auth.new),
        ],
      );
      final keep = container.listen(
        workoutTimezoneSettingsControllerProvider,
        (_, _) {},
      );
      final c = keep.read()!;
      await sdk.drain();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.missing);
      (container.read(authControllerProvider.notifier) as _Auth).incomplete();
      expect(c.state.phase, WorkoutTimezoneSettingsPhase.locked);
      expect(c.state.preference, isNull);
      keep.close();
      container.dispose();
      expect(source.identity, isNotNull);
    },
  );
  test(
    'fresh creation reads current zone, resolves its day and leaves cached context unchanged',
    () async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      final host = SupabaseWorkoutHostController(
        workspace: rig.workspace,
        source: source,
        auth: auth,
        loader: _Context(),
        todayForTimezone: (zone) => WorkoutDate.parse(
          zone == 'Asia/Tokyo' ? '2026-12-04' : '2026-12-03',
        ),
      );
      addTearDown(host.dispose);
      await sdk.drain();
      gateway.zone = 'Asia/Tokyo';
      gateway.version = 1;
      final result = await host.freshCreationDefaults(
        (lease) async => (await gateway.readBinding(lease)).timezoneIana,
      );
      expect(result.timezoneIana, 'Asia/Tokyo');
      expect(result.date.value, '2026-12-04');
      expect(host.context!.timezoneIana, 'Asia/Ho_Chi_Minh');
      expect(rig.workspace.state.editor.draft, isNull);
      await rig.workspace.begin(harness.draft());
      final draft = rig.workspace.state.editor.draft;
      await expectLater(
        host.freshCreationDefaults((_) async => 'UTC'),
        throwsStateError,
      );
      expect(identical(draft, rig.workspace.state.editor.draft), isTrue);
    },
  );
  test(
    'fresh creation read is rejected after profile/session changes',
    () async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      final host = SupabaseWorkoutHostController(
        workspace: rig.workspace,
        source: source,
        auth: auth,
        loader: _Context(),
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
      );
      addTearDown(host.dispose);
      await sdk.drain();
      final gate = Completer<String>();
      final checked = expectLater(
        host.freshCreationDefaults((_) => gate.future),
        throwsStateError,
      );
      auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
      gate.complete('Asia/Tokyo');
      await checked;
      expect(host.context, isNull);
      expect(rig.workspace.state.editor.draft, isNull);
    },
  );
}
