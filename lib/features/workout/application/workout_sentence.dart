import '../../assistant/application/vietnamese_draft.dart';
import '../domain/workout.dart';
import 'workout_catalog_option.dart';
import 'workout_draft_editor.dart';
import 'workout_guide_data.dart';
import 'workout_session_draft.dart';

/// A group of identical, performed working sets. The option is always taken
/// directly from the active catalog, never constructed from user input.
final class WorkoutSentenceGroup {
  const WorkoutSentenceGroup._(
    this.option,
    this.side,
    this.count,
    this.reps,
    this.load,
    this.inferredCount,
  );

  final WorkoutCatalogOption option;
  final WorkoutSide side;
  final int count;
  final int reps;
  final WorkoutLoad? load;
  final bool inferredCount;
}

// Keep the two equipment words distinct before Vietnamese accent folding.
// Plain "ta don" can match either and must go through the choice dialog.
String _equipment(String text) => text.replaceAllMapped(
  RegExp(r'\b(?:tạ|ta) +(đòn|đơn)(?=\s|$|[.,;:)])', caseSensitive: false),
  (m) => m[1]!.toLowerCase() == 'đòn' ? 'ta barbell' : 'ta dumbbell',
);

String _plainEquipment(String name) =>
    name.replaceAll(RegExp(r'\bta (?:barbell|dumbbell)\b'), 'ta don');

// Keep "tay sau qua đầu" together so the meal parser cannot read "sau qua" as six pieces.
String _fold(String text) =>
    normalizeVietnameseDraft(
          _equipment(text).replaceAll(
            RegExp(r'\btay +sau +qua +', caseSensitive: false),
            'tay sau-qua ',
          ),
        )
        .replaceAll(RegExp(r'\b1 ben\b'), 'mot ben')
        .replaceAll(RegExp(r'\b2 ben\b'), 'hai ben')
        .replaceAll(
          RegExp(r'\b1 (?=tay|chan|ta don|ta dumbbell|ta barbell)'),
          'mot ',
        )
        .replaceAll(
          RegExp(r'\b2 (?=tay|chan|ta don|ta dumbbell|ta barbell)'),
          'hai ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

String _name(String value) => value
    .replaceAll(RegExp(r'[\(\)\-]+'), ' ')
    .replaceAll(RegExp(r'\b(?:voi|bang|mot ben)\b'), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

const _plainPushUps = {'hit dat', 'chong day', 'push up', 'pushup'};

Set<String> _names(WorkoutCatalogOption option) {
  final full = _name(_fold(option.displayName));
  final equipment = _name(_fold(option.basisLabel));
  final names = {full, '$full $equipment'};
  if (option.mode == WorkoutLoadMode.repsOnly && _plainPushUps.contains(full)) {
    names.addAll(_plainPushUps);
  }
  if (full == 'day nguc thanh don' || full == 'bench press') {
    names.addAll({'day nguc thanh don', 'bench press'});
  }
  if (full == 'ganh ta' ||
      full == 'squat' ||
      full == 'squat thanh don' ||
      full == 'ganh ta thanh don') {
    names.addAll({'ganh ta', 'squat'});
  }
  return {...names, ...names.map(_plainEquipment)};
}

/// A choice belongs to one clause, never to all occurrences of the same name.
final class WorkoutNameQuestion extends FormatException {
  WorkoutNameQuestion(
    this.clause,
    List<WorkoutCatalogOption> options,
    String message,
  ) : choices = List.unmodifiable(options),
      super(message);

  final int clause;
  final List<WorkoutCatalogOption> choices;
}

// Match whole synonyms only against the current catalog revision.
final _aliases = {
  for (final entry in workoutGuides.entries)
    entry.key: {
      for (final alias in [
        entry.value.english,
        if (entry.key == 'noura-ex-dumbbell-curl-v1') 'cuốn tạ đơn',
        if (entry.key == 'noura-ex-leg-press-v1') ...['leg press', 'đạp chân'],
        ...entry.value.aliases.split(', '),
      ]) ...{_name(_fold(alias)), _plainEquipment(_name(_fold(alias)))},
    },
};

typedef _Entry = ({WorkoutCatalogOption option, WorkoutSide side});

_Entry _matchExercise(
  String raw,
  List<WorkoutCatalogOption> catalog,
  int clause,
  WorkoutCatalogOption? picked,
  Map<WorkoutCatalogOption, Set<String>> names,
) {
  final sideMatch = RegExp(
    r'(?:^| )(?:ben |tay |chan )?(trai|phai|hai ben)$',
  ).firstMatch(raw);
  final side = switch (sideMatch?[1]) {
    'trai' => WorkoutSide.left,
    'phai' => WorkoutSide.right,
    'hai ben' => WorkoutSide.bilateral,
    _ => null,
  };
  final name = _name(
    sideMatch == null ? raw : raw.substring(0, sideMatch.start),
  );
  if (name.isEmpty) {
    throw const FormatException(
      'Bạn tập bài nào? Hãy ghi tên bài trước số hiệp.',
    );
  }
  final candidates = catalog.where((option) {
    if (option.retired) return false;
    // A plain push-up is a complete name, even when only a variant is live.
    if (_plainPushUps.contains(name)) {
      return _names(option).contains(name);
    }
    if ((_aliases[option.exerciseId]?.contains(name) ?? false) &&
        workoutGuides[option.exerciseId]!.describes(option)) {
      return true;
    }
    return names
        .putIfAbsent(option, () => _names(option))
        .any(
          (text) =>
              text == name || (name.contains(' ') && text.startsWith('$name ')),
        );
  }).toList();
  if (candidates.isEmpty) {
    throw const FormatException(
      'Chưa nhận ra bài tập. Hãy dùng tên bài trong danh mục bên dưới.',
    );
  }
  // A filtered catalog cannot disambiguate this accentless equipment name.
  if (name == 'cuon ta don' && candidates.length == 1) {
    throw const FormatException(
      'Bạn dùng tạ đòn hay tạ đơn? Hãy ghi có dấu hoặc dùng tên bài trong danh mục.',
    );
  }
  if (candidates.length != 1 && !candidates.contains(picked)) {
    final choices = candidates
        .take(4)
        .map((o) => '${o.displayName} (${o.basisLabel})')
        .join(' hoặc ');
    throw WorkoutNameQuestion(
      clause,
      candidates,
      'Bạn muốn chọn bài nào? Hãy ghi rõ tên bài và thiết bị, ví dụ $choices.',
    );
  }
  final option = candidates.length == 1 ? candidates.single : picked!;
  final selected =
      side ??
      (option.allowedSides.length == 1 &&
              option.allowedSides.contains(WorkoutSide.bilateral)
          ? WorkoutSide.bilateral
          : null);
  if (selected == null || !option.allowedSides.contains(selected)) {
    final choices = option.allowedSides
        .map(
          (s) => switch (s) {
            WorkoutSide.left => 'bên trái',
            WorkoutSide.right => 'bên phải',
            WorkoutSide.bilateral => 'hai bên',
          },
        )
        .join(' hoặc ');
    throw FormatException(
      'Bạn tập ${option.displayName} bên nào? Thêm “$choices” sau tên bài.',
    );
  }
  return (option: option, side: selected);
}

// Only numeric amounts with explicit units are accepted. An x between two
// integers means sets x repetitions; a load must always carry its own unit.
String _units(String value) {
  return value
      .replaceAll('×', 'x')
      .replaceAll(
        RegExp(r'\b(?:ki lo gam|ki lo|ky lo|kilo|kilogam|kilogram)\b'),
        'kg',
      )
      .replaceAll(RegExp(r'(?:ky|ki|can|kgs)\b'), 'kg')
      .replaceAll(RegExp(r'sets?\b'), 'hiep')
      .replaceAll(RegExp(r'(?:reps?|cai)\b'), 'lan')
      .replaceAll(RegExp(r'\bmoi (?:hiep|lan)\b'), ' ')
      .replaceAll(RegExp(r'\b(?:lap lai|duoc)\b'), ' ')
      .replaceAll(RegExp(r'\bhiep chinh\b'), 'hiep')
      .replaceAllMapped(
        RegExp(r'(\d+)\s*x\s*(\d+)(?:\s*lan)?(?!\d|\s*kg)'),
        (m) => '${m[1]} hiep ${m[2]} lan',
      )
      .replaceAllMapped(
        RegExp(r'(kg|hiep)\s*x\s*(\d+)(?:\s*lan)?(?!\d|\s*kg)'),
        (m) => '${m[1]} ${m[2]} lan',
      )
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
}

WorkoutSentenceGroup _readGroup(_Entry entry, String value) {
  final option = entry.option;
  final name = option.displayName;
  final amounts = <String, String>{};
  final perHand = RegExp(r'\bkg moi (?:ben|tay)\b');
  final pair = perHand.hasMatch(value);
  if (pair &&
      (option.basisId != 'dumbbell-pair-total-kg-v1' ||
          entry.side != WorkoutSide.bilateral ||
          !(workoutGuides[option.exerciseId]?.describes(option) ?? false))) {
    throw FormatException(
      'Với $name, hãy ghi rõ mức tạ mỗi lần theo dụng cụ đã chọn.',
    );
  }
  final rest = value
      .replaceFirst(perHand, 'kg')
      .replaceAllMapped(RegExp(r'(\d+(?:[.,]\d+)?)\s*(kg|hiep|lan)'), (match) {
        final unit = match[2]!;
        if (amounts.containsKey(unit)) {
          throw FormatException(
            '$name có nhiều thông số trùng nhau. Tách mỗi nhóm hiệp bằng dấu chấm phẩy.',
          );
        }
        amounts[unit] = match[1]!;
        return ' ';
      })
      .replaceAll(RegExp(r'\b(?:voi|muc ta|moi|ta)\b'), ' ')
      .trim();
  if (rest.isNotEmpty) {
    throw FormatException(
      'Bạn kiểm tra lại số hiệp và số lần của $name nhé. ${option.mode == WorkoutLoadMode.repsOnly ? 'Ví dụ “2 hiệp 12 lần”.' : 'Ví dụ “3 hiệp 60 kg x 8 lần”.'}',
    );
  }
  final count = int.tryParse(amounts['hiep'] ?? '1');
  if (count == null || count < 1 || count > 100) {
    throw FormatException('$name cần từ 1 đến 100 hiệp.');
  }
  if (!amounts.containsKey('lan')) {
    throw FormatException('$name có bao nhiêu lần lặp mỗi hiệp?');
  }
  final reps = parseWorkoutReps(amounts['lan']!);
  final weight = amounts['kg'];
  if (option.mode == WorkoutLoadMode.externalTotal && weight == null) {
    throw FormatException('$name dùng mức tạ bao nhiêu kg mỗi lần?');
  }
  if (option.mode == WorkoutLoadMode.repsOnly && weight != null) {
    throw FormatException(
      '$name chỉ đếm số lần. Hãy bỏ phần kg hoặc chọn bài có tạ.',
    );
  }
  return WorkoutSentenceGroup._(
    option,
    entry.side,
    count,
    reps,
    weight == null
        ? null
        : pair
        ? WorkoutLoad.parse(
            workoutDecimal(WorkoutLoad.parse(weight).hundredths * 2),
          )
        : WorkoutLoad.parse(weight),
    !amounts.containsKey('hiep'),
  );
}

bool mentionsWorkoutToday(String raw) =>
    RegExp(r'\bhom nay\b').hasMatch(_fold(raw));

/// All clauses must be understood before a preview can be shown. Never skip
/// unrecognized fragments or infer a load, date, unilateral side or device.
List<WorkoutSentenceGroup> parseWorkoutSentence(
  String raw,
  List<WorkoutCatalogOption> catalog, {
  Map<int, WorkoutCatalogOption> selections = const {},
}) {
  if (raw.length > 500) {
    throw const FormatException('Hãy rút gọn còn tối đa 500 ký tự.');
  }
  final original = _fold(raw);
  if (RegExp(r'\bmoi (?:ben|tay)\b').hasMatch(original) &&
      RegExp(r'\btong (?:tai|cong)\b').hasMatch(original)) {
    throw const FormatException('Hãy ghi riêng mức tạ mỗi bên và tổng tải.');
  }
  final folded = original
      .replaceAllMapped(
        RegExp(r'\bmoi (?:ben|tay) (\d+(?:[.,]\d+)?)\s*(?:ky|ki|kg)\b'),
        (m) => '${m[1]} kg moi ben',
      )
      .replaceAllMapped(
        RegExp(r'\b(\d+) (?:hiep|sets?) ([a-z ]+?) moi (?:hiep|set) (?=\d)'),
        (m) => '${m[2]} ${m[1]} hiep moi hiep ',
      )
      .replaceAll(
        RegExp(r'\btong (?:tai|cong) (?=\d+(?:[.,]\d+)?\s*(?:ky|ki|kg)\b)'),
        '',
      );
  if (RegExp(r'[-−+–]\s*\d').hasMatch(folded)) {
    throw const FormatException(
      'Bạn kiểm tra lại số hiệp, số kg và số lần nhé.',
    );
  }
  final clauses = folded.replaceAllMapped(
    RegExp(r'(\d+[.,]\d+)|[,.;:\n]|\b(?:sau do|tiep theo|roi|va)\b'),
    (m) => m[1] ?? ';',
  );
  // Only share a stated load across an explicit first/next pair. Never
  // inherit it across exercise names or supply a missing number of reps.
  final text = clauses.replaceAllMapped(
    RegExp(
      r'\b(\d+(?:[.,]\d+)?\s*kg)\s*;\s*hiep dau (\d+) lan\s*;\s*hiep sau (\d+) lan(?=\s*(?:;|$))',
    ),
    (m) => '${m[1]} 1 hiep ${m[2]} lan;${m[1]} 1 hiep ${m[3]} lan',
  );
  final groups = <WorkoutSentenceGroup>[];
  _Entry? current;
  String amounts = '';
  var total = 0;
  final perExercise = <String, int>{};
  void finish() {
    final entry = current;
    if (entry == null) return;
    final group = _readGroup(entry, amounts);
    final id = entry.option.exerciseId;
    total += group.count;
    perExercise[id] = (perExercise[id] ?? 0) + group.count;
    if (total > 500 || perExercise[id]! > 100 || groups.length >= 50) {
      throw const FormatException(
        'Buổi tập vượt giới hạn 50 mục bài, 100 hiệp mỗi bài hoặc 500 hiệp cả buổi.',
      );
    }
    groups.add(group);
    amounts = '';
  }

  final names = <WorkoutCatalogOption, Set<String>>{};
  for (final (index, clause) in text.split(';').indexed) {
    var part = clause.trim();
    if (part.isEmpty) continue;
    part = part.replaceFirst(
      RegExp(
        // Keep "đá chân" after accent folding; only "đã" is filler.
        r'^(?:(?:hom nay|toi|minh|em|da(?! chan\b)|vua|tap|ghi|them|buoi tap|bai|giup|cho|lam|tiep) )+',
      ),
      '',
    );
    if (part == 'hom nay' || part == 'toi tap' || part == 'minh tap') {
      continue;
    }
    if (RegExp(r'^(?:nguc|lung|chan|tay|vai|bung)$').hasMatch(part)) {
      throw const FormatException(
        'Bạn đã tập bài nào cho nhóm cơ này? Chọn tên bài trong danh mục hoặc thay tên nhóm cơ bằng tên bài.',
      );
    }
    // Digits inside a registered name (e.g. M6A) are not load or reps.
    // Keep rejecting unrecognized numeric tokens instead of skipping them.
    var start = part.indexOf(RegExp(r'\d'));
    if (start >= 0) {
      for (final option in catalog) {
        if (option.retired) continue;
        final label = _fold(option.displayName);
        if (label.length <= start || !part.startsWith('$label ')) continue;
        if (!RegExp(r'\d').hasMatch(label)) continue;
        final next = part.indexOf(RegExp(r'\d'), label.length);
        if (next > start) start = next;
      }
    }
    final heading = (start < 0 ? part : part.substring(0, start))
        .trim()
        .replaceFirst(RegExp(r'\s+(?:voi|muc ta|tap|lam|gom)$'), '');
    final continuation =
        heading.isEmpty ||
        RegExp(r'^(?:moi hiep|moi set|voi|muc ta|ta|x|×)$').hasMatch(heading);
    if (!continuation) {
      finish();
      current = _matchExercise(
        heading,
        catalog,
        index,
        selections[index],
        names,
      );
      amounts = start < 0 ? '' : _units(part.substring(start));
      continue;
    }
    if (current == null) {
      throw const FormatException(
        'Bạn tập bài nào? Hãy ghi tên bài trước số hiệp.',
      );
    }
    final next = _units(part);
    if (amounts.contains('lan') &&
        (next.contains('lan') ||
            (next.contains('kg') && amounts.contains('kg')))) {
      finish();
    }
    amounts = '$amounts $next'.trim();
  }
  finish();
  if (groups.isEmpty) {
    throw const FormatException('Hãy nhập tên bài, số hiệp và số lần lặp.');
  }
  return List.unmodifiable(groups);
}

/// Apply the proposal to a temporary immutable buffer. Callers publish it in
/// a single edit only after rechecking the active editor and catalog.
WorkoutSessionDraft stageWorkoutSentence(
  WorkoutSessionDraft draft,
  List<WorkoutSentenceGroup> groups,
  WorkoutDraftEditor editor,
) {
  if (draft.exercises.isNotEmpty || groups.isEmpty) {
    throw const FormatException('Hãy bắt đầu bằng buổi tập mới.');
  }
  var next = draft;
  WorkoutSentenceGroup? previous;
  for (final group in groups) {
    if (previous?.option != group.option || previous?.side != group.side) {
      next = editor.addExercise(next, group.option, group.side);
    }
    final id = next.exercises.last.entryId;
    for (var i = 0; i < group.count; i++) {
      next = editor.addSet(next, id);
      next = editor.updateSet(
        next,
        id,
        next.exercises.last.sets.last.id,
        loadText: group.load?.decimal,
        repsText: group.reps.toString(),
        performed: true,
      );
    }
    previous = group;
  }
  return next;
}
