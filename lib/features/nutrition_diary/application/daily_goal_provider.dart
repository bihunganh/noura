import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/application/auth_controller.dart';
import '../../food_logging/domain/food_diary.dart' show diaryDate;
import '../../progress_review/domain/nutrition_adherence.dart';
import 'nutrition_diary_controller.dart';

/// Only the integrated app with versioned goals installs a reader.
typedef DailyGoalReader =
    Future<DailyGoal?> Function(String owner, String date);
final dailyGoalReaderProvider = Provider<DailyGoalReader?>((_) => null);

typedef DailyGoalWriter =
    Future<void> Function(
      String owner,
      String date,
      int kcal,
      DateTime expectedRecordedAt,
    );

/// Another request already changed the goal displayed by this editor.
final class GoalRevisionConflict implements Exception {}

final dailyGoalWriterProvider = Provider<DailyGoalWriter?>((_) => null);

final diaryGoalProvider = FutureProvider.autoDispose<DailyGoal?>((ref) async {
  final view = ref.watch(nutritionDiaryControllerProvider);
  final session = ref.watch(authControllerProvider.select((s) => s.session));
  final read = ref.watch(dailyGoalReaderProvider);
  final owner = session.userId;
  if (owner == null ||
      !session.onboardingComplete ||
      read == null ||
      view.phase != NutritionDiaryPhase.ready) {
    return null;
  }
  final day = view.day;
  if (day == null ||
      day.date != view.date ||
      day.groups.values.expand((s) => s).any((row) => row.ownerId != owner)) {
    return null;
  }
  final goal = await read(
    owner,
    view.date,
  ).timeout(const Duration(seconds: 10));
  if (!ref.mounted ||
      !identical(ref.read(authControllerProvider).session, session) ||
      !identical(ref.read(nutritionDiaryControllerProvider), view)) {
    return null;
  }
  if (goal != null && goal.date.compareTo(view.date) > 0) {
    throw const FormatException('Invalid goal date');
  }
  return goal;
});

/// One owner-scoped read ending on Sunday, sorted newest first. Seven daily
/// revisions plus the preceding one cover any week, even across a year boundary.
typedef WeeklyGoalReader =
    Future<GoalHistory> Function(String owner, String sunday);
final weeklyGoalReaderProvider = Provider<WeeklyGoalReader?>((_) => null);
typedef WeekGoal = ({
  String start,
  String end,
  int calories,
  Map<String, int> targets,
});

/// The target includes future days. No target is inferred before the first
/// effective revision. Return the covered interval to scope intake identically.
final diaryWeekGoalProvider = FutureProvider.autoDispose<WeekGoal?>((
  ref,
) async {
  final read = ref.watch(weeklyGoalReaderProvider);
  if (read == null) return null;
  final view = ref.watch(nutritionDiaryControllerProvider);
  final session = ref.watch(authControllerProvider.select((v) => v.session));
  final gateway = ref.watch(authenticationGatewayProvider);
  final owner = session.userId;
  final day = view.day;
  if (owner == null ||
      !session.onboardingComplete ||
      gateway.currentSession?.userId != owner ||
      view.phase != NutritionDiaryPhase.ready ||
      day == null ||
      day.date != view.date ||
      day.groups.values
          .expand((rows) => rows)
          .any((row) => row.ownerId != owner)) {
    return null;
  }
  final selected = DateTime.parse('${day.date}T00:00Z');
  final monday = selected.subtract(Duration(days: selected.weekday - 1));
  final sunday = diaryDate(monday.add(const Duration(days: 6)));
  final history = await read(
    owner,
    sunday,
  ).timeout(const Duration(seconds: 10));
  if (!ref.mounted ||
      gateway.currentSession?.userId != owner ||
      !identical(ref.read(authControllerProvider).session, session) ||
      !identical(ref.read(nutritionDiaryControllerProvider), view)) {
    return null;
  }
  if (history.owner != owner ||
      history.versions.any((g) => g.date.compareTo(sunday) > 0)) {
    throw const FormatException('Invalid weekly goal history');
  }
  final targets = <String, int>{};
  var calories = 0;
  for (var i = 0; i < 7; i++) {
    final date = diaryDate(monday.add(Duration(days: i)));
    final goal = history.on(date);
    if (goal == null) continue;
    targets[date] = goal.calories;
    calories += goal.calories;
  }
  if (targets.isEmpty) return null;
  return (
    start: targets.keys.first,
    end: sunday,
    calories: calories,
    targets: Map<String, int>.unmodifiable(targets),
  );
}, retry: (_, _) => null);
