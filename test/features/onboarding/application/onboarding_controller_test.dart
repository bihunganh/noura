import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  test('stores typed onboarding fields and calculates a plan', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    controller.selectGoal(NutritionGoal.lose);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: 60,
    );
    controller.selectActivity(ActivityLevel.moderate);

    final profile = container.read(onboardingControllerProvider);
    expect(profile.goal, NutritionGoal.lose);
    expect(profile.equationSex, EquationSex.female);
    expect(profile.age, 29);
    expect(profile.heightCm, 164.5);
    expect(profile.currentWeightKg, 67.4);
    expect(profile.targetWeightKg, 60);
    expect(profile.activityLevel, ActivityLevel.moderate);
    expect(profile.dailyPlan, isNotNull);
  });

  test('input changes recalculate and invalidate completion', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    controller.selectGoal(NutritionGoal.maintain);
    controller.saveBodyDetails(
      equationSex: EquationSex.male,
      age: 30,
      heightCm: 180,
      currentWeightKg: 80,
      targetWeightKg: 80,
    );
    controller.selectActivity(ActivityLevel.light);
    final originalTarget = container
        .read(onboardingControllerProvider)
        .dailyPlan!
        .calorieTarget;
    controller.completeOnboarding();
    expect(container.read(onboardingControllerProvider).isCompleted, isTrue);

    controller.selectActivity(ActivityLevel.veryActive);
    final changed = container.read(onboardingControllerProvider);
    expect(changed.isCompleted, isFalse);
    expect(changed.dailyPlan!.calorieTarget, isNot(originalTarget));
  });

  test('target weight is stored but does not change calculation output', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    controller.selectGoal(NutritionGoal.maintain);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 40,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: 55,
    );
    controller.selectActivity(ActivityLevel.moderate);
    final first = container.read(onboardingControllerProvider).dailyPlan!;

    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 40,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: 75,
    );
    final second = container.read(onboardingControllerProvider).dailyPlan!;

    expect(second.calorieTarget, first.calorieTarget);
    expect(container.read(onboardingControllerProvider).targetWeightKg, 75);
  });

  test('reset clears all in-memory onboarding state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);
    controller.selectGoal(NutritionGoal.gain);

    controller.reset();

    expect(container.read(onboardingControllerProvider).goal, isNull);
    expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
  });

  test('rejects invalid body fields before storing state', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    expect(
      () => controller.saveBodyDetails(
        equationSex: EquationSex.female,
        age: 30,
        heightCm: 165,
        currentWeightKg: 65,
        targetWeightKg: double.nan,
      ),
      throwsArgumentError,
    );
    expect(container.read(onboardingControllerProvider).targetWeightKg, isNull);
  });
}
