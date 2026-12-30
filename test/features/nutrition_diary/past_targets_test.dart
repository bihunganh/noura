import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';

void main() {
  final now = DateTime.utc(2026, 12, 26, 4);
  Map<String, dynamic> row(int day) => {
    'user_id': 'A',
    'recorded_at': '2026-12-26T03:00:00Z',
    'effective_on': '2026-12-$day',
    'daily_calories': 2200,
    'protein_grams': 155,
  };
  final base = {
    ...row(20),
    'recorded_at': '2026-12-20T03:00:00Z',
    'immediate': true,
    'daily_calories': 2390,
  };
  test('Only exact days override the underlying timeline', () {
    final history = GoalHistory('A', now, [base], past: [row(18), row(25)]);
    expect(history.on('2026-12-17'), isNull);
    expect(history.on('2026-12-18')!.calories, 2200);
    expect(history.on('2026-12-19'), isNull);
    expect(history.on('2026-12-24')!.calories, 2390);
    expect(history.on('2026-12-25')!.protein, 155);
    expect(history.on('2026-12-26')!.calories, 2390);
    expect(history.revision, isNot(GoalHistory('A', now, [base]).revision));
  });
  test(
    'Disallow other owners, duplicate days, future, today and invalid amounts',
    () {
      for (final invalid in [
        [row(25), row(25)],
        [row(26)],
        [row(27)],
        [
          {...row(23), 'user_id': 'B'},
        ],
        [
          {...row(21), 'protein_grams': 0},
        ],
        [
          {...row(21), 'daily_calories': 400},
        ],
      ]) {
        expect(
          () => GoalHistory('A', now, [], past: invalid),
          throwsFormatException,
        );
      }
    },
  );
  test('Use Vietnam midnight and retain original version checks', () {
    expect(
      DailyGoal.past('A', {
        ...row(25),
        'recorded_at': '2026-12-25T17:00:00Z',
      }).historical,
      isTrue,
    );
    expect(
      () => DailyGoal.past('A', {
        ...row(25),
        'recorded_at': '2026-12-25T16:59:59Z',
      }),
      throwsFormatException,
    );
    expect(() => DailyGoal.fromRow('A', row(25)), throwsFormatException);
  });
  test('Skip gaps and today, count exact plus and minus ten percent', () {
    final history = GoalHistory(
      'A',
      now,
      [],
      past: [row(21), row(22), row(23), row(24)],
    );
    FoodNutrition meal(String k, String p) =>
        FoodNutrition({'kcal': k, 'protein': p, 'carb': '0', 'fat': '0'});
    final score = NutritionAdherence.calculate({
      '2026-12-21': meal('1980', '139.5'),
      '2026-12-23': meal('2420', '170.5'),
      '2026-12-24': meal('2421', '180'),
      '2026-12-25': meal('2200', '155'),
      '2026-12-26': meal('2200', '155'),
    }, history);
    expect(score.energy.label, '2/3 ngày (66,7%)');
    expect(score.protein.label, score.energy.label);
    expect(score.openDays, 1);
  });
}
