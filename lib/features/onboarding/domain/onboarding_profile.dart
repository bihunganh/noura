enum NutritionFocus { weightManagement, muscleAndBodyComposition }

enum WeightGoal { loseWeight, maintainWeight, gainWeight }

enum BodyCompositionGoal { loseFat, buildMuscle, recomposition }

enum EquationSex { female, male }

enum ActivityLevel { sedentary, light, moderate, veryActive }

enum ResistanceTrainingFrequency {
  notCurrently,
  oneToTwo,
  threeToFour,
  fivePlus,
}

enum OnboardingStep { goal, body, activity, plan }

extension NutritionFocusDetails on NutritionFocus {
  String get label => switch (this) {
    NutritionFocus.weightManagement => 'Weight management',
    NutritionFocus.muscleAndBodyComposition => 'Muscle & body composition',
  };

  String get description => switch (this) {
    NutritionFocus.weightManagement =>
      'Manage a lower, stable, or higher body weight.',
    NutritionFocus.muscleAndBodyComposition =>
      'Support fat loss, muscle growth, or recomposition.',
  };
}

extension WeightGoalDetails on WeightGoal {
  String get label => switch (this) {
    WeightGoal.loseWeight => 'Lose weight',
    WeightGoal.maintainWeight => 'Maintain weight',
    WeightGoal.gainWeight => 'Gain weight',
  };

  String get description => switch (this) {
    WeightGoal.loseWeight =>
      'Move toward a lower scale weight with a calorie target.',
    WeightGoal.maintainWeight =>
      'Keep your weight stable and build consistent eating habits.',
    WeightGoal.gainWeight =>
      'Move toward a higher scale weight with a controlled surplus.',
  };

  String get directionLabel => switch (this) {
    WeightGoal.loseWeight => 'Toward a lower scale weight',
    WeightGoal.maintainWeight => 'Keep scale weight stable',
    WeightGoal.gainWeight => 'Toward a higher scale weight',
  };
}

extension BodyCompositionGoalDetails on BodyCompositionGoal {
  String get label => switch (this) {
    BodyCompositionGoal.loseFat => 'Lose fat',
    BodyCompositionGoal.buildMuscle => 'Build muscle',
    BodyCompositionGoal.recomposition => 'Body recomposition',
  };

  String get description => switch (this) {
    BodyCompositionGoal.loseFat =>
      'Reduce body fat while supporting muscle retention.',
    BodyCompositionGoal.buildMuscle =>
      'Support muscle growth with protein and a controlled surplus.',
    BodyCompositionGoal.recomposition =>
      'Support muscle gain and fat loss around a stable body weight.',
  };

  String get planExplanation => switch (this) {
    BodyCompositionGoal.loseFat =>
      'Uses a conservative calorie deficit and a higher protein target. '
          'It does not guarantee muscle retention.',
    BodyCompositionGoal.buildMuscle =>
      'Uses a modest calorie surplus and a protein target to support training. '
          'It is not a weight-gain prescription.',
    BodyCompositionGoal.recomposition =>
      'Uses estimated maintenance calories with a higher protein target. '
          'Simultaneous muscle gain and fat loss is not guaranteed.',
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

extension ResistanceTrainingFrequencyDetails on ResistanceTrainingFrequency {
  String get label => switch (this) {
    ResistanceTrainingFrequency.notCurrently => 'Not currently',
    ResistanceTrainingFrequency.oneToTwo => '1–2 days/week',
    ResistanceTrainingFrequency.threeToFour => '3–4 days/week',
    ResistanceTrainingFrequency.fivePlus => '5+ days/week',
  };
}

class NutritionGoalSelection {
  const NutritionGoalSelection.weightManagement(this.weightGoal)
    : focus = NutritionFocus.weightManagement,
      bodyCompositionGoal = null;

  const NutritionGoalSelection.bodyComposition(this.bodyCompositionGoal)
    : focus = NutritionFocus.muscleAndBodyComposition,
      weightGoal = null;

  final NutritionFocus focus;
  final WeightGoal? weightGoal;
  final BodyCompositionGoal? bodyCompositionGoal;

  String get label => weightGoal?.label ?? bodyCompositionGoal!.label;
}

class OnboardingProfile {
  OnboardingProfile({
    this.nutritionFocus,
    this.goalSelection,
    this.equationSex,
    this.age,
    this.heightCm,
    this.currentWeightKg,
    this.targetWeightKg,
    this.activityLevel,
    this.resistanceTrainingFrequency,
    this.dailyPlan,
    this.isCompleted = false,
  }) {
    if (goalSelection != null && goalSelection!.focus != nutritionFocus) {
      throw ArgumentError(
        'Goal selection must match the selected nutrition focus.',
      );
    }
    if (nutritionFocus != NutritionFocus.muscleAndBodyComposition &&
        resistanceTrainingFrequency != null) {
      throw ArgumentError(
        'Resistance frequency belongs only to body-composition plans.',
      );
    }
  }

  final NutritionFocus? nutritionFocus;
  final NutritionGoalSelection? goalSelection;
  final EquationSex? equationSex;
  final int? age;
  final double? heightCm;
  final double? currentWeightKg;
  final double? targetWeightKg;
  final ActivityLevel? activityLevel;
  final ResistanceTrainingFrequency? resistanceTrainingFrequency;
  final DailyPlan? dailyPlan;
  final bool isCompleted;

  WeightGoal? get weightGoal => goalSelection?.weightGoal;
  BodyCompositionGoal? get bodyCompositionGoal =>
      goalSelection?.bodyCompositionGoal;

  bool get hasValidGoal =>
      nutritionFocus != null && goalSelection?.focus == nutritionFocus;

  bool get targetWeightIsRequired =>
      weightGoal == WeightGoal.loseWeight ||
      weightGoal == WeightGoal.gainWeight;

  bool get hasValidTargetWeight {
    final target = targetWeightKg;
    final current = currentWeightKg;
    if (target == null) return !targetWeightIsRequired;
    if (!target.isFinite || target < 30 || target > 350) return false;
    if (weightGoal == WeightGoal.loseWeight) {
      return current != null && target < current;
    }
    if (weightGoal == WeightGoal.gainWeight) {
      return current != null && target > current;
    }
    return true;
  }

  bool get hasValidBodyDetails =>
      equationSex != null &&
      age != null &&
      age! >= 18 &&
      age! <= 100 &&
      heightCm != null &&
      heightCm!.isFinite &&
      heightCm! >= 100 &&
      heightCm! <= 250 &&
      currentWeightKg != null &&
      currentWeightKg!.isFinite &&
      currentWeightKg! >= 30 &&
      currentWeightKg! <= 350 &&
      hasValidTargetWeight;

  bool get hasValidActivity =>
      activityLevel != null &&
      (nutritionFocus != NutritionFocus.muscleAndBodyComposition ||
          resistanceTrainingFrequency != null);

  bool get canCalculate =>
      hasValidGoal && hasValidBodyDetails && hasValidActivity;

  OnboardingStep get earliestIncompleteStep {
    if (!hasValidGoal) return OnboardingStep.goal;
    if (!hasValidBodyDetails) return OnboardingStep.body;
    if (!hasValidActivity) return OnboardingStep.activity;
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
    required this.proteinCapApplied,
  });

  final double reeKcal;
  final double tdeeKcal;
  final int calorieTarget;
  final int carbohydrateGrams;
  final int proteinGrams;
  final int fatGrams;
  final bool lowerBoundaryApplied;
  final bool proteinCapApplied;
}
