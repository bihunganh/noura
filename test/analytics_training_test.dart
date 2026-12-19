import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_guide_data.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:noura/features/workout/planner/analytics.dart';
import 'package:noura/features/workout/planner/book.dart';

final _guide = workoutGuides['noura-ex-bench-barbell-v1']!;
final _start = DateTime.utc(2026, 12, 1), _end = DateTime.utc(2026, 12, 31);

class _Book extends PlanBook {
  _Book()
    : super(
        'A',
        clock: DateTime(2026, 12, 16),
        catalog: [
          WorkoutCatalogOption(
            exerciseId: _guide.id,
            displayName: _guide.name,
            catalogVersion: _guide.version,
            basisId: _guide.basis,
            basisLabel: _guide.loadLabel,
            mode: WorkoutLoadMode.externalTotal,
            allowedSides: {WorkoutSide.bilateral},
          ),
        ],
      ) {
    ready = true;
  }
  @override
  Future<void> preferences(Map<String, dynamic> value) async {
    settings = {...settings, ...value};
    notifyListeners();
  }
}

WorkoutSession _row(
  int day, {
  String owner = 'A',
  String? basis,
  int reps = 8,
  String weight = '60',
}) {
  final id = 'session-$day-$owner';
  return WorkoutSession(
    id: id,
    title: 'Push $day',
    ownerId: owner,
    date: WorkoutDate.parse('2026-12-${day.toString().padLeft(2, '0')}'),
    timezoneIana: 'Asia/Ho_Chi_Minh',
    createdAt: DateTime.utc(2026, 12, day),
    status: WorkoutStatus.completed,
    exercises: [
      WorkoutExercise(
        entryId: 'entry',
        exerciseId: _guide.id,
        displayName: _guide.name,
        basisId: basis ?? _guide.basis,
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
        sets: [
          WorkoutSet(
            id: 'warm',
            kind: WorkoutSetKind.warmup,
            performed: true,
            reps: 15,
            load: WorkoutLoad.parse('20'),
          ),
          WorkoutSet(
            id: 'skip',
            kind: WorkoutSetKind.working,
            performed: false,
            reps: 16,
            load: WorkoutLoad.parse('99'),
          ),
          WorkoutSet(
            id: 'work',
            kind: WorkoutSetKind.working,
            performed: true,
            reps: reps,
            load: WorkoutLoad.parse(weight),
          ),
        ],
      ),
    ],
  );
}

void main() {
  test(
    'scope, ownership, check-only, streaks and known timers remain distinct from measured work',
    () {
      final b = _Book();
      final first = _row(14);
      b.live(first.id)['seconds'] = 121;
      b.calendar = {
        'overrides': {
          for (final day in [14, 15, 16])
            'weekly@2026-12-$day': {
              'day': '2026-12-$day',
              'minute': 960,
              'group': 'weekly',
              'templateId': 's',
              'title': 'test',
              if (day == 14) 'sessionId': first.id,
              if (day == 15) 'done': true,
            },
        },
      };
      final stats = TrainingStats(
        b,
        [first, _row(14, owner: 'B'), _row(13), _row(21)],
        DateTime(2026, 12, 14),
        _end,
      );
      expect((stats.planned, stats.done, stats.checked), (3, 2, 1));
      expect((stats.dayRun, stats.weekRun), (2, 2));
      expect((stats.timed, stats.seconds), (1, 121));
      expect(stats.summary.sessionCount, 2);
      expect(stats.summary.workingSets, 2);
      expect(stats.performed, 4);
      expect(stats.summary.externalVolumeDecimal, '960.00');
      expect(stats.muscles, {'Ngực': 2});
      expect(stats.weeks[DateTime.utc(2026, 12, 14)], {'Ngực': 1});
    },
  );
  test(
    'same-weight histories are exact and PR comparisons require the same equipment',
    () {
      final b = _Book();
      final stats = TrainingStats(
        b,
        [_row(14), _row(16, reps: 10), _row(17, weight: '60.01')],
        _start,
        _end,
      );
      final byLoad = sessionBests(
        stats.summary.perExercise.values.single,
        atLoad: 6000,
      );
      expect(byLoad.map((p) => p.set.reps), [10, 8]);
      expect(
        stats.improvedOver(
          WorkoutSummary.calculate(ownerId: 'A', sessions: [_row(1)]),
        ),
        1,
      );
      expect(
        stats.improvedOver(
          WorkoutSummary.calculate(
            ownerId: 'A',
            sessions: [_row(1, basis: 'other')],
          ),
        ),
        0,
      );
    },
  );
  testWidgets(
    'narrow display large text, six-session cap and adjustable weekly goals',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final b = _Book();
      await tester.pumpWidget(
        MaterialApp(
          theme: NouraTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(14),
              child: TrainingAnalytics(
                book: b,
                sessions: [for (int i = 1; i <= 10; i++) _row(i)],
                previous: null,
                start: _start,
                end: _end,
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Thành tích từng bài'));
      expect(find.text('Push 10'), findsOneWidget);
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .where((bar) => bar.minHeight == 12);
      expect(bars.map((bar) => bar.color).toSet(), {
        const Color(0xFF1648D8),
        const Color(0xFFC34A00),
      });
      expect(bars.length, 12);
      expect(find.text('Push 4'), findsNothing);
      await tap(find.byTooltip('Buổi cũ hơn'));
      expect(find.text('Push 4'), findsOneWidget);
      await tap(find.text('Hiệp theo nhóm cơ'));
      await tap(find.byKey(const Key('analytics-goal-Ngực')));
      await tap(find.text('8 hiệp'));
      expect(b.settings['goals'], {'Ngực': 8});
      expect(tester.takeException(), isNull);
    },
  );
}
