import '../domain/workout.dart';

/// Unsaved text buffer. No persistence or gateway success is implied.
final class WorkoutSetInput {
  const WorkoutSetInput({
    required this.id,
    required this.mode,
    required this.kind,
    required this.performed,
    this.loadText = '',
    this.repsText = '',
  });

  final String id;
  final WorkoutLoadMode mode;
  final WorkoutSetKind kind;
  final bool performed;
  final String loadText;
  final String repsText;

  WorkoutSetValidation validate({bool requireComplete = true}) {
    final errors = <String, String>{};
    WorkoutLoad? load;
    int? reps;
    if (id.trim().isEmpty || id != id.trim() || id.length > 160) {
      errors['id'] = 'Thiếu hoặc sai định danh hiệp.';
    }
    if (mode == WorkoutLoadMode.repsOnly) {
      if (loadText.trim().isNotEmpty) {
        errors['load'] = 'Hiệp tự trọng không có tải ngoài.';
      }
    } else if (loadText.trim().isEmpty) {
      if (requireComplete) errors['load'] = 'Nhập tổng tải ngoài (kg).';
    } else {
      try {
        load = WorkoutLoad.parse(loadText);
      } on FormatException catch (e) {
        errors['load'] = e.message;
      }
    }
    if (repsText.trim().isEmpty) {
      if (requireComplete) errors['reps'] = 'Nhập số lần thực hiện.';
    } else {
      try {
        reps = parseWorkoutReps(repsText);
      } on FormatException catch (e) {
        errors['reps'] = e.message;
      }
    }
    final complete =
        reps != null && (mode == WorkoutLoadMode.repsOnly || load != null);
    final set = errors.isEmpty && complete
        ? WorkoutSet(
            id: id,
            kind: kind,
            performed: performed,
            reps: reps,
            load: load,
          )
        : null;
    final warnings = <WorkoutIssue>[];
    if ((load?.hundredths ?? 0) > 30000) {
      warnings.add(
        WorkoutIssue(
          'load_high',
          WorkoutIssueScope.set,
          id,
          'Tải ngoài vượt 300 kg; hãy kiểm tra.',
        ),
      );
    }
    if ((reps ?? 0) > 30) {
      warnings.add(
        WorkoutIssue(
          'reps_high',
          WorkoutIssueScope.set,
          id,
          'Số lần vượt 30; hãy kiểm tra.',
        ),
      );
    }
    return WorkoutSetValidation._(errors, warnings, set);
  }
}

final class WorkoutSetValidation {
  WorkoutSetValidation._(
    Map<String, String> errors,
    List<WorkoutIssue> warnings,
    this.normalizedSet,
  ) : fieldErrors = Map.unmodifiable(errors),
      warnings = List.unmodifiable(warnings);

  final Map<String, String> fieldErrors;
  final List<WorkoutIssue> warnings;
  final WorkoutSet? normalizedSet;
  bool get hasBlockingErrors => fieldErrors.isNotEmpty;
}
