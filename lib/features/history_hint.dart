import 'progress/domain/progress.dart';
import 'workout/domain/workout.dart';
import 'workout/application/workout_session_draft.dart';

// One value per previous civil day, newest first. Never cache across accounts.
int? recentMedian(Map<String, int> days) {
  final keys = days.keys.toList()..sort((a, b) => b.compareTo(a));
  final values = keys.take(5).map((key) => days[key]!).toList()..sort();
  if (values.length < 3) return null;
  final i = values.length ~/ 2;
  return values.length.isOdd
      ? values[i]
      : ((values[i - 1] + values[i] + 1) ~/ 2);
}

String? weightHint(
  ProgressDailyMetric? row,
  Iterable<ProgressDailyMetric> history,
) {
  if (row == null || row.deleted || row.weight == null) return null;
  final value = row.weight!.hundredths;
  final days = <String, int>{};
  for (final r in history) {
    if (r.ownerId != row.ownerId || r.deleted || r.weight == null) continue;
    if (r.date == row.date && r.weight == row.weight) return null;
    if (r.date.value.compareTo(row.date.value) < 0) {
      days[r.date.value] = r.weight!.hundredths;
    }
  }
  final mid = recentMedian(days);
  if (mid == null || (value - mid).abs() * 100 < mid * 15) return null;
  return 'Bạn nhập ${row.weight!.decimal} kg. Trung vị cân nặng gần đây là ${progressDecimal(mid)} kg. Hãy kiểm tra lại ngày và số cân trước khi lưu.';
}

String? loadHint(
  String? owner,
  WorkoutSessionDraft draft,
  Iterable<WorkoutSession> history,
) {
  if (owner == null) return null;
  final prior = history
      .where(
        (s) =>
            s.ownerId == owner &&
            s.id != draft.id &&
            s.status == WorkoutStatus.completed &&
            s.date.compareTo(draft.date) < 0,
      )
      .toList();
  for (final e in draft.exercises) {
    if (e.mode == WorkoutLoadMode.repsOnly) continue;
    final days = <String, int>{};
    for (final session in prior) {
      for (final old in session.exercises) {
        if (old.exerciseId != e.exerciseId ||
            old.basisId != e.basisId ||
            old.side != e.side ||
            old.mode != e.mode) {
          continue;
        }
        for (final set in old.sets) {
          if (!set.performed ||
              set.kind != WorkoutSetKind.working ||
              set.load == null) {
            continue;
          }
          final day = session.date.value;
          final v = set.load!.hundredths;
          if (v > (days[day] ?? 0)) days[day] = v;
        }
      }
    }
    final mid = recentMedian(days);
    if (mid == null) continue;
    for (final set in e.sets) {
      if (!set.performed ||
          set.kind != WorkoutSetKind.working ||
          set.mode != e.mode) {
        continue;
      }
      final WorkoutLoad load;
      try {
        load = WorkoutLoad.parse(set.loadText);
      } on FormatException {
        continue;
      }
      if (load.hundredths * 2 >= mid * 3 || load.hundredths * 2 <= mid) {
        return '${e.displayName} · ${load.decimal} kg. Trung vị mức tạ cao nhất mỗi ngày gần đây là ${workoutDecimal(mid)} kg. Kiểm tra các hiệp và dấu thập phân trước khi lưu.';
      }
    }
  }
  return null;
}
