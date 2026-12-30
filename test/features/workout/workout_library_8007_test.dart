import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_guide_data.dart';
import 'package:noura/features/workout/application/workout_library.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';

import 'workout_domain_test.dart' as fixtures;

List<WorkoutCatalogOption> catalogFixture() {
  final source = jsonDecode(
    File('data/workout_m6/workout_70.json').readAsStringSync(),
  );
  WorkoutCatalogOption option(dynamic row) {
    final basis = source['bases'][row['basis']];
    return WorkoutCatalogOption(
      exerciseId: row['exercise_id'],
      displayName: row['display_name'],
      catalogVersion: row['catalog_version'],
      basisId: basis['basis_id'],
      basisLabel: basis['basis_label'],
      mode: WorkoutLoadMode.values.byName(basis['load_mode']),
      allowedSides: {
        for (final side in basis['allowed_sides'])
          WorkoutSide.values.byName(side),
      },
    );
  }

  return [for (final row in source['items']) option(row)];
}

void main() {
  final options = catalogFixture();
  WorkoutCatalogOption byId(String key) =>
      options.singleWhere((o) => o.exerciseId == 'noura-ex-$key-v1');

  test(
    '70 distinct library guides match metadata and search across two languages',
    () {
      expect(options.length, 70);
      expect(workoutGuides.length, 70);
      final counts = <String, int>{};
      for (final o in options) {
        final guide = WorkoutLibrary.describe(o)!;
        counts.update(guide.muscle, (v) => v + 1, ifAbsent: () => 1);
        expect(WorkoutLibrary.matches(o, guide.english), isTrue);
        expect(WorkoutLibrary.matches(o, guide.name), isTrue);
        for (final alias in guide.aliases.split(', ')) {
          expect(WorkoutLibrary.matches(o, alias), isTrue, reason: alias);
        }
        expect(WorkoutLibrary.matches(o, guide.muscle), isTrue);
        expect(WorkoutLibrary.matches(o, guide.equipment), isTrue);
        for (final side in o.allowedSides) {
          final draft = o.createEntry(entryId: 'entry', side: side);
          expect(draft.mode, o.mode);
          expect(draft.side, side);
          expect(draft.catalogVersion, o.catalogVersion);
        }
      }
      expect(counts, {
        'Ngực': 10,
        'Lưng': 12,
        'Vai': 8,
        'Tay trước': 6,
        'Tay sau': 6,
        'Chân': 12,
        'Mông': 6,
        'Bụng': 6,
        'Khác': 4,
      });
      expect(
        WorkoutLibrary.matches(byId('dumbbell-curl'), 'cuon ta tay'),
        isTrue,
      );
      expect(WorkoutLibrary.matches(byId('romanian-deadlift'), 'rdl'), isTrue);
      expect(
        WorkoutLibrary.matches(byId('row-dumbbell'), 'one arm row'),
        isTrue,
      );
    },
  );

  test(
    'Push / Pull / Legs retain real M2 modes, side keys, working sets, PR and volume',
    () {
      WorkoutExercise performed(
        String key,
        String? kg,
        int count, {
        WorkoutSide side = WorkoutSide.bilateral,
        bool warmup = false,
      }) {
        final o = byId(key);
        final draft = o.createEntry(entryId: '$key-${side.name}', side: side);
        return fixtures.exercise(
          o.exerciseId,
          [
            if (warmup)
              fixtures.row(
                '${draft.entryId}-warmup',
                kg,
                5,
                kind: WorkoutSetKind.warmup,
              ),
            fixtures.row('${draft.entryId}-actual', kg, count),
          ],
          name: draft.displayName,
          basis: draft.basisId,
          mode: draft.mode,
          side: draft.side,
          entryId: draft.entryId,
        );
      }

      final push = fixtures.session([
        performed('bench-barbell', '40', 8, warmup: true),
        performed('lateral-raise', '10', 12),
        performed('triceps-pushdown', '15', 10),
        performed('pushup-reps', null, 12),
      ], id: 'push');
      final pull = fixtures.session([
        performed('lat-pulldown', '35', 10),
        performed('row-dumbbell', '15', 8, side: WorkoutSide.left),
        performed('row-dumbbell', '15', 7, side: WorkoutSide.right),
        performed('dumbbell-curl', '10', 10, side: WorkoutSide.left),
      ], id: 'pull');
      final legs = fixtures.session([
        performed('squat-barbell', '50', 8),
        performed('romanian-deadlift', '40', 8),
        performed('leg-extension', '25', 10),
        performed('calf-raise', null, 15),
      ], id: 'legs');
      final summary = WorkoutSummary.calculate(
        ownerId: 'A',
        sessions: [push, pull, legs],
      );
      expect(summary.sessionCount, 3);
      expect(summary.workingSets, 12);
      expect(summary.repsOnlyWorkingSets, 2);
      expect(summary.externalVolumeHundredths, 223500);
      expect(
        summary.perExercise[pull.exercises[1].key]!.externalVolumeHundredths,
        12000,
      );
      expect(
        summary.perExercise[pull.exercises[2].key]!.externalVolumeHundredths,
        10500,
      );
      expect(
        summary.perExercise[pull.exercises.last.key]!.best.set.load!.hundredths,
        1000,
      );
      expect(
        summary.perExercise[push.exercises.last.key]!.externalVolumeHundredths,
        isNull,
      );
    },
  );
}
