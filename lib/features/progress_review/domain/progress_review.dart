import '../../food_logging/domain/food_diary.dart';
import '../../nutrition_diary/domain/nutrition_diary_read.dart';
import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';
import '../../workout/domain/workout_summary.dart';

import 'nutrition_adherence.dart';

/// The v03 fixture schema stays compatible. Goal history is optional.
/// Local mock implementation only; carries no authentication authority.
const progressReviewContractVersion = 'noura-review-local-v03';

final class ReviewSelection {
  ReviewSelection({
    required this.owner,
    required this.range,
    this.phase,
    int? expectedPhaseVersion,
    ProgressDate? firstDate,
    ProgressDate? secondDate,
    this.firstPhotoId,
    this.secondPhotoId,
  }) : firstDate = firstDate ?? range.start,
       secondDate = secondDate ?? range.end {
    progressIdentifier(owner);
    if ((phase == null && expectedPhaseVersion != null) ||
        (phase != null &&
            (phase!.deleted ||
                phase!.ownerId != owner ||
                phase!.version != expectedPhaseVersion ||
                phase!.range.key != range.key)) ||
        !range.contains(this.firstDate) ||
        !range.contains(this.secondDate)) {
      throw const FormatException('Lựa chọn Review không nhất quán.');
    }
  }
  final String owner;
  final ProgressRange range;
  final ProgressGoalPhase? phase;
  final ProgressDate firstDate, secondDate;
  final String? firstPhotoId, secondPhotoId;
  int get selectedDays =>
      DateTime.parse(
        '${range.end}T00:00:00Z',
      ).difference(DateTime.parse('${range.start}T00:00:00Z')).inDays +
      1;
}

/// Identity binds an individual request, including refreshes of the same range.
final class ReviewRequest {
  ReviewRequest(this.selection);
  final ReviewSelection selection;
}

final class ReviewRead<T> {
  ReviewRead({
    required this.request,
    required this.value,
    required this.revision,
    required this.loadedAt,
    required this.complete,
    required this.rowCount,
    this.goals,
  });
  final ReviewRequest request;
  final T value;
  final String revision;
  final DateTime loadedAt;
  final bool complete;
  final int rowCount;
  final GoalHistory? goals;
  void validate(ReviewRequest expected, int actualCount) {
    if (!identical(request, expected) ||
        !complete ||
        revision.trim().isEmpty ||
        rowCount != actualCount ||
        rowCount < 0) {
      throw const FormatException('Nguồn chưa đủ hoặc khác lượt lựa chọn.');
    }
  }
}

abstract interface class ReviewSource {
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(ReviewRequest r);
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r);
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r);
}

final class ReviewNutrition {
  ReviewNutrition._(
    this.totals,
    this.loggedDays,
    this.selectedDays,
    this.adherence,
  );
  factory ReviewNutrition.calculate(
    ReviewRequest r,
    ReviewRead<List<NutritionDiarySnapshot>> read,
  ) {
    read.validate(r, read.value.length);
    var total = FoodNutrition({for (final k in FoodNutrition.keys) k: '0'});
    final ids = <String>{};
    final days = <String, FoodNutrition>{};
    for (final row in read.value) {
      if (row.ownerId != r.selection.owner ||
          !ids.add(row.id) ||
          !r.selection.range.contains(ProgressDate.parse(row.date))) {
        throw const FormatException('Nguồn dinh dưỡng không nhất quán.');
      }
      days.update(
        row.date,
        (v) => v + row.nutrition,
        ifAbsent: () => row.nutrition,
      );
      total += row.nutrition;
    }
    final goals = read.goals;
    if (goals != null && goals.owner != r.selection.owner) {
      throw const FormatException('Goal owner mismatch');
    }
    return ReviewNutrition._(
      total,
      days.length,
      r.selection.selectedDays,
      goals == null || days.isEmpty
          ? null
          : NutritionAdherence.calculate(days, goals),
    );
  }
  final FoodNutrition totals;
  final int loggedDays, selectedDays;
  // Four-place diagnostic text retained for v00 fixture compatibility.
  // D5 UI text rounds the exact numerator/denominator directly to two places.
  Map<String, String>? get averageDisplay => loggedDays == 0
      ? null
      : {
          for (final k in FoodNutrition.keys)
            k: _average(totals.values[k]!.units, loggedDays),
        };
  static String _average(BigInt units, int count) {
    final divisor = BigInt.from(count);
    final rounded = (units * BigInt.two + divisor) ~/ (divisor * BigInt.two);
    final text = rounded.toString().padLeft(5, '0');
    return '${text.substring(0, text.length - 4)}.${text.substring(text.length - 4)}';
  }

  final NutritionAdherence? adherence;
  String get adherenceText =>
      adherence?.summary ??
      (loggedDays == 0
          ? 'Bám mục tiêu: chưa có ngày ghi nhật ký.'
          : 'Bám mục tiêu: chưa đọc được lịch sử mục tiêu.');
}

WorkoutSummary reviewWorkout(
  ReviewRequest r,
  ReviewRead<List<WorkoutSession>> read,
) {
  read.validate(r, read.value.length);
  final ids = <String>{};
  for (final row in read.value) {
    if (row.ownerId != r.selection.owner ||
        !ids.add(row.id) ||
        !r.selection.range.contains(ProgressDate.parse(row.date.value))) {
      throw const FormatException('Nguồn tập luyện không nhất quán.');
    }
  }
  return WorkoutSummary.calculate(
    ownerId: r.selection.owner,
    sessions: read.value,
    from: WorkoutDate.parse(r.selection.range.start.value),
    to: WorkoutDate.parse(r.selection.range.end.value),
  );
}

final class ReviewProgress {
  ReviewProgress._(this.snapshot, this.comparison, this.photos);
  factory ReviewProgress.calculate(
    ReviewRequest r,
    ReviewRead<ProgressSnapshot> read,
  ) {
    final s = read.value, choice = r.selection;
    read.validate(r, s.metrics.length + s.photos.length + s.phases.length);
    if (s.ownerId != choice.owner ||
        s.range.key != choice.range.key ||
        s.revision != read.revision) {
      throw const FormatException('Nguồn Progress khác lựa chọn.');
    }
    final p = choice.phase;
    if (p != null &&
        !s.phases.any(
          (v) =>
              v.id == p.id &&
              v.version == p.version &&
              !v.deleted &&
              v.range.key == p.range.key,
        )) {
      throw const FormatException('Giai đoạn đã thay đổi.');
    }
    final comparison = choice.firstDate == choice.secondDate
        ? null
        : ProgressComparison.fromSnapshot(
            s,
            choice.firstDate,
            choice.secondDate,
          );
    return ReviewProgress._(
      s,
      comparison,
      progressPhotoPair(
        snapshot: s,
        firstDate: choice.firstDate,
        secondDate: choice.secondDate,
        firstId: choice.firstPhotoId,
        secondId: choice.secondPhotoId,
      ),
    );
  }
  final ProgressSnapshot snapshot;
  final ProgressComparison? comparison;
  final List<ProgressPhoto> photos;
  bool get isEmpty =>
      !snapshot.metrics.any((r) => !r.deleted) &&
      !snapshot.photos.any((r) => r.state == ProgressPhotoState.ready);
}
