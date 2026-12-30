import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/app/router/app_routes.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_host_binding.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import '../../helpers/auth_fakes.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_app_host.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/data/review_progress_gateway.dart';
import 'package:noura/features/progress_review/data/workout_review_capture.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

String uuid(String id) =>
    '00000000-0000-4000-8000-${utf8.encode(id).map((v) => v.toRadixString(16)).join().padLeft(12, '0')}';

class AppFixture {
  AppFixture(this.index) {
    final data = input(index);
    owner = uuid(data['owner']);
    final phase = data['phase'];
    final photos = data['selected_photo_ids'] as List;
    data['owner'] = owner;
    if (phase != null) {
      phase['owner'] = owner;
      phase['id'] = uuid('phase');
    }
    for (final key in ['metrics', 'photos', 'workout', 'nutrition']) {
      for (final row in data[key]) {
        row['owner'] = owner;
        if (key == 'metrics' || key == 'photos') row['id'] = uuid(row['id']);
      }
    }
    for (var i = 0; i < photos.length; i++) {
      if (photos[i] != null) photos[i] = uuid(photos[i]);
    }
    source = MockReviewSource(data);
    days.i['owner'] = owner;
    days.i['nutrition'] = data['nutrition'];
    days.session = NutritionDiarySession(owner);
    scope = ProgressSessionScope(ownerId: owner, isCurrent: () => live);
  }
  final int index;
  late final FixtureModulePorts days = FixtureModulePorts(index);
  late final String owner;
  late final MockReviewSource source;
  late final ProgressSessionScope scope;
  bool live = true;
  int reads = 0;
  bool wrongVersion = false, malformed = false, failContext = false;
  bool includeCalendar = false;
  ProgressSessionScope? calendarScope;
  Completer<void>? wait;
  late final port = ReviewProgressGateway(read, () => live ? scope : null);
  late final host = ReviewAppHost(
    session: ReviewHostSession(ownerId: owner, isCurrent: () => live),
    day: days.nutritionDay,
    maxDays: 31,
    history: (lease) async {
      final sessions = (await source.workout(lease.request)).value;
      return captureReviewWorkoutHistory(
        lease: lease,
        gateway: FixtureHistoryGateway(sessions),
        identity: WorkoutIdentity(owner, 'fixture'),
        isCurrent: () => live,
      );
    },
    currentScope: () => live ? scope : null,
    gateway: port,
  );

  Future<ProgressReadResult> read(
    ProgressSessionScope s,
    ProgressRange range,
    ProgressReadDecoder decode,
  ) async {
    reads++;
    final pending = wait;
    final snapshot = (await source.progress(
      ReviewRequest(source.selection),
    )).value;
    const nonce = '00000000-0000-4000-8000-000000000111';
    final decoded = decode(
      {
        'protocol': 'noura-progress-api-v1',
        'action': 'read',
        'owner_id': s.ownerId,
        'request_nonce': nonce,
        'body': {
          'context': {
            'timezone': null,
            'preference_version': 0,
            'calendar': null,
          },
          'snapshot': {
            'from': range.start.value,
            'to': range.end.value,
            'revision': 'a' * 64,
            'phases': [
              for (final p in snapshot.phases)
                {
                  'id': p.id,
                  'owner_id': p.ownerId,
                  'name': 'Đợt tập tháng 12',
                  'objective': p.objective,
                  'start_date': p.range.start.value,
                  'end_date': p.range.end.value,
                  'note': '',
                  'version': wrongVersion ? p.version + 1 : p.version,
                  'deleted': p.deleted,
                },
            ],
            'metrics': [
              for (final m in snapshot.metrics)
                {
                  'id': m.id,
                  'owner_id': malformed ? uuid('X') : m.ownerId,
                  'date': m.date.value,
                  'version': m.version,
                  'timezone_snapshot': m.timezoneSnapshot,
                  'deleted': m.deleted,
                  'weight_kg': m.weight?.decimal,
                  'waist_cm': m.waist?.decimal,
                },
            ],
            'photos': [
              for (final p in snapshot.photos)
                {
                  'id': p.id,
                  'owner_id': p.ownerId,
                  'date': p.date.value,
                  'state': p.state.name,
                  'version': p.version,
                },
            ],
          },
        },
      },
      nonce,
      () => live,
    );
    await pending?.future;
    if (failContext) throw StateError('invalid context');
    final observed = DateTime.now().toUtc();
    return ProgressReadResult(
      scope: s,
      snapshot: decoded,
      calendar: includeCalendar
          ? ProgressCalendar(
              scope: calendarScope ?? s,
              today: range.end,
              timezone: 'UTC',
              preferenceVersion: 1,
              observedAtUtc: observed,
              expiresAtUtc: observed.add(const Duration(seconds: 5)),
            )
          : null,
    );
  }
}

class ReviewSeed extends ChangeNotifier
    implements ProgressHostSessionSource, ProgressReadGateway {
  ReviewSeed(this.fixture);
  final AppFixture fixture;
  @override
  ProgressSessionScope get scope => fixture.scope;
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    final p = fixture.source.selection.phase!;
    return ProgressReadResult(
      scope: scope,
      snapshot: ProgressSnapshot(
        ownerId: scope.ownerId,
        range: range,
        revision: 'a' * 64,
        phases: [
          ProgressGoalPhase(
            id: p.id,
            ownerId: p.ownerId,
            range: p.range,
            name: 'Đợt tập tháng 12',
            objective: p.objective,
            version: p.version,
          ),
        ],
        metrics: [],
        photos: [],
      ),
    );
  }
}

void main() {
  for (final byPhase in [true, false]) {
    testWidgets('draft calendar expiry keeps Review data (phase=$byPhase)', (
      tester,
    ) async {
      final f = AppFixture(0)..includeCalendar = true;
      addTearDown(f.host.dispose);
      final choice = byPhase
          ? f.source.selection
          : ReviewSelection(owner: f.owner, range: f.source.selection.range);
      final hold = Completer<void>();
      if (!byPhase) {
        f.days.dayFactory = (_, rows) =>
            FixtureDaySource(rows)..beforePage = () => hold.future;
      }
      final pending = f.host.select(choice);
      await tester.pump();
      final c = f.host.controller;
      final request = c.currentRequest!;
      final progress = c.progress.value!;
      final workout = c.workout.value!;
      final receipt = f.port.producer.receiptFor(progress.snapshot, f.scope)!;
      expect(
        c.nutrition.status,
        byPhase ? ReviewStatus.ready : ReviewStatus.loading,
      );
      await tester.pump(const Duration(seconds: 6));
      expect(c.currentRequest, same(request));
      expect(c.progress.value, same(progress));
      expect(c.workout.value, same(workout));
      expect(receipt.isCurrent(), isTrue);
      expect(f.host.message, isNull);
      hold.complete();
      await pending;
      expect(c.nutrition.status, ReviewStatus.ready);
      expect(f.reads, 1);
      f.host.revoke();
      expect(c.selection, isNull);
      expect(receipt.isCurrent(), isFalse);
    });
  }

  test('stale phase explains where to refresh the phase list', () async {
    final f = AppFixture(0)..wrongVersion = true;
    addTearDown(f.host.dispose);
    await f.host.select(f.source.selection);
    expect(f.host.controller.selection, isNull);
    expect(f.host.message, contains('Tiến trình'));
    expect(f.host.message, contains('tải lại danh sách'));
  });

  test(
    'read-only Review rejects a calendar from another scope of the same owner',
    () async {
      final f = AppFixture(0)..includeCalendar = true;
      addTearDown(f.host.dispose);
      f.calendarScope = ProgressSessionScope(
        ownerId: f.owner,
        isCurrent: () => true,
      );
      await f.host.select(f.source.selection);
      expect(f.host.controller.selection, isNull);
      expect(f.days.dates, isEmpty);
      expect(f.host.message, isNotNull);
    },
  );

  for (final i in [3, 5]) {
    testWidgets(
      'R0${i + 1} dates missing measurements and reports ready photos',
      (tester) async {
        final f = AppFixture(i);
        addTearDown(f.host.dispose);
        await f.host.select(f.source.selection);
        await tester.pumpWidget(
          MaterialApp(
            home: ProgressReviewPage.connected(
              controller: f.host.controller,
              controls: const SizedBox.shrink(),
              onSelect: f.host.select,
            ),
          ),
        );
        await tester.scrollUntilVisible(find.text('Số đo và ảnh'), 300);
        await tester.drag(find.byType(ListView), const Offset(0, -900));
        await tester.pumpAndSettle();
        Finder missingOn(String date) => find.byWidgetPredicate(
          (widget) =>
              widget is Column &&
              widget.children.whereType<Text>().any((t) => t.data == date) &&
              widget.children.whereType<Text>().any(
                (t) => t.data == 'Chưa có số đo',
              ),
        );
        expect(missingOn('03/12/2026'), findsOneWidget);
        expect(missingOn('01/12/2026'), i == 5 ? findsOneWidget : findsNothing);
        expect(
          find.text(
            i == 3
                ? '1 ảnh sẵn sàng ngày 01/12/2026'
                : 'Chưa có ảnh sẵn sàng trong khoảng này.',
          ),
          findsOneWidget,
        );
        expect(find.byType(FilterChip), findsNothing);
        expect(find.text('So sánh hai mốc đã chọn'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('default app without M3 accepts a single day and a long range', (
    tester,
  ) async {
    final owner = AppFixture(0).owner;
    final auth = FakeAuthenticationGateway(
      session: AuthUserSession(userId: owner),
      onboardingComplete: true,
    );
    addTearDown(auth.dispose);
    final router = createAppRouter(
      initialLocation: AppRoutes.reviewPath,
      readAuth: () => AuthViewState(
        session: AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: owner,
        ),
      ),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            FakeOnboardingPersistenceGateway(),
          ),
        ],
        child: NouraApp(router: router),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.text('Chọn khoảng ngày');
    final host = ProviderScope.containerOf(
      tester.element(button),
      listen: false,
    ).read(reviewAppHostProvider)!;
    expect(host.gateway, isNull);
    Future<void> choose(DateTime end) async {
      if (button.evaluate().isEmpty) {
        await tester.tap(find.text('Đổi thời gian'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      final dialog = tester.element(find.byType(DateRangePickerDialog));
      Navigator.of(
        dialog,
      ).pop(DateTimeRange(start: DateTime(2026, 11, 1), end: end));
      await tester.pumpAndSettle();
    }

    await choose(DateTime(2026, 11, 1));
    final first = host.controller.currentRequest!;
    expect(first.selection.phase, isNull);
    expect(first.selection.selectedDays, 1);
    expect(host.controller.progress.status, ReviewStatus.unavailable);
    expect(find.textContaining('01/11/2026 · 1 ngày'), findsOneWidget);
    expect(find.textContaining('Tổng năng lượng'), findsNothing);
    await tester.ensureVisible(find.byTooltip('Tải lại tổng kết'));
    await tester.tap(find.byTooltip('Tải lại tổng kết'));
    await tester.pumpAndSettle();
    expect(host.controller.currentRequest, isNot(same(first)));
    await choose(DateTime(2026, 12, 2));
    expect(host.controller.selection!.selectedDays, 32);
    expect(host.controller.nutrition.status, ReviewStatus.unavailable);
    const limit = 'Để xem dinh dưỡng, hãy chọn tối đa 31 ngày.';
    await tester.ensureVisible(find.text(limit, skipOffstage: false));
    await tester.pumpAndSettle();
    expect(find.text(limit).hitTestable(), findsOneWidget);
    expect(find.textContaining('01/11/2026 · 1 ngày'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Phase details open Review with the exact phase and no second selection',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = AppFixture(0), seed = ReviewSeed(f);
      addTearDown(seed.dispose);
      addTearDown(f.host.dispose);
      final auth = FakeAuthenticationGateway(
        session: AuthUserSession(userId: f.owner),
        onboardingComplete: true,
      );
      addTearDown(auth.dispose);
      final router = createAppRouter(
        initialLocation: AppRoutes.progressPath,
        readAuth: () => AuthViewState(
          session: AuthSessionState(
            status: AuthStatus.signedInComplete,
            userId: f.owner,
          ),
        ),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            onboardingPersistenceGatewayProvider.overrideWithValue(
              FakeOnboardingPersistenceGateway(),
            ),
            progressHostSessionSourceProvider.overrideWithValue(seed),
            progressReadGatewayProvider.overrideWithValue(seed),
            reviewAppHostProvider.overrideWithValue(f.host),
          ],
          child: NouraApp(router: router),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byKey(const Key('progress-tab-phases')));
      await tap(find.text('Xem chi tiết'));
      expect(
        find.text('Bạn chưa có số đo trong giai đoạn này.'),
        findsOneWidget,
      );
      await tap(find.byKey(const Key('progress-phase-review')));
      final selected = f.host.controller.selection;
      expect(selected?.phase?.id, f.source.selection.phase!.id);
      expect(selected?.phase?.version, f.source.selection.phase!.version);
      expect(selected?.range.key, f.source.selection.range.key);
      expect(f.reads, 1);
      expect(find.byTooltip('Tải lại tổng kết'), findsOneWidget);
      expect(find.text('Hỏi về giai đoạn này'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'Progress → Review → C11 phase, independent domains and raw session lock',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f = AppFixture(0), seed = ReviewSeed(f);
      final auth = FakeAuthenticationGateway(
        session: AuthUserSession(userId: f.owner),
        onboardingComplete: true,
      );
      addTearDown(auth.dispose);
      final router = createAppRouter(
        initialLocation: AppRoutes.progressPath,
        readAuth: () => AuthViewState(
          session: AuthSessionState(
            status: AuthStatus.signedInComplete,
            userId: f.owner,
          ),
        ),
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            onboardingPersistenceGatewayProvider.overrideWithValue(
              FakeOnboardingPersistenceGateway(),
            ),
            progressHostSessionSourceProvider.overrideWithValue(seed),
            progressReadGatewayProvider.overrideWithValue(seed),
            reviewVerifiedReadProvider.overrideWithValue(f.read),
          ],
          child: NouraApp(router: router),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem tổng kết giai đoạn'));
      await tester.pumpAndSettle();
      expect(
        router.routeInformationProvider.value.uri.path,
        AppRoutes.reviewPath,
      );
      expect(find.textContaining('DỮ LIỆU MOCK'), findsNothing);
      expect(find.textContaining(f.owner), findsNothing);
      await tester.tap(find.text('Đợt tập tháng 12').last);
      await tester.pumpAndSettle();
      expect(f.reads, 1);
      expect(find.byTooltip('Tải lại tổng kết'), findsOneWidget);
      expect(
        find.textContaining('Không tải được dữ liệu đầy đủ'),
        findsWidgets,
      );
      await tester.scrollUntilVisible(
        find.textContaining('69,50 kg'),
        180,
        scrollable: find
            .descendant(
              of: find.byType(ListView).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('69,50 kg'), findsOneWidget);
      await tester.ensureVisible(find.widgetWithText(FilterChip, '03/12/2026'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, '03/12/2026'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(FilterChip, '01/12/2026'));
      await tester.tap(find.widgetWithText(FilterChip, '01/12/2026'));
      await tester.pumpAndSettle();
      final compare = find.text('So sánh hai mốc đã chọn');
      await tester.ensureVisible(compare);
      await tester.tap(compare);
      await tester.pumpAndSettle();
      expect(f.reads, 2);
      expect(
        find.textContaining('Hai ảnh đã chọn • 01/12/2026 và 03/12/2026'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      auth.emit(null);
      await tester.pumpAndSettle();
      expect(find.textContaining('69,50 kg'), findsNothing);
      expect(find.textContaining('Hai ảnh đã chọn'), findsNothing);
      expect(find.byTooltip('Tải lại tổng kết'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      seed.dispose();
    },
  );
  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1} uses C11 decoder, phase controller, projection and Review host',
      () async {
        final f = AppFixture(i);
        addTearDown(f.host.dispose);
        await f.host.select(f.source.selection);
        final c = f.host.controller;
        expect(f.host.message, isNull);
        final n = c.nutrition.value!,
            w = c.workout.value!,
            p = c.progress.value!;
        final expected = Map<String, dynamic>.from(fixtures()[i]['expected'])
          ..remove('late_A_callback');
        expected['photo_pair'] = [
          for (final id in expected['photo_pair']) uuid(id),
        ];
        expect({
          'selected_days': c.selection!.selectedDays,
          'nutrition_logged_days': n.loggedDays,
          'nutrition_totals': n.totals.toJson(),
          'nutrition_average_logged_days': n.averageDisplay,
          'adherence': n.adherence,
          'workout_sessions': w.sessionCount,
          'working_sets': w.workingSets,
          'external_volume_hundredths': w.externalVolumeHundredths,
          'range_PR': w.perExercise.isEmpty
              ? null
              : {
                  'load_hundredths':
                      w.perExercise.values.single.best.set.load?.hundredths,
                  'reps': w.perExercise.values.single.best.set.reps,
                },
          'weight_delta_hundredths': p.comparison?.weightDelta,
          'waist_delta_hundredths': p.comparison?.waistDelta,
          'photo_pair': p.photos.map((r) => r.id).toList(),
        }, expected);
        expect(f.reads, 1);
        expect(
          f.port.producer.receiptFor(p.snapshot, f.scope)!.observedAtUtc,
          c.progress.loadedAt,
        );
        expect(f.days.dates.length, c.selection!.selectedDays);
      },
    );
  }
  for (final error in ['version', 'owner', 'context']) {
    test('invalid phase read ($error) cannot label other domains', () async {
      final f = AppFixture(0);
      addTearDown(f.host.dispose);
      f.wrongVersion = error == 'version';
      f.malformed = error == 'owner';
      f.failContext = error == 'context';
      await f.host.select(f.source.selection);
      expect(f.host.controller.selection, isNull);
      expect(f.host.message, isNotNull);
      expect(f.days.dates, isEmpty);
    });
  }
  test(
    'late result cannot replace new receipt or revive after revoke',
    () async {
      final f = AppFixture(0);
      addTearDown(f.host.dispose);
      final hold = f.wait = Completer<void>();
      final lateRead = f.host.select(f.source.selection);
      await Future<void>.delayed(Duration.zero);
      f.wait = null;
      await f.host.select(f.source.selection);
      final p = f.host.controller.progress.value!;
      final receipt = f.port.producer.receiptFor(p.snapshot, f.scope)!;
      hold.complete();
      await lateRead;
      expect(f.host.controller.progress.value, same(p));
      expect(receipt.isCurrent(), isTrue);
      f.host.revoke();
      expect(f.host.controller.selection, isNull);
      expect(receipt.isCurrent(), isFalse);
      await f.host.select(f.source.selection);
      expect(f.reads, 2);
    },
  );
  test('custom range keeps M1/M2 after C11 rejects a foreign row', () async {
    final f = AppFixture(0)..malformed = true;
    addTearDown(f.host.dispose);
    await f.host.select(
      ReviewSelection(owner: f.owner, range: f.source.selection.range),
    );
    final c = f.host.controller;
    expect(c.progress.status, ReviewStatus.unavailable);
    expect(c.workout.status, ReviewStatus.ready);
    expect(c.nutrition.status, ReviewStatus.ready);
  });
  test(
    'day fingerprint binds count, saved values, row versions and empty date',
    () {
      const d = '2026-12-01';
      final row = {
        'user_id': 'A',
        'diary_date': d,
        'id': 'one',
        'updated_at': '2026-12-01T12:00:00Z',
        'calories_snapshot': '200.0000',
      };
      final a = nutritionDayRevision('A', d, 1, [row]);
      expect(
        nutritionDayRevision('A', d, 1, [
          {...row, 'calories_snapshot': '250.0000'},
        ]),
        isNot(a),
      );
      expect(
        nutritionDayRevision('A', d, 1, [
          {...row, 'updated_at': '2026-12-01T12:01:00Z'},
        ]),
        isNot(a),
      );
      expect(() => nutritionDayRevision('A', d, 0, [row]), throwsStateError);
      expect(() => nutritionDayRevision('B', d, 1, [row]), throwsStateError);
      expect(
        nutritionDayRevision('A', d, 0, []),
        isNot(nutritionDayRevision('A', '2026-12-02', 0, [])),
      );
    },
  );
}
