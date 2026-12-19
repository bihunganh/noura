import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/domain/assistant_intent.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/progress/domain/progress.dart';
import '../progress_review/review_test_support.dart';

void main() {
  test('Provider cannot supply authority or change action type', () {
    final p = IntentPlan([IntentToken.meal, IntentToken.add]);
    expect(p.validate({'version': 1, 'intent': 'food'}), AssistantIntent.food);
    for (final invalid in [
      null,
      {'version': 1, 'intent': 'execute'},
      {'version': 1, 'intent': 'food', 'owner': 'B'},
      {'version': 1, 'intent': 'weight'},
      {'version': 1, 'intent': 'food', 'confirmed': true},
    ]) {
      expect(() => p.validate(invalid), throwsFormatException);
    }
    expect(() => IntentPlan([]), throwsFormatException);
  });
  test('M1 limits, no meal 9, no future date', () {
    FoodInput parse(String q, {String day = '2026-12-12', int meal = 2}) =>
        FoodInput(
          query: 'cơm',
          quantity: q,
          day: day,
          today: DateTime(2026, 12, 12),
          meal: meal,
        );
    expect(parse('5000').grams.decimal, '5000.0000');
    for (final q in ['-1', '5001', '0', '1.00001']) {
      expect(() => parse(q), throwsFormatException);
    }
    expect(() => parse('150', meal: 9), throwsFormatException);
    expect(() => parse('150', day: '2026-12-13'), throwsFormatException);
  });
  test('M2 respects load mode and reps', () {
    for (final reps in ['0', '-8', '1.3', '1001']) {
      expect(
        () => WorkingSetInput(
          repetitions: reps,
          mode: WorkoutLoadMode.repsOnly,
          load: null,
        ),
        throwsFormatException,
      );
    }
    expect(
      () => WorkingSetInput(
        repetitions: '8',
        mode: WorkoutLoadMode.repsOnly,
        load: WorkoutLoad.parse('80'),
      ),
      throwsFormatException,
    );
  });
  test(
    'M3 patch changes weight only, retains id, waist and timezone',
    () async {
      final s = mock(0), c = ReviewController(s);
      await c.select(s.selection);
      final snap = c.progress.value!.snapshot;
      final old = snap.metrics.first;
      final proposal = WeightInput(old.date, '75.25').propose(
        snapshot: snap,
        today: ProgressDate.parse('2026-12-12'),
        timezone: 'Asia/Ho_Chi_Minh',
        newId: () => throw StateError('no new ID'),
      );
      expect(proposal.id, old.id);
      expect(proposal.waist, old.waist);
      expect(proposal.timezoneSnapshot, old.timezoneSnapshot);
      expect(proposal.version, old.version + 1);
      c.dispose();
    },
  );
  test(
    'lease cannot be reused on refresh or a new session of the same owner',
    () async {
      final s = mock(0), c = ReviewController(s);
      final b = ReviewSessionPhaseBridge(c);
      void bind() =>
          b.bindSession(ReviewHostSession(ownerId: 'A', isCurrent: () => true));
      bind();
      await b.select(s.selection);
      final first = AssistantScope(c, b.capture(c.currentRequest!));
      await b.select(s.selection);
      expect(first.current, isFalse);
      final second = AssistantScope(c, b.capture(c.currentRequest!));
      bind();
      expect(second.current, isFalse);
      b.dispose();
      c.dispose();
    },
  );
}
