import '../../nutrition_diary/domain/nutrition_food.dart';
import '../domain/assistant_action.dart';
import 'food_action.dart';
import 'review_assistant.dart';

final class IncompleteFoodSearch implements Exception {
  const IncompleteFoodSearch();
}

/// Resolve only existing words in display names, in order. No guessed ID or
/// unapproved synonyms. Never send the whole utterance as a search term.
Future<List<NutritionFood>> findCatalogFoods({
  required FoodInput input,
  required String owner,
  required NutritionFoodGateway source,
  required bool Function() current,
}) async {
  final words = foldVietnamese(input.query).split(' ');
  if (!current() || words.any((w) => !RegExp(r'^[a-z]+$').hasMatch(w))) {
    return const [];
  }
  final rows = <NutritionFood>[], seen = <String>{};
  String? lookahead;
  final elapsed = Stopwatch()..start();
  // Same 20 results + one lookahead as M1. Never offer partial choices.
  for (int offset = 0; ; offset += 20) {
    if (!current()) return const [];
    final remaining = const Duration(seconds: 12) - elapsed.elapsed;
    if (offset > 500 || remaining <= Duration.zero) {
      throw const IncompleteFoodSearch();
    }
    final page = await source
        .search(ownerId: owner, query: words.first, offset: offset)
        .timeout(remaining);
    if (!current()) return const [];
    if (page.length > 21 ||
        (lookahead != null &&
            (page.isEmpty || page.first.identity != lookahead))) {
      throw const IncompleteFoodSearch();
    }
    lookahead = page.length == 21 ? page.last.identity : null;
    for (final food in page.take(20)) {
      if (!seen.add(food.identity)) throw const IncompleteFoodSearch();
      if (FoodActions.eligible(food)) rows.add(food);
    }
    if (page.length <= 20) break;
  }
  bool matches(NutritionFood food) {
    if (!FoodActions.eligible(food)) {
      return false;
    }
    final name = foldVietnamese(food.name).split(RegExp(r'[^a-z0-9]+'));
    int cursor = 0;
    for (final word in words) {
      final i = name.indexOf(word, cursor);
      if (i < 0) {
        return false;
      }
      cursor = i + 1;
    }
    return true;
  }

  return List.unmodifiable(rows.where(matches));
}
