import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/onboarding/domain/daily_plan_calculator.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  DailyPlan calculate(NutritionGoalSelection goal) {
    return DailyPlanCalculator.calculate(
      goal: goal,
      equationSex: EquationSex.male,
      age: 30,
      heightCm: 180,
      currentWeightKg: 80,
      activityLevel: ActivityLevel.moderate,
    );
  }

  group('DailyPlanCalculator v2 calories', () {
    final expectedTargets = <NutritionGoalSelection, int>{
      const NutritionGoalSelection.weightManagement(WeightGoal.loseWeight):
          2350,
      const NutritionGoalSelection.weightManagement(WeightGoal.maintainWeight):
          2760,
      const NutritionGoalSelection.weightManagement(WeightGoal.gainWeight):
          3040,
      const NutritionGoalSelection.bodyComposition(BodyCompositionGoal.loseFat):
          2490,
      const NutritionGoalSelection.bodyComposition(
        BodyCompositionGoal.buildMuscle,
      ): 2900,
      const NutritionGoalSelection.bodyComposition(
        BodyCompositionGoal.recomposition,
      ): 2760,
    };

    for (final entry in expectedTargets.entries) {
      test('maps ${entry.key.label} to its v2 calorie policy', () {
        expect(calculate(entry.key).calorieTarget, entry.value);
      });
    }

    test('lose-fat deficit is smaller than lose-weight deficit', () {
      final loseWeight = calculate(
        const NutritionGoalSelection.weightManagement(WeightGoal.loseWeight),
      );
      final loseFat = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.loseFat,
        ),
      );

      expect(loseFat.calorieTarget, greaterThan(loseWeight.calorieTarget));
    });

    test('build-muscle surplus is smaller than gain-weight surplus', () {
      final gainWeight = calculate(
        const NutritionGoalSelection.weightManagement(WeightGoal.gainWeight),
      );
      final buildMuscle = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.buildMuscle,
        ),
      );

      expect(buildMuscle.calorieTarget, lessThan(gainWeight.calorieTarget));
    });

    test('applies every deficit and surplus cap at high TDEE', () {
      DailyPlan highEnergy(NutritionGoalSelection goal) =>
          DailyPlanCalculator.calculate(
            goal: goal,
            equationSex: EquationSex.male,
            age: 18,
            heightCm: 250,
            currentWeightKg: 350,
            activityLevel: ActivityLevel.veryActive,
          );

      expect(
        highEnergy(
          const NutritionGoalSelection.weightManagement(WeightGoal.loseWeight),
        ).calorieTarget,
        8080,
      );
      expect(
        highEnergy(
          const NutritionGoalSelection.weightManagement(WeightGoal.gainWeight),
        ).calorieTarget,
        8880,
      );
      expect(
        highEnergy(
          const NutritionGoalSelection.bodyComposition(
            BodyCompositionGoal.loseFat,
          ),
        ).calorieTarget,
        8280,
      );
      expect(
        highEnergy(
          const NutritionGoalSelection.bodyComposition(
            BodyCompositionGoal.buildMuscle,
          ),
        ).calorieTarget,
        8780,
      );
    });

    test('recomposition uses the maintenance estimate', () {
      final maintain = calculate(
        const NutritionGoalSelection.weightManagement(
          WeightGoal.maintainWeight,
        ),
      );
      final recomposition = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.recomposition,
        ),
      );

      expect(recomposition.calorieTarget, maintain.calorieTarget);
    });

    test('applies female and male lower boundaries', () {
      DailyPlan boundary(EquationSex sex) => DailyPlanCalculator.calculate(
        goal: const NutritionGoalSelection.weightManagement(
          WeightGoal.loseWeight,
        ),
        equationSex: sex,
        age: 100,
        heightCm: 100,
        currentWeightKg: 30,
        activityLevel: ActivityLevel.sedentary,
      );

      expect(boundary(EquationSex.female).calorieTarget, 1200);
      expect(boundary(EquationSex.male).calorieTarget, 1500);
      expect(boundary(EquationSex.female).lowerBoundaryApplied, isTrue);
      expect(boundary(EquationSex.male).lowerBoundaryApplied, isTrue);
    });
  });

  group('DailyPlanCalculator v2 macros', () {
    test('keeps balanced 45/25/30 weight-management macros', () {
      final plan = calculate(
        const NutritionGoalSelection.weightManagement(
          WeightGoal.maintainWeight,
        ),
      );

      expect(plan.carbohydrateGrams, 311);
      expect(plan.proteinGrams, 173);
      expect(plan.fatGrams, 92);
      expect(plan.proteinCapApplied, isFalse);
    });

    test('uses 1.8 g/kg for lose fat', () {
      final plan = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.loseFat,
        ),
      );

      expect(plan.proteinGrams, 144);
      expect(plan.fatGrams, 69);
      expect(plan.carbohydrateGrams, 323);
    });

    test('uses 1.6 g/kg for build muscle', () {
      final plan = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.buildMuscle,
        ),
      );

      expect(plan.proteinGrams, 128);
      expect(plan.fatGrams, 81);
      expect(plan.carbohydrateGrams, 416);
    });

    test('uses 1.8 g/kg for recomposition', () {
      final plan = calculate(
        const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.recomposition,
        ),
      );

      expect(plan.proteinGrams, 144);
    });

    test('caps protein calories at 30 percent and exposes the flag', () {
      final plan = DailyPlanCalculator.calculate(
        goal: const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.loseFat,
        ),
        equationSex: EquationSex.female,
        age: 100,
        heightCm: 100,
        currentWeightKg: 350,
        activityLevel: ActivityLevel.sedentary,
      );

      expect(plan.proteinCapApplied, isTrue);
      expect(
        plan.proteinGrams * 4,
        lessThanOrEqualTo(plan.calorieTarget * 0.30 + 2),
      );
    });

    test(
      'reconciles rounded macros with calories within rounding tolerance',
      () {
        for (final goal in BodyCompositionGoal.values) {
          final plan = calculate(NutritionGoalSelection.bodyComposition(goal));
          final macroCalories =
              (plan.carbohydrateGrams * 4) +
              (plan.proteinGrams * 4) +
              (plan.fatGrams * 9);
          expect(
            (macroCalories - plan.calorieTarget).abs(),
            lessThanOrEqualTo(8),
          );
        }
      },
    );
  });

  group('DailyPlanCalculator v2 safety', () {
    test('supports every activity factor', () {
      final targets = <int>[];
      for (final level in ActivityLevel.values) {
        targets.add(
          DailyPlanCalculator.calculate(
            goal: const NutritionGoalSelection.weightManagement(
              WeightGoal.maintainWeight,
            ),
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
      DailyPlan invalid({
        int age = 30,
        double height = 170,
        double weight = 70,
      }) => DailyPlanCalculator.calculate(
        goal: const NutritionGoalSelection.weightManagement(
          WeightGoal.maintainWeight,
        ),
        equationSex: EquationSex.female,
        age: age,
        heightCm: height,
        currentWeightKg: weight,
        activityLevel: ActivityLevel.light,
      );

      expect(() => invalid(age: 17), throwsArgumentError);
      expect(() => invalid(age: 101), throwsArgumentError);
      expect(() => invalid(height: double.nan), throwsArgumentError);
      expect(() => invalid(height: double.infinity), throwsArgumentError);
      expect(() => invalid(weight: -1), throwsArgumentError);
      expect(() => invalid(weight: 351), throwsArgumentError);
    });

    test('is deterministic for identical inputs', () {
      const goal = NutritionGoalSelection.bodyComposition(
        BodyCompositionGoal.recomposition,
      );
      final first = calculate(goal);
      final second = calculate(goal);

      expect(second.reeKcal, first.reeKcal);
      expect(second.tdeeKcal, first.tdeeKcal);
      expect(second.calorieTarget, first.calorieTarget);
      expect(second.carbohydrateGrams, first.carbohydrateGrams);
      expect(second.proteinGrams, first.proteinGrams);
      expect(second.fatGrams, first.fatGrams);
      expect(second.proteinCapApplied, first.proteinCapApplied);
    });
  });
}
