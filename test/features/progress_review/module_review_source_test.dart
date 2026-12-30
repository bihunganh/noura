import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

void main() {
  ModuleReviewSource adapter(FixtureModulePorts ports) =>
      ModuleReviewSource(ports: ports, maxNutritionDays: 31);

  test(
    'module lease rejects a different request even for identical selection',
    () {
      final r = ReviewRequest(mock(0).selection);
      final lease = ReviewModuleLease(
        request: r,
        owner: 'A',
        isCurrent: () => true,
      );
      lease.requireCurrent(r);
      expect(
        () => lease.requireCurrent(ReviewRequest(r.selection)),
        throwsStateError,
      );
    },
  );

  for (var i = 0; i < 6; i++) {
    test(
      'module adapters R0${i + 1}: all v00 expected fields unchanged',
      () async {
        final ports = FixtureModulePorts(i);
        final c = ReviewController(adapter(ports));
        addTearDown(c.dispose);
        await c.select(mock(i).selection);
        final n = c.nutrition.value!,
            w = c.workout.value!,
            p = c.progress.value!;
        expect(
          c.nutrition.status,
          i == 1 || i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
        );
        expect(
          c.workout.status,
          i == 2 || i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
        );
        expect(
          c.progress.status,
          i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
        );
        final actual = {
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
          'photo_pair': p.photos.map((v) => v.id).toList(),
        };
        final expected = Map<String, dynamic>.from(
          fixtures()[ports.index]['expected'] as Map,
        )..remove('late_A_callback');
        expect(actual, expected);
      },
    );
  }

  test(
    'M1 reuses day pagination; checks all days and retains per-day revisions',
    () async {
      final ports = FixtureModulePorts(0), raw = FixtureModulePorts(0).i;
      final rows = ports.i['nutrition'] as List;
      rows.add(<String, dynamic>{
        ...((raw['nutrition'] as List).first as Map),
        'id': 'n-extra',
      });
      ports.dayCapture = (date, d) => changeDay(
        d,
        loadedAt: date.endsWith('01')
            ? ports.now.subtract(const Duration(days: 1))
            : ports.now,
      );
      final r = ReviewRequest(mock(0).selection);
      final read = await adapter(ports).nutrition(r);
      expect(ports.dates, ['2026-12-01', '2026-12-02', '2026-12-03']);
      expect(ports.days['2026-12-01']!.calls, 2);
      expect(
        ReviewNutrition.calculate(r, read).totals.toJson()['kcal'],
        '4000.0000',
      );
      expect(read.rowCount, 3);
      expect(read.loadedAt, ports.now.subtract(const Duration(days: 1)));
      expect(jsonDecode(read.revision.substring('m1-day-vector:'.length)), {
        '2026-12-01': 'day-2026-12-01',
        '2026-12-02': 'day-2026-12-02',
        '2026-12-03': 'day-2026-12-03',
      });
    },
  );

  for (final fault in [
    'count',
    'revision',
    'incomplete',
    'duplicate',
    'duplicateAcrossDays',
    'foreign',
    'date',
    'numeric',
    'dayRevoked',
    'sessionReplaced',
    'priorDayRevoked',
  ]) {
    test('M1 fails closed: $fault', () async {
      final ports = FixtureModulePorts(0);
      if (fault == 'count' || fault == 'revision') {
        ports.dayCapture = (_, d) => changeDay(
          d,
          count: fault == 'count' ? d.expectedRows + 1 : null,
          revision: fault == 'revision' ? '' : null,
        );
      }
      if (fault == 'incomplete') {
        ports.dayFactory = (_, rows) => FixtureDaySource(rows, complete: false);
      }
      if (fault == 'duplicate') {
        final rows = ports.i['nutrition'] as List;
        rows.add(<String, dynamic>{...rows.first as Map});
      }
      if (fault == 'duplicateAcrossDays') {
        final rows = ports.i['nutrition'] as List;
        rows.last['id'] = rows.first['id'];
      }
      if (fault == 'foreign') {
        (ports.i['nutrition'] as List).first['owner'] = 'B';
      }
      if (fault == 'date') {
        ports.dayFactory = (_, rows) => FixtureDaySource([
          for (final row in rows) {...row, 'diary_date': '2026-11-30'},
        ]);
      }
      if (fault == 'numeric') {
        ports.dayFactory = (_, rows) => FixtureDaySource([
          for (final row in rows) {...row, 'calories_snapshot': 1.1},
        ]);
      }
      if (fault == 'dayRevoked' || fault == 'sessionReplaced') {
        ports.dayFactory = (_, rows) =>
            FixtureDaySource(rows)
              ..beforePage = () async {
                if (fault == 'dayRevoked') {
                  ports.dayCurrent = false;
                } else {
                  ports.session = NutritionDiarySession('A');
                }
              };
      }
      if (fault == 'priorDayRevoked') {
        var firstCurrent = true;
        ports.dayCapture = (date, d) {
          if (date.endsWith('03')) firstCurrent = false;
          return date.endsWith('01')
              ? changeDay(d, current: () => firstCurrent)
              : d;
        };
      }
      final c = ReviewController(adapter(ports));
      addTearDown(c.dispose);
      await c.select(mock(0).selection);
      expect(c.nutrition.status, ReviewStatus.unavailable);
      expect(c.nutrition.value, isNull);
      expect(c.workout.status, ReviewStatus.ready);
    });
  }

  test('M1 timeout stops late pagination and emits no partial value', () async {
    final ports = FixtureModulePorts(0), gate = Completer<void>();
    ports.dayFactory = (_, rows) =>
        FixtureDaySource(rows)..beforePage = () => gate.future;
    final source = ModuleReviewSource(
      ports: ports,
      maxNutritionDays: 31,
      nutritionDayTimeout: const Duration(milliseconds: 20),
    );
    final pending = source.nutrition(ReviewRequest(mock(0).selection));
    await expectLater(pending, throwsA(isA<TimeoutException>()));
    gate.complete();
    await Future<void>.delayed(Duration.zero);
    expect(ports.dates, ['2026-12-01']);
    expect(ports.days.values.single.calls, 1);
  });

  test(
    'M1 explicit transport budget rejects without opening day sources',
    () async {
      final ports = FixtureModulePorts(0);
      final source = ModuleReviewSource(ports: ports, maxNutritionDays: 2);
      await expectLater(
        source.nutrition(ReviewRequest(mock(0).selection)),
        throwsStateError,
      );
      expect(ports.dates, isEmpty);
    },
  );

  Future<FixtureHistoryGateway> twoSessions() async {
    final original = (await mock(
      0,
    ).workout(ReviewRequest(mock(0).selection))).value.single;
    return FixtureHistoryGateway([
      WorkoutSession(
        id: 's-later',
        ownerId: original.ownerId,
        date: WorkoutDate.parse('2026-12-03'),
        timezoneIana: original.timezoneIana,
        createdAt: original.createdAt,
        status: original.status,
        exercises: original.exercises,
      ),
      original,
    ]);
  }

  test(
    'M2 reuses existing history reader across pages and preserves snapshot ID',
    () async {
      final ports = FixtureModulePorts(0)..history = await twoSessions();
      final r = ReviewRequest(mock(0).selection);
      final read = await adapter(ports).workout(r);
      expect(read.revision, 'fixture-workout-snapshot');
      expect(read.rowCount, 2);
      expect(ports.history!.calls, 2);
      expect(reviewWorkout(r, read).externalVolumeHundredths, 20000);
    },
  );

  for (final fault in [
    'count',
    'revision',
    'earlyEnd',
    'duplicate',
    'scope',
    'owner',
    'cursor',
    'revoked',
  ]) {
    test('M2 rejects inconsistent pagination: $fault', () async {
      final ports = FixtureModulePorts(0)..history = await twoSessions();
      final history = ports.history!;
      history.alter = (page) {
        if (fault == 'earlyEnd') return changeHistory(page, finish: true);
        if (fault == 'cursor') return changeHistory(page, next: '1');
        if (page.requestCursor == null) return page;
        return switch (fault) {
          'count' => changeHistory(page, count: 3),
          'revision' => changeHistory(page, revision: 'changed-snapshot'),
          'duplicate' => changeHistory(page, rows: [history.rows.first]),
          'scope' => changeHistory(page, scope: 'wrong'),
          'owner' => changeHistory(page, owner: 'B'),
          _ => (() {
            ports.workoutCurrent = false;
            return page;
          })(),
        };
      };
      await expectLater(
        adapter(ports).workout(ReviewRequest(mock(0).selection)),
        throwsStateError,
      );
    });
  }

  for (final fault in [
    'owner',
    'revision',
    'phase',
    'range',
    'comparison',
    'metric',
    'photo',
    'privateField',
    'atomic',
    'revoked',
    'incomplete',
  ]) {
    test(
      'M3 validates exact public projection and current snapshot: $fault',
      () async {
        final ports = FixtureModulePorts(0);
        if (fault == 'incomplete') ports.progressComplete = false;
        ports.projectionTransform = (wire) {
          switch (fault) {
            case 'owner':
              wire['owner_id'] = 'B';
            case 'revision':
              wire['revision'] = 'old';
            case 'phase':
              (wire['selection'] as Map)['phase_version'] = 2;
            case 'range':
              (wire['selection'] as Map)['to'] = '2026-12-04';
            case 'comparison':
              (wire['comparison'] as Map)['weight_delta_hundredths_kg'] = 123;
            case 'metric':
              ((wire['metrics'] as List).first as Map)['version'] = 99;
            case 'photo':
              ((wire['photo_pair'] as List).first as Map)['id'] = 'other-photo';
            case 'privateField':
              wire['raw_storage_url'] = 'https://invalid.example/private';
            case 'atomic':
              wire['atomic_with_other_domains'] = true;
            case 'revoked':
              ports.progressCurrent = false;
          }
          return wire;
        };
        await expectLater(
          adapter(ports).progress(ReviewRequest(mock(0).selection)),
          throwsStateError,
        );
      },
    );
  }

  test(
    'all adapters reject wrong owner or revoked same-owner epoch before reads',
    () async {
      for (final index in [0, 5]) {
        final ports = FixtureModulePorts(index)..current = index == 5;
        final c = ReviewController(adapter(ports));
        await c.select(mock(0).selection);
        expect(c.nutrition.status, ReviewStatus.unavailable);
        expect(c.workout.status, ReviewStatus.unavailable);
        expect(c.progress.status, ReviewStatus.unavailable);
        expect(ports.dates, isEmpty);
        expect(ports.history, isNull);
        c.dispose();
      }
    },
  );

  test(
    'module epoch replacement while pending rejects captured old reads',
    () async {
      final ports = FixtureModulePorts(0), gate = Completer<void>();
      ports.dayFactory = (_, rows) =>
          FixtureDaySource(rows)..beforePage = () => gate.future;
      ports.history = await twoSessions();
      ports.history!.beforePage = () => gate.future;
      ports.beforeProgress = () => gate.future;
      final r = ReviewRequest(mock(0).selection), source = adapter(ports);
      final reads = [
        source.nutrition(r),
        source.workout(r),
        source.progress(r),
      ];
      final assertions = [
        for (final read in reads)
          expectLater(
            read,
            throwsA(anyOf(isA<StateError>(), isA<NutritionDiaryReadFailure>())),
          ),
      ];
      await Future<void>.delayed(Duration.zero);
      ports.epoch =
          Object(); // A→A replacement, not just a different owner string.
      gate.complete();
      await Future.wait(assertions);
      expect(ports.dates.length, 1);
      expect(ports.history!.calls, 1);
    },
  );

  testWidgets('module seam renders v03 screen and isolates failed M1 day', (
    tester,
  ) async {
    final ports = FixtureModulePorts(0);
    ports.dayCapture = (_, d) => changeDay(d, count: 999);
    final c = ReviewController(adapter(ports));
    addTearDown(c.dispose);
    await c.select(mock(0).selection);
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage(controller: c, choices: const {}),
      ),
    );
    expect(
      find.text('Không tải được dữ liệu đầy đủ; thử lại lựa chọn'),
      findsOneWidget,
    );
    expect(find.text('Tổng kcal: 0.00'), findsNothing);
    expect(find.text('Buổi đã ghi hoàn tất: 1'), findsOneWidget);
    expect(find.text('-0.50 kg'), findsOneWidget);
  });
}
