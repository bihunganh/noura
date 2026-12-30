import 'dart:io';
import 'package:noura/features/progress_review/presentation/review_nutrition_format.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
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

import 'package:noura/features/workout/domain/workout.dart';

const _a = 'synthetic-A', _b = 'synthetic-B';
const _start = '2026-12-01', _end = '2026-12-14';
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

/// Independent saved rows, not a calculator and not a live DEV reader.
class _SavedRows implements ReviewSource {
  bool changed = true;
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
        ('n1', '2026-12-01', 1, 'Mẫu 1', '500', '2000', '100', '0', '0'),
        ('n2', '2026-12-02', 1, 'Mẫu 2', '500', '1800', '90', '0', '0'),
        ('n4', '2026-12-04', 1, 'Mẫu 4', '500', '2200', '111', '0', '0'),
        ('n5', '2026-12-05', 1, 'Mẫu 5', '500', '0', '0', '0', '0'),
        ('n6', '2026-12-06', 1, 'Mẫu 6', '500', '2100', '110', '0', '0'),
        ('n7', '2026-12-07', 1, 'Mẫu 7', '500', '2399', '120', '0', '0'),
        ('n8', '2026-12-08', 1, 'Mẫu 8', '500', '2400', '120', '0', '0'),
        ('n9', '2026-12-09', 1, 'Mẫu 9', '500', '2160', '107', '0', '0'),
        ('n10', '2026-12-10', 1, 'Mẫu 10', '500', '2640', '132', '0', '0'),
        ('n12', '2026-12-12', 1, 'Mẫu 12', '500', '2000', '100', '0', '0'),
        ('n13', '2026-12-13', 1, 'Mẫu 13', '500', '2641', '120', '0', '0'),
        ('n14', '2026-12-14', 1, 'Mẫu 14', '500', '2300', '125', '0', '0'),
      ])
        if (r.selection.range.contains(ProgressDate.parse(day)))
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
        (_start, '2026-11-30T05:00:00Z', 2000, 100),
        if (changed) ('2026-12-08', '2026-12-07T05:00:00Z', 2400, 120),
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
      for (final date in [_start, "2026-12-08", _end])
        if (r.selection.range.contains(ProgressDate.parse(date)))
          for (final status in [WorkoutStatus.completed, WorkoutStatus.draft])
            WorkoutSession(
              id: 'session-$date-${status.name}',
              ownerId: _a,
              date: WorkoutDate.parse(date),
              timezoneIana: 'Asia/Ho_Chi_Minh',
              createdAt: DateTime.parse('${date}T00:00:00Z'),
              status: status,
              exercises: [
                WorkoutExercise(
                  entryId: 'entry-$date-${status.name}',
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
                  entryId: 'body-$date-${status.name}',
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

    if (offline) throw StateError('synthetic transport failure');
    final snapshot = ProgressSnapshot(
      ownerId: owner,
      range: r.selection.range,
      revision: 'local',
      phases: [if (r.selection.phase != null) _phase()],
      metrics: [
        if (owner == _a)
          for (final (day, kg, waist) in [
            (_start, '70', '80'),
            (_end, '69.5', '79.5'),
          ])
            if (r.selection.range.contains(ProgressDate.parse(day)))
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
            ('pending', '2026-12-06', ProgressPhotoState.deletePending),
          ])
            if (r.selection.range.contains(ProgressDate.parse(day)))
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
  final cases =
      jsonDecode(
            r'''{"range": [1, 14, true, [14, 12, 24640, 1235, 8, 7, 12, 3, 6, 3, 300, 2]], "phase": [1, 14, true, [14, 12, 24640, 1235, 8, 7, 12, 3, 6, 3, 300, 2]], "old": [1, 14, false, [14, 12, 24640, 1235, 6, 5, 12, 3, 6, 3, 300, 2]], "week1": [1, 7, true, [7, 6, 10499, 531, 4, 3, 6, 1, 2, 1, 100, 1]], "week1_old": [1, 7, false, [7, 6, 10499, 531, 4, 3, 6, 1, 2, 1, 100, 1]], "week2": [8, 14, true, [7, 6, 14141, 704, 4, 4, 6, 2, 4, 2, 200, 1]], "edge": [7, 8, true, [2, 2, 4799, 240, 1, 1, 2, 1, 2, 1, 100, 0]], "middle": [2, 13, true, [12, 10, 20340, 1010, 6, 5, 10, 1, 2, 1, 100, 0]], "first": [1, 1, true, [1, 1, 2000, 100, 1, 1, 1, 1, 2, 1, 100, 1]], "last": [14, 14, true, [1, 1, 2300, 125, 1, 1, 1, 1, 2, 1, 100, 1]], "missing": [3, 3, true, [1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]], "zero": [5, 5, true, [1, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0]]}''',
          )
          as Map;
  for (final id in cases.keys) {
    test('F16 $id', () async {
      final spec = cases[id];
      final source = _SavedRows()..changed = spec[2];
      final c = ReviewController(source);
      final b = ReviewSessionPhaseBridge(c);
      addTearDown(() {
        b.dispose();
        c.dispose();
      });
      b.bindSession(ReviewHostSession(ownerId: _a, isCurrent: () => true));
      ProgressDate day(int i) =>
          ProgressDate.parse('2026-12-${i.toString().padLeft(2, '0')}');
      final phase = id == 'phase';
      expect(
        await b.select(
          ReviewSelection(
            owner: _a,
            range: ProgressRange(day(spec[0]), day(spec[1])),
            firstPhotoId: spec[0] == 1 && spec[1] == 14 ? 'photo-1' : null,
            secondPhotoId: spec[0] == 1 && spec[1] == 14 ? 'photo-2' : null,
            phase: phase ? _phase() : null,
            expectedPhaseVersion: phase ? 1 : null,
          ),
        ),
        true,
      );
      final n = c.nutrition.value!, w = c.workout.value!, p = c.progress.value!;
      final sc = AssistantScope(c, b.capture(c.currentRequest!));
      if (id == 'missing') {
        expect(n.adherence, isNull);
        expect(n.averageDisplay, isNull);
      }
      if (id == 'zero') {
        expect(n.averageText!['kcal'], '0.00');
      }
      if (id == 'range') {
        expect(p.photos.length, 2);
        expect(n.averageText!['kcal'], '2053.33');
        final ans = <String, String>{};
        for (final q in [
          'Tổng protein giai đoạn này?',
          'Tôi có log bao nhiêu ngày?',
          'Tổng volume?',
          'Giai đoạn có ảnh ngày nào?',
          'Dữ liệu dinh dưỡng đã đủ chưa?',
          'Tôi tăng cơ giảm mỡ chưa?',
          'Nhận xét tổng thể',
        ]) {
          ans[q] = await IntentRouter(
            sc,
            null,
            workoutToday: (_) async => WorkoutDate.parse('2026-12-16'),
          ).answer(q);
        }
        if (Platform.environment.containsKey('M6_OUT')) {
          File(
            '${Platform.environment["M6_OUT"]}/READ_ANALYZE/f16.json',
          ).writeAsStringSync(jsonEncode(ans));
        }
      }
      final out = [
        n.selectedDays,
        n.loggedDays,
        num.parse(n.totals.toJson()['kcal']!),
        num.parse(n.totals.toJson()['protein']!),
        n.adherence?.energy.hits ?? 0,
        n.adherence?.protein.hits ?? 0,
        n.adherence?.energy.days ?? 0,
        w.sessionCount,
        w.workingSets,
        w.repsOnlyWorkingSets,
        num.parse(w.externalVolumeDecimal ?? '0'),
        p.snapshot.photos
            .where((a) => a.state == ProgressPhotoState.ready)
            .length,
      ];
      final summary = ReviewAssistant(sc).answer('Tổng kết giai đoạn này');
      final raw = jsonDecode(reviewJson(sc, details: true));
      if (Platform.environment.containsKey('M6_OUT')) {
        File(
          '${Platform.environment["M6_OUT"]}/F16/$id.json',
        ).writeAsStringSync(
          jsonEncode({
            'actual': out,
            'expected': spec[3],
            'answer': summary,
            'goal': n.adherence?.details,
            'daysProtein': n.adherence?.protein.days ?? 0,
            'selected': raw['selected_phase'],
            'delta': [p.comparison?.weightDelta, p.comparison?.waistDelta],
          }),
        );
      }
      expect(out, spec[3]);
      expect(n.adherence?.protein.days ?? 0, n.loggedDays);
      expect(raw['selected_phase'], phase ? 'Đợt thử' : null);
      if (n.selectedDays == 14) {
        expect(p.comparison!.weightDelta, -50);
        expect(p.comparison!.waistDelta, -50);
      }
    });
  }
}
