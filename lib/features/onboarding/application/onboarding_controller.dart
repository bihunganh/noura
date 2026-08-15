import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/daily_plan_calculator.dart';
import '../domain/onboarding_profile.dart';
import '../domain/onboarding_validators.dart';

final onboardingControllerProvider =
    NotifierProvider<OnboardingController, OnboardingProfile>(
      OnboardingController.new,
    );

class OnboardingController extends Notifier<OnboardingProfile> {
  @override
  OnboardingProfile build() => const OnboardingProfile();

  void selectGoal(NutritionGoal goal) {
    state = OnboardingProfile(
      goal: goal,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
    );
    _recalculateIfReady();
  }

  void saveBodyDetails({
    required EquationSex equationSex,
    required int age,
    required double heightCm,
    required double currentWeightKg,
    required double targetWeightKg,
  }) {
    OnboardingValidators.validateAge(age);
    OnboardingValidators.validateHeight(heightCm);
    OnboardingValidators.validateWeight(
      currentWeightKg,
      name: 'currentWeightKg',
    );
    OnboardingValidators.validateWeight(targetWeightKg, name: 'targetWeightKg');
    state = OnboardingProfile(
      goal: state.goal,
      equationSex: equationSex,
      age: age,
      heightCm: heightCm,
      currentWeightKg: currentWeightKg,
      targetWeightKg: targetWeightKg,
      activityLevel: state.activityLevel,
    );
    _recalculateIfReady();
  }

  void selectActivity(ActivityLevel activityLevel) {
    state = OnboardingProfile(
      goal: state.goal,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: activityLevel,
    );
    _recalculateIfReady();
  }

  void calculatePlan() {
    if (!state.canCalculate) return;
    _recalculateIfReady();
  }

  void completeOnboarding() {
    state = OnboardingProfile(
      goal: state.goal,
      equationSex: state.equationSex,
      age: state.age,
      heightCm: state.heightCm,
      currentWeightKg: state.currentWeightKg,
      targetWeightKg: state.targetWeightKg,
      activityLevel: state.activityLevel,
      dailyPlan: state.dailyPlan,
      isCompleted: true,
    );
  }

  void reset() => state = const OnboardingProfile();

  void _recalculateIfReady() {
    final profile = state;
    if (!profile.canCalculate) return;
    final plan = DailyPlanCalculator.calculate(
      goal: profile.goal!,
      equationSex: profile.equationSex!,
      age: profile.age!,
      heightCm: profile.heightCm!,
      currentWeightKg: profile.currentWeightKg!,
      activityLevel: profile.activityLevel!,
    );
    state = OnboardingProfile(
      goal: profile.goal,
      equationSex: profile.equationSex,
      age: profile.age,
      heightCm: profile.heightCm,
      currentWeightKg: profile.currentWeightKg,
      targetWeightKg: profile.targetWeightKg,
      activityLevel: profile.activityLevel,
      dailyPlan: plan,
      isCompleted: false,
    );
  }
}
