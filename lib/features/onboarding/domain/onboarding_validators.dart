import 'onboarding_profile.dart';

abstract final class OnboardingValidators {
  static void validateAge(int age) {
    if (age < 18 || age > 100) {
      throw ArgumentError.value(age, 'age', 'Tuổi phải từ 18 đến 100.');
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
        return 'Hãy nhập cân nặng mục tiêu.';
      }
      return null;
    }
    if (!targetWeightKg.isFinite ||
        targetWeightKg < 30 ||
        targetWeightKg > 350) {
      return 'Nhập số từ 30 đến 350.';
    }
    if (weightGoal == WeightGoal.loseWeight &&
        targetWeightKg >= currentWeightKg) {
      return 'Cân nặng mục tiêu phải thấp hơn cân nặng hiện tại.';
    }
    if (weightGoal == WeightGoal.gainWeight &&
        targetWeightKg <= currentWeightKg) {
      return 'Cân nặng mục tiêu phải cao hơn cân nặng hiện tại.';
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
        'Giá trị phải là số hữu hạn từ ${min.toInt()} đến ${max.toInt()}.',
      );
    }
  }
}
