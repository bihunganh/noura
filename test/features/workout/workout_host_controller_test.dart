import 'dart:async';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'workout_server_preview_test.dart' show ConfirmedGateway, versionedDraft;
import 'package:noura/features/workout/planner/binding.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';
import 'workout_history_controller_test.dart' as history;
import 'package:noura/features/workout/application/workout_personal.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_host_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_host_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_workspace_controller_test.dart' as harness;

class _HistoryGateway extends ConfirmedGateway {
  _HistoryGateway() : super(() => DateTime.utc(2026, 12, 20));

  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String id) async {
    final original = versionedDraft();
    return WorkoutSavedSession(
      ownerId: identity.ownerId,
      draft: WorkoutSessionDraft(
        id: original.id,
        date: WorkoutDate.parse('2026-12-16'),
        timezoneIana: original.timezoneIana,
        createdAt: DateTime.utc(2026, 12, 16),
        exercises: original.exercises,
      ),
      version: 1,
      status: WorkoutStatus.completed,
    );
  }
}

class _Request {
  _Request(this.lease);
  final WorkoutSessionLease lease;
  final result = Completer<WorkoutHostContext>();
}

class _Loader implements WorkoutHostContextLoader {
  final requests = <_Request>[];
  @override
  Future<WorkoutHostContext> load(WorkoutSessionLease lease) {
    final request = _Request(lease);
    requests.add(request);
    return request.result.future;
  }
}

class _PersonalLoader extends _Loader implements WorkoutPersonalWriter {
  static const id = 'noura-personal-11111111-1111-4111-8111-111111111111';
  WorkoutSessionLease? writerLease;
  int writes = 0;
  bool loseReply = false;
  @override
  Future<String> createPersonal(
    WorkoutSessionLease lease,
    WorkoutPersonalRequest request,
  ) async {
    writerLease = lease;
    writes++;
    if (loseReply) throw TimeoutException('synthetic');
    return id;
  }
}

WorkoutCatalogOption option() => WorkoutCatalogOption(
  exerciseId: 'bench',
  displayName: 'Đẩy ngực',
  catalogVersion: 'r1',
  basisId: 'total',
  basisLabel: 'Tổng tải',
  mode: WorkoutLoadMode.externalTotal,
  allowedSides: {WorkoutSide.bilateral},
);
WorkoutHostContext _context(
  _Request request, {
  WorkoutIdentity? identity,
  String? owner,
  bool complete = true,
  String zone = 'Asia/Ho_Chi_Minh',
  List<WorkoutCatalogOption>? catalog,
}) => WorkoutHostContext(
  identity: identity ?? request.lease.identity,
  profileOwnerId: owner ?? request.lease.identity.ownerId,
  profileComplete: complete,
  timezoneIana: zone,
  catalog: catalog ?? [option()],
  exerciseLabels: const {},
);

class _ProfileController extends AuthController {
  @override
  AuthViewState build() => AuthViewState(session: harness.auth('A'));
  void emit(AuthSessionState session) {
    state = AuthViewState(session: session);
  }
}

void main() {
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late ValueNotifier<AuthSessionState> auth;
  late harness.Rig rig;
  late _Loader loader;
  SupabaseWorkoutHostController? host;
  late DateTime now;
  late WorkoutDate today;

  Future<void> install(String owner, String sid) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(owner, sid, now.add(const Duration(hours: 1))),
        'refresh_token': 'synthetic-refresh',
        'token_type': 'bearer',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  SupabaseWorkoutHostController attach({
    WorkoutHostContextLoader? useLoader,
    Duration? timeout,
  }) {
    return host = SupabaseWorkoutHostController(
      workspace: rig.workspace,
      source: source,
      auth: auth,
      loader: useLoader ?? loader,
      timeout: timeout ?? const Duration(seconds: 15),
      todayForTimezone: (zone) {
        if (zone != 'Asia/Ho_Chi_Minh') {
          throw StateError('unsupported secret zone');
        }
        return today;
      },
    );
  }

  setUp(() async {
    now = DateTime.now().toUtc();
    today = WorkoutDate.parse('2026-12-03');
    host = null;
    client = SupabaseClient(
      'http://127.0.0.1:9',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install('A', sdk.sidA);
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await sdk.drain();
    auth = ValueNotifier(harness.auth('A'));
    rig = harness.Rig();
    loader = _Loader();
  });
  tearDown(() async {
    host?.dispose();
    source.dispose();
    auth.dispose();
    rig.workspace.dispose();
    await client.dispose();
  });

  for (final scenario in ['valid', 'mismatch', 'switch', 'wrongId']) {
    test(
      'personal create rereads before publication and preserves draft ($scenario)',
      () async {
        final writer = _PersonalLoader();
        final h = attach(useLoader: writer);
        await sdk.drain();
        final first = writer.requests.single;
        first.result.complete(_context(first));
        await sdk.drain();
        expect(await rig.workspace.begin(harness.draft()), isTrue);
        final before = rig.workspace.state.editor.draft;
        final request = WorkoutPersonalRequest(
          name: 'Gánh riêng',
          muscle: 'Chân',
          basis: 'barbell-total-kg-v1',
        );
        final result = h.createPersonal(request);
        final check = expectLater(
          result,
          scenario == 'valid'
              ? completion(equals(_PersonalLoader.id))
              : throwsStateError,
        );
        await sdk.drain();
        expect(writer.requests.length, 2);
        final second = writer.requests.last;
        expect(second.lease, same(writer.writerLease));
        expect(h.context!.catalog.single.exerciseId, 'bench');
        if (scenario == 'switch') await install('B', sdk.sidB);
        final added = WorkoutCatalogOption(
          exerciseId: scenario == 'wrongId'
              ? 'noura-personal-22222222-2222-4222-8222-222222222222'
              : _PersonalLoader.id,
          displayName: scenario == 'mismatch' ? 'Đổi tên' : request.name,
          catalogVersion: 'noura-personal-v1.Chân',
          basisId: request.basis,
          basisLabel: 'Tổng thanh đòn và bánh tạ (kg)',
          mode: WorkoutLoadMode.externalTotal,
          allowedSides: {WorkoutSide.bilateral},
        );
        second.result.complete(_context(second, catalog: [option(), added]));
        await check;
        if (scenario == 'switch') {
          expect(h.context, isNull);
          expect(rig.workspace.state.editor.draft, isNull);
        } else {
          expect(rig.workspace.state.editor.draft, same(before));
          expect(h.context!.catalog.length, scenario == 'valid' ? 2 : 1);
        }
      },
    );
  }

  for (final scenario in [
    'committed',
    'late',
    'otherOwner',
    'wrongLabel',
    'reopened',
  ]) {
    test(
      'Lost personal reply reconciles only exact owned cable rule, never resends ($scenario)',
      () async {
        final writer = _PersonalLoader()..loseReply = true;
        final h = attach(useLoader: writer);
        await sdk.drain();
        final first = writer.requests.single;
        first.result.complete(_context(first));
        await sdk.drain();
        expect(await rig.workspace.begin(harness.draft()), isTrue);
        final request = WorkoutPersonalRequest(
          name: 'Keo cap M6A',
          muscle: 'Lưng',
          basis: 'cable-stack-kg-v1',
        );
        final cable = WorkoutCatalogOption(
          exerciseId: _PersonalLoader.id,
          displayName: request.name,
          catalogVersion: 'noura-personal-v1.Lưng',
          basisId: request.basis,
          basisLabel: scenario == 'wrongLabel'
              ? 'Sai quy tắc'
              : 'Mức kg chọn trên một chồng tạ cáp',
          mode: WorkoutLoadMode.externalTotal,
          allowedSides: {WorkoutSide.bilateral},
        );
        final result = h.createPersonal(request);
        final outcome = expectLater(
          result,
          scenario == 'committed'
              ? completion(_PersonalLoader.id)
              : throwsStateError,
        );
        await expectLater(h.createPersonal(request), throwsStateError);
        await sdk.drain();
        expect(writer.writes, 1);
        expect(writer.requests, hasLength(2));
        final read = writer.requests.last;
        expect(read.lease, same(writer.writerLease));
        expect(rig.workspace.setTitle('Đã chỉnh sửa'), isTrue);
        final before = rig.workspace.state.editor.draft;
        if (scenario == 'otherOwner') {
          await install('B', sdk.sidB);
          expect(rig.workspace.state.editor.draft, isNull);
        }
        final delayed = scenario == 'late' || scenario == 'reopened';
        read.result.complete(
          _context(read, catalog: delayed ? [option()] : [option(), cable]),
        );
        await outcome;
        if (delayed) {
          // Even if the editor is rebuilt, a second submit must only read.
          final check = scenario == 'late'
              ? h.checkPersonal(request)
              : h.createPersonal(request);
          await sdk.drain();
          expect(writer.requests, hasLength(3));
          final lookup = writer.requests.last;
          lookup.result.complete(_context(lookup, catalog: [option(), cable]));
          expect(await check, _PersonalLoader.id);
        }
        if (scenario == 'otherOwner') {
          expect(h.context, isNull);
        } else {
          expect(rig.workspace.state.editor.draft, same(before));
          expect(h.context!.catalog.length, scenario == 'wrongLabel' ? 1 : 2);
        }
        expect(writer.writes, 1);
      },
    );
  }

  test(
    'withholds workspace and immutable catalog until fresh exact-session context settles',
    () async {
      final h = attach();
      expect(h.context, isNull);
      expect(h.phase, WorkoutHostPhase.loading);
      expect(rig.workspace.state.canNavigate, isFalse);
      await sdk.drain();
      expect(loader.requests, hasLength(1));
      final request = loader.requests.single;
      final data = _context(request);
      request.result.complete(data);
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.ready);
      expect(identical(h.context, data), isTrue);
      expect(rig.workspace.state.canNavigate, isTrue);
      expect(() => data.catalog.clear(), throwsUnsupportedError);
      expect(() => data.exerciseLabels.clear(), throwsUnsupportedError);
      expect(h.currentDate().value, '2026-12-03');
      today = WorkoutDate.parse('2026-12-04');
      expect(h.currentDate().value, '2026-12-04');
      h.retry();
      await sdk.drain();
      expect(loader.requests, hasLength(1));
    },
  );

  test(
    'incomplete, wrong-owner and failure profile states never start context reads',
    () async {
      auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
      final h = attach();
      await sdk.drain();
      expect(loader.requests, isEmpty);
      for (final state in [
        harness.auth('B'),
        harness.auth('A', status: AuthStatus.failure),
        const AuthSessionState.bootstrapping(),
      ]) {
        auth.value = state;
        await sdk.drain();
        expect(h.phase, WorkoutHostPhase.locked);
      }
      auth.value = harness.auth('A');
      await sdk.drain();
      expect(loader.requests, hasLength(1));
    },
  );

  test(
    'A to B and same-owner new SDK session discard old context responses',
    () async {
      final h = attach();
      await sdk.drain();
      final old = loader.requests.single;
      await install('B', sdk.sidB);
      expect(h.context, isNull);
      expect(rig.workspace.state.editor.draft, isNull);
      auth.value = harness.auth('B');
      await sdk.drain();
      final second = loader.requests.last;
      old.result.complete(_context(old));
      await sdk.drain();
      expect(h.context, isNull);
      second.result.complete(_context(second));
      await sdk.drain();
      expect(h.context!.profileOwnerId, 'B');
      await install('B', sdk.sidA);
      await sdk.drain();
      expect(h.context, isNull);
      expect(h.phase, WorkoutHostPhase.loading);
      final third = loader.requests.last;
      expect(identical(third.lease.identity, second.lease.identity), isFalse);
      third.result.complete(_context(third));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.ready);
    },
  );

  test(
    'rejects wrong binding/profile/unsupported zone/ambiguous catalog and retries fresh',
    () async {
      final h = attach();
      await sdk.drain();
      for (var i = 0; i < 5; i++) {
        final request = loader.requests.last;
        final wrong = switch (i) {
          0 => _context(
            request,
            identity: WorkoutIdentity('A', request.lease.identity.sessionKey),
          ),
          1 => _context(request, owner: 'B'),
          2 => _context(request, complete: false),
          3 => _context(request, zone: 'Unknown/Zone'),
          _ => _context(request, catalog: [option(), option()]),
        };
        request.result.complete(wrong);
        await sdk.drain();
        expect(h.phase, WorkoutHostPhase.unavailable);
        expect(h.context, isNull);
        expect(rig.workspace.state.canNavigate, isFalse);
        h.retry();
        await sdk.drain();
      }
      final last = loader.requests.last;
      last.result.complete(_context(last));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.ready);
      expect(loader.requests, hasLength(6));
    },
  );

  test(
    'errors and timed-out context cannot publish late; retry is isolated',
    () async {
      final h = attach(timeout: const Duration(milliseconds: 500));
      await sdk.drain();
      final expired = loader.requests.single;
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(h.phase, WorkoutHostPhase.unavailable);
      h.retry();
      await sdk.drain();
      final current = loader.requests.last;
      expired.result.complete(_context(expired));
      await sdk.drain();
      expect(h.context, isNull);
      current.result.completeError(StateError('SECRET_TOKEN'));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.unavailable);
      h.retry();
      await sdk.drain();
      final third = loader.requests.last;
      third.result.complete(_context(third, catalog: []));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.ready);
      expect(h.context!.catalog, isEmpty);
    },
  );

  test(
    'session expiry masks loaded workspace; disposed host ignores late data and leaves caller objects alive',
    () async {
      final h = attach();
      await sdk.drain();
      final request = loader.requests.single;
      request.result.complete(_context(request));
      await sdk.drain();
      await rig.workspace.begin(harness.draft());
      now = now.add(const Duration(hours: 2));
      source.recheck();
      await sdk.drain();
      expect(h.context, isNull);
      expect(rig.workspace.state.editor.draft, isNull);
      expect(() => h.currentDate(), throwsStateError);
      h.dispose();
      host = null;
      now = now.subtract(const Duration(hours: 2));
      await install('A', sdk.sidB);
      auth.value = harness.auth('A');
      expect(source.phase, WorkoutSdkSessionPhase.ready);
      await rig.workspace.bindAuth(harness.auth('A'), source.identity);
      expect(await rig.workspace.begin(harness.draft()), isTrue);
    },
  );

  test(
    'dispose during a load prevents late context and ready binding',
    () async {
      final h = attach();
      await sdk.drain();
      final request = loader.requests.single;
      h.dispose();
      host = null;
      request.result.complete(_context(request));
      await sdk.drain();
      expect(rig.workspace.state.canNavigate, isFalse);
      expect(rig.workspace.state.editor.draft, isNull);
    },
  );

  test(
    'missing loader keeps workspace unavailable without fixture fallback',
    () async {
      final h = host = SupabaseWorkoutHostController(
        workspace: rig.workspace,
        source: source,
        auth: auth,
        loader: null,
        todayForTimezone: (_) => today,
      );
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.unavailable);
      expect(h.context, isNull);
      expect(rig.workspace.state.canNavigate, isFalse);
    },
  );

  test(
    'expired request lease fails closed even after same-session SDK refresh',
    () async {
      final h = attach();
      await sdk.drain();
      final request = loader.requests.single;
      final identity = source.identity;
      now = now.add(const Duration(minutes: 30));
      await install('A', sdk.sidA);
      expect(identical(source.identity, identity), isTrue);
      now = now.add(const Duration(minutes: 40));
      source.recheck();
      expect(source.phase, WorkoutSdkSessionPhase.ready);
      request.result.complete(_context(request));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.unavailable);
      expect(h.context, isNull);
      expect(rig.workspace.state.canNavigate, isFalse);
    },
  );

  test(
    'Riverpod bridge follows app auth notifier and releases binding without owning workspace',
    () async {
      final container = ProviderContainer(
        overrides: [
          workoutWorkspaceProvider.overrideWithValue(rig.workspace),
          workoutSdkSessionSourceProvider.overrideWithValue(source),
          workoutHostContextLoaderProvider.overrideWithValue(loader),
          workoutTodayResolverProvider.overrideWithValue((_) => today),
          authControllerProvider.overrideWith(_ProfileController.new),
        ],
      );
      final keep = container.listen(workoutHostControllerProvider, (_, _) {});
      final h = keep.read()!;
      await sdk.drain();
      final request = loader.requests.single;
      request.result.complete(_context(request));
      await sdk.drain();
      expect(h.phase, WorkoutHostPhase.ready);
      await rig.workspace.begin(harness.draft());
      (container.read(authControllerProvider.notifier) as _ProfileController)
          .emit(harness.auth('A', status: AuthStatus.signedInIncomplete));
      expect(h.context, isNull);
      expect(rig.workspace.state.editor.draft, isNull);
      keep.close();
      container.dispose();
      await sdk.drain();
      await rig.workspace.bindAuth(harness.auth('A'), source.identity);
      expect(await rig.workspace.begin(harness.draft()), isTrue);
    },
  );

  test(
    'provider-owned SDK source disposes after host without disposing shared client',
    () async {
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          workoutWorkspaceProvider.overrideWithValue(rig.workspace),
          workoutHostContextLoaderProvider.overrideWithValue(loader),
          workoutTodayResolverProvider.overrideWithValue((_) => today),
          authControllerProvider.overrideWith(_ProfileController.new),
        ],
      );
      final keep = container.listen(workoutHostControllerProvider, (_, _) {});
      final ownedSource = container.read(workoutSdkSessionSourceProvider);
      await sdk.drain();
      final request = loader.requests.single;
      request.result.complete(_context(request));
      await sdk.drain();
      expect(keep.read()!.phase, WorkoutHostPhase.ready);
      keep.close();
      container.dispose();
      await sdk.drain();
      expect(ownedSource.identity, isNull);
      expect(client.auth.currentSession!.user.id, 'A');
      expect(rig.workspace.state.editor.draft, isNull);
      expect(rig.workspace.state.canNavigate, isFalse);
    },
  );

  test(
    'unconfigured provider does not initialize Supabase or auth as a fallback',
    () {
      final container = ProviderContainer();
      expect(container.read(workoutHostControllerProvider), isNull);
      container.dispose();
    },
  );

  testWidgets(
    '8078 Back returns to the selected training week and day before home',
    (t) async {
      today = WorkoutDate.parse('2026-12-20');
      final book = PlanBook('A', clock: DateTime(2026, 12, 20))..ready = true;
      addTearDown(book.dispose);
      await t.runAsync(() async {
        rig.workspace.dispose();
        rig = harness.Rig(gateway: _HistoryGateway());
        rig.reader.rows.add(history.session('session', date: '2026-12-16'));
        attach();
        await sdk.drain();
        final request = loader.requests.single;
        request.result.complete(_context(request));
        await sdk.drain();
      });
      final nav = GlobalKey<NavigatorState>();
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            workoutWorkspaceProvider.overrideWithValue(rig.workspace),
            workoutHostControllerProvider.overrideWithValue(host),
            planBookProvider.overrideWithValue(book),
          ],
          child: MaterialApp(
            navigatorKey: nav,
            theme: NouraTheme.light,
            home: const Scaffold(body: Text('QA home')),
          ),
        ),
      );
      nav.currentState!.push<void>(
        MaterialPageRoute<void>(builder: (_) => const WorkoutPage()),
      );
      await t.pumpAndSettle();
      Future<void> select(Finder finder) async {
        await t.ensureVisible(finder);
        await t.pumpAndSettle();
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await select(find.byKey(const Key('training-tab-3')));
      final week = find.widgetWithText(ChoiceChip, 'Tuần');
      final day = find.widgetWithText(FilterChip, '16/12');
      await select(week);
      await select(day);
      expect(t.widget<FilterChip>(day).selected, isTrue);
      await select(
        find.byWidgetPredicate(
          (w) => w is ListTile && w.trailing is PopupMenuButton<String>,
        ),
      );
      expect(rig.workspace.state.editor.persisted?.draft.id, 'session');
      expect(
        rig.workspace.state.editor.persisted?.draft.date.value,
        '2026-12-16',
      );
      expect(
        rig.workspace.state.editor.persisted?.status,
        WorkoutStatus.completed,
      );
      expect(rig.workspace.state.requiresDiscardConfirmation, isFalse);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.byType(WorkoutPage), findsOneWidget);
      expect(find.text('14/12/2026 – 20/12/2026'), findsOneWidget);
      expect(t.widget<ChoiceChip>(week).selected, isTrue);
      expect(t.widget<FilterChip>(day).selected, isTrue);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('QA home'), findsOneWidget);
      expect(rig.gateway.writes, 0);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('missing preference opens settings and reloads on return', (
    tester,
  ) async {
    var opened = 0;
    await tester.runAsync(() async {
      attach();
      await sdk.drain();
      loader.requests.single.result.completeError(
        const WorkoutTimezoneRequired(),
      );
      await sdk.drain();
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: Scaffold(
          body: WorkoutHostPanel(
            host: host!,
            chooseDate: (_) async => null,
            openTimezone: () => opened++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsNothing);
    expect(find.text('Chọn múi giờ để bắt đầu tập'), findsOneWidget);
    await tester.tap(find.text('Chọn múi giờ tập luyện'));
    await tester.pumpAndSettle();
    expect(opened, 1);
    expect(loader.requests, hasLength(1));
    await tester.runAsync(() async {
      host!.retry();
      await sdk.drain();
      expect(loader.requests, hasLength(2));
      loader.requests.last.result.completeError(StateError('unavailable'));
      await sdk.drain();
    });
    await tester.pumpAndSettle();
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text('Chọn múi giờ tập luyện'), findsNothing);
    expect(find.text('Chưa tải được dữ liệu tập luyện'), findsOneWidget);
    expect(rig.workspace.state.editor.draft, isNull);
    auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
    await tester.pumpAndSettle();
    expect(find.text('Chọn múi giờ tập luyện'), findsNothing);
  });

  testWidgets(
    'host panel withholds editor until ready and masks private data on profile invalidation',
    (tester) async {
      // Drain the SDK/bootstrap with real async I/O before pumping fake widget time.
      await tester.runAsync(() async {
        attach();
        await sdk.drain();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: NouraTheme.light,
          home: Scaffold(
            body: ProviderScope(
              child: WorkoutHostPanel(
                host: host!,
                chooseDate: (_) async => null,
              ),
            ),
          ),
        ),
      );
      expect(find.byType(WorkoutWorkspaceView), findsNothing);
      final request = loader.requests.single;
      await tester.runAsync(() async {
        request.result.complete(_context(request));
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutWorkspaceView), findsOneWidget);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
        await sdk.drain();
      });
      await tester.pumpAndSettle();
      expect(
        rig.workspace.state.editor.draft!.timezoneIana,
        'Asia/Ho_Chi_Minh',
      );
      rig.workspace.setTitle('PRIVATE_A');
      await tester.pump();
      auth.value = harness.auth('A', status: AuthStatus.signedInIncomplete);
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutWorkspaceView), findsNothing);
      expect(find.textContaining('PRIVATE_A'), findsNothing);
      expect(rig.workspace.state.editor.draft, isNull);
    },
  );
}
