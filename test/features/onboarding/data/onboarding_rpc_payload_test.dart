import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/onboarding/data/onboarding_rpc_payload.dart';
import 'package:noura/features/onboarding/domain/daily_plan_calculator.dart';
import 'package:noura/features/onboarding/domain/onboarding_profile.dart';

void main() {
  OnboardingProfile profileFor({
    required NutritionGoalSelection goal,
    required ActivityLevel activity,
    ResistanceTrainingFrequency? resistance,
    double? target,
  }) {
    final plan = DailyPlanCalculator.calculate(
      goal: goal,
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      activityLevel: activity,
    );
    return OnboardingProfile(
      nutritionFocus: goal.focus,
      goalSelection: goal,
      equationSex: EquationSex.female,
      age: 29,
      heightCm: 164.5,
      currentWeightKg: 67.4,
      targetWeightKg: target,
      activityLevel: activity,
      resistanceTrainingFrequency: resistance,
      dailyPlan: plan,
    );
  }

  test('maps all weight goals, activities, equation and nullable fields', () {
    const goalValues = {
      WeightGoal.loseWeight: 'lose_weight',
      WeightGoal.maintainWeight: 'maintain_weight',
      WeightGoal.gainWeight: 'gain_weight',
    };
    const activityValues = {
      ActivityLevel.sedentary: 'sedentary',
      ActivityLevel.light: 'lightly_active',
      ActivityLevel.moderate: 'moderately_active',
      ActivityLevel.veryActive: 'very_active',
    };
    for (final goal in goalValues.entries) {
      for (final activity in activityValues.entries) {
        final target = goal.key == WeightGoal.loseWeight
            ? 60.0
            : goal.key == WeightGoal.gainWeight
            ? 70.0
            : null;
        final payload = OnboardingRpcPayload.fromProfile(
          profileFor(
            goal: NutritionGoalSelection.weightManagement(goal.key),
            activity: activity.key,
            target: target,
          ),
        );
        expect(payload['p_nutrition_focus'], 'weight_management');
        expect(payload['p_weight_goal'], goal.value);
        expect(payload['p_body_composition_goal'], isNull);
        expect(payload['p_activity_level'], activity.value);
        expect(payload['p_resistance_frequency'], isNull);
        expect(payload['p_energy_equation'], 'female');
        expect(payload, isNot(contains('user_id')));
        expect(payload, isNot(contains('p_user_id')));
      }
    }
  });

  test('maps every body composition goal and resistance frequency', () {
    const goals = {
      BodyCompositionGoal.loseFat: 'lose_fat',
      BodyCompositionGoal.buildMuscle: 'build_muscle',
      BodyCompositionGoal.recomposition: 'recomposition',
    };
    const frequencies = {
      ResistanceTrainingFrequency.notCurrently: 'none',
      ResistanceTrainingFrequency.oneToTwo: 'one_to_two',
      ResistanceTrainingFrequency.threeToFour: 'three_to_four',
      ResistanceTrainingFrequency.fivePlus: 'five_plus',
    };
    for (final goal in goals.entries) {
      for (final frequency in frequencies.entries) {
        final payload = OnboardingRpcPayload.fromProfile(
          profileFor(
            goal: NutritionGoalSelection.bodyComposition(goal.key),
            activity: ActivityLevel.moderate,
            resistance: frequency.key,
          ),
        );
        expect(payload['p_nutrition_focus'], 'muscle_body_composition');
        expect(payload['p_body_composition_goal'], goal.value);
        expect(payload['p_weight_goal'], isNull);
        expect(payload['p_resistance_frequency'], frequency.value);
      }
    }
  });

  test('serializes calculator version, numeric output and flags exactly', () {
    final profile = profileFor(
      goal: const NutritionGoalSelection.bodyComposition(
        BodyCompositionGoal.buildMuscle,
      ),
      activity: ActivityLevel.moderate,
      resistance: ResistanceTrainingFrequency.threeToFour,
    );
    final payload = OnboardingRpcPayload.fromProfile(profile);
    expect(payload['p_calculator_version'], DailyPlanCalculator.formulaVersion);
    expect(payload['p_resting_energy_kcal'], profile.dailyPlan!.reeKcal);
    expect(payload['p_tdee_kcal'], profile.dailyPlan!.tdeeKcal);
    expect(payload['p_daily_calories'], profile.dailyPlan!.calorieTarget);
    expect(
      payload['p_carbohydrate_grams'],
      profile.dailyPlan!.carbohydrateGrams,
    );
    expect(payload['p_protein_grams'], profile.dailyPlan!.proteinGrams);
    expect(payload['p_fat_grams'], profile.dailyPlan!.fatGrams);
    expect(
      payload['p_lower_boundary_applied'],
      profile.dailyPlan!.lowerBoundaryApplied,
    );
    expect(
      payload['p_protein_cap_applied'],
      profile.dailyPlan!.proteinCapApplied,
    );
  });
}
