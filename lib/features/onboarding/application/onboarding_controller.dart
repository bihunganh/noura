import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/daily_plan_calculator.dart';
import '../domain/onboarding_profile.dart';
import '../domain/onboarding_validators.dart';

final onboardingControllerProvider =
    NotifierProvider<OnboardingController, OnboardingProfile>(
      OnboardingController.new,
    );

class OnboardingController extends Notifier<OnboardingProfile> {
  OnboardingController([this._initialState]);

  final OnboardingProfile? _initialState;

  @override
  OnboardingProfile build() => _initialState ?? OnboardingProfile();

  void selectFocus(NutritionFocus focus) {
    if (state.nutritionFocus == focus) return;
    state = OnboardingProfile(
      nutritionFocus: focus,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
    );
  }

  void selectWeightGoal(WeightGoal goal) {
    state = OnboardingProfile(
      nutritionFocus: NutritionFocus.weightManagement,
      goalSelection: NutritionGoalSelection.weightManagement(goal),
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
    );
    _recalculateIfReady();
  }

  void selectBodyCompositionGoal(BodyCompositionGoal goal) {
    state = OnboardingProfile(
      nutritionFocus: NutritionFocus.muscleAndBodyComposition,
      goalSelection: NutritionGoalSelection.bodyComposition(goal),
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
      resistanceTrainingFrequency:
          state.nutritionFocus == NutritionFocus.muscleAndBodyComposition
          ? state.resistanceTrainingFrequency
          : null,
    );
    _recalculateIfReady();
  }

  void saveBodyDetails({
    required EquationSex equationSex,
    required int age,
    required double heightCm,
    required double currentWeightKg,
    required double? targetWeightKg,
  }) {
    final goal = state.goalSelection;
    if (goal == null) throw StateError('A valid nutrition goal is required.');
    OnboardingValidators.validateAge(age);
    OnboardingValidators.validateHeight(heightCm);
    OnboardingValidators.validateWeight(
      currentWeightKg,
      name: 'currentWeightKg',
    );
    OnboardingValidators.validateTargetWeight(
      goal: goal,
      currentWeightKg: currentWeightKg,
      targetWeightKg: targetWeightKg,
    );
    state = OnboardingProfile(
      nutritionFocus: state.nutritionFocus,
      goalSelection: goal,
      equationSex: equationSex,
      age: age,
      heightCm: heightCm,
      currentWeightKg: currentWeightKg,
      targetWeightKg: targetWeightKg,
      activityLevel: state.activityLevel,
      resistanceTrainingFrequency: state.resistanceTrainingFrequency,
    );
    _recalculateIfReady();
  }

  void selectActivity(ActivityLevel activityLevel) {
    state = OnboardingProfile(
      nutritionFocus: state.nutritionFocus,
      goalSelection: state.goalSelection,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: activityLevel,
      resistanceTrainingFrequency: state.resistanceTrainingFrequency,
    );
    _recalculateIfReady();
  }

  void selectResistanceTrainingFrequency(
    ResistanceTrainingFrequency frequency,
  ) {
    if (state.nutritionFocus != NutritionFocus.muscleAndBodyComposition) {
      throw StateError(
        'Resistance frequency is only valid for body-composition plans.',
      );
    }
    state = OnboardingProfile(
      nutritionFocus: state.nutritionFocus,
      goalSelection: state.goalSelection,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
      resistanceTrainingFrequency: frequency,
    );
    _recalculateIfReady();
  }

  void calculatePlan() {
    if (!state.canCalculate) return;
    _recalculateIfReady();
  }

  void reset() => state = OnboardingProfile();

  void markCompleted() {
    final profile = state;
    state = OnboardingProfile(
      nutritionFocus: profile.nutritionFocus,
      goalSelection: profile.goalSelection,
      equationSex: profile.equationSex,
      age: profile.age,
      heightCm: profile.heightCm,
      currentWeightKg: profile.currentWeightKg,
      targetWeightKg: profile.targetWeightKg,
      activityLevel: profile.activityLevel,
      resistanceTrainingFrequency: profile.resistanceTrainingFrequency,
      dailyPlan: profile.dailyPlan,
      isCompleted: true,
    );
  }

  void _recalculateIfReady() {
    final profile = state;
    if (!profile.canCalculate) return;
    final plan = DailyPlanCalculator.calculate(
      goal: profile.goalSelection!,
      equationSex: profile.equationSex!,
      age: profile.age!,
      heightCm: profile.heightCm!,
      currentWeightKg: profile.currentWeightKg!,
      activityLevel: profile.activityLevel!,
    );
    state = OnboardingProfile(
      nutritionFocus: profile.nutritionFocus,
      goalSelection: profile.goalSelection,
      equationSex: profile.equationSex,
      age: profile.age,
      heightCm: profile.heightCm,
      currentWeightKg: profile.currentWeightKg,
      targetWeightKg: profile.targetWeightKg,
      activityLevel: profile.activityLevel,
      resistanceTrainingFrequency: profile.resistanceTrainingFrequency,
      dailyPlan: plan,
      isCompleted: false,
    );
  }
}
