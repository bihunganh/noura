import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/draft_intent.dart';
import 'package:noura/features/workout/application/workout_sentence.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'workout_library_8007_test.dart' show catalogFixture;

void main() {
  final catalog = catalogFixture();
  test('Known curl without reps reaches the specific workout question', () {
    const text = 'Cuốn tạ đòn 10 kg';
    expect(draftClarification(text, workout: true), isNull);
    expect(
      () => parseWorkoutSentence(text, catalog),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'question',
          contains('bao nhiêu lần'),
        ),
      ),
    );
  });
  List<WorkoutSentenceGroup> review(String text) {
    final reason = draftClarification(
      text,
      workout: true,
      workoutNames: catalog.map((e) => e.displayName),
    );
    expect(reason, isNull, reason: text);
    return parseWorkoutSentence(text, catalog);
  }

  for (final item in [
    ('Barbell Curl 10kg x 10', 1, 10, '10.00'),
    ('Barbell Curl 10 kg × 10', 1, 10, '10.00'),
    ('cuốn tạ đòn 10 kg 10 lần', 1, 10, '10.00'),
    ('Cuốn tạ đòn 3 hiệp, mỗi hiệp 10 lần, tạ 10 kg', 3, 10, '10.00'),
    ('Cuốn tạ đòn 7,5kg × 8', 1, 8, '7.50'),
    ('Hôm nay mình cuốn tạ đòn 10 ký được 10 cái', 1, 10, '10.00'),
  ]) {
    test('workout shorthand ${item.$1}', () {
      final group = review(item.$1).single;
      expect(group.option.exerciseId, 'noura-ex-barbell-curl-v1');
      expect(group.count, item.$2);
      expect(group.reps, item.$3);
      expect(group.load!.decimal, item.$4);
    });
  }
  test('Two different set sizes keep a single explicitly given load', () {
    final groups = review('Cuốn tạ đòn 10 kg, hiệp đầu 10 lần, hiệp sau 8 lần');
    expect(groups.map((g) => g.reps), [10, 8]);
    expect(
      groups.every((g) => g.count == 1 && g.load!.decimal == '10.00'),
      isTrue,
    );
  });
  test('Bodyweight never inherits a previous exercise load', () {
    final groups = review('Cuốn tạ đòn 10 kg x 10, chống đẩy 12 lần');
    expect(groups.last.load, isNull);
    expect(groups.last.reps, 12);
  });
  test('A dumbbell curl cannot silently become a barbell curl', () {
    expect(
      () => parseWorkoutSentence('Cuốn tạ đơn 10 kg x 10', catalog),
      throwsFormatException,
    );
    final g = review('Cuốn tạ đơn bên trái 10 kg x 10').single;
    expect(g.side, WorkoutSide.left);
    expect(g.option.exerciseId, 'noura-ex-dumbbell-curl-v1');
    expect(g.load!.decimal, '10.00');
  });
  test('A missing equipment variant is not evidence for the other one', () {
    final filtered = catalog
        .where((o) => o.exerciseId != 'noura-ex-dumbbell-curl-v1')
        .toList();
    expect(
      () => parseWorkoutSentence('cuon ta don 10kg x10', filtered),
      throwsFormatException,
    );
    expect(
      parseWorkoutSentence('Cuốn tạ đòn 10kg x10', filtered).single.reps,
      10,
    );
  });
  test('Without accents ask which equipment', () {
    expect(
      () => review('cuon ta don 10kg x10'),
      throwsA(isA<WorkoutNameQuestion>()),
    );
  });
  for (final text in [
    'Cuốn tạ đòn 10 kg',
    'cuốn tay 10 x 10',
    'Cuốn tạ đòn 10 kg x 0',
    'Cuốn tạ đơn 10 kg mỗi bên x 10 lần',
  ]) {
    test('Never infer missing or unsupported quantities $text', () {
      expect(() => parseWorkoutSentence(text, catalog), throwsFormatException);
    });
  }
  test('Only explicitly named private exercises receive notation priority', () {
    expect(
      DraftIntentModel.instance.predict(
        'M6Curl 10 kg x 8',
        workoutNames: ['M6Curl'],
      ),
      DraftIntent.workout,
    );
    expect(
      DraftIntentModel.instance.predict('Tôi nặng 70 kg'),
      isNot(DraftIntent.workout),
    );
    for (final input in [
      'Đừng ghi Barbell Curl 10kg x 10',
      'Barbell Curl 10 kg x 10 rồi ăn cơm',
      'Ngày mai tập Barbell Curl 10kg x 10',
      'Barbell Curl 10kg x 10?',
    ]) {
      expect(draftClarification(input, workout: true), isNotNull);
    }
  });
}
