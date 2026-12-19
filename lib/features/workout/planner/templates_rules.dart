import '../application/workout_catalog_option.dart';
import '../application/workout_library.dart';
import '../domain/workout.dart';
import 'book.dart';

/// Starter sessions are examples. Resolve every exercise against the live
/// catalog so an unavailable movement can never be silently substituted.
enum TemplateSplit {
  ppl('Push Pull Legs', ['Push', null, 'Pull', null, 'Legs', null, null]),
  upperLower('Upper Lower', [
    'Upper A',
    'Lower A',
    null,
    'Upper B',
    'Lower B',
    null,
    null,
  ]),
  fullBody('Full Body', [
    'Full Body A',
    null,
    'Full Body B',
    null,
    'Full Body C',
    null,
    null,
  ]),
  bro('Bro Split', ['Chest', 'Back', 'Legs', 'Shoulders', 'Arms', null, null]),
  arnold('Arnold Split', [
    'Chest & Back',
    'Shoulders & Arms',
    'Legs',
    'Chest & Back',
    'Shoulders & Arms',
    'Legs',
    null,
  ]),
  custom('Tự tạo chương trình', [null, null, null, null, null, null, null]);

  const TemplateSplit(this.title, this.week);
  final String title;
  final List<String?> week;
}

const _sessions = {
  'Push': [
    'bench-barbell',
    'incline-dumbbell-press',
    'seated-dumbbell-press',
    'lateral-raise',
    'triceps-pushdown',
  ],
  'Pull': [
    'lat-pulldown',
    'barbell-row',
    'seated-cable-row',
    'face-pull',
    'barbell-curl',
  ],
  'Legs': [
    'squat-barbell',
    'romanian-deadlift',
    'leg-press',
    'seated-leg-curl',
    'standing-calf-raise',
  ],
  'Upper A': [
    'bench-barbell',
    'lat-pulldown',
    'seated-dumbbell-press',
    'seated-cable-row',
  ],
  'Lower A': [
    'squat-barbell',
    'romanian-deadlift',
    'standing-calf-raise',
    'crunch',
  ],
  'Upper B': [
    'barbell-row',
    'incline-dumbbell-press',
    'lateral-raise',
    'triceps-pushdown',
  ],
  'Lower B': ['leg-press', 'hip-thrust', 'leg-extension', 'seated-leg-curl'],
  'Full Body A': ['squat-barbell', 'bench-barbell', 'lat-pulldown', 'crunch'],
  'Full Body B': [
    'romanian-deadlift',
    'seated-dumbbell-press',
    'seated-cable-row',
    'pushup-reps',
  ],
  'Full Body C': [
    'leg-press',
    'barbell-row',
    'incline-dumbbell-press',
    'glute-bridge',
  ],
  'Chest': ['bench-barbell', 'incline-dumbbell-press', 'pec-deck'],
  'Back': ['lat-pulldown', 'barbell-row', 'seated-cable-row'],
  'Shoulders': ['standing-barbell-press', 'lateral-raise', 'reverse-fly'],
  'Arms': [
    'barbell-curl',
    'triceps-pushdown',
    'cable-curl',
    'overhead-cable-extension',
  ],
  'Chest & Back': [
    'bench-barbell',
    'lat-pulldown',
    'incline-dumbbell-press',
    'seated-cable-row',
  ],
  'Shoulders & Arms': [
    'seated-dumbbell-press',
    'lateral-raise',
    'barbell-curl',
    'triceps-pushdown',
  ],
};

PlanMove planMoveFor(WorkoutCatalogOption option, WorkoutSide side) {
  if (option.retired || !option.allowedSides.contains(side)) {
    throw const FormatException('Hãy chọn bài và bên tập khả dụng.');
  }
  return PlanMove(
    exerciseId: option.exerciseId,
    basisId: option.basisId,
    side: side,
    name: option.displayName,
  );
}

WorkoutCatalogOption? planCatalogMatch(
  List<WorkoutCatalogOption> catalog,
  PlanMove move,
) => catalog
    .where(
      (o) =>
          !o.retired &&
          o.exerciseId == move.exerciseId &&
          o.basisId == move.basisId &&
          o.allowedSides.contains(move.side),
    )
    .singleOrNull;

/// Generate a single local draft per distinct session, including when the
/// same template is linked to two weekdays. No persistence on preview.
({PlanProgram program, List<PlanTemplate> templates, int missing}) prepareSplit(
  TemplateSplit split,
  List<WorkoutCatalogOption> catalog,
  String Function() newId,
) {
  final templates = <String, PlanTemplate>{};
  var missing = 0;
  for (final name in split.week.whereType<String>().toSet()) {
    final moves = <PlanMove>[];
    for (final slug in _sessions[name]!) {
      final option = catalog
          .where(
            (o) =>
                o.exerciseId == 'noura-ex-$slug-v1' &&
                o.allowedSides.contains(WorkoutSide.bilateral) &&
                WorkoutLibrary.describe(o) != null,
          )
          .singleOrNull;
      if (option == null) {
        missing++;
        continue;
      }
      moves.add(planMoveFor(option, WorkoutSide.bilateral));
    }
    templates[name] = PlanTemplate(id: newId(), name: name, moves: moves);
  }
  return (
    program: PlanProgram(
      id: newId(),
      name: split == TemplateSplit.custom ? '' : split.title,
      days: [for (final name in split.week) templates[name]?.id],
    ),
    templates: templates.values.toList(),
    missing: missing,
  );
}

String? validateTemplate(
  PlanTemplate template,
  List<WorkoutCatalogOption> catalog,
) {
  final name = template.name.trim();
  if (name.isEmpty || name.length > 60) {
    return 'Đặt tên mẫu từ 1 đến 60 ký tự.';
  }
  if (template.moves.isEmpty) {
    return 'Thêm ít nhất một bài tập.';
  }
  if (template.moves.length > 50) {
    return 'Mỗi mẫu có tối đa 50 mục bài tập.';
  }
  final perExercise = <String, int>{};
  final groups = <String, int>{};
  var total = 0;
  for (final move in template.moves) {
    final option = planCatalogMatch(catalog, move);
    if (option == null) {
      return '${move.name} không còn khả dụng. Hãy đổi hoặc bỏ bài.';
    }
    if (move.load.isNotEmpty) {
      if (option.mode == WorkoutLoadMode.repsOnly) {
        return '${move.name} chỉ ghi số lần.';
      }
      try {
        WorkoutLoad.parse(move.load);
      } on FormatException {
        return 'Hãy kiểm tra tạ mục tiêu của ${move.name}.';
      }
    }
    final count = move.sets + move.warmups;
    if (move.sets < 1 ||
        move.warmups < 0 ||
        count > 20 ||
        move.low < 1 ||
        move.high < move.low ||
        move.high > 1000 ||
        move.rest < 0 ||
        move.rest > 600 ||
        move.note.length > 240 ||
        move.group.length > 24) {
      return 'Kiểm tra số hiệp, lần, thời gian nghỉ và ghi chú của ${move.name}.';
    }
    total += count;
    perExercise.update(
      move.exerciseId,
      (n) => n + count,
      ifAbsent: () => count,
    );
    if (move.group.isNotEmpty) {
      groups.update(move.group, (n) => n + 1, ifAbsent: () => 1);
    }
  }
  if (total > 500 || perExercise.values.any((count) => count > 100)) {
    return 'Tối đa 100 hiệp cùng bài và 500 hiệp mỗi buổi.';
  }
  for (final entry in groups.entries) {
    if (entry.value == 1) {
      return 'Chọn thêm một bài cho Superset ${entry.key} hoặc bỏ ghép.';
    }
  }
  return null;
}
