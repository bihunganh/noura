import 'dart:convert';

import '../domain/workout.dart';
import '../domain/workout_summary.dart';
import 'workout_set_input.dart';

final class WorkoutExerciseDraft {
  WorkoutExerciseDraft({
    required this.entryId,
    required this.exerciseId,
    required this.displayName,
    required this.basisId,
    required this.side,
    required this.mode,
    this.catalogVersion,
    required List<WorkoutSetInput> sets,
  }) : sets = List.unmodifiable(sets);

  final String entryId;
  final String exerciseId;
  final String displayName;
  final String basisId;
  final WorkoutSide side;
  final WorkoutLoadMode mode;
  final String? catalogVersion;
  final List<WorkoutSetInput> sets;

  WorkoutExerciseDraft withSets(List<WorkoutSetInput> values) =>
      WorkoutExerciseDraft(
        entryId: entryId,
        exerciseId: exerciseId,
        displayName: displayName,
        basisId: basisId,
        side: side,
        mode: mode,
        catalogVersion: catalogVersion,
        sets: values,
      );

  Map<String, Object?> toJson() => {
    'entry_id': entryId,
    'exercise_id': exerciseId,
    'display_name': displayName,
    'basis_id': basisId,
    'side': side.name,
    'mode': mode.name,
    if (catalogVersion != null) 'catalog_version': catalogVersion,
    'sets': [
      for (final s in sets)
        {
          'id': s.id,
          'kind': s.kind.name,
          'performed': s.performed,
          'load': s.loadText.trim().isEmpty
              ? null
              : WorkoutLoad.parse(s.loadText).decimal,
          'reps': s.repsText.trim().isEmpty
              ? null
              : parseWorkoutReps(s.repsText),
        },
    ],
  };
}

/// Caller text is retained; serialization is canonical only after validation.
/// Audit createdAt is excluded from mutation payload and owned by the server.
final class WorkoutSessionDraft {
  WorkoutSessionDraft({
    required this.id,
    required this.date,
    required this.timezoneIana,
    required this.createdAt,
    this.title = '',
    required List<WorkoutExerciseDraft> exercises,
  }) : exercises = List.unmodifiable(exercises);

  final String id;
  final WorkoutDate date;
  final String timezoneIana;
  final DateTime createdAt;
  final String title;
  final List<WorkoutExerciseDraft> exercises;

  WorkoutSessionDraft withExercises(List<WorkoutExerciseDraft> values) =>
      WorkoutSessionDraft(
        id: id,
        date: date,
        timezoneIana: timezoneIana,
        createdAt: createdAt,
        title: title,
        exercises: values,
      );

  Map<String, Object?> toJson() => {
    'id': id,
    'date': date.value,
    'timezone': timezoneIana,
    'title': title.trim(),
    'exercises': [for (final e in exercises) e.toJson()],
  };

  // Raw comparison must also work for invalid/unfinished text buffers.
  String get editFingerprint => jsonEncode({
    'id': id,
    'date': date.value,
    'timezone': timezoneIana,
    'title': title,
    'exercises': [
      for (final e in exercises)
        {
          'entry': e.entryId,
          'exercise': e.exerciseId,
          'name': e.displayName,
          'basis': e.basisId,
          'side': e.side.name,
          'mode': e.mode.name,
          if (e.catalogVersion != null) 'catalog_version': e.catalogVersion,
          'sets': [
            for (final s in e.sets)
              [
                s.id,
                s.mode.name,
                s.kind.name,
                s.performed,
                s.loadText,
                s.repsText,
              ],
          ],
        },
    ],
  });

  WorkoutDraftValidation validate({
    required bool completing,
    required WorkoutDate today,
    WorkoutDate? retainedDate,
    required String ownerId,
  }) {
    final errors = <String, String>{};
    bool validId(String id) =>
        id.isNotEmpty && id == id.trim() && id.length <= 160;
    if (!validId(id)) errors['session'] = 'Sai định danh buổi tập.';
    if (title.trim().length > 160) {
      errors['title'] = 'Tên buổi tối đa 160 ký tự.';
    }
    if (timezoneIana.trim().isEmpty || !createdAt.isUtc) {
      errors['timezone'] = 'Thiếu múi giờ hoặc thời điểm UTC.';
    }
    if (!date.allowsWrite(today: today, retainedDate: retainedDate)) {
      errors['date'] =
          'Ngày tạo hoặc di chuyển buổi tập ngoài cửa sổ cho phép.';
    }
    if (exercises.length > 50) errors['exercises'] = 'Tối đa 50 mục bài tập.';
    final entryIds = <String>{};
    final setIds = <String>{};
    final counts = <String, int>{};
    final normalized = <WorkoutExercise>[];
    final warnings = <WorkoutIssue>[];
    for (final e in exercises) {
      if (!validId(e.entryId) ||
          !entryIds.add(e.entryId) ||
          !validId(e.exerciseId) ||
          !validId(e.basisId) ||
          e.displayName.trim().isEmpty) {
        errors['entry:${e.entryId}'] = 'Sai hoặc trùng định danh bài tập.';
      }
      if (e.catalogVersion != null && !validId(e.catalogVersion!)) {
        errors['entry:${e.entryId}'] =
            'Phiên bản danh mục bài tập không hợp lệ.';
      }
      counts.update(
        e.exerciseId,
        (n) => n + e.sets.length,
        ifAbsent: () => e.sets.length,
      );
      final rows = <WorkoutSet>[];
      for (final s in e.sets) {
        if (!setIds.add(s.id) || s.mode != e.mode) {
          errors['set:${s.id}'] = 'Trùng hiệp hoặc sai chế độ tải.';
        }
        final result = s.validate(requireComplete: completing);
        for (final field in result.fieldErrors.entries) {
          errors['set:${s.id}:${field.key}'] = field.value;
        }
        warnings.addAll(result.warnings);
        if (result.normalizedSet != null) rows.add(result.normalizedSet!);
      }
      if (errors.isEmpty) {
        normalized.add(
          WorkoutExercise(
            entryId: e.entryId,
            exerciseId: e.exerciseId,
            displayName: e.displayName,
            basisId: e.basisId,
            side: e.side,
            mode: e.mode,
            sets: rows,
          ),
        );
      }
    }
    final total = exercises.fold<int>(0, (n, e) => n + e.sets.length);
    if (total > 500 || counts.values.any((n) => n > 100)) {
      errors['sets'] = 'Tối đa 100 hiệp mỗi bài và 500 hiệp mỗi buổi.';
    }
    WorkoutSession? session;
    if (errors.isEmpty) {
      try {
        session = WorkoutSession(
          id: id,
          ownerId: ownerId,
          date: date,
          timezoneIana: timezoneIana,
          createdAt: createdAt,
          status: completing ? WorkoutStatus.completed : WorkoutStatus.draft,
          exercises: normalized,
        );
        warnings.addAll(session.warnings);
      } on FormatException catch (e) {
        errors['session'] = e.message;
      }
    }
    final unique = <String, WorkoutIssue>{};
    for (final w in warnings) {
      unique['${w.scope.name}:${w.resourceId}:${w.code}'] = w;
    }
    return WorkoutDraftValidation._(
      errors,
      unique.values.toList(),
      session != null && completing && errors.isEmpty
          ? WorkoutSummary.calculate(ownerId: ownerId, sessions: [session])
          : null,
    );
  }
}

final class WorkoutDraftValidation {
  WorkoutDraftValidation._(
    Map<String, String> errors,
    List<WorkoutIssue> warnings,
    this.summary,
  ) : errors = Map.unmodifiable(errors),
      warnings = List.unmodifiable(warnings);
  final Map<String, String> errors;
  final List<WorkoutIssue> warnings;
  final WorkoutSummary? summary;
}
