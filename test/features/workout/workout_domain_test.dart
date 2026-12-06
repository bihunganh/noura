import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';

WorkoutSet row(
  String id,
  String? kg,
  int reps, {
  WorkoutSetKind kind = WorkoutSetKind.working,
  bool performed = true,
}) => WorkoutSet(
  id: id,
  kind: kind,
  performed: performed,
  reps: reps,
  load: kg == null ? null : WorkoutLoad.parse(kg),
);

WorkoutExercise exercise(
  String id,
  List<WorkoutSet> sets, {
  String? entryId,
  String basis = 'basis',
  WorkoutSide side = WorkoutSide.bilateral,
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
  String name = 'Cùng tên',
}) => WorkoutExercise(
  entryId: entryId ?? id,
  exerciseId: id,
  displayName: name,
  basisId: basis,
  side: side,
  mode: mode,
  sets: sets,
);

WorkoutSession session(
  List<WorkoutExercise> exercises, {
  String id = 'session',
  String owner = 'A',
  String date = '2026-12-02',
  WorkoutStatus status = WorkoutStatus.completed,
  String time = '2026-12-02T10:00:00Z',
}) => WorkoutSession(
  id: id,
  ownerId: owner,
  date: WorkoutDate.parse(date),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: DateTime.parse(time),
  status: status,
  exercises: exercises,
);

WorkoutSession fixture({
  String? editId,
  int? editedReps,
  String? deleteId,
  String? warmupId,
  String name = 'Cùng tên',
}) {
  final json =
      jsonDecode(
            File(
              'docs/m2/handoff/workout-fixtures.proposed.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final sets = (json['session']['sets'] as List).cast<Map<String, dynamic>>();
  return session([
    for (final id in ['ex-a', 'ex-b'])
      exercise(id, [
        for (final s in sets.where(
          (s) => s['exercise_id'] == id && s['set_id'] != deleteId,
        ))
          row(
            s['set_id'] as String,
            s['load_kg'] as String,
            s['set_id'] == editId ? editedReps! : s['reps'] as int,
            kind: s['kind'] == 'warmup' || s['set_id'] == warmupId
                ? WorkoutSetKind.warmup
                : WorkoutSetKind.working,
          ),
      ], name: name),
  ]);
}

WorkoutSummary sum(
  Iterable<WorkoutSession> sessions, {
  String owner = 'A',
  WorkoutDate? from,
  WorkoutDate? to,
  String? sessionId,
}) => WorkoutSummary.calculate(
  ownerId: owner,
  sessions: sessions,
  from: from,
  to: to,
  sessionId: sessionId,
);

void main() {
  group('Exact input and reject boundaries', () {
    test(
      'comma, point and exact product; 0.25 is a UI step, not input quantization',
      () {
        expect(WorkoutLoad.parse('12,35').decimal, '12.35');
        expect(WorkoutLoad.parse(' 0.01 ').hundredths, 1);
        expect(WorkoutLoad.parse('1000').decimal, '1000.00');
        expect(
          sum([
            session([
              exercise('e', [row('s', '12.35', 3)]),
            ]),
          ]).externalVolumeDecimal,
          '37.05',
        );
        expect(parseWorkoutReps('1000'), 1000);
      },
    );
    for (final bad in [
      '',
      '0',
      '-1',
      '1000.01',
      '12.345',
      '1e2',
      'NaN',
      'Infinity',
      '1,000.00',
      '1 000',
      '.5',
    ]) {
      test(
        'reject load "$bad" without rounding',
        () => expect(() => WorkoutLoad.parse(bad), throwsFormatException),
      );
    }
    for (final bad in ['', '0', '-1', '8.5', '1001', '1e2', 'NaN']) {
      test(
        'reject reps "$bad"',
        () => expect(() => parseWorkoutReps(bad), throwsFormatException),
      );
    }
    test('mode/load mismatch, missing identity and duplicate set rejected', () {
      expect(
        () =>
            exercise('bw', [row('s', '1', 5)], mode: WorkoutLoadMode.repsOnly),
        throwsFormatException,
      );
      expect(
        () => exercise('load', [row('s', null, 5)]),
        throwsFormatException,
      );
      expect(() => exercise('', []), throwsFormatException);
      expect(
        () => session([
          exercise('a', [row('s', '1', 1)]),
          exercise('b', [row('s', '1', 1)]),
        ]),
        throwsFormatException,
      );
    });
  });

  group('AC-W1/W2/W3 synthetic expected values', () {
    test('approved two-exercise JSON fixture', () {
      final result = sum([fixture()]);
      expect(result.workingSets, 5);
      expect(result.exerciseCount, 2);
      expect(result.externalVolumeDecimal, '2265.00');
      final a = result.perExercise.entries
          .firstWhere((e) => e.key.exerciseId == 'ex-a')
          .value;
      expect(a.externalVolumeHundredths, 186500);
      expect(a.best.set.load!.decimal, '85.00');
      expect(a.best.set.reps, 5);
      expect(a.bestRepsByLoadHundredths[8000], 10);
    });
    test('edit, delete, warmup conversion and warmup deletion recompute', () {
      expect(
        sum([fixture(editId: 'a-3', editedReps: 6)]).externalVolumeDecimal,
        '2350.00',
      );
      final deleted = sum([fixture(deleteId: 'a-3')]);
      expect(deleted.externalVolumeDecimal, '1840.00');
      expect(deleted.workingSets, 4);
      final pr = deleted.perExercise.entries
          .firstWhere((e) => e.key.exerciseId == 'ex-a')
          .value
          .best;
      expect(pr.set.load!.decimal, '80.00');
      expect(pr.set.reps, 10);
      expect(sum([fixture(warmupId: 'a-2')]).externalVolumeDecimal, '1465.00');
      expect(
        sum([fixture(deleteId: 'a-warm')]).externalVolumeDecimal,
        '2265.00',
      );
    });
    test('bodyweight count, distinct reps PR and volume coverage', () {
      final bw = exercise('bw', [
        row('bw1', null, 12),
        row('bw2', null, 10),
      ], mode: WorkoutLoadMode.repsOnly);
      final result = sum([
        session([...fixture().exercises, bw]),
      ]);
      expect(result.workingSets, 7);
      expect(result.loadedWorkingSets, 5);
      expect(result.repsOnlyWorkingSets, 2);
      expect(result.externalVolumeDecimal, '2265.00');
      final b = result.perExercise[bw.key]!;
      expect(b.best.set.reps, 12);
      expect(b.externalVolumeHundredths, isNull);
      expect(
        sum([
          session([bw]),
        ]).externalVolumeDecimal,
        isNull,
      );
    });
    test('rename, same name different ID, basis and side stay distinct', () {
      expect(sum([fixture(name: 'Tên mới')]).externalVolumeDecimal, '2265.00');
      final result = sum([
        session([
          exercise('a', [row('1', '20', 5)], side: WorkoutSide.left),
          exercise(
            'a',
            [row('2', '30', 5)],
            entryId: 'right',
            side: WorkoutSide.right,
          ),
          exercise(
            'a',
            [row('3', '40', 5)],
            entryId: 'machine',
            basis: 'machine',
          ),
          exercise('b', [row('4', '50', 5)]),
        ]),
      ]);
      expect(result.perExercise.length, 4);
      expect(result.workingSets, 4);
      expect(result.externalVolumeDecimal, '700.00');
    });
    test(
      'draft and unperformed excluded; warmup-only completed has no working PR',
      () {
        final draft = session(
          [
            exercise('e', [row('s', '1000', 50)]),
          ],
          id: 'draft',
          status: WorkoutStatus.draft,
        );
        final candidate = session([
          ...fixture().exercises,
          exercise('e', [row('future', '1000', 50, performed: false)]),
        ]);
        expect(sum([draft, candidate]).externalVolumeDecimal, '2265.00');
        expect(sum([draft, candidate]).sessionCount, 1);
        final warm = session([
          exercise('e', [row('s', '20', 10, kind: WorkoutSetKind.warmup)]),
        ]);
        expect(sum([warm]).sessionCount, 1);
        expect(sum([warm]).workingSets, 0);
        expect(sum([warm]).exerciseCount, 1);
        expect(sum([warm]).externalVolumeDecimal, isNull);
        expect(() => session([]), throwsFormatException);
        expect(
          () => session([
            exercise('e', [row('s', '20', 10, performed: false)]),
          ]),
          throwsFormatException,
        );
        expect(
          session([], status: WorkoutStatus.draft).status,
          WorkoutStatus.draft,
        );
      },
    );
    test(
      'owner, session and inclusive date scope; filtering never resets all-time PR',
      () {
        final all = [
          fixture(),
          session(
            [
              exercise('ex-a', [row('s2', '90', 2)]),
            ],
            id: 'day3',
            date: '2026-12-03',
          ),
          session(
            [
              exercise('ex-a', [row('s1', '100', 1)]),
            ],
            id: 'day1',
            date: '2026-12-01',
          ),
          session(
            [
              exercise('ex-a', [row('b', '100', 10)]),
            ],
            id: 'B',
            owner: 'B',
          ),
        ];
        final range = sum(
          all,
          from: WorkoutDate.parse('2026-12-02'),
          to: WorkoutDate.parse('2026-12-03'),
        );
        expect(range.externalVolumeDecimal, '2445.00');
        expect(range.workingSets, 6);
        expect(range.perExercise.values.first.best.set.load!.decimal, '90.00');
        expect(
          sum(all).perExercise.values.first.best.set.load!.decimal,
          '100.00',
        );
        expect(sum(all).externalVolumeDecimal, '2545.00');
        expect(sum(all, owner: 'B').externalVolumeDecimal, '1000.00');
        expect(sum(all, sessionId: 'session').externalVolumeDecimal, '2265.00');
        expect(sum(all, owner: 'C').perExercise, isEmpty);
        expect(() => sum([fixture(), fixture()]), throwsFormatException);
        expect(
          () => sum(
            all,
            from: WorkoutDate.parse('2026-12-03'),
            to: WorkoutDate.parse('2026-12-02'),
          ),
          throwsFormatException,
        );
      },
    );
    test(
      'PR ties deterministic across ordering: reps, day, createdAt, set ID',
      () {
        final candidates = [
          session(
            [
              exercise('e', [row('z', '85', 5)]),
            ],
            id: 'later',
            date: '2026-12-03',
          ),
          session(
            [
              exercise('e', [row('z', '85', 6)]),
            ],
            id: 'best-reps',
            date: '2026-12-04',
          ),
          session(
            [
              exercise('e', [row('z', '85', 6)]),
            ],
            id: 'late-time',
            time: '2026-12-02T11:00:00Z',
          ),
          session([
            exercise('e', [row('z', '85', 6), row('a', '85', 6)]),
          ], id: 'winner'),
        ];
        for (final list in [candidates, candidates.reversed]) {
          final best = sum(list).perExercise.values.single.best;
          expect(best.session.id, 'winner');
          expect(best.set.id, 'a');
        }
      },
    );
    test('collections immutable after construction', () {
      final rows = [row('s', '10', 10)];
      final ex = exercise('e', rows);
      rows.clear();
      expect(ex.sets.length, 1);
      expect(() => ex.sets.clear(), throwsUnsupportedError);
      expect(
        () => sum([
          session([ex]),
        ]).perExercise.clear(),
        throwsUnsupportedError,
      );
    });
  });

  group('Warning and hard caps', () {
    Set<String> codes(WorkoutSession s) =>
        s.warnings.map((e) => e.code).toSet();
    test(
      'load/reps strict thresholds; includes unperformed/warmup input warnings',
      () {
        expect(
          codes(
            session([
              exercise('e', [row('s', '300', 30)]),
            ]),
          ),
          isEmpty,
        );
        expect(
          codes(
            session([
              exercise('e', [row('s', '300.01', 31)]),
            ]),
          ),
          containsAll(['load_high', 'reps_high']),
        );
        expect(
          codes(
            session([
              exercise('e', [row('s', '301', 31, performed: false)]),
            ], status: WorkoutStatus.draft),
          ),
          containsAll(['load_high', 'reps_high']),
        );
      },
    );
    test(
      'per-exercise warning groups split entries; sides do not bypass cap',
      () {
        final sets = List.generate(10, (i) => row('s$i', '1', 1));
        expect(codes(session([exercise('e', sets)])), isEmpty);
        expect(
          codes(
            session([
              exercise('e', sets),
              exercise(
                'e',
                [row('extra', '1', 1)],
                entryId: 'right',
                side: WorkoutSide.right,
              ),
            ]),
          ),
          contains('exercise_sets_high'),
        );
        expect(
          () => session([
            exercise('e', List.generate(100, (i) => row('a$i', '1', 1))),
            exercise('e', [row('extra', '1', 1)], entryId: 'another'),
          ]),
          throwsFormatException,
        );
      },
    );
    test('session set count 40 vs 41, volume 50000 vs 50000.01', () {
      final a = exercise('a', List.generate(40, (i) => row('s$i', '1', 1)));
      expect(codes(session([a])), isNot(contains('session_sets_high')));
      expect(
        codes(
          session([
            a,
            exercise('b', [row('last', '1', 1)]),
          ]),
        ),
        contains('session_sets_high'),
      );
      expect(
        codes(
          session([
            exercise('a', [row('s', '1000', 50)]),
          ]),
        ),
        isNot(contains('volume_high')),
      );
      expect(
        codes(
          session([
            exercise('a', [row('s', '1000', 50), row('t', '0.01', 1)]),
          ]),
        ),
        contains('volume_high'),
      );
    });
    test('session 500 sets and 50 entries are inclusive hard limits', () {
      final five = List.generate(
        5,
        (e) => exercise('e$e', List.generate(100, (i) => row('$e-$i', '1', 1))),
      );
      expect(session(five).exercises.length, 5);
      expect(
        () => session([
          ...five,
          exercise('extra', [row('over', '1', 1)]),
        ]),
        throwsFormatException,
      );
      expect(
        session(
          List.generate(50, (e) => exercise('e$e', [row('s$e', '1', 1)])),
        ).exercises.length,
        50,
      );
      expect(
        () => session(
          List.generate(51, (e) => exercise('e$e', [row('s$e', '1', 1)])),
        ),
        throwsFormatException,
      );
    });
  });

  group('Calendar policy independent of execution machine timezone', () {
    test('inclusive 365-day window, retained date and leap day', () {
      final today = WorkoutDate.parse('2026-12-02');
      expect(WorkoutDate.parse('2025-12-02').allowsWrite(today: today), isTrue);
      expect(
        WorkoutDate.parse('2025-12-01').allowsWrite(today: today),
        isFalse,
      );
      expect(today.allowsWrite(today: today), isTrue);
      expect(
        WorkoutDate.parse('2026-12-03').allowsWrite(today: today),
        isFalse,
      );
      final retained = WorkoutDate.parse('2020-02-29');
      expect(
        retained.allowsWrite(today: today, retainedDate: retained),
        isTrue,
      );
      expect(
        WorkoutDate.parse(
          '2020-03-01',
        ).allowsWrite(today: today, retainedDate: retained),
        isFalse,
      );
      expect(() => WorkoutDate.parse('2026-02-29'), throwsFormatException);
      expect(
        () => WorkoutDate.parse('2026-12-02T00:00:00Z'),
        throwsFormatException,
      );
    });
  });
}
