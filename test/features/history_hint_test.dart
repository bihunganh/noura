import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/history_hint.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/progress/domain/progress.dart';

String date(int i) => '2026-12-${i.toString().padLeft(2, '0')}';
ProgressDailyMetric metric(int i, int kg, {String owner = 'A'}) =>
    ProgressDailyMetric(
      id: 'm$i',
      ownerId: owner,
      date: ProgressDate.parse(date(i)),
      timezoneSnapshot: 'Asia/Ho_Chi_Minh',
      version: 1,
      weight: ProgressValue.parse('$kg'),
    );
WorkoutSession past(
  int i,
  int kg, {
  String owner = 'A',
  String basis = 'kg',
  String exercise = 'bench',
  WorkoutSide side = WorkoutSide.bilateral,
  WorkoutSetKind kind = WorkoutSetKind.working,
}) => WorkoutSession(
  id: 's$i',
  ownerId: owner,
  date: WorkoutDate.parse(date(i)),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: DateTime.utc(2026, 12, i),
  status: WorkoutStatus.completed,
  exercises: [
    WorkoutExercise(
      entryId: 'e',
      exerciseId: exercise,
      displayName: 'Bench',
      basisId: basis,
      side: side,
      mode: WorkoutLoadMode.externalTotal,
      sets: [
        WorkoutSet(
          id: 'x',
          kind: kind,
          performed: true,
          load: WorkoutLoad.parse('$kg'),
          reps: 8,
        ),
      ],
    ),
  ],
);
WorkoutSessionDraft draft(String kg) => WorkoutSessionDraft(
  id: 'new',
  date: WorkoutDate.parse(date(10)),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: DateTime.utc(2026, 12, 10),
  exercises: [
    WorkoutExerciseDraft(
      entryId: 'e',
      exerciseId: 'bench',
      displayName: 'Bench',
      basisId: 'kg',
      side: WorkoutSide.bilateral,
      mode: WorkoutLoadMode.externalTotal,
      sets: [
        WorkoutSetInput(
          id: 'x',
          kind: WorkoutSetKind.working,
          performed: true,
          loadText: kg,
          repsText: '8',
          mode: WorkoutLoadMode.externalTotal,
        ),
      ],
    ),
  ],
);
void main() {
  final weights = [metric(1, 72), metric(2, 70), metric(3, 68)];
  final loads = [past(1, 39), past(2, 41), past(3, 40)];
  test('recent five, including even count', () {
    expect(recentMedian({'1': 1, '4': 5, '2': 3, '3': 7}), 4);
    expect(
      recentMedian({'1': 1, '2': 2, '3': 3, '4': 4, '5': 5, '6': 6, '7': 7}),
      5,
    );
  });
  test('body normal, unusual, correction', () {
    expect(weightHint(metric(10, 71), weights), isNull);
    expect(weightHint(metric(10, 90), weights), contains('70.00'));
    expect(weightHint(metric(10, 70), weights), isNull);
  });
  test('no cross owner or later weight and no unchanged edit', () {
    expect(
      weightHint(metric(10, 90), [
        ...weights.take(2),
        metric(3, 68, owner: 'B'),
        metric(11, 70),
      ]),
      isNull,
    );
    expect(weightHint(metric(10, 90), [...weights, metric(10, 90)]), isNull);
  });
  test('normal, extra zero, correction, repeat', () {
    expect(loadHint('A', draft('45'), loads), isNull);
    for (var i = 0; i < 2; i++) {
      expect(loadHint('A', draft('400'), loads), contains('40.00'));
    }
    expect(loadHint('A', draft('40'), loads), isNull);
  });
  test('skip other owner, side, exercise, basis, warmup, today and later', () {
    expect(
      loadHint('A', draft('400'), [
        ...loads.take(2),
        past(3, 40, owner: 'B'),
        past(4, 40, side: WorkoutSide.left),
        past(5, 40, basis: 'other'),
        past(6, 40, exercise: 'other'),
        past(7, 40, kind: WorkoutSetKind.warmup),
        past(10, 40),
        past(11, 40),
      ]),
      isNull,
    );
  });
  test('equal threshold, malformed and hard limit unchanged', () {
    expect(loadHint('A', draft('60'), loads), isNotNull);
    expect(loadHint('A', draft('20'), loads), isNotNull);
    expect(loadHint('A', draft('invalid'), loads), isNull);
    expect(() => WorkoutLoad.parse('4000'), throwsFormatException);
  });
}
