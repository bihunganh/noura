import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/application/auth_controller.dart';
import '../../food_logging/domain/food_diary.dart';
import '../data/nutrition_diary_reader.dart';
import '../data/supabase_nutrition_diary_source.dart';
import 'nutrition_diary_controller.dart';

typedef WeekEnergy = ({String date, FoodAmount? kcal, int count});

/// Loaded only for the open week tab. Keep daily totals, never the other
/// days' individual records. Null denotes a future day, not a zero intake.
final diaryWeekProvider = FutureProvider.autoDispose<List<WeekEnergy>>((
  ref,
) async {
  final view = ref.watch(nutritionDiaryControllerProvider);
  final session = ref.watch(authControllerProvider.select((s) => s.session));
  final gateway = ref.watch(authenticationGatewayProvider);
  final factory = ref.watch(nutritionDiarySourceProvider);
  final owner = session.userId;
  final base = view.day;
  if (owner == null ||
      !session.onboardingComplete ||
      factory == null ||
      view.phase != NutritionDiaryPhase.ready ||
      base == null ||
      view.date != base.date ||
      gateway.currentSession?.userId != owner ||
      base.groups.values
          .expand((items) => items)
          .any((e) => e.ownerId != owner)) {
    throw StateError('Diary unavailable');
  }
  final scope = NutritionDiarySession(owner);
  final today = diaryDate(ref.watch(nutritionDiaryCalendarProvider)());
  final selected = DateTime.parse('${view.date}T00:00Z');
  final monday = selected.subtract(Duration(days: selected.weekday - 1));
  final timeout = ref.watch(nutritionDiaryTimeoutProvider);
  var active = true;
  ref.onDispose(() => active = false);
  bool current() =>
      active &&
      ref.mounted &&
      identical(ref.read(nutritionDiaryControllerProvider), view) &&
      identical(ref.read(authControllerProvider).session, session) &&
      gateway.currentSession?.userId == owner;
  final dates = [
    for (var i = 0; i < 7; i++) diaryDate(monday.add(Duration(days: i))),
  ];
  Map<String, NutritionDiaryPageSource>? window;
  NutritionDiaryPageSource? single;
  NutritionDiaryPageSource sourceFor(String date) {
    final batch = window;
    if (batch != null) return batch[date]!;
    final source = single ?? factory();
    single = null;
    return source;
  }

  Future<WeekEnergy> read(int i) async {
    if (!current()) throw StateError('Diary changed');
    final date = dates[i];
    if (date.compareTo(today) > 0) return (date: date, kcal: null, count: 0);
    final day = date == view.date
        ? base
        : await NutritionDiaryReader(
            source: sourceFor(date),
            currentSession: () => current() ? scope : null,
          ).readDay(session: scope, date: date);
    if (!current()) throw StateError('Diary changed');
    return (
      date: date,
      kcal: day.totals.values['kcal'],
      count: day.groups.values.fold<int>(0, (n, rows) => n + rows.length),
    );
  }

  Future<List<WeekEnergy>> load() async {
    final past = dates.where((d) => d.compareTo(today) <= 0);
    if (past.where((d) => d != view.date).length > 1) {
      final source = factory();
      if (source is SupabaseNutritionDiarySource) {
        window = await source.captureWeek(
          owner: owner,
          first: past.first,
          last: past.last,
          selected: view.date,
          requireCurrent: () {
            if (!current()) throw StateError('Diary changed');
          },
        );
      } else {
        single = source;
      }
    }
    final result = <WeekEnergy>[];
    for (var i = 0; i < 7; i += 2) {
      result.addAll(
        await Future.wait([read(i), if (i < 6) read(i + 1)], eagerError: true),
      );
    }
    return List.unmodifiable(result);
  }

  try {
    return await load().timeout(timeout);
  } finally {
    active = false;
  }
});
