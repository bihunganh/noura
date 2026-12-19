import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/draft_intent.dart';
import 'package:noura/features/assistant/application/module_request.dart';
import 'package:noura/features/assistant/application/module_text.dart';
import 'package:noura/features/assistant/application/review_assistant.dart';
import 'package:noura/features/assistant/domain/assistant_intent.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'review_assistant_test.dart' show setupCase;

void main() {
  for (final q in [
    'Đừng giúp mình ghi 3 hiệp',
    'Chưa hề uống 200 ml sữa',
    'Mình sắp chống đẩy 2 hiệp',
    'Mình định đi tập squat',
    'Mình có nên ghi 2 quả trứng không',
    'Chống đẩy 2 hiệp rồi ăn 2 quả trứng',
    'ăn một quả chuối？',
  ]) {
    test('ambiguous request $q', () {
      for (final workout in [true, false]) {
        expect(draftClarification(q, workout: workout), isNotNull);
      }
    });
  }
  test('natural statements pass to domain parsers', () {
    for (final q in [
      'Sáng nay mình ăn 2 quả trứng luộc và một chén cơm',
      'Sang nay minh an 2 qua trung luoc va mot chen com',
      'Mình ăn một hũ sữa chua',
      'Mình ăn một hũ sữa chua không đường',
    ]) {
      expect(draftClarification(q, workout: false), isNull, reason: q);
    }
    expect(
      draftClarification(
        'Hôm nay mình đẩy ngực 60 ký 3 hiệp mỗi hiệp 10 lần rồi chống đẩy 2 hiệp 12 lần',
        workout: true,
      ),
      isNull,
    );
  });
  test('no ACT on plans, negatives or questions', () async {
    final a = await setupCase(0);
    for (final q in [
      'Thêm hiệp chính 12 lần được không',
      'Đừng ghi cân nặng 70 kg',
      'Ghi cân nặng 70 kg ngày 1/1/2026?',
      'Thêm 100 g cơm được không',
      'Không muốn ghi 1 hiệp',
    ]) {
      expect(ModuleRequest.fromChat(a.scope, q), isNull, reason: q);
      expect(
        ReviewAssistant(a.scope).classify(q),
        AssistantIntent.clarify,
        reason: q,
      );
    }
  });
  test('ACT keeps explicit date and per repetition load', () {
    final w = parseWeightSentence(
      'Ghi cân nặng bảy mươi ký rưỡi ngày 15/12/2026',
    );
    expect(w.weight.decimal, '70.50');
    expect(w.day.value, '2026-12-15');
    final set = parseSetSentence(
      'Thêm một hiệp chính với tạ mười ký mười lần',
      WorkoutLoadMode.externalTotal,
    );
    expect(set.load!.decimal, '10.00');
    expect(set.reps, 10);
    expect(
      () => parseWeightSentence('Ghi cân nặng 70,2 ký rưỡi ngày 15/12/2026'),
      throwsFormatException,
    );
  });
}
