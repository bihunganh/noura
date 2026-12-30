import 'workout.dart';

final class WorkoutPerformance {
  const WorkoutPerformance(this.session, this.set);

  final WorkoutSession session;
  final WorkoutSet set;

  /// Lower sort order means a better PR; earliest occurrence wins exact ties.
  int compareTo(WorkoutPerformance other) {
    var result = (other.set.load?.hundredths ?? 0).compareTo(
      set.load?.hundredths ?? 0,
    );
    if (result == 0) result = other.set.reps.compareTo(set.reps);
    if (result == 0) result = session.date.compareTo(other.session.date);
    if (result == 0) {
      result = session.createdAt.compareTo(other.session.createdAt);
    }
    if (result == 0) result = set.id.compareTo(other.set.id);
    if (result == 0) result = session.id.compareTo(other.session.id);
    return result;
  }
}

final class WorkoutExerciseSummary {
  WorkoutExerciseSummary._(List<WorkoutPerformance> performances)
    : performances = List.unmodifiable(performances) {
    final sorted = [...performances]..sort((a, b) => a.compareTo(b));
    best = sorted.first;
    final byLoad = <int, int>{};
    for (final p in performances) {
      final load = p.set.load;
      if (load != null && p.set.reps > (byLoad[load.hundredths] ?? 0)) {
        byLoad[load.hundredths] = p.set.reps;
      }
    }
    bestRepsByLoadHundredths = Map.unmodifiable(byLoad);
  }

  final List<WorkoutPerformance> performances;
  late final WorkoutPerformance best;
  late final Map<int, int> bestRepsByLoadHundredths;
  int get workingSets => performances.length;
  int? get externalVolumeHundredths => best.set.load == null
      ? null
      : performances.fold<int>(
          0,
          (sum, p) => sum + p.set.load!.hundredths * p.set.reps,
        );
}

/// Explicit scope. Owner filtering is defensive local logic, not RLS evidence.
/// Call separately for session, selected date range and all-time summaries.
final class WorkoutSummary {
  WorkoutSummary._({
    required this.ownerId,
    required this.from,
    required this.to,
    required this.sessionId,
    required this.exerciseId,
    required this.sessionCount,
    required this.exerciseCount,
    required this.perExercise,
  });

  factory WorkoutSummary.calculate({
    required String ownerId,
    required Iterable<WorkoutSession> sessions,
    WorkoutDate? from,
    WorkoutDate? to,
    String? sessionId,
    String? exerciseId,
  }) {
    if (ownerId.trim().isEmpty ||
        (exerciseId != null &&
            (exerciseId.trim().isEmpty ||
                exerciseId != exerciseId.trim() ||
                exerciseId.length > 160)) ||
        (from != null && to != null && from.compareTo(to) > 0)) {
      throw const FormatException('Chủ sở hữu hoặc khoảng ngày không hợp lệ.');
    }
    final groups = <WorkoutExerciseKey, List<WorkoutPerformance>>{};
    final sessionIds = <String>{};
    final performedExerciseIds = <String>{};
    for (final session in sessions) {
      if (session.ownerId != ownerId ||
          session.status != WorkoutStatus.completed ||
          (sessionId != null && session.id != sessionId) ||
          (from != null && session.date.compareTo(from) < 0) ||
          (to != null && session.date.compareTo(to) > 0) ||
          (exerciseId != null &&
              !session.exercises.any((e) => e.exerciseId == exerciseId))) {
        continue;
      }
      if (!sessionIds.add(session.id)) {
        // Duplicate pages must never silently double the totals or pick a version.
        throw const FormatException(
          'Kết quả chứa buổi tập trùng; cần tải lại.',
        );
      }
      for (final exercise in session.exercises) {
        if (exerciseId != null && exercise.exerciseId != exerciseId) continue;
        if (exercise.sets.any((s) => s.performed)) {
          performedExerciseIds.add(exercise.exerciseId);
        }
        for (final set in exercise.sets.where((s) => s.eligibleWorking)) {
          groups
              .putIfAbsent(exercise.key, () => [])
              .add(WorkoutPerformance(session, set));
        }
      }
    }
    return WorkoutSummary._(
      ownerId: ownerId,
      from: from,
      to: to,
      sessionId: sessionId,
      exerciseId: exerciseId,
      sessionCount: sessionIds.length,
      exerciseCount: performedExerciseIds.length,
      perExercise: Map.unmodifiable(
        groups.map(
          (key, values) => MapEntry(key, WorkoutExerciseSummary._(values)),
        ),
      ),
    );
  }

  final String ownerId;
  final WorkoutDate? from;
  final WorkoutDate? to;
  final String? sessionId;
  final String? exerciseId;
  final int sessionCount;
  final Map<WorkoutExerciseKey, WorkoutExerciseSummary> perExercise;
  final int exerciseCount;
  int get workingSets =>
      perExercise.values.fold(0, (n, e) => n + e.workingSets);
  int get loadedWorkingSets => perExercise.entries
      .where((e) => e.key.mode == WorkoutLoadMode.externalTotal)
      .fold(0, (n, e) => n + e.value.workingSets);
  int get repsOnlyWorkingSets => workingSets - loadedWorkingSets;
  int? get externalVolumeHundredths => loadedWorkingSets == 0
      ? null
      : perExercise.values.fold<int>(
          0,
          (n, e) => n + (e.externalVolumeHundredths ?? 0),
        );
  String? get externalVolumeDecimal => externalVolumeHundredths == null
      ? null
      : workoutDecimal(externalVolumeHundredths!);
}
