import '../../food_logging/domain/food_diary.dart';
import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';

/// Local user inputs. No model-generated owner, object IDs or nutrition facts.
sealed class AssistantAction {
  const AssistantAction();
}

final class FoodInput extends AssistantAction {
  FoodInput({
    required this.query,
    required String quantity,
    required this.day,
    required DateTime today,
    required this.meal,
  }) : grams = FoodAmount.grams(quantity) {
    validateDiaryDate(day, today);
    if (query.trim().isEmpty ||
        query.runes.length > 120 ||
        (meal != null && (meal! < 1 || meal! > 8))) {
      throw const FormatException();
    }
  }
  final String query, day;
  final FoodAmount grams;
  // null is explicit Snack only. An unresolved meal must not construct FoodInput.
  final int? meal;
}

final class WorkingSetInput extends AssistantAction {
  WorkingSetInput({
    required String repetitions,
    required this.mode,
    required this.load,
  }) : reps = parseWorkoutReps(repetitions) {
    if ((load != null) != (mode == WorkoutLoadMode.externalTotal)) {
      throw const FormatException();
    }
  }
  final WorkoutLoadMode mode;
  final WorkoutLoad? load;
  final int reps;
}

final class WeightInput extends AssistantAction {
  WeightInput(this.day, String value) : weight = ProgressValue.parse(value);
  final ProgressDate day;
  final ProgressValue weight;
  ProgressDailyMetric propose({
    required ProgressSnapshot snapshot,
    required ProgressDate today,
    required String timezone,
    required String Function() newId,
  }) {
    if (!snapshot.range.contains(day)) throw const FormatException();
    final old = snapshot.metricOn(day);
    if (old?.deleted == true || old?.weight == weight) {
      throw const FormatException('Cần kiểm tra bản ghi ngày.');
    }
    return proposeProgressMetric(
      ownerId: snapshot.ownerId,
      createId: old?.id ?? newId(),
      date: day,
      timezone: timezone,
      today: today,
      expectedVersion: old?.version ?? 0,
      operation: old == null
          ? ProgressMetricOperation.create
          : ProgressMetricOperation.patch,
      current: old,
      weight: ProgressFieldInput.set(weight.decimal),
      waist: const ProgressFieldInput.unchanged(),
    );
  }
}
