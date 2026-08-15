import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/onboarding/domain/daily_plan_calculator.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  group('DailyPlanCalculator', () {
    test(
      'calculates a female weight-loss plan without intermediate rounding',
      () {
        final plan = DailyPlanCalculator.calculate(
          goal: NutritionGoal.lose,
          equationSex: EquationSex.female,
          age: 30,
          heightCm: 165,
          currentWeightKg: 65,
          activityLevel: ActivityLevel.moderate,
        );

        expect(plan.reeKcal, closeTo(1372, 0.0001));
        expect(plan.tdeeKcal, closeTo(2126.6, 0.0001));
        expect(plan.calorieTarget, 1810);
        expect(plan.carbohydrateGrams, 204);
        expect(plan.proteinGrams, 113);
        expect(plan.fatGrams, 60);
        expect(plan.lowerBoundaryApplied, isFalse);
      },
    );

    test('calculates a male maintenance plan', () {
      final plan = DailyPlanCalculator.calculate(
        goal: NutritionGoal.maintain,
        equationSex: EquationSex.male,
        age: 30,
        heightCm: 180,
        currentWeightKg: 80,
        activityLevel: ActivityLevel.moderate,
      );

      expect(plan.reeKcal, closeTo(1781.6, 0.0001));
      expect(plan.tdeeKcal, closeTo(2761.48, 0.0001));
      expect(plan.calorieTarget, 2760);
      expect(plan.carbohydrateGrams, 311);
      expect(plan.proteinGrams, 173);
      expect(plan.fatGrams, 92);
    });

    test('caps a high-energy loss adjustment at 500 kcal', () {
      final plan = DailyPlanCalculator.calculate(
        goal: NutritionGoal.lose,
        equationSex: EquationSex.male,
        age: 18,
        heightCm: 250,
        currentWeightKg: 350,
        activityLevel: ActivityLevel.veryActive,
      );

      expect(plan.tdeeKcal, closeTo(8582.634, 0.001));
      expect(plan.calorieTarget, 8080);
    });

    test('caps a high-energy gain adjustment at 300 kcal', () {
      final plan = DailyPlanCalculator.calculate(
        goal: NutritionGoal.gain,
        equationSex: EquationSex.male,
        age: 18,
        heightCm: 250,
        currentWeightKg: 350,
        activityLevel: ActivityLevel.veryActive,
      );

      expect(plan.calorieTarget, 8880);
    });

    test('applies female and male lower boundaries', () {
      final female = DailyPlanCalculator.calculate(
        goal: NutritionGoal.lose,
        equationSex: EquationSex.female,
        age: 100,
        heightCm: 100,
        currentWeightKg: 30,
        activityLevel: ActivityLevel.sedentary,
      );
      final male = DailyPlanCalculator.calculate(
        goal: NutritionGoal.lose,
        equationSex: EquationSex.male,
        age: 100,
        heightCm: 100,
        currentWeightKg: 30,
        activityLevel: ActivityLevel.sedentary,
      );

      expect(female.calorieTarget, 1200);
      expect(male.calorieTarget, 1500);
      expect(female.lowerBoundaryApplied, isTrue);
      expect(male.lowerBoundaryApplied, isTrue);
    });

    test('supports every activity factor', () {
      final targets = <int>[];
      for (final level in ActivityLevel.values) {
        targets.add(
          DailyPlanCalculator.calculate(
            goal: NutritionGoal.maintain,
            equationSex: EquationSex.male,
            age: 35,
            heightCm: 175,
            currentWeightKg: 75,
            activityLevel: level,
          ).calorieTarget,
        );
      }

      expect(targets, orderedEquals(targets.toList()..sort()));
      expect(targets.toSet(), hasLength(4));
    });

    test('rejects out-of-range and non-finite values', () {
      DailyPlan calculate({
        int age = 30,
        double height = 170,
        double weight = 70,
      }) => DailyPlanCalculator.calculate(
        goal: NutritionGoal.maintain,
        equationSex: EquationSex.female,
        age: age,
        heightCm: height,
        currentWeightKg: weight,
        activityLevel: ActivityLevel.light,
      );

      expect(() => calculate(age: 17), throwsArgumentError);
      expect(() => calculate(age: 101), throwsArgumentError);
      expect(() => calculate(height: double.nan), throwsArgumentError);
      expect(() => calculate(height: double.infinity), throwsArgumentError);
      expect(() => calculate(height: 99), throwsArgumentError);
      expect(() => calculate(weight: -1), throwsArgumentError);
      expect(() => calculate(weight: 351), throwsArgumentError);
    });
  });
}
