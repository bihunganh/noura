import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'review_test_support.dart';

void main() {
  for (var index = 0; index < 6; index++) {
    test('v00 R0${index + 1}: all supplied numeric expected fields', () async {
      final source = mock(index), c = ReviewController(mock(index));
      addTearDown(c.dispose);
      await c.select(source.selection);
      expect(
        c.nutrition.status,
        index == 1 || index == 5 ? ReviewStatus.empty : ReviewStatus.ready,
      );
      expect(
        c.workout.status,
        index == 2 || index == 5 ? ReviewStatus.empty : ReviewStatus.ready,
      );
      expect(
        c.progress.status,
        index == 5 ? ReviewStatus.empty : ReviewStatus.ready,
      );
      final n = c.nutrition.value!, w = c.workout.value!, p = c.progress.value!;
      final expected = Map<String, dynamic>.from(
        fixtures()[index]['expected'] as Map,
      )..remove('late_A_callback');
      final actual = {
        'selected_days': source.selection.selectedDays,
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
      expect(actual, expected);
    });
  }

  test(
    'phase owner, stale version, mismatched range and inverted dates rejected',
    () {
      final s = mock(0).selection;
      expect(
        () => ReviewSelection(
          owner: 'B',
          range: s.range,
          phase: s.phase,
          expectedPhaseVersion: 1,
        ),
        throwsFormatException,
      );
      expect(
        () => ReviewSelection(
          owner: 'A',
          range: s.range,
          phase: s.phase,
          expectedPhaseVersion: 2,
        ),
        throwsFormatException,
      );
      final one = ProgressRange(s.range.start, s.range.start);
      expect(
        () => ReviewSelection(
          owner: 'A',
          range: one,
          phase: s.phase,
          expectedPhaseVersion: 1,
        ),
        throwsFormatException,
      );
      expect(
        () => ProgressRange(s.range.end, s.range.start),
        throwsFormatException,
      );
    },
  );

  test('single day: denominator one, no invented comparison or pair', () async {
    final source = mock(0), c = ReviewController(mock(0));
    addTearDown(c.dispose);
    final date = source.selection.range.start;
    await c.select(
      ReviewSelection(owner: 'A', range: ProgressRange(date, date)),
    );
    expect(c.nutrition.value!.selectedDays, 1);
    expect(c.nutrition.value!.loggedDays, 1);
    expect(c.progress.value!.comparison, isNull);
    expect(c.progress.value!.photos, isEmpty);
  });

  test('each domain fails closed independently on incomplete read', () async {
    for (final domain in ['nutrition', 'workout', 'progress']) {
      final source = TestSource(mock(0));
      if (domain == 'nutrition') {
        source.onNutrition = (r) async =>
            altered(await source.base.nutrition(r), complete: false);
      }
      if (domain == 'workout') {
        source.onWorkout = (r) async =>
            altered(await source.base.workout(r), complete: false);
      }
      if (domain == 'progress') {
        source.onProgress = (r) async =>
            altered(await source.base.progress(r), complete: false);
      }
      final c = ReviewController(source);
      await c.select(mock(0).selection);
      expect(
        c.nutrition.status,
        domain == 'nutrition' ? ReviewStatus.unavailable : ReviewStatus.ready,
      );
      expect(
        c.workout.status,
        domain == 'workout' ? ReviewStatus.unavailable : ReviewStatus.ready,
      );
      expect(
        c.progress.status,
        domain == 'progress' ? ReviewStatus.unavailable : ReviewStatus.ready,
      );
      c.dispose();
    }
  });

  test(
    'duplicate pages, count mismatch, revision and request mismatch rejected',
    () async {
      for (final fault in ['duplicate', 'count', 'revision', 'request']) {
        final source = TestSource(mock(0));
        source.onNutrition = (r) async {
          final v = await source.base.nutrition(r);
          return switch (fault) {
            'duplicate' => altered(
              v,
              data: [...v.value, v.value.first],
              count: v.rowCount + 1,
            ),
            'count' => altered(v, count: v.rowCount + 1),
            'revision' => altered(v, revision: ''),
            _ => altered(v, request: ReviewRequest(r.selection)),
          };
        };
        final c = ReviewController(source);
        await c.select(mock(0).selection);
        expect(c.nutrition.status, ReviewStatus.unavailable, reason: fault);
        expect(c.nutrition.value, isNull);
        c.dispose();
      }
    },
  );

  test('mixed owner fails, including a foreign row outside range', () async {
    final i = input(4);
    (i['nutrition'] as List).last['owner'] = 'B';
    final source = MockReviewSource(i), c = ReviewController(source);
    addTearDown(c.dispose);
    await c.select(source.selection);
    expect(c.nutrition.status, ReviewStatus.unavailable);
    expect(c.workout.status, ReviewStatus.ready);
  });

  test(
    'workout duplicate and Progress revision/phase drift are unavailable',
    () async {
      for (final fault in [
        'workoutDuplicate',
        'progressRevision',
        'phaseVersion',
      ]) {
        final source = TestSource(mock(0));
        if (fault == 'workoutDuplicate') {
          source.onWorkout = (r) async {
            final v = await source.base.workout(r);
            return altered(
              v,
              data: [...v.value, v.value.first],
              count: v.rowCount + 1,
            );
          };
        } else {
          source.onProgress = (r) async {
            final v = await source.base.progress(r);
            if (fault == 'progressRevision') {
              return altered(v, revision: 'mixed-revision');
            }
            final s = v.value, p = s.phases.single;
            return altered(
              v,
              data: ProgressSnapshot(
                ownerId: s.ownerId,
                range: s.range,
                revision: s.revision,
                metrics: s.metrics,
                photos: s.photos,
                phases: [
                  ProgressGoalPhase(
                    id: p.id,
                    ownerId: p.ownerId,
                    range: p.range,
                    name: p.name,
                    objective: p.objective,
                    version: p.version + 1,
                  ),
                ],
              ),
            );
          };
        }
        final c = ReviewController(source);
        await c.select(mock(0).selection);
        expect(
          fault == 'workoutDuplicate' ? c.workout.status : c.progress.status,
          ReviewStatus.unavailable,
          reason: fault,
        );
        c.dispose();
      }
    },
  );

  test(
    'R06 pending A success and failure discarded after B; values cleared synchronously',
    () async {
      for (final fail in [false, true]) {
        final delayed = Completer<ReviewRead<List<NutritionDiarySnapshot>>>();
        ReviewRequest? old;
        final source = TestSource(mock(0));
        source.onNutrition = (r) {
          if (r.selection.owner == 'A') {
            old = r;
            return delayed.future;
          }
          return mock(5).nutrition(r);
        };
        source.onWorkout = (r) =>
            r.selection.owner == 'A' ? mock(0).workout(r) : mock(5).workout(r);
        source.onProgress = (r) => r.selection.owner == 'A'
            ? mock(0).progress(r)
            : mock(5).progress(r);
        final c = ReviewController(source);
        final a = c.select(mock(0).selection);
        final b = c.select(mock(5).selection);
        expect(c.nutrition.value, isNull);
        expect(c.workout.value, isNull);
        expect(c.progress.value, isNull);
        await b;
        if (fail) {
          delayed.completeError(StateError('late A'));
        } else {
          delayed.complete(await mock(0).nutrition(old!));
        }
        await a;
        expect(c.selection!.owner, 'B');
        expect(c.nutrition.status, ReviewStatus.empty);
        expect(c.nutrition.value!.loggedDays, 0);
        expect(c.workout.value!.sessionCount, 0);
        expect(c.progress.value!.photos, isEmpty);
        c.dispose();
      }
    },
  );

  test(
    'same-owner range change, refresh, clear and dispose discard late reads',
    () async {
      for (final action in ['range', 'refresh', 'clear', 'dispose']) {
        final delayed = Completer<ReviewRead<List<NutritionDiarySnapshot>>>();
        ReviewRequest? first;
        final source = TestSource(mock(0));
        source.onNutrition = (r) {
          if (first == null) {
            first = r;
            return delayed.future;
          }
          return mock(0).nutrition(r);
        };
        final c = ReviewController(source), s = mock(0).selection;
        final old = c.select(s);
        if (action == 'range') {
          await c.select(
            ReviewSelection(
              owner: 'A',
              range: ProgressRange(s.range.start, s.range.start),
            ),
          );
        } else if (action == 'refresh') {
          await c.select(s);
        } else if (action == 'clear') {
          c.clear();
        } else {
          c.dispose();
        }
        delayed.complete(await mock(0).nutrition(first!));
        await old;
        if (action == 'range') expect(c.nutrition.value!.loggedDays, 1);
        if (action == 'refresh') expect(c.nutrition.value!.loggedDays, 2);
        if (action == 'clear') {
          expect(c.selection, isNull);
          expect(c.nutrition.value, isNull);
        }
        if (action != 'dispose') c.dispose();
      }
    },
  );

  test(
    'grouped PR side/mode, completed/performed/working semantics reused',
    () async {
      final i = input(0), rows = i['workout'] as List;
      final original = Map<String, dynamic>.from(rows.single as Map);
      rows.add({
        ...original,
        'id': 'right',
        'key': {...original['key'] as Map, 'side': 'right'},
      });
      rows.add({...original, 'id': 'draft', 'status': 'draft'});
      rows.add({
        ...original,
        'id': 'reps',
        'key': {...original['key'] as Map, 'mode': 'repsOnly'},
        'sets': [
          {
            'id': 'r',
            'kind': 'working',
            'performed': true,
            'reps': 12,
            'load_hundredths': null,
          },
        ],
      });
      final source = MockReviewSource(i), c = ReviewController(source);
      addTearDown(c.dispose);
      await c.select(source.selection);
      final w = c.workout.value!;
      expect(w.sessionCount, 3);
      expect(w.workingSets, 3);
      expect(w.loadedWorkingSets, 2);
      expect(w.repsOnlyWorkingSets, 1);
      expect(w.perExercise.length, 3);
      expect(w.externalVolumeHundredths, 20000);
    },
  );

  test(
    'deleted/null metrics and processing photos never fill endpoints',
    () async {
      final i = input(0), metrics = i['metrics'] as List;
      metrics.last['deleted'] = true;
      metrics.last['weight_hundredths'] = null;
      metrics.last['waist_hundredths'] = null;
      (i['photos'] as List).last['state'] = 'processing';
      final source = MockReviewSource(i), c = ReviewController(source);
      addTearDown(c.dispose);
      await c.select(source.selection);
      expect(c.progress.value!.comparison!.weightDelta, isNull);
      expect(c.progress.value!.photos, isEmpty);
    },
  );

  test(
    'exact decimal sum and repeating average retain numerator/denominator',
    () async {
      final i = input(0), rows = i['nutrition'] as List;
      rows.add({...rows.first as Map, 'id': 'n2', 'date': '2026-12-02'});
      for (final row in rows) {
        row['saved_totals'] = {
          'kcal': '0.0001',
          'protein': '0.0000',
          'carb': '0.0000',
          'fat': '0.0000',
        };
      }
      rows.last['saved_totals']['kcal'] = '0.0002';
      final source = MockReviewSource(i), c = ReviewController(source);
      addTearDown(c.dispose);
      await c.select(source.selection);
      expect(c.nutrition.value!.totals.toJson()['kcal'], '0.0004');
      expect(c.nutrition.value!.loggedDays, 3);
      expect(c.nutrition.value!.averageDisplay!['kcal'], '0.0001');
    },
  );
}
