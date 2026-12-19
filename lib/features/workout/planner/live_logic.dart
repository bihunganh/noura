import '../application/workout_catalog_option.dart';
import '../application/workout_history_controller.dart';
import '../application/workout_session_draft.dart';
import '../application/workout_set_input.dart';
import '../domain/workout.dart';

String liveTime(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    if (seconds >= 3600) two(seconds ~/ 3600),
    two(seconds ~/ 60 % 60),
    two(seconds % 60),
  ].join(':');
}

/// Elapsed time derives from timestamps, never from the number of UI ticks.
class TrainingClock {
  TrainingClock({int seconds = 0, DateTime Function()? now})
    : _elapsed = Duration(seconds: seconds),
      _now = now ?? DateTime.now;
  final DateTime Function() _now;
  Duration _elapsed;
  DateTime? _start;
  DateTime? get deadline =>
      running && restId != null ? _start!.add(_restEnd - _elapsed) : null;
  Duration _restEnd = Duration.zero;
  String? restId;
  bool get running => _start != null;
  Duration get elapsed {
    final delta = running ? _now().difference(_start!) : Duration.zero;
    return _elapsed + (delta.isNegative ? Duration.zero : delta);
  }

  int get seconds => elapsed.inSeconds;
  int get remaining {
    final ms = (_restEnd - elapsed).inMilliseconds;
    return ms > 0 ? (ms + 999) ~/ 1000 : 0;
  }

  void resume() => _start ??= _now();
  void pause() {
    _elapsed = elapsed;
    _start = null;
  }

  void rest(String id, int duration) {
    if (duration <= 0) {
      skip();
      return;
    }
    restId = id;
    _restEnd = elapsed + Duration(seconds: duration);
  }

  void adjust(int delta) {
    if (restId == null) return;
    _restEnd += Duration(seconds: delta);
    if (remaining == 0) skip();
  }

  void skip() {
    restId = null;
    _restEnd = Duration.zero;
  }

  bool expire() {
    if (restId == null || remaining > 0) return false;
    skip();
    return true;
  }
}

/// Only comparable performed sets, retaining warm-up/working set ordinals.
/// Backdated editing must not surface a later performance as a previous one.
List<WorkoutSet> livePrevious({
  required Iterable<WorkoutSession> sessions,
  required String owner,
  required WorkoutSessionDraft draft,
  required WorkoutExerciseDraft entry,
}) {
  WorkoutSession? best;
  var matches = <WorkoutSet>[];
  for (final s in sessions) {
    if (s.ownerId != owner ||
        s.status != WorkoutStatus.completed ||
        s.id == draft.id ||
        s.date.compareTo(draft.date) > 0 ||
        (s.date.compareTo(draft.date) == 0 &&
            s.createdAt.isAfter(draft.createdAt)) ||
        (best != null && compareWorkoutHistory(s, best) >= 0)) {
      continue;
    }
    final sets = [
      for (final e in s.exercises)
        if (e.exerciseId == entry.exerciseId &&
            e.basisId == entry.basisId &&
            e.side == entry.side &&
            e.mode == entry.mode)
          for (final set in e.sets)
            if (set.performed) set,
    ];
    if (sets.isNotEmpty) {
      best = s;
      matches = sets;
    }
  }
  return matches;
}

WorkoutSet? liveAt(
  List<WorkoutSet> previous,
  WorkoutExerciseDraft entry,
  int index,
) {
  final kind = entry.sets[index].kind;
  final ordinal = entry.sets.take(index).where((s) => s.kind == kind).length;
  return previous.where((s) => s.kind == kind).elementAtOrNull(ordinal);
}

/// Never transplant performed sets or weights into a different movement.
/// A fresh catalog selection always gets fresh identifiers.
WorkoutSessionDraft substituteMovement(
  WorkoutSessionDraft draft,
  WorkoutExerciseDraft original,
  WorkoutCatalogOption option,
  WorkoutSide side,
  String Function() newId,
) {
  if (!draft.exercises.contains(original) ||
      original.sets.any((s) => s.performed)) {
    throw const FormatException(
      'Chỉ đổi được bài khi chưa thực hiện hiệp nào.',
    );
  }
  final existing = draft.exercises
      .where((e) => e != original && e.exerciseId == option.exerciseId)
      .fold<int>(0, (total, e) => total + e.sets.length);
  if (existing + original.sets.length > 100) {
    throw const FormatException('Bài thay thế vượt giới hạn 100 hiệp.');
  }
  final fresh = option.createEntry(entryId: newId(), side: side).withSets([
    for (final s in original.sets)
      WorkoutSetInput(
        id: newId(),
        mode: option.mode,
        kind: s.kind,
        performed: false,
      ),
  ]);
  return draft.withExercises([
    for (final e in draft.exercises)
      if (e == original) fresh else e,
  ]);
}
