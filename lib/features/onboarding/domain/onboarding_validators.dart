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
