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
    NutritionFocus.weightManagement => 'Kiểm soát cân nặng',
    NutritionFocus.muscleAndBodyComposition => 'Cơ và mỡ cơ thể',
  };

  String get description => switch (this) {
    NutritionFocus.weightManagement => 'Giảm cân, giữ cân hoặc tăng cân.',
    NutritionFocus.muscleAndBodyComposition =>
      'Hỗ trợ giảm mỡ, tăng cơ hoặc kết hợp cả hai.',
  };
}

extension WeightGoalDetails on WeightGoal {
  String get label => switch (this) {
    WeightGoal.loseWeight => 'Giảm cân',
    WeightGoal.maintainWeight => 'Giữ cân',
    WeightGoal.gainWeight => 'Tăng cân',
  };

  String get description => switch (this) {
    WeightGoal.loseWeight => 'Tôi muốn giảm số kg trên cân.',
    WeightGoal.maintainWeight => 'Tôi muốn duy trì cân nặng hiện tại.',
    WeightGoal.gainWeight => 'Tôi muốn tăng thêm vài kg.',
  };

  String get directionLabel => switch (this) {
    WeightGoal.loseWeight => 'Giảm dần',
    WeightGoal.maintainWeight => 'Giữ ổn định',
    WeightGoal.gainWeight => 'Tăng dần',
  };
}

extension BodyCompositionGoalDetails on BodyCompositionGoal {
  String get label => switch (this) {
    BodyCompositionGoal.loseFat => 'Giảm mỡ',
    BodyCompositionGoal.buildMuscle => 'Tăng cơ',
    BodyCompositionGoal.recomposition => 'Tăng cơ và giảm mỡ',
  };

  String get description => switch (this) {
    BodyCompositionGoal.loseFat => 'Tôi muốn gọn hơn và giữ cơ.',
    BodyCompositionGoal.buildMuscle => 'Tôi muốn phát triển cơ bắp.',
    BodyCompositionGoal.recomposition =>
      'Tôi muốn săn chắc hơn mà vẫn giữ cân.',
  };

  String get planExplanation => switch (this) {
    BodyCompositionGoal.loseFat =>
      'Mục tiêu chất đạm giúp bạn giữ cơ khi giảm mỡ. '
          'Khả năng giữ cơ còn tùy thuộc từng người.',
    BodyCompositionGoal.buildMuscle =>
      'Kế hoạch chú trọng chất đạm để hỗ trợ cơ bắp khi tập luyện. '
          'Bạn không cần đặt mục tiêu tăng cân.',
    BodyCompositionGoal.recomposition =>
      'Kế hoạch hướng tới giữ cân và chú trọng chất đạm. '
          'Tốc độ thay đổi cơ và mỡ có thể khác nhau.',
  };
}

extension EquationSexDetails on EquationSex {
  String get label => switch (this) {
    EquationSex.female => 'Công thức cho nữ',
    EquationSex.male => 'Công thức cho nam',
  };
}

extension ActivityLevelDetails on ActivityLevel {
  String get label => switch (this) {
    ActivityLevel.sedentary => 'Ít vận động',
    ActivityLevel.light => 'Vận động nhẹ',
    ActivityLevel.moderate => 'Vận động vừa',
    ActivityLevel.veryActive => 'Vận động nhiều',
  };

  String get description => switch (this) {
    ActivityLevel.sedentary => 'Tôi thường ngồi làm việc, ít đi lại và ít tập.',
    ActivityLevel.light => 'Tôi đi bộ thư thả hoặc tập nhẹ 1–3 ngày mỗi tuần.',
    ActivityLevel.moderate =>
      'Tôi tập vừa sức 3–5 ngày mỗi tuần hoặc đi lại nhiều khi làm việc.',
    ActivityLevel.veryActive =>
      'Tôi làm việc nặng hoặc tập cường độ cao hầu hết các ngày.',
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
    ResistanceTrainingFrequency.notCurrently => 'Hiện chưa tập',
    ResistanceTrainingFrequency.oneToTwo => '1–2 ngày/tuần',
    ResistanceTrainingFrequency.threeToFour => '3–4 ngày/tuần',
    ResistanceTrainingFrequency.fivePlus => 'Từ 5 ngày/tuần',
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
