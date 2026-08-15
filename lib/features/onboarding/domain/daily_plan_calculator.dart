import 'dart:math' as math;

import 'onboarding_profile.dart';
import 'onboarding_validators.dart';

abstract final class DailyPlanCalculator {
  static const double carbohydrateEnergyShare = 0.45;
  static const double proteinEnergyShare = 0.25;
  static const double fatEnergyShare = 0.30;

  static DailyPlan calculate({
    required NutritionGoal goal,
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

    final adjustedTarget = switch (goal) {
      NutritionGoal.lose => tdee - math.min(tdee * 0.15, 500.0),
      NutritionGoal.maintain => tdee,
      NutritionGoal.gain => tdee + math.min(tdee * 0.10, 300.0),
    };
    final lowerBoundary = equationSex == EquationSex.female ? 1200.0 : 1500.0;
    final boundaryApplied = adjustedTarget < lowerBoundary;
    final boundedTarget = math.max(adjustedTarget, lowerBoundary);
    final calorieTarget = (boundedTarget / 10).round() * 10;

    return DailyPlan(
      reeKcal: ree,
      tdeeKcal: tdee,
      calorieTarget: calorieTarget,
      carbohydrateGrams: (calorieTarget * carbohydrateEnergyShare / 4).round(),
      proteinGrams: (calorieTarget * proteinEnergyShare / 4).round(),
      fatGrams: (calorieTarget * fatEnergyShare / 9).round(),
      lowerBoundaryApplied: boundaryApplied,
    );
  }
}
