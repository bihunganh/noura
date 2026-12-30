import '../../food_logging/domain/food_diary.dart';
import '../../progress/domain/progress.dart';

/// Vietnam civil dates. New goal events apply on their recorded day.
/// Existing versions retain their original next-day effective dates.
String goalDay(DateTime instant, [int offset = 0]) => instant
    .toUtc()
    .add(Duration(hours: 7, days: offset))
    .toIso8601String()
    .substring(0, 10);

final class DailyGoal {
  DailyGoal.fromRow(String owner, Map<String, dynamic> row)
    : date = ProgressDate.parse(row['effective_on'] as String).value,
      recorded = DateTime.parse(row['recorded_at'] as String),
      calories = row['daily_calories'] as int,
      carbs = row['carbohydrate_grams'] as int?,
      fat = row['fat_grams'] as int?,
      options = row['suggested'] == null ? null : CalorieOptions.fromRow(row),
      protein = row['protein_grams'] as int {
    if (row['user_id'] != owner ||
        owner.isEmpty ||
        !recorded.isUtc ||
        goalDay(recorded, row['immediate'] == true ? 0 : 1) != date ||
        (carbs ?? 0) < 0 ||
        (fat ?? 0) < 0 ||
        calories <= 0 ||
        protein < 0) {
      throw const FormatException('Invalid goal version');
    }
  }
  DailyGoal.past(String owner, Map<String, dynamic> row)
    : date = ProgressDate.parse(row['effective_on'] as String).value,
      recorded = DateTime.parse(row['recorded_at'] as String),
      calories = row['daily_calories'] as int,
      protein = row['protein_grams'] as int,
      carbs = null,
      fat = null,
      options = null {
    if (owner.isEmpty ||
        owner != row['user_id'] ||
        !recorded.isUtc ||
        date.compareTo(goalDay(recorded)) >= 0 ||
        !validPastAmounts(calories, protein)) {
      throw const FormatException('Invalid past target');
    }
  }
  bool get historical => date.compareTo(goalDay(recorded)) < 0;
  final String date;
  final DateTime recorded;
  final int calories, protein;
  final int? carbs, fat;
  final CalorieOptions? options;
}

final class CalorieOptions {
  CalorieOptions.fromRow(Map<String, dynamic> row)
    : suggested = row['suggested'] as int,
      maintenance = row['maintenance'] as int,
      min = row['min_kcal'] as int,
      max = row['max_kcal'] as int {
    if (suggested <= 0 ||
        maintenance <= 0 ||
        min <= 0 ||
        max < min ||
        max > 10000) {
      throw const FormatException('Invalid goal range');
    }
  }
  final int suggested, maintenance, min, max;
  bool accepts(int kcal) => kcal == suggested || (kcal >= min && kcal <= max);
  int? fromInput(String text, {required bool deficit}) {
    if (!RegExp(r'^[0-9]{1,5}$').hasMatch(text.trim())) return null;
    final n = int.parse(text);
    final kcal = deficit ? maintenance - n : n;
    return accepts(kcal) ? kcal : null;
  }
}

bool validPastAmounts(int kcal, int protein) =>
    kcal > 0 &&
    kcal <= 10000 &&
    protein > 0 &&
    protein <= 1000 &&
    protein * 4 <= kcal;

final class GoalHistory {
  GoalHistory(
    this.owner,
    this.observed,
    List<Map<String, dynamic>> rows, {
    List<Map<String, dynamic>> past = const [],
  }) : overrides = Map.unmodifiable({
         for (final row in past)
           row['effective_on'] as String: DailyGoal.past(owner, row),
       }),
       versions = List.unmodifiable(
         rows.map((r) => DailyGoal.fromRow(owner, r)),
       ) {
    if (!observed.isUtc ||
        rows.length > 32 ||
        past.length > 31 ||
        overrides.length != past.length ||
        overrides.values.any((g) => g.recorded.isAfter(observed)) ||
        versions.map((v) => v.date).toSet().length != versions.length ||
        versions.any((v) => v.recorded.isAfter(observed))) {
      throw const FormatException('Invalid goal history');
    }
  }
  final String owner;
  final DateTime observed;
  final Map<String, DailyGoal> overrides;
  final List<DailyGoal> versions;
  String get revision => [
    ...versions.map((g) => g.recorded.toIso8601String()),
    for (final g in overrides.values)
      '${g.date}=${g.calories}/${g.protein}@${g.recorded.toIso8601String()}',
  ].join(',');
  DailyGoal? on(String day) {
    if (overrides.containsKey(day)) return overrides[day];
    DailyGoal? latest;
    for (final goal in versions) {
      if (goal.date.compareTo(day) <= 0 &&
          (latest == null || goal.date.compareTo(latest.date) > 0)) {
        latest = goal;
      }
    }
    return latest;
  }
}

final class GoalRate {
  const GoalRate(this.hits, this.days);
  final int hits, days;
  String get label {
    if (days == 0) return 'chưa đủ dữ liệu';
    final tenths = (2000 * hits + days) ~/ (2 * days);
    return '$hits/$days ngày (${tenths ~/ 10},${tenths % 10}%)';
  }
}

final class NutritionAdherence {
  NutritionAdherence._(this.energy, this.protein, this.openDays, this.details);
  final GoalRate energy, protein;
  final int openDays;
  final List<String> details;
  String get summary => [
    'Bám mục tiêu theo nhật ký (±10%)',
    'Năng lượng: ${energy.label}',
    'Protein: ${protein.label}',
    if (openDays > 0) 'Chưa tính $openDays ngày có log chưa kết thúc.',
    if (energy.days == 0 && openDays == 0) 'Thiếu mục tiêu lịch sử tương ứng.',
    'Chỉ tính ngày đã qua có log và mục tiêu. Nhật ký có thể chưa đủ bữa.',
  ].join('\n');

  static NutritionAdherence calculate(
    Map<String, FoodNutrition> totals,
    GoalHistory history,
  ) {
    int e = 0, p = 0, days = 0, pdays = 0, open = 0;
    final details = <String>[];
    final today = goalDay(history.observed);
    for (final day in totals.keys.toList()..sort()) {
      if (day.compareTo(today) >= 0) {
        open++;
        details.add('$day · Ngày chưa kết thúc');
        continue;
      }
      final goal = history.on(day);
      if (goal == null) {
        details.add('$day · Chưa có mục tiêu có hiệu lực');
        continue;
      }
      final row = totals[day]!;
      String status(String key, int target, void Function() hit) {
        final value = row.values[key]!.units;
        final unit = BigInt.from(target) * BigInt.from(10000);
        final delta = (value - unit) * BigInt.from(10);
        if (delta < -unit) return 'dưới khoảng';
        if (delta > unit) return 'trên khoảng';
        hit();
        return 'trong khoảng';
      }

      days++;
      final kcal = status('kcal', goal.calories, () => e++);
      String prot = 'thiếu mục tiêu';
      if (goal.protein > 0) {
        pdays++;
        prot = status('protein', goal.protein, () => p++);
      }
      details.add(
        '$day · ${goal.historical ? 'Mục tiêu bổ sung cho' : 'Mục tiêu từ'} ${goal.date}\n'
        '${row.toJson()["kcal"]} / ${goal.calories} kcal · $kcal\n'
        'Protein ${row.toJson()["protein"]} g · ${goal.protein > 0 ? "${goal.protein} g · " : ""}$prot',
      );
    }
    return NutritionAdherence._(
      GoalRate(e, days),
      GoalRate(p, pdays),
      open,
      List.unmodifiable(details),
    );
  }
}
