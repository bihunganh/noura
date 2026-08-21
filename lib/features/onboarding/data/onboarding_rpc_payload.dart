import '../domain/daily_plan_calculator.dart';
import '../domain/onboarding_profile.dart';

abstract final class OnboardingRpcPayload {
  static Map<String, Object?> fromProfile(OnboardingProfile profile) {
    final goal = profile.goalSelection;
    final plan = profile.dailyPlan;
    if (!profile.canCalculate || goal == null || plan == null) {
      throw StateError('A complete calculated onboarding profile is required.');
    }
    return {
      'p_nutrition_focus': _nutritionFocus(profile.nutritionFocus!),
      'p_weight_goal': profile.weightGoal == null
          ? null
          : _weightGoal(profile.weightGoal!),
      'p_body_composition_goal': profile.bodyCompositionGoal == null
          ? null
          : _bodyGoal(profile.bodyCompositionGoal!),
      'p_energy_equation': _equation(profile.equationSex!),
      'p_age': profile.age,
      'p_height_cm': profile.heightCm,
      'p_current_weight_kg': profile.currentWeightKg,
      'p_target_weight_kg': profile.targetWeightKg,
      'p_activity_level': _activity(profile.activityLevel!),
      'p_resistance_frequency': profile.resistanceTrainingFrequency == null
          ? null
          : _resistance(profile.resistanceTrainingFrequency!),
      'p_calculator_version': DailyPlanCalculator.formulaVersion,
      'p_resting_energy_kcal': plan.reeKcal,
      'p_tdee_kcal': plan.tdeeKcal,
      'p_daily_calories': plan.calorieTarget,
      'p_carbohydrate_grams': plan.carbohydrateGrams,
      'p_protein_grams': plan.proteinGrams,
      'p_fat_grams': plan.fatGrams,
      'p_lower_boundary_applied': plan.lowerBoundaryApplied,
      'p_protein_cap_applied': plan.proteinCapApplied,
    };
  }

  static String _nutritionFocus(NutritionFocus value) => switch (value) {
    NutritionFocus.weightManagement => 'weight_management',
    NutritionFocus.muscleAndBodyComposition => 'muscle_body_composition',
  };
  static String _weightGoal(WeightGoal value) => switch (value) {
    WeightGoal.loseWeight => 'lose_weight',
    WeightGoal.maintainWeight => 'maintain_weight',
    WeightGoal.gainWeight => 'gain_weight',
  };
  static String _bodyGoal(BodyCompositionGoal value) => switch (value) {
    BodyCompositionGoal.loseFat => 'lose_fat',
    BodyCompositionGoal.buildMuscle => 'build_muscle',
    BodyCompositionGoal.recomposition => 'recomposition',
  };
  static String _equation(EquationSex value) => switch (value) {
    EquationSex.female => 'female',
    EquationSex.male => 'male',
  };
  static String _activity(ActivityLevel value) => switch (value) {
    ActivityLevel.sedentary => 'sedentary',
    ActivityLevel.light => 'lightly_active',
    ActivityLevel.moderate => 'moderately_active',
    ActivityLevel.veryActive => 'very_active',
  };
  static String _resistance(ResistanceTrainingFrequency value) =>
      switch (value) {
        ResistanceTrainingFrequency.notCurrently => 'none',
        ResistanceTrainingFrequency.oneToTwo => 'one_to_two',
        ResistanceTrainingFrequency.threeToFour => 'three_to_four',
        ResistanceTrainingFrequency.fivePlus => 'five_plus',
      };
}
