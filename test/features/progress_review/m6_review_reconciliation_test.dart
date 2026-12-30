import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/review_assistant.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/review_export.dart';
import 'package:noura/features/progress_review/presentation/review_nutrition_format.dart';
import 'package:noura/features/workout/domain/workout.dart';

const _a = 'synthetic-A', _b = 'synthetic-B';
const _start = '2026-12-13', _end = '2026-12-15';
final _range = ProgressRange(
  ProgressDate.parse(_start),
  ProgressDate.parse(_end),
);
final _stamp = DateTime.utc(2026, 12, 16);

ProgressGoalPhase _phase() => ProgressGoalPhase(
  id: 'phase-A',
  ownerId: _a,
  range: _range,
  name: 'Đợt thử',
  objective: 'Theo dõi',
  version: 1,
);

ReviewSelection _selection(String owner) => ReviewSelection(
  owner: owner,
  range: _range,
  phase: owner == _a ? _phase() : null,
  expectedPhaseVersion: owner == _a ? 1 : null,
  firstDate: _range.end,
  secondDate: _range.start,
  firstPhotoId: owner == _a ? 'photo-2' : null,
  secondPhotoId: owner == _a ? 'photo-1' : null,
);

/// Independent saved rows, not a calculator and not a live DEV reader.
class _SavedRows implements ReviewSource {
  Completer<void>? delay;
  bool offline = false;
  ReviewRead<T> _read<T>(
    ReviewRequest r,
    T value,
    int count, {
    GoalHistory? goals,
  }) => ReviewRead(
    request: r,
    value: value,
    revision: 'local',
    loadedAt: _stamp,
    complete: true,
    rowCount: count,
    goals: goals,
  );

  @override
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(
    ReviewRequest r,
  ) async {
    if (r.selection.owner == _b) return _read(r, [], 0);
    final rows = [
      for (final (id, day, slot, name, grams, kcal, protein, carb, fat) in [
        ('water', _start, 0, 'Nước lọc', '200', '0', '0', '0', '0'),
        ('private', _end, 1, 'Món riêng', '436', '218', '12', '30', '6'),
        (
          'recipe-1',
          _end,
          3,
          'Cơm chín',
          '150',
          '195',
          '4.035',
          '42.255',
          '0.42',
        ),
        (
          'recipe-2',
          _end,
          3,
          'Trứng luộc',
          '50',
          '77.5',
          '6.29',
          '0.56',
          '5.305',
        ),
      ])
        NutritionDiarySnapshot.fromRow({
          'id': id,
          'user_id': _a,
          'diary_date': day,
          'meal_kind': slot == 0 ? 'snack' : 'meal',
          'meal_number': slot == 0 ? null : slot,
          'food_name_snapshot': name,
          'quantity_grams': grams,
          'calories_snapshot': kcal,
          'protein_snapshot': protein,
          'carbohydrate_snapshot': carb,
          'fat_snapshot': fat,
        }),
    ];
    final goals = GoalHistory(_a, _stamp, [
      for (final (day, stamp, calories, protein) in [
        (_start, '2026-12-12T05:00:00Z', 2000, 100),
        (_end, '2026-12-14T05:00:00Z', 500, 22),
      ])
        {
          'user_id': _a,
          'effective_on': day,
          'recorded_at': stamp,
          'daily_calories': calories,
          'protein_grams': protein,
        },
    ]);
    return _read(r, rows, rows.length, goals: goals);
  }

  @override
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r) async {
    if (r.selection.owner == _b) return _read(r, [], 0);
    final rows = [
      for (final status in [WorkoutStatus.completed, WorkoutStatus.draft])
        WorkoutSession(
          id: 'session-${status.name}',
          ownerId: _a,
          date: WorkoutDate.parse(_end),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.utc(2026, 12, 15),
          status: status,
          exercises: [
            WorkoutExercise(
              entryId: 'entry-${status.name}',
              exerciseId: 'personal-A',
              displayName: 'Cuốn tay riêng',
              basisId: 'basis-A',
              side: WorkoutSide.left,
              mode: WorkoutLoadMode.externalTotal,
              sets: [
                WorkoutSet(
                  id: 'warm',
                  kind: WorkoutSetKind.warmup,
                  performed: true,
                  reps: 8,
                  load: WorkoutLoad.parse('5'),
                ),
                WorkoutSet(
                  id: 'main',
                  kind: WorkoutSetKind.working,
                  performed: true,
                  reps: 10,
                  load: WorkoutLoad.parse('10'),
                ),
              ],
            ),
            WorkoutExercise(
              entryId: 'body-${status.name}',
              exerciseId: 'pushup',
              displayName: 'Chống đẩy',
              basisId: 'body',
              side: WorkoutSide.bilateral,
              mode: WorkoutLoadMode.repsOnly,
              sets: [
                WorkoutSet(
                  id: 'bw',
                  kind: WorkoutSetKind.working,
                  performed: true,
                  reps: 12,
                ),
              ],
            ),
          ],
        ),
    ];
    return _read(r, rows, rows.length);
  }

  @override
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r) async {
    final owner = r.selection.owner;
    if (owner == _a) await delay?.future;
    if (offline) throw StateError('synthetic transport failure');
    final snapshot = ProgressSnapshot(
      ownerId: owner,
      range: _range,
      revision: 'local',
      phases: [if (owner == _a) _phase()],
      metrics: [
        if (owner == _a)
          for (final (day, kg, waist) in [
            (_start, '70', '80'),
            (_end, '69.5', '79.5'),
          ])
            ProgressDailyMetric(
              id: 'metric-$day',
              ownerId: owner,
              date: ProgressDate.parse(day),
              timezoneSnapshot: 'Asia/Ho_Chi_Minh',
              version: 1,
              weight: ProgressValue.parse(kg),
              waist: ProgressValue.parse(waist),
            ),
      ],
      photos: [
        if (owner == _a)
          for (final (id, day, state) in [
            ('photo-1', _start, ProgressPhotoState.ready),
            ('photo-2', _end, ProgressPhotoState.ready),
            ('pending', '2026-12-14', ProgressPhotoState.deletePending),
          ])
            ProgressPhoto(
              id: id,
              ownerId: owner,
              date: ProgressDate.parse(day),
              version: 3,
              state: state,
            ),
      ],
    );
    return _read(
      r,
      snapshot,
      snapshot.metrics.length + snapshot.phases.length + snapshot.photos.length,
    );
  }
}

void main() {
  late _SavedRows rows;
  late ReviewController controller;
  late ReviewSessionPhaseBridge bridge;
  AssistantScope capture() =>
      AssistantScope(controller, bridge.capture(controller.currentRequest!));
  void bind(String owner) => bridge.bindSession(
    ReviewHostSession(ownerId: owner, isCurrent: () => true),
  );
  setUp(() async {
    rows = _SavedRows();
    controller = ReviewController(rows);
    bridge = ReviewSessionPhaseBridge(controller);
    bind(_a);
    expect(await bridge.select(_selection(_a)), isTrue);
  });
  tearDown(() {
    bridge.dispose();
    controller.dispose();
  });

  test(
    'M6 H09 saved meals, portion ingredients, personal sets and reversed photo dates agree across Review, assistant and export',
    () {
      final scope = capture();
      final n = controller.nutrition.value!,
          w = controller.workout.value!,
          p = controller.progress.value!;
      expect((n.loggedDays, n.selectedDays), (2, 3));
      expect(n.totals.toJson(), {
        'kcal': '490.5000',
        'protein': '22.3250',
        'carb': '72.8150',
        'fat': '11.7250',
      });
      expect(n.averageText, {
        'kcal': '245.25',
        'protein': '11.16',
        'carb': '36.41',
        'fat': '5.86',
      });
      for (final rate in [n.adherence!.energy, n.adherence!.protein]) {
        expect((rate.hits, rate.days), (1, 2));
      }
      expect(
        (
          w.sessionCount,
          w.workingSets,
          w.repsOnlyWorkingSets,
          w.externalVolumeDecimal,
        ),
        (1, 2, 1, '100.00'),
      );
      final best = w.perExercise.entries
          .singleWhere((e) => e.key.exerciseId == 'personal-A')
          .value
          .best
          .set;
      expect((best.load!.decimal, best.reps), ('10.00', 10));
      expect(p.photos.map((p) => p.date.value), [_start, _end]);
      expect((p.comparison!.weightDelta, p.comparison!.waistDelta), (-50, -50));
      final summary = ReviewAssistant(scope).answer('Tổng kết giai đoạn này');
      for (final token in [
        '2/3',
        '490.50',
        '245.25',
        '100.00',
        '10.00 kg × 10',
        '69.50 kg',
        '79.50 cm',
        '$_start, $_end',
      ]) {
        expect(summary, contains(token));
      }
      final raw = reviewJson(scope, details: true);
      final body = jsonDecode(raw);
      expect(body['selected_phase'], 'Đợt thử');
      expect(body['nutrition']['totals_kcal_and_grams'], n.totals.toJson());
      expect(body['nutrition']['days_in_band'], {
        'kcal': 1,
        'kcal_days': 2,
        'protein': 1,
        'protein_days': 2,
      });
      expect(body['workout']['volume_kg_reps'], '100.00');
      expect(body['details']['completed_workouts'], hasLength(1));
      expect(body['details']['diary'], hasLength(4));
      expect(body['progress']['photo_dates_only'], [_start, _end]);
      expect(body['progress']['metrics'][1]['kg'], '69.50');
      for (final token in [
        _a,
        'photo-1',
        'pending',
        'personal-A',
        'object_path',
        'recipe-1',
      ]) {
        expect(raw, isNot(contains(token)));
      }
      final simple = reviewJson(scope);
      for (final token in ['Món riêng', 'Cuốn tay riêng']) {
        expect(simple, isNot(contains(token)));
        expect(raw, contains(token));
      }
    },
  );

  test(
    'M6 H12 stale A reply and stale export cannot follow A → B → A',
    () async {
      final first = capture();
      final blocked = rows.delay = Completer<void>();
      final old = bridge.select(_selection(_a));
      bind(_b);
      expect(await bridge.select(_selection(_b)), isTrue);
      final second = capture();
      blocked.complete();
      expect(await old, isFalse);
      expect(() => reviewJson(first, details: true), throwsStateError);
      expect(() => ReviewAssistant(first).answer('Tổng kết'), throwsStateError);
      final empty = jsonDecode(reviewJson(second, details: true));
      expect(empty['details']['diary'], isEmpty);
      expect(empty['details']['completed_workouts'], isEmpty);
      expect(empty['progress']['metrics'], isEmpty);
      expect(empty['progress']['photo_dates_only'], isEmpty);
      bind(_a);
      expect(await bridge.select(_selection(_a)), isTrue);
      expect(second.current, isFalse);
      expect(first.current, isFalse);
      expect(jsonDecode(reviewJson(capture()))['nutrition']['logged_days'], 2);
    },
  );

  test(
    'M6 H09 offline Progress blocks export until a fresh read without fabricating zero',
    () async {
      rows.offline = true;
      await bridge.select(_selection(_a));
      expect(controller.progress.status, ReviewStatus.unavailable);
      expect(controller.progress.value, isNull);
      expect(controller.nutrition.value!.loggedDays, 2);
      final failed = capture();
      expect(() => reviewJson(failed), throwsStateError);
      expect(ReviewAssistant(failed).answer('Ảnh'), contains('Chưa đọc được'));
      rows.offline = false;
      await bridge.select(_selection(_a));
      expect(failed.current, isFalse);
      expect(
        jsonDecode(reviewJson(capture()))['progress']['metrics'],
        hasLength(2),
      );
    },
  );
}
