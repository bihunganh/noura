import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/onboarding/application/onboarding_controller.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  ProviderContainer createContainer([OnboardingProfile? initialState]) {
    if (initialState == null) return ProviderContainer();
    return ProviderContainer(
      overrides: [
        onboardingControllerProvider.overrideWith(
          () => OnboardingController(initialState),
        ),
      ],
    );
  }

  DailyPlan samplePlan() => const DailyPlan(
    reeKcal: 1400,
    tdeeKcal: 2100,
    calorieTarget: 2000,
    carbohydrateGrams: 225,
    proteinGrams: 125,
    fatGrams: 67,
    lowerBoundaryApplied: false,
    proteinCapApplied: false,
  );

  test('typed goal selection cannot contain both subgoal families', () {
    const weight = NutritionGoalSelection.weightManagement(
      WeightGoal.loseWeight,
    );
    const body = NutritionGoalSelection.bodyComposition(
      BodyCompositionGoal.loseFat,
    );

    expect(weight.weightGoal, WeightGoal.loseWeight);
    expect(weight.bodyCompositionGoal, isNull);
    expect(body.weightGoal, isNull);
    expect(body.bodyCompositionGoal, BodyCompositionGoal.loseFat);
    expect(
      () => OnboardingProfile(
        nutritionFocus: NutritionFocus.weightManagement,
        goalSelection: body,
      ),
      throwsArgumentError,
    );
  });

  test('focus requires a matching subgoal to become valid', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    controller.selectFocus(NutritionFocus.weightManagement);
    expect(container.read(onboardingControllerProvider).hasValidGoal, isFalse);

    controller.selectWeightGoal(WeightGoal.maintainWeight);
    expect(container.read(onboardingControllerProvider).hasValidGoal, isTrue);
  });

  test(
    'changing focus clears incompatible goal, resistance, plan, and completion',
    () {
      final initial = OnboardingProfile(
        nutritionFocus: NutritionFocus.muscleAndBodyComposition,
        goalSelection: const NutritionGoalSelection.bodyComposition(
          BodyCompositionGoal.buildMuscle,
        ),
        resistanceTrainingFrequency: ResistanceTrainingFrequency.threeToFour,
        dailyPlan: samplePlan(),
        isCompleted: true,
      );
      final container = createContainer(initial);
      addTearDown(container.dispose);

      container
          .read(onboardingControllerProvider.notifier)
          .selectFocus(NutritionFocus.weightManagement);
      final profile = container.read(onboardingControllerProvider);

      expect(profile.nutritionFocus, NutritionFocus.weightManagement);
      expect(profile.goalSelection, isNull);
      expect(profile.bodyCompositionGoal, isNull);
      expect(profile.weightGoal, isNull);
      expect(profile.resistanceTrainingFrequency, isNull);
      expect(profile.dailyPlan, isNull);
      expect(profile.isCompleted, isFalse);
    },
  );

  test('changing subgoal invalidates an existing plan and completion', () {
    final initial = OnboardingProfile(
      nutritionFocus: NutritionFocus.weightManagement,
      goalSelection: const NutritionGoalSelection.weightManagement(
        WeightGoal.maintainWeight,
      ),
      dailyPlan: samplePlan(),
      isCompleted: true,
    );
    final container = createContainer(initial);
    addTearDown(container.dispose);

    container
        .read(onboardingControllerProvider.notifier)
        .selectWeightGoal(WeightGoal.gainWeight);
    final profile = container.read(onboardingControllerProvider);

    expect(profile.weightGoal, WeightGoal.gainWeight);
    expect(profile.dailyPlan, isNull);
    expect(profile.isCompleted, isFalse);
  });

  test('enforces target-weight direction for weight management', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);
    controller.selectWeightGoal(WeightGoal.loseWeight);

    expect(
      () => controller.saveBodyDetails(
        equationSex: EquationSex.female,
        age: 30,
        heightCm: 165,
        currentWeightKg: 65,
        targetWeightKg: 65,
      ),
      throwsArgumentError,
    );

    controller.selectWeightGoal(WeightGoal.gainWeight);
    expect(
      () => controller.saveBodyDetails(
        equationSex: EquationSex.female,
        age: 30,
        heightCm: 165,
        currentWeightKg: 65,
        targetWeightKg: 60,
      ),
      throwsArgumentError,
    );
  });

  test('allows no target for maintenance and body-composition goals', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);

    controller.selectWeightGoal(WeightGoal.maintainWeight);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 30,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: null,
    );
    expect(container.read(onboardingControllerProvider).targetWeightKg, isNull);

    controller.selectBodyCompositionGoal(BodyCompositionGoal.recomposition);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 30,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: null,
    );
    expect(
      container.read(onboardingControllerProvider).hasValidBodyDetails,
      isTrue,
    );
  });

  test('optional target weight never changes calculator output', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);
    controller.selectBodyCompositionGoal(BodyCompositionGoal.recomposition);
    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 30,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: 55,
    );
    controller.selectActivity(ActivityLevel.moderate);
    controller.selectResistanceTrainingFrequency(
      ResistanceTrainingFrequency.threeToFour,
    );
    final first = container.read(onboardingControllerProvider).dailyPlan!;

    controller.saveBodyDetails(
      equationSex: EquationSex.female,
      age: 30,
      heightCm: 165,
      currentWeightKg: 65,
      targetWeightKg: 75,
    );
    final second = container.read(onboardingControllerProvider).dailyPlan!;

    expect(second.calorieTarget, first.calorieTarget);
    expect(second.proteinGrams, first.proteinGrams);
  });

  test(
    'requires resistance frequency before calculating body-composition plan',
    () {
      final container = createContainer();
      addTearDown(container.dispose);
      final controller = container.read(onboardingControllerProvider.notifier);
      controller.selectBodyCompositionGoal(BodyCompositionGoal.buildMuscle);
      controller.saveBodyDetails(
        equationSex: EquationSex.male,
        age: 30,
        heightCm: 180,
        currentWeightKg: 80,
        targetWeightKg: null,
      );
      controller.selectActivity(ActivityLevel.moderate);

      expect(container.read(onboardingControllerProvider).dailyPlan, isNull);
      controller.selectResistanceTrainingFrequency(
        ResistanceTrainingFrequency.oneToTwo,
      );
      expect(container.read(onboardingControllerProvider).dailyPlan, isNotNull);
    },
  );

  test('resistance frequency does not change TDEE or macro calculation', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);
    controller.selectBodyCompositionGoal(BodyCompositionGoal.buildMuscle);
    controller.saveBodyDetails(
      equationSex: EquationSex.male,
      age: 30,
      heightCm: 180,
      currentWeightKg: 80,
      targetWeightKg: null,
    );
    controller.selectActivity(ActivityLevel.moderate);
    controller.selectResistanceTrainingFrequency(
      ResistanceTrainingFrequency.notCurrently,
    );
    final first = container.read(onboardingControllerProvider).dailyPlan!;

    controller.selectResistanceTrainingFrequency(
      ResistanceTrainingFrequency.fivePlus,
    );
    final second = container.read(onboardingControllerProvider).dailyPlan!;

    expect(second.tdeeKcal, first.tdeeKcal);
    expect(second.calorieTarget, first.calorieTarget);
    expect(second.proteinGrams, first.proteinGrams);
  });

  test('reset clears all in-memory onboarding state', () {
    final container = createContainer();
    addTearDown(container.dispose);
    final controller = container.read(onboardingControllerProvider.notifier);
    controller.selectBodyCompositionGoal(BodyCompositionGoal.loseFat);

    controller.reset();

    expect(container.read(onboardingControllerProvider).nutritionFocus, isNull);
    expect(container.read(onboardingControllerProvider).isCompleted, isFalse);
  });
}
