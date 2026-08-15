import 'dart:math' as math;

import 'onboarding_profile.dart';
import 'onboarding_validators.dart';

abstract final class DailyPlanCalculator {
  static const formulaVersion = 'noura-daily-plan-v2';

  static DailyPlan calculate({
    required NutritionGoalSelection goal,
    required EquationSex equationSex,
    required int age,
    required double heightCm,
    required double currentWeightKg,
    required ActivityLevel activityLevel,
  }) {
    OnboardingValidators.validateAge(age);
    OnboardingValidators.validateHeight(heightCm);
    OnboardingValidators.validateWeight(
      currentWeightKg,
      name: 'currentWeightKg',
    );

    final sexConstant = equationSex == EquationSex.male ? 5.0 : -161.0;
    final ree =
        (9.99 * currentWeightKg) +
        (6.25 * heightCm) -
        (4.92 * age) +
        sexConstant;
    final tdee = ree * activityLevel.factor;
    final adjustedTarget = _adjustedTarget(tdee: tdee, goal: goal);
    final lowerBoundary = equationSex == EquationSex.female ? 1200.0 : 1500.0;
    final lowerBoundaryApplied = adjustedTarget < lowerBoundary;
    final boundedTarget = math.max(adjustedTarget, lowerBoundary);
    final calorieTarget = (boundedTarget / 10).round() * 10;

    final macros = goal.focus == NutritionFocus.weightManagement
        ? _balancedMacros(calorieTarget)
        : _bodyCompositionMacros(
            calorieTarget: calorieTarget,
            currentWeightKg: currentWeightKg,
            goal: goal.bodyCompositionGoal!,
          );

    if (macros.carbohydrateGrams < 0 ||
        !macros.carbohydrateGrams.isFinite ||
        !macros.proteinGrams.isFinite ||
        !macros.fatGrams.isFinite) {
      throw StateError(
        'The calculated macro targets must be finite and nonnegative.',
      );
    }

    return DailyPlan(
      reeKcal: ree,
      tdeeKcal: tdee,
      calorieTarget: calorieTarget,
      carbohydrateGrams: macros.carbohydrateGrams.round(),
      proteinGrams: macros.proteinGrams.round(),
      fatGrams: macros.fatGrams.round(),
      lowerBoundaryApplied: lowerBoundaryApplied,
      proteinCapApplied: macros.proteinCapApplied,
    );
  }

  static double _adjustedTarget({
    required double tdee,
    required NutritionGoalSelection goal,
  }) {
    final weightGoal = goal.weightGoal;
    if (weightGoal != null) {
      return switch (weightGoal) {
        WeightGoal.loseWeight => tdee - math.min(tdee * 0.15, 500.0),
        WeightGoal.maintainWeight => tdee,
        WeightGoal.gainWeight => tdee + math.min(tdee * 0.10, 300.0),
      };
    }
    return switch (goal.bodyCompositionGoal!) {
      BodyCompositionGoal.loseFat => tdee - math.min(tdee * 0.10, 300.0),
      BodyCompositionGoal.buildMuscle => tdee + math.min(tdee * 0.05, 200.0),
      BodyCompositionGoal.recomposition => tdee,
    };
  }

  static _MacroTargets _balancedMacros(int calorieTarget) {
    return _MacroTargets(
      carbohydrateGrams: calorieTarget * 0.45 / 4,
      proteinGrams: calorieTarget * 0.25 / 4,
      fatGrams: calorieTarget * 0.30 / 9,
      proteinCapApplied: false,
    );
  }

  static _MacroTargets _bodyCompositionMacros({
    required int calorieTarget,
    required double currentWeightKg,
    required BodyCompositionGoal goal,
  }) {
    final proteinFactor = switch (goal) {
      BodyCompositionGoal.loseFat => 1.8,
      BodyCompositionGoal.buildMuscle => 1.6,
      BodyCompositionGoal.recomposition => 1.8,
    };
    final rawProteinGrams = currentWeightKg * proteinFactor;
    final maxProteinGrams = calorieTarget * 0.30 / 4;
    final proteinGrams = math.min(rawProteinGrams, maxProteinGrams);
    final fatGrams = calorieTarget * 0.25 / 9;
    final carbohydrateGrams =
        (calorieTarget - (proteinGrams * 4) - (fatGrams * 9)) / 4;
    return _MacroTargets(
      carbohydrateGrams: carbohydrateGrams,
      proteinGrams: proteinGrams,
      fatGrams: fatGrams,
      proteinCapApplied: rawProteinGrams > maxProteinGrams,
    );
  }
}

class _MacroTargets {
  const _MacroTargets({
    required this.carbohydrateGrams,
    required this.proteinGrams,
    required this.fatGrams,
    required this.proteinCapApplied,
  });

  final double carbohydrateGrams;
  final double proteinGrams;
  final double fatGrams;
  final bool proteinCapApplied;
}
