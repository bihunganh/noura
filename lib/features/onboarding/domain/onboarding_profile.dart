enum NutritionGoal { lose, maintain, gain }

enum EquationSex { female, male }

enum ActivityLevel { sedentary, light, moderate, veryActive }

enum OnboardingStep { goal, body, activity, plan }

extension NutritionGoalDetails on NutritionGoal {
  String get label => switch (this) {
    NutritionGoal.lose => 'Lose weight',
    NutritionGoal.maintain => 'Maintain weight',
    NutritionGoal.gain => 'Gain weight',
  };

  String get description => switch (this) {
    NutritionGoal.lose => 'Create a calorie deficit and see results.',
    NutritionGoal.maintain => 'Stay balanced and maintain your weight.',
    NutritionGoal.gain => 'Build healthy habits and gain strength.',
  };
}

extension EquationSexDetails on EquationSex {
  String get label => switch (this) {
    EquationSex.female => 'Female equation',
    EquationSex.male => 'Male equation',
  };
}

extension ActivityLevelDetails on ActivityLevel {
  String get label => switch (this) {
    ActivityLevel.sedentary => 'Sedentary',
    ActivityLevel.light => 'Lightly active',
    ActivityLevel.moderate => 'Moderately active',
    ActivityLevel.veryActive => 'Very active',
  };

  String get description => switch (this) {
    ActivityLevel.sedentary => 'Mostly seated with little planned exercise.',
    ActivityLevel.light => 'Light exercise or active movement 1–3 days a week.',
    ActivityLevel.moderate => 'Moderate exercise 3–5 days a week.',
    ActivityLevel.veryActive => 'Hard exercise or physical work most days.',
  };

  double get factor => switch (this) {
    ActivityLevel.sedentary => 1.2,
    ActivityLevel.light => 1.375,
    ActivityLevel.moderate => 1.55,
    ActivityLevel.veryActive => 1.725,
  };
}

class OnboardingProfile {
  const OnboardingProfile({
    this.goal,
    this.equationSex,
    this.age,
    this.heightCm,
    this.currentWeightKg,
    this.targetWeightKg,
    this.activityLevel,
    this.dailyPlan,
    this.isCompleted = false,
  });

  final NutritionGoal? goal;
  final EquationSex? equationSex;
  final int? age;
  final double? heightCm;
  final double? currentWeightKg;
  final double? targetWeightKg;
  final ActivityLevel? activityLevel;
  final DailyPlan? dailyPlan;
  final bool isCompleted;

  bool get hasValidBodyDetails =>
      equationSex != null &&
      age != null &&
      heightCm != null &&
      currentWeightKg != null &&
      targetWeightKg != null;

  bool get canCalculate =>
      goal != null && hasValidBodyDetails && activityLevel != null;

  OnboardingStep get earliestIncompleteStep {
    if (goal == null) return OnboardingStep.goal;
    if (!hasValidBodyDetails) return OnboardingStep.body;
    if (activityLevel == null) return OnboardingStep.activity;
    return OnboardingStep.plan;
  }
}

class DailyPlan {
  const DailyPlan({
    required this.reeKcal,
    required this.tdeeKcal,
    required this.calorieTarget,
    required this.carbohydrateGrams,
    required this.proteinGrams,
    required this.fatGrams,
    required this.lowerBoundaryApplied,
  });

  final double reeKcal;
  final double tdeeKcal;
  final int calorieTarget;
  final int carbohydrateGrams;
  final int proteinGrams;
  final int fatGrams;
  final bool lowerBoundaryApplied;
}
