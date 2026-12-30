import 'dart:convert';
import '../../nutrition_diary/domain/nutrition_diary_read.dart';
import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';
import '../domain/progress_review.dart';

/// Synthetic fixture adapter only. Never accepts credentials or calls a service.
final class MockReviewSource implements ReviewSource {
  MockReviewSource(Map<String, dynamic> inputs)
    : _inputs = jsonDecode(jsonEncode(inputs)) as Map<String, dynamic>;
  final Map<String, dynamic> _inputs;
  static ProgressDate _date(dynamic v) => ProgressDate.parse(v as String);

  ReviewSelection get selection {
    final i = _inputs, p = i['phase'] as Map<String, dynamic>?;
    final range = ProgressRange(_date(i['from']), _date(i['to']));
    final dates = i['selected_metric_dates'] as List;
    final photos = i['selected_photo_ids'] as List;
    return ReviewSelection(
      owner: i['owner'] as String,
      range: range,
      phase: p == null ? null : _phase(p),
      expectedPhaseVersion: p?['version'] as int?,
      firstDate: _date(dates[0]),
      secondDate: _date(dates[1]),
      firstPhotoId: photos[0] as String?,
      secondPhotoId: photos[1] as String?,
    );
  }

  static ProgressGoalPhase _phase(Map<String, dynamic> p) => ProgressGoalPhase(
    id: p['id'] as String,
    ownerId: p['owner'] as String,
    range: ProgressRange(_date(p['from']), _date(p['to'])),
    name: 'Giai đoạn mock',
    objective: 'Dữ liệu tổng hợp giả lập',
    version: p['version'] as int,
    deleted: p['deleted'] as bool? ?? false,
  );

  List<Map<String, dynamic>> _rows(String key, ReviewRequest r) {
    final selected = r.selection;
    // A different source owner is an error, never a silent empty response.
    if (selected.owner != _inputs['owner']) {
      throw const FormatException('Mock owner');
    }
    final available = ProgressRange(
      _date(_inputs['from']),
      _date(_inputs['to']),
    );
    if (!available.contains(selected.range.start) ||
        !available.contains(selected.range.end)) {
      throw const FormatException('Mock range is not completely covered.');
    }
    final rows = (_inputs[key] as List).cast<Map<String, dynamic>>();
    if (rows.any((v) => v['owner'] != selected.owner)) {
      throw const FormatException('Mixed mock owner');
    }
    return rows
        .where((v) => selected.range.contains(_date(v['date'])))
        .toList();
  }

  ReviewRead<T> _read<T>(ReviewRequest r, T value, String domain, int count) =>
      ReviewRead(
        request: r,
        value: value,
        revision: 'mock-v00-$domain',
        loadedAt: DateTime.utc(2026, 12, 8),
        complete: _inputs['all_reads_complete'] == true,
        rowCount: count,
      );

  @override
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(
    ReviewRequest r,
  ) async {
    final rows = _rows('nutrition', r).map((v) {
      final n = v['saved_totals'] as Map<String, dynamic>;
      // Fixture rows already contain saved totals, never per-100g/catalog facts.
      return NutritionDiarySnapshot.fromRow({
        'id': v['id'],
        'user_id': v['owner'],
        'diary_date': v['date'],
        'meal_kind': 'meal',
        'meal_number': 1,
        'quantity_grams': '1',
        'food_name_snapshot': 'Synthetic saved totals',
        'calories_snapshot': n['kcal'],
        'protein_snapshot': n['protein'],
        'carbohydrate_snapshot': n['carb'],
        'fat_snapshot': n['fat'],
      });
    }).toList();
    return _read(r, List.unmodifiable(rows), 'nutrition', rows.length);
  }

  @override
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r) async {
    final rows = _rows('workout', r).map((v) {
      final key = v['key'] as Map<String, dynamic>;
      return WorkoutSession(
        id: v['id'] as String,
        ownerId: v['owner'] as String,
        date: WorkoutDate.parse(v['date'] as String),
        timezoneIana: 'Asia/Ho_Chi_Minh',
        createdAt: DateTime.parse('${v['date']}T00:00:00Z'),
        status: WorkoutStatus.values.byName(v['status'] as String),
        exercises: [
          WorkoutExercise(
            entryId: '${v['id']}-entry',
            exerciseId: key['exerciseId'] as String,
            displayName: 'Đẩy ngực với thanh đòn',
            basisId: key['basisId'] as String,
            side: WorkoutSide.values.byName(key['side'] as String),
            mode: WorkoutLoadMode.values.byName(key['mode'] as String),
            sets: [
              for (final s in (v['sets'] as List).cast<Map<String, dynamic>>())
                WorkoutSet(
                  id: s['id'] as String,
                  kind: WorkoutSetKind.values.byName(s['kind'] as String),
                  performed: s['performed'] as bool,
                  reps: s['reps'] as int,
                  load: s['load_hundredths'] == null
                      ? null
                      : WorkoutLoad.parse(
                          workoutDecimal(s['load_hundredths'] as int),
                        ),
                ),
            ],
          ),
        ],
      );
    }).toList();
    return _read(r, List.unmodifiable(rows), 'workout', rows.length);
  }

  @override
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r) async {
    ProgressValue? metric(dynamic v) =>
        v == null ? null : ProgressValue.parse(progressDecimal(v as int));
    final metrics = _rows('metrics', r)
        .map(
          (v) => ProgressDailyMetric(
            id: v['id'] as String,
            ownerId: v['owner'] as String,
            date: _date(v['date']),
            timezoneSnapshot: 'Asia/Ho_Chi_Minh',
            version: v['version'] as int,
            deleted: v['deleted'] as bool,
            weight: metric(v['weight_hundredths']),
            waist: metric(v['waist_hundredths']),
          ),
        )
        .toList();
    final photos = _rows('photos', r)
        .map(
          (v) => ProgressPhoto(
            id: v['id'] as String,
            ownerId: v['owner'] as String,
            date: _date(v['date']),
            version: v['version'] as int,
            state: ProgressPhotoState.values.byName(v['state'] as String),
          ),
        )
        .toList();
    final p = _inputs['phase'] as Map<String, dynamic>?;
    final snapshot = ProgressSnapshot(
      ownerId: r.selection.owner,
      range: r.selection.range,
      revision: 'mock-v00-progress',
      phases: [if (p != null) _phase(p)],
      metrics: metrics,
      photos: photos,
    );
    return _read(
      r,
      snapshot,
      'progress',
      metrics.length + photos.length + snapshot.phases.length,
    );
  }
}
