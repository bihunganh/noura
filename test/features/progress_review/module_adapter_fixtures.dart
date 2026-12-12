import 'dart:math';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'review_test_support.dart';

class FixtureDaySource implements NutritionDiaryPageSource {
  FixtureDaySource(this.rows, {this.complete = true});
  final List<Map<String, Object?>> rows;
  final bool complete;
  int calls = 0;
  Future<void> Function()? beforePage;
  NutritionDiaryPage Function(NutritionDiaryPage, int)? alter;
  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    calls++;
    await beforePage?.call();
    final end = min<int>(offset + min<int>(limit, 1), rows.length);
    final page = NutritionDiaryPage(
      rows: rows.sublist(offset, end),
      isComplete: complete && end == rows.length,
    );
    return alter?.call(page, offset) ?? page;
  }
}

class FixtureHistoryGateway implements WorkoutHistoryGateway {
  FixtureHistoryGateway(this.rows);
  final List<WorkoutSession> rows;
  int calls = 0;
  Future<void> Function()? beforePage;
  WorkoutHistoryPage Function(WorkoutHistoryPage)? alter;
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) async {
    calls++;
    await beforePage?.call();
    final start = cursor == null ? 0 : int.parse(cursor);
    final end = min<int>(start + min<int>(limit, 1), rows.length);
    final page = WorkoutHistoryPage(
      ownerId: identity.ownerId,
      scopeKey: scope.canonicalKey,
      snapshotId: 'fixture-workout-snapshot',
      requestCursor: cursor,
      nextCursor: end < rows.length ? '$end' : null,
      totalSessions: rows.length,
      sessions: rows.sublist(start, end),
    );
    return alter?.call(page) ?? page;
  }
}

WorkoutHistoryPage changeHistory(
  WorkoutHistoryPage p, {
  String? owner,
  String? scope,
  String? revision,
  int? count,
  bool finish = false,
  String? next,
  List<WorkoutSession>? rows,
}) => WorkoutHistoryPage(
  ownerId: owner ?? p.ownerId,
  scopeKey: scope ?? p.scopeKey,
  snapshotId: revision ?? p.snapshotId,
  requestCursor: p.requestCursor,
  nextCursor: finish ? null : (next ?? p.nextCursor),
  totalSessions: count ?? p.totalSessions,
  sessions: rows ?? p.sessions,
);

ReviewNutritionDayLease changeDay(
  ReviewNutritionDayLease d, {
  int? count,
  String? revision,
  DateTime? loadedAt,
  bool Function()? current,
}) => ReviewNutritionDayLease(
  lease: d.lease,
  date: d.date,
  source: d.source,
  session: d.session,
  currentSession: d.currentSession,
  revision: revision ?? d.revision,
  loadedAt: loadedAt ?? d.loadedAt,
  expectedRows: count ?? d.expectedRows,
  isCurrent: current ?? d.isCurrent,
);

/// Synthetic module-interface fixture. No SDK/host or live implementation.
class FixtureModulePorts implements ReviewModulePorts {
  FixtureModulePorts(this.index)
    : i = input(index),
      session = NutritionDiarySession(input(index)['owner'] as String);
  final int index;
  final Map<String, dynamic> i;
  NutritionDiarySession session;
  bool current = true,
      dayCurrent = true,
      workoutCurrent = true,
      progressCurrent = true;
  Object epoch = Object();
  final days = <String, FixtureDaySource>{};
  final dates = <String>[];
  final now = DateTime.utc(2026, 12, 10);
  FixtureDaySource Function(String, List<Map<String, Object?>>)? dayFactory;
  ReviewNutritionDayLease Function(String, ReviewNutritionDayLease)? dayCapture;
  FixtureHistoryGateway? history;
  Map<String, Object?> Function(Map<String, Object?>)? projectionTransform;
  Future<void> Function()? beforeProgress;
  bool progressComplete = true;
  int captures = 0;

  @override
  ReviewModuleLease capture(ReviewRequest request) {
    captures++;
    final observedEpoch = epoch;
    return ReviewModuleLease(
      request: request,
      owner: i['owner'] as String,
      isCurrent: () => current && identical(observedEpoch, epoch),
    );
  }

  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) async {
    dates.add(date);
    final rows = [
      for (final v in (i['nutrition'] as List).cast<Map<String, dynamic>>())
        if (v['date'] == date)
          <String, Object?>{
            'id': v['id'],
            'user_id': v['owner'],
            'diary_date': v['date'],
            'meal_kind': 'meal',
            'meal_number': 1,
            'quantity_grams': '1.0000',
            'food_name_snapshot': 'Saved synthetic snapshot',
            'calories_snapshot': v['saved_totals']['kcal'],
            'protein_snapshot': v['saved_totals']['protein'],
            'carbohydrate_snapshot': v['saved_totals']['carb'],
            'fat_snapshot': v['saved_totals']['fat'],
          },
    ];
    final source =
        dayFactory?.call(date, rows) ??
        FixtureDaySource(rows, complete: i['all_reads_complete'] == true);
    days[date] = source;
    final result = ReviewNutritionDayLease(
      lease: lease,
      date: date,
      source: source,
      session: session,
      currentSession: () => session,
      revision: 'day-$date',
      loadedAt: now,
      expectedRows: rows.length,
      isCurrent: () => dayCurrent,
    );
    return dayCapture?.call(date, result) ?? result;
  }

  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) async {
    final sessions = (await mock(index).workout(lease.request)).value.toList()
      ..sort(compareWorkoutHistory);
    return ReviewWorkoutLease(
      lease: lease,
      expectedSnapshotId: 'fixture-workout-snapshot',
      gateway: history ??= FixtureHistoryGateway(sessions),
      identity: WorkoutIdentity(i['owner'] as String, 'synthetic-session'),
      loadedAt: now,
      isCurrent: () => workoutCurrent,
    );
  }

  @override
  Future<ReviewProgressLease> progressProjection(
    ReviewModuleLease lease,
  ) async {
    await beforeProgress?.call();
    final snapshot = (await mock(index).progress(lease.request)).value;
    return ReviewProgressLease(
      lease: lease,
      snapshot: snapshot,
      loadedAt: now,
      complete: progressComplete,
      isCurrent: () => progressCurrent,
      readProjection: () {
        final wire = fixtureProjection(snapshot);
        return projectionTransform?.call(wire) ?? wire;
      },
    );
  }

  Map<String, Object?> fixtureProjection(ProgressSnapshot s) {
    final expected = fixtures()[index]['expected'] as Map;
    Map<String, Object?>? metric(ProgressDailyMetric? m) =>
        m == null || m.deleted
        ? null
        : {
            'id': m.id,
            'date': m.date.value,
            'version': m.version,
            'timezone_snapshot': m.timezoneSnapshot,
            'weight_hundredths_kg': m.weight?.hundredths,
            'waist_hundredths_cm': m.waist?.hundredths,
          };
    final dates = i['selected_metric_dates'] as List;
    final phase = i['phase'] as Map?;
    final photoIds = expected['photo_pair'] as List;
    return {
      'contract': 'noura-m3-review-source-v1',
      'owner_id': i['owner'],
      'revision': s.revision,
      'selection': {
        'phase_id': phase?['id'],
        'phase_version': phase?['version'],
        'from': i['from'],
        'to': i['to'],
      },
      'metrics': [
        for (final row in s.metrics)
          if (!row.deleted) metric(row),
      ],
      'comparison': {
        'from': dates[0],
        'to': dates[1],
        'start_record': metric(
          s.metricOn(ProgressDate.parse(dates[0] as String)),
        ),
        'end_record': metric(
          s.metricOn(ProgressDate.parse(dates[1] as String)),
        ),
        'weight_delta_hundredths_kg': expected['weight_delta_hundredths'],
        'waist_delta_hundredths_cm': expected['waist_delta_hundredths'],
      },
      'photo_pair': [
        for (final id in photoIds)
          for (final p in s.photos)
            if (p.id == id)
              {'id': p.id, 'date': p.date.value, 'version': p.version},
      ],
      'has_complete_photo_pair': photoIds.length == 2,
      'atomic_with_other_domains': false,
    };
  }
}
