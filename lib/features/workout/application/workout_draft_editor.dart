import '../domain/workout.dart';
import 'workout_catalog_option.dart';
import 'workout_session_draft.dart';
import 'workout_set_input.dart';

/// Raw-buffer operations only. Catalog objects are not publication/permission
/// proof; preview/server must recheck authoritative catalog and all Q5 rules.
final class WorkoutDraftEditor {
  const WorkoutDraftEditor({required this.newId});
  final String Function() newId;

  WorkoutSessionDraft newSession({
    required WorkoutDate date,
    required String timezoneIana,
    required DateTime createdAt,
    String title = '',
  }) => WorkoutSessionDraft(
    id: _id(const []),
    date: date,
    timezoneIana: timezoneIana,
    createdAt: createdAt,
    title: title,
    exercises: const [],
  );

  WorkoutSessionDraft details(
    WorkoutSessionDraft d, {
    String? title,
    WorkoutDate? date,
  }) => WorkoutSessionDraft(
    id: d.id,
    date: date ?? d.date,
    timezoneIana: d.timezoneIana,
    createdAt: d.createdAt,
    title: title ?? d.title,
    exercises: d.exercises,
  );

  String _id(Iterable<String> existing) {
    final id = newId();
    if (id.trim().isEmpty ||
        id != id.trim() ||
        id.length > 160 ||
        existing.contains(id)) {
      throw const FormatException('Invalid or duplicate generated identity');
    }
    return id;
  }

  WorkoutExerciseDraft _entry(WorkoutSessionDraft draft, String id) {
    final entries = draft.exercises.where((e) => e.entryId == id).toList();
    if (entries.length != 1) {
      throw const FormatException('Missing/ambiguous entry');
    }
    return entries.single;
  }

  WorkoutSessionDraft _replace(WorkoutSessionDraft d, WorkoutExerciseDraft e) =>
      d.withExercises([
        for (final old in d.exercises)
          if (old.entryId == e.entryId) e else old,
      ]);

  static bool canAddSet(WorkoutSessionDraft d, WorkoutExerciseDraft e) =>
      d.exercises.fold<int>(0, (n, entry) => n + entry.sets.length) < 500 &&
      d.exercises
              .where((entry) => entry.exerciseId == e.exerciseId)
              .fold<int>(0, (n, entry) => n + entry.sets.length) <
          100;

  WorkoutSessionDraft addExercise(
    WorkoutSessionDraft d,
    WorkoutCatalogOption option,
    WorkoutSide side,
  ) {
    if (d.exercises.length >= 50) {
      throw const FormatException('Exercise entry limit');
    }
    final entry = option.createEntry(
      entryId: _id(d.exercises.map((e) => e.entryId)),
      side: side,
    );
    return d.withExercises([...d.exercises, entry]);
  }

  WorkoutSessionDraft removeExercise(
    WorkoutSessionDraft d,
    String entryId, {
    bool discardSets = false,
  }) {
    final entry = _entry(d, entryId);
    if (entry.sets.isNotEmpty && !discardSets) {
      throw const FormatException('Confirm dropping buffered sets');
    }
    return d.withExercises(
      d.exercises.where((e) => e.entryId != entryId).toList(),
    );
  }

  WorkoutSessionDraft addSet(WorkoutSessionDraft d, String entryId) {
    final entry = _entry(d, entryId);
    if (!canAddSet(d, entry)) throw const FormatException('Set count limit');
    final id = _id(d.exercises.expand((e) => e.sets).map((s) => s.id));
    // UI default only: a new blank working row is NOT performed until marked.
    return _replace(
      d,
      entry.withSets([
        ...entry.sets,
        WorkoutSetInput(
          id: id,
          mode: entry.mode,
          kind: WorkoutSetKind.working,
          performed: false,
        ),
      ]),
    );
  }

  WorkoutSessionDraft duplicateSet(
    WorkoutSessionDraft d,
    String entryId,
    String setId,
  ) {
    final entry = _entry(d, entryId);
    final source = entry.sets.where((s) => s.id == setId).toList();
    if (source.length != 1 || !canAddSet(d, entry)) {
      throw const FormatException('Cannot duplicate set');
    }
    final id = _id(d.exercises.expand((e) => e.sets).map((s) => s.id));
    final s = source.single;
    return _replace(
      d,
      entry.withSets([
        for (final old in entry.sets) ...[
          old,
          if (identical(old, s))
            WorkoutSetInput(
              id: id,
              mode: s.mode,
              kind: s.kind,
              performed: s.performed,
              loadText: s.loadText,
              repsText: s.repsText,
            ),
        ],
      ]),
    );
  }

  WorkoutSessionDraft removeSet(
    WorkoutSessionDraft d,
    String entryId,
    String setId,
  ) {
    final entry = _entry(d, entryId);
    if (entry.sets.where((s) => s.id == setId).length != 1) {
      throw const FormatException('Missing/ambiguous set');
    }
    return _replace(
      d,
      entry.withSets(entry.sets.where((s) => s.id != setId).toList()),
    );
  }

  WorkoutSessionDraft updateSet(
    WorkoutSessionDraft d,
    String entryId,
    String setId, {
    String? loadText,
    String? repsText,
    WorkoutSetKind? kind,
    bool? performed,
  }) {
    final entry = _entry(d, entryId);
    final rows = entry.sets.where((s) => s.id == setId).toList();
    if (rows.length != 1) throw const FormatException('Missing/ambiguous set');
    final s = rows.single;
    final changed = WorkoutSetInput(
      id: s.id,
      mode: s.mode,
      kind: kind ?? s.kind,
      performed: performed ?? s.performed,
      loadText: loadText ?? s.loadText,
      repsText: repsText ?? s.repsText,
    );
    return _replace(
      d,
      entry.withSets([
        for (final old in entry.sets)
          if (identical(old, s)) changed else old,
      ]),
    );
  }
}

/// Prepared by the application listener, never by widget build. Missing or
/// duplicate IDs deliberately omit validations so existing cards fail closed.
final class WorkoutEditorFields {
  WorkoutEditorFields(
    WorkoutSessionDraft draft, {
    required bool requireComplete,
  }) {
    final entryCounts = <String, int>{}, setCounts = <String, int>{};
    for (final e in draft.exercises) {
      entryCounts.update(e.entryId, (n) => n + 1, ifAbsent: () => 1);
      for (final s in e.sets) {
        setCounts.update(s.id, (n) => n + 1, ifAbsent: () => 1);
      }
    }
    final fields = <String, Map<String, WorkoutSetValidation>>{};
    final additions = <String, bool>{};
    bool validId(String id) =>
        id.trim().isNotEmpty && id == id.trim() && id.length <= 160;
    for (final e in draft.exercises) {
      if (entryCounts[e.entryId] != 1 || !validId(e.entryId)) continue;
      fields[e.entryId] = Map.unmodifiable({
        for (final s in e.sets)
          if (setCounts[s.id] == 1 && validId(s.id) && s.mode == e.mode)
            s.id: s.validate(requireComplete: requireComplete),
      });
      additions[e.entryId] = WorkoutDraftEditor.canAddSet(draft, e);
    }
    validations = Map.unmodifiable(fields);
    canAddSets = Map.unmodifiable(additions);
    canAddExercise = draft.exercises.length < 50;
  }
  late final Map<String, Map<String, WorkoutSetValidation>> validations;
  late final Map<String, bool> canAddSets;
  late final bool canAddExercise;
}
