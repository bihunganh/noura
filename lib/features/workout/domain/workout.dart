/// Approved owner rules Q5-W1..W5. Server authorization is a separate boundary.
const workoutContractVersion = 'noura-workout-v1';

enum WorkoutLoadMode { externalTotal, repsOnly }

enum WorkoutSide { bilateral, left, right }

enum WorkoutSetKind { working, warmup }

enum WorkoutStatus { draft, completed }

enum WorkoutIssueScope { session, exercise, set }

/// Exact kilograms represented in hundredths. No floating-point arithmetic.
final class WorkoutLoad {
  const WorkoutLoad._(this.hundredths);

  factory WorkoutLoad.parse(String input) {
    final value = input.trim();
    if (!RegExp(r'^\d{1,4}([.,]\d{1,2})?$').hasMatch(value)) {
      throw const FormatException('Nhập kg với tối đa 2 chữ số thập phân.');
    }
    final parts = value.replaceAll(',', '.').split('.');
    final units =
        int.parse(parts[0]) * 100 +
        (parts.length == 2 ? int.parse(parts[1].padRight(2, '0')) : 0);
    if (units <= 0 || units > 100000) {
      throw const FormatException(
        'Tải ngoài phải lớn hơn 0 và tối đa 1000 kg.',
      );
    }
    return WorkoutLoad._(units);
  }

  final int hundredths;
  String get decimal => workoutDecimal(hundredths);
}

String workoutDecimal(int hundredths) =>
    '${hundredths ~/ 100}.${(hundredths % 100).toString().padLeft(2, '0')}';

int parseWorkoutReps(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d{1,4}$').hasMatch(value)) {
    throw const FormatException('Số lần phải là số nguyên từ 1 đến 1000.');
  }
  final reps = int.parse(value);
  if (reps < 1 || reps > 1000) {
    throw const FormatException('Số lần phải là số nguyên từ 1 đến 1000.');
  }
  return reps;
}

void _identifier(String value) {
  if (value.trim().isEmpty || value != value.trim() || value.length > 160) {
    throw const FormatException('Thiếu hoặc sai định danh tập luyện.');
  }
}

/// Calendar date, not an instant. UTC is used only for calendar arithmetic.
final class WorkoutDate implements Comparable<WorkoutDate> {
  WorkoutDate._(this.value, this.calendar);

  factory WorkoutDate.parse(String value) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
      throw const FormatException('Ngày tập không hợp lệ.');
    }
    final date = DateTime.tryParse('${value}T00:00:00Z');
    if (date == null ||
        date.year < 1 ||
        date.toIso8601String().split('T')[0] != value) {
      throw const FormatException('Ngày tập không hợp lệ.');
    }
    return WorkoutDate._(value, date);
  }

  final String value;
  final DateTime calendar;

  /// Caller must resolve today in the session's validated IANA timezone.
  /// Does not infer local today from UTC or implement server timezone validation.
  bool allowsWrite({required WorkoutDate today, WorkoutDate? retainedDate}) =>
      retainedDate?.value == value ||
      (compareTo(today) <= 0 &&
          calendar.difference(today.calendar).inDays >= -365);

  @override
  int compareTo(WorkoutDate other) => value.compareTo(other.value);
}

typedef WorkoutExerciseKey = ({
  String exerciseId,
  String basisId,
  WorkoutSide side,
  WorkoutLoadMode mode,
});

final class WorkoutSet {
  WorkoutSet({
    required this.id,
    required this.kind,
    required this.performed,
    required this.reps,
    this.load,
  }) {
    _identifier(id);
    if (reps < 1 || reps > 1000) {
      throw const FormatException('Số lần phải từ 1 đến 1000.');
    }
  }

  final String id;
  final WorkoutSetKind kind;
  final bool performed;
  final int reps;
  final WorkoutLoad? load;
  bool get eligibleWorking => performed && kind == WorkoutSetKind.working;
}

final class WorkoutExercise {
  WorkoutExercise({
    required this.entryId,
    required this.exerciseId,
    required this.displayName,
    required this.basisId,
    required this.side,
    required this.mode,
    required List<WorkoutSet> sets,
  }) : sets = List.unmodifiable(sets) {
    for (final value in [entryId, exerciseId, basisId]) {
      _identifier(value);
    }
    if (displayName.trim().isEmpty) {
      throw const FormatException('Thiếu tên bài tập.');
    }
    for (final set in this.sets) {
      if ((mode == WorkoutLoadMode.externalTotal) != (set.load != null)) {
        throw const FormatException('Tải không khớp chế độ bài tập.');
      }
    }
  }

  final String entryId;
  final String exerciseId;
  final String displayName;
  final String basisId;
  final WorkoutSide side;
  final WorkoutLoadMode mode;
  final List<WorkoutSet> sets;

  WorkoutExerciseKey get key =>
      (exerciseId: exerciseId, basisId: basisId, side: side, mode: mode);
}

final class WorkoutIssue {
  const WorkoutIssue(this.code, this.scope, this.resourceId, this.message);

  final String code;
  final WorkoutIssueScope scope;
  final String resourceId;
  final String message;
}

final class WorkoutSession {
  final String title;
  WorkoutSession({
    this.title = '',
    required this.id,
    required this.ownerId,
    required this.date,
    required this.timezoneIana,
    required this.createdAt,
    required this.status,
    required List<WorkoutExercise> exercises,
  }) : exercises = List.unmodifiable(exercises) {
    _identifier(id);
    _identifier(ownerId);
    // An IANA name must be resolved/validated by the gateway before use. This
    // guard only rejects missing metadata; it is not a timezone database.
    if (timezoneIana.trim().isEmpty || !createdAt.isUtc) {
      throw const FormatException('Thiếu múi giờ hoặc thời điểm UTC của buổi.');
    }
    if (exercises.length > 50) {
      throw const FormatException('Tối đa 50 mục bài tập mỗi buổi.');
    }
    final entryIds = <String>{};
    final setIds = <String>{};
    final counts = <String, int>{};
    var performedCount = 0;
    for (final exercise in this.exercises) {
      if (!entryIds.add(exercise.entryId)) {
        throw const FormatException('Trùng định danh mục bài tập.');
      }
      counts.update(
        exercise.exerciseId,
        (n) => n + exercise.sets.length,
        ifAbsent: () => exercise.sets.length,
      );
      for (final set in exercise.sets) {
        if (!setIds.add(set.id)) {
          throw const FormatException('Trùng định danh hiệp.');
        }
        if (set.performed) performedCount++;
      }
    }
    if (setIds.length > 500 || counts.values.any((n) => n > 100)) {
      throw const FormatException(
        'Vượt giới hạn số hiệp mỗi bài hoặc mỗi buổi.',
      );
    }
    if (status == WorkoutStatus.completed && performedCount == 0) {
      throw const FormatException('Cần ít nhất một hiệp đã thực hiện hợp lệ.');
    }
  }

  final String id;
  final String ownerId;
  final WorkoutDate date;
  final String timezoneIana;
  final DateTime createdAt;
  final WorkoutStatus status;
  final List<WorkoutExercise> exercises;

  /// Warnings describe the candidate session, including drafts. They never
  /// grant write permission; confirmation/backend revalidation is separate.
  List<WorkoutIssue> get warnings {
    final issues = <WorkoutIssue>[];
    final perExercise = <String, int>{};
    var working = 0;
    var volume = 0;
    for (final exercise in exercises) {
      for (final set in exercise.sets) {
        if ((set.load?.hundredths ?? 0) > 30000) {
          issues.add(
            WorkoutIssue(
              'load_high',
              WorkoutIssueScope.set,
              set.id,
              'Tải ngoài vượt 300 kg; hãy kiểm tra.',
            ),
          );
        }
        if (set.reps > 30) {
          issues.add(
            WorkoutIssue(
              'reps_high',
              WorkoutIssueScope.set,
              set.id,
              'Số lần vượt 30; hãy kiểm tra.',
            ),
          );
        }
        if (!set.eligibleWorking) continue;
        working++;
        perExercise.update(
          exercise.exerciseId,
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        volume += (set.load?.hundredths ?? 0) * set.reps;
      }
    }
    for (final entry in perExercise.entries) {
      if (entry.value > 10) {
        issues.add(
          WorkoutIssue(
            'exercise_sets_high',
            WorkoutIssueScope.exercise,
            entry.key,
            'Vượt 10 hiệp chính mỗi bài; hãy kiểm tra.',
          ),
        );
      }
    }
    if (working > 40) {
      issues.add(
        WorkoutIssue(
          'session_sets_high',
          WorkoutIssueScope.session,
          id,
          'Vượt 40 hiệp chính mỗi buổi; hãy kiểm tra.',
        ),
      );
    }
    if (volume > 5000000) {
      issues.add(
        WorkoutIssue(
          'volume_high',
          WorkoutIssueScope.session,
          id,
          'Tải ngoài vượt 50000 kg·rep mỗi buổi; hãy kiểm tra.',
        ),
      );
    }
    return List.unmodifiable(issues);
  }
}
