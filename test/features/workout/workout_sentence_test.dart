import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/review_assistant.dart'
    show foldVietnamese;
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_draft_editor.dart';
import 'package:noura/features/workout/application/workout_sentence.dart';
import 'package:noura/features/workout/domain/workout.dart';

import 'workout_library_8007_test.dart' show catalogFixture;

WorkoutCatalogOption _option(
  String name,
  String equipment, {
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
  Set<WorkoutSide> sides = const {WorkoutSide.bilateral},
  bool retired = false,
}) => WorkoutCatalogOption(
  exerciseId: 'exercise-$name',
  displayName: name,
  catalogVersion: 'rev-1',
  basisId: 'equipment-$equipment',
  basisLabel: equipment,
  mode: mode,
  allowedSides: sides,
  retired: retired,
);

void main() {
  final full = catalogFixture();
  test(
    'A spoken per-hand load is valid only for a verified simultaneous pair',
    () {
      for (final raw in [
        'Dumbbell bench press hai hiệp, mỗi hiệp mười lần, mỗi bên mười hai phẩy năm ký.',
        'Dumbbell bench press 2 hiệp 10 lần 12,5 kg mỗi tay',
      ]) {
        final g = parseWorkoutSentence(raw, full).single;
        expect((g.load!.decimal, g.count, g.reps), ('25.00', 2, 10));
      }
      for (final raw in [
        'Dumbbell bench press tổng tải 20 kg mỗi tay 8 lần',
        'Squat 3 hiệp 10 lần 20 kg mỗi bên',
        'Dumbbell bench press 8 lần mỗi bên 550 kg',
      ]) {
        expect(() => parseWorkoutSentence(raw, full), throwsFormatException);
      }
    },
  );
  test(
    'Spoken set count first, explicit load per repetition and ambiguity',
    () {
      final squat = parseWorkoutSentence(
        'Ba hiệp squat mỗi hiệp tám lần với bảy mươi ký.',
        full,
      ).single;
      expect((squat.count, squat.reps, squat.load!.decimal), (3, 8, '70.00'));
      final press = parseWorkoutSentence(
        'Hôm nay barbell bench press một set tám rep tổng tải sáu mươi ký.',
        full,
      ).single;
      expect((press.count, press.reps, press.load!.decimal), (1, 8, '60.00'));
      for (final raw in [
        'Sáu mươi hai phẩy năm ký tám lần.',
        'Squat 2 hiệp 8 lần mỗi bên 20 kg',
        'Squat 2 hiệp tổng cộng 20 lần 60 kg',
      ]) {
        expect(
          () => parseWorkoutSentence(raw, full),
          throwsFormatException,
          reason: raw,
        );
      }
    },
  );
  test(
    'Short leg press aliases require the active exercise and a matching rule',
    () {
      for (final alias in ['leg press', 'dap chan', 'đạp chân']) {
        final sentence =
            'Squat 40 kg 2 hiep 8 lan roi $alias 40 kg 2 hiep 10 lan';
        final groups = parseWorkoutSentence(sentence, full);
        expect(groups.last.option.exerciseId, 'noura-ex-leg-press-v1');
        expect(groups.last.load!.decimal, '40.00');
        expect(groups.last.reps, 10);
        expect(
          () => parseWorkoutSentence(
            sentence,
            full.where((o) => o.exerciseId != 'noura-ex-leg-press-v1').toList(),
          ),
          throwsFormatException,
        );
      }
    },
  );
  test('Spoken aliases, units and live per-clause disambiguation', () {
    const text =
        'hom nay minh day nguc 60 ky 3 hiep moi hiep 10 lan roi chong day 2 hiep 12 lan';
    expect(
      () => parseWorkoutSentence(text, full),
      throwsA(isA<WorkoutNameQuestion>()),
    );
    final parsed = parseWorkoutSentence(
      text,
      full,
      selections: {0: full.first},
    );
    expect(parsed.map((g) => g.reps), [10, 12]);
    expect(parsed.map((g) => g.count), [3, 2]);
    expect(
      () => parseWorkoutSentence(text, full, selections: {0: full[1]}),
      throwsFormatException,
    );
    final english = parseWorkoutSentence(
      'rdl 40 cân 3 sets 8 reps rồi pushup 2 hiệp 10 cái',
      full,
    );
    expect(english.first.option.exerciseId, 'noura-ex-romanian-deadlift-v1');
    expect(english.first.load!.decimal, '40.00');
    expect(english.last.option.exerciseId, 'noura-ex-pushup-reps-v1');
  });
  test(
    'Every current Vietnamese catalog name is recognized or explicitly disambiguated',
    () {
      for (final entry in full) {
        final side = entry.allowedSides.contains(WorkoutSide.left)
            ? ' bên trái'
            : '';
        final amount = entry.mode == WorkoutLoadMode.externalTotal
            ? ' 10 kg'
            : '';
        for (final label in [
          entry.displayName,
          foldVietnamese(entry.displayName),
        ]) {
          final text = '$label$side$amount 3 hiệp 10 lần';
          final g = parseWorkoutSentence(
            text,
            full,
            selections: {0: entry},
          ).single;
          expect(g.option, same(entry), reason: text);
          expect(g.count, 3);
          expect(g.reps, 10);
        }
      }
    },
  );
  final bench = _option('Đẩy ngực với thanh đòn', 'Thanh đòn');
  final press = _option('Đẩy ngực', 'Máy đẩy');
  final push = _option('Chống đẩy', 'Tự trọng', mode: WorkoutLoadMode.repsOnly);
  final row = _option(
    'Kéo tạ đơn một bên',
    'Tạ đơn',
    sides: {WorkoutSide.left, WorkoutSide.right},
  );
  final squat = _option(
    'Squat với thanh đòn',
    'Tổng thanh đòn và bánh tạ (kg)',
  );
  final options = [
    bench,
    push,
    row,
    squat,
    _option('Bài cũ', 'Máy', retired: true),
  ];
  test('Four catalog names, alias resolution and no implied set splits', () {
    final parsed = parseWorkoutSentence(
      'Squat 80 kg x 8; gánh tạ 60 ký 10 lần; đẩy ngực 60 ký 8 lần; chống đẩy 30 lần; kéo tạ đơn bên trái 10 ký 8 lần; kéo tạ đơn bên phải 12 ký 8 lần',
      options,
    );
    expect(parsed.map((g) => g.option), [squat, squat, bench, push, row, row]);
    expect(parsed.map((g) => g.reps), [8, 10, 8, 30, 8, 8]);
    expect(parsed.every((g) => g.count == 1), isTrue);
    expect(parsed[4].side, WorkoutSide.left);
    expect(parsed[5].side, WorkoutSide.right);
  });
  test('Plain push-ups never stand for the elevated variant', () {
    final elevated = _option(
      'Chống đẩy kê cao tay',
      'Tự trọng',
      mode: WorkoutLoadMode.repsOnly,
    );
    final live = [elevated, ...options];
    for (final name in ['chống đẩy', 'chong day', 'hit dat', 'push up']) {
      final raw = 'Hom nay minh $name 3 hiep moi hiep 12 lan';
      final group = parseWorkoutSentence(raw, live).single;
      expect(group.option, same(push));
      expect(group.count, 3);
      expect(group.reps, 12);
      expect(group.load, isNull);
      expect(
        () => parseWorkoutSentence(raw, [elevated]),
        throwsFormatException,
      );
      expect(
        () => parseWorkoutSentence(raw, [...live, push]),
        throwsFormatException,
      );
    }
    expect(
      parseWorkoutSentence('Chống đẩy kê cao tay 10 lần', live).single.option,
      same(elevated),
    );
    expect(
      () => parseWorkoutSentence('Chống đẩy 10 kg x 10', live),
      throwsFormatException,
    );
  });

  test('Dictation placeholder keeps the repetition clause after a comma', () {
    final group = parseWorkoutSentence(
      'Hôm nay mình chống đẩy 3 hiệp, mỗi hiệp 12 lần',
      options,
    ).single;
    expect(group.option, same(push));
    expect(group.count, 3);
    expect(group.reps, 12);
    final press = parseWorkoutSentence(
      'Hôm nay mình tập đẩy ngực với thanh đòn 3 hiệp mỗi hiệp 8 lần 60 ký',
      options,
    ).single;
    expect(press.option, same(bench));
    expect(press.count, 3);
    expect(press.reps, 8);
    expect(press.load!.decimal, '60.00');
  });

  test(
    'Spoken multi-exercise workout resolves only live options and exact amounts',
    () {
      final groups = parseWorkoutSentence(
        'Hôm nay mình tập đẩy ngực ba hiệp mỗi hiệp tám lần sáu mươi ký rồi hít đất hai hiệp mỗi hiệp mười hai lần',
        options,
      );
      expect(groups, hasLength(2));
      expect(groups.first.option, same(bench));
      expect(groups.first.count, 3);
      expect(groups.first.reps, 8);
      expect(groups.first.load!.decimal, '60.00');
      expect(groups.last.option, same(push));
      expect(groups.last.count, 2);
      expect(groups.last.reps, 12);
      expect(groups.last.load, isNull);
      var id = 0;
      final editor = WorkoutDraftEditor(newId: () => 'item-${id++}');
      final start = editor.newSession(
        date: WorkoutDate.parse('2026-12-15'),
        timezoneIana: 'Asia/Ho_Chi_Minh',
        createdAt: DateTime.utc(2026, 12, 15),
        title: 'Thân trên',
      );
      final next = stageWorkoutSentence(start, groups, editor);
      expect(start.exercises, isEmpty);
      expect(next.id, start.id);
      expect(next.title, start.title);
      expect(next.date, start.date);
      expect(next.createdAt, start.createdAt);
      expect(next.timezoneIana, start.timezoneIana);
      expect(next.exercises.first.sets, hasLength(3));
      expect(next.exercises.first.catalogVersion, bench.catalogVersion);
      expect(next.exercises.last.sets, hasLength(2));
      expect(next.exercises.last.sets.first.loadText, isEmpty);
      final sets = next.exercises.expand((e) => e.sets);
      expect(
        sets.every((s) => s.performed && s.kind == WorkoutSetKind.working),
        isTrue,
      );
      expect(sets.map((s) => s.id).toSet(), hasLength(5));
      expect(
        () => stageWorkoutSentence(next, groups, editor),
        throwsFormatException,
      );
    },
  );

  test(
    'Repeated loads and unilateral details preserve the order and decimal comma',
    () {
      final parsed = parseWorkoutSentence(
        'Đẩy ngực 60,5 kg × 8 lần, 65kg x 6; Kéo tạ đơn bên trái 3x8 12kg\nKéo tạ đơn bên phải 12 kg 3 hiệp mỗi hiệp 8 lần',
        options,
      );
      expect(parsed.map((e) => e.load!.decimal), [
        '60.50',
        '65.00',
        '12.00',
        '12.00',
      ]);
      expect(parsed.map((e) => e.count), [1, 1, 3, 3]);
      expect(parsed.map((e) => e.reps), [8, 6, 8, 8]);
      expect(parsed[2].side, WorkoutSide.left);
      expect(parsed[3].side, WorkoutSide.right);
    },
  );
  test('Ask for the equipment instead of guessing between similar names', () {
    final catalog = [bench, press];
    expect(
      () => parseWorkoutSentence('Đẩy ngực 40 kg x 10', catalog),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'question',
          allOf(contains('Thanh đòn'), contains('Máy đẩy')),
        ),
      ),
    );
    expect(
      parseWorkoutSentence(
        'Đẩy ngực với thanh đòn 40 kg x 10',
        catalog,
      ).single.option,
      same(bench),
    );
    expect(
      parseWorkoutSentence(
        'Đẩy ngực máy đẩy 40 kg x 10',
        catalog,
      ).single.option,
      same(press),
    );
  });
  for (final text in [
    '',
    'Đẩy ngực 60kg',
    'Đẩy ngực 3 hiệp 8 lần',
    'Đẩy ngực 3 hiệp 8 lần 60',
    'Chống đẩy 20 kg x 5 lần',
    'Chống đẩy 1 hiệp 0 lần',
    'Chống đẩy 2 hiệp 10 lần; bài cũ 12 kg x 10',
    'Kéo tạ đơn 10 kg x 6 lần',
    'Kéo tạ đơn hai bên 10 kg x 6 lần',
    'Đẩy ngực bên trái 10 kg x 6 lần',
    'Đẩy ngực 60.123kg x 4',
    'Đẩy ngực 1001 kg x 4',
    'Đẩy ngực -60 kg x 4',
    'Hôm qua mình tập đẩy ngực 60kg x 5',
    'Đẩy ngực 3 hiệp 10 lần 60 kg rồi bài không có 12 lần',
    'Chống đẩy 101 hiệp 5 lần',
    'Đẩy ngực 90 hiệp 40 kg x 6; Đẩy ngực 11 hiệp 35 kg x 5',
    'Chống đẩy 2 hiệp 10 lần rồi xóa buổi cũ',
  ]) {
    test('Reject incomplete, unsupported or ambiguous input • $text', () {
      expect(() => parseWorkoutSentence(text, options), throwsFormatException);
    });
  }
}
