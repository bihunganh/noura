import 'onboarding_profile.dart';

abstract final class OnboardingValidators {
  static void validateAge(int age) {
    if (age < 18 || age > 100) {
      throw ArgumentError.value(age, 'age', 'Must be between 18 and 100.');
    }
  }

  static void validateHeight(double heightCm) {
    _validateFiniteRange(value: heightCm, name: 'heightCm', min: 100, max: 250);
  }

  static void validateWeight(double weightKg, {required String name}) {
    _validateFiniteRange(value: weightKg, name: name, min: 30, max: 350);
  }

  static String? targetWeightError({
    required NutritionGoalSelection goal,
    required double currentWeightKg,
    required double? targetWeightKg,
  }) {
    final weightGoal = goal.weightGoal;
    if (targetWeightKg == null) {
      if (weightGoal == WeightGoal.loseWeight ||
          weightGoal == WeightGoal.gainWeight) {
        return 'Target weight is required for this goal.';
      }
      return null;
    }
    if (!targetWeightKg.isFinite ||
        targetWeightKg < 30 ||
        targetWeightKg > 350) {
      return 'Enter a number from 30 to 350.';
    }
    if (weightGoal == WeightGoal.loseWeight &&
        targetWeightKg >= currentWeightKg) {
      return 'Target weight must be lower than current weight.';
    }
    if (weightGoal == WeightGoal.gainWeight &&
        targetWeightKg <= currentWeightKg) {
      return 'Target weight must be higher than current weight.';
    }
    return null;
  }

  static void validateTargetWeight({
    required NutritionGoalSelection goal,
    required double currentWeightKg,
    required double? targetWeightKg,
  }) {
    final error = targetWeightError(
      goal: goal,
      currentWeightKg: currentWeightKg,
      targetWeightKg: targetWeightKg,
    );
    if (error != null) {
      throw ArgumentError.value(targetWeightKg, 'targetWeightKg', error);
    }
  }

  static void _validateFiniteRange({
    required double value,
    required String name,
    required double min,
    required double max,
  }) {
    if (!value.isFinite || value < min || value > max) {
      throw ArgumentError.value(
        value,
        name,
        'Must be finite and between ${min.toInt()} and ${max.toInt()}.',
      );
    }
  }
}
