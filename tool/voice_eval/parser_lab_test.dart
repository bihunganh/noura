// Run explicitly with flutter test. Offline diagnostic, not an ASR acceptance test.
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/draft_intent.dart';
import 'package:noura/features/assistant/application/review_assistant.dart'
    show foldVietnamese;
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';
import 'package:noura/features/workout/application/workout_sentence.dart';
import '../../test/features/workout/workout_library_8007_test.dart'
    show catalogFixture;

String norm(String value) =>
    foldVietnamese(value).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
dynamic read(String path) => jsonDecode(File(path).readAsStringSync());

void main() {
  final cases = read('tool/voice_eval/cases.json') as List;
  final exercises = catalogFixture();
  final foods = <dynamic>[
    ...read('data/food_catalog/m6/batch_01.json')['retained'],
    for (final n in [1, 2, 3])
      ...read('data/food_catalog/m6/batch_0$n.json')['additions'],
  ];
  // Check only whether a local candidate can be retrieved uniquely.
  // This does not perform a production RPC or assume a user selection.
  String? candidate(String query) {
    final key = norm(diaryFoodLookup(query));
    final possible = foods.where((row) {
      final name = norm(row['display_name']);
      return name == key || name.startsWith('$key ');
    });
    return possible.length == 1 ? possible.single['catalog_key'] : null;
  }

  for (final mode in ['text', 'synthetic']) {
    final path = 'build/voice-lab8060/public_synthetic.json';
    test(
      'Non-identifying scores $mode',
      () {
        final samples = mode == 'text'
            ? {for (final c in cases) c['id']: c['transcript']}
            : read(path);
        expect(samples.length, cases.length);
        final total = <String, int>{}, ok = <String, int>{};
        final lines = [
          'id,parsed,name,amount,unit,catalog,all_foods,simple_draft',
        ];
        for (final c in cases) {
          final id = c['id'], sentence = samples[id] as String;
          final workout = c['intent'] == 'log_workout';
          final goal = c['items'] as List;
          final parsed =
              <({String name, num? amount, String? unit, String? key})>[];
          var contextOk = false;
          if (c['intent'] == 'unknown') continue;
          try {
            if (draftClarification(
                  sentence,
                  workout: workout,
                  workoutNames: exercises.map((e) => e.displayName),
                ) !=
                null) {
              throw const FormatException();
            }
            if (workout) {
              final groups = parseWorkoutSentence(sentence, exercises);
              contextOk =
                  mentionsWorkoutToday(sentence) &&
                  groups.length == goal.length;
              for (final (i, g) in groups.indexed) {
                if (i >= goal.length ||
                    g.inferredCount ||
                    g.count != goal[i]['sets'] ||
                    g.reps != goal[i]['reps'] ||
                    (g.load == null ? null : double.parse(g.load!.decimal)) !=
                        goal[i]['weight_kg']) {
                  contextOk = false;
                }
                parsed.add((
                  name: g.option.displayName,
                  amount: g.reps,
                  unit: 'rep',
                  key: g.option.exerciseId,
                ));
              }
            } else {
              final result = DiaryFoodSentence.parse(
                sentence,
                today: DateTime(2026, 12, 18),
                defaultDay: '2026-12-16',
                defaultMeal: 4,
              );
              contextOk =
                  result.day ==
                      (c['date_reference'] == 'today'
                          ? '2026-12-18'
                          : '2026-12-17') &&
                  result.meal ==
                      {
                        'breakfast': 1,
                        'lunch': 2,
                        'dinner': 3,
                        'snack': 0,
                      }[c['meal']];
              for (final food in result.items) {
                final portion = (food.portion ?? '').split(' ');
                final String? unit = food.grams != null
                    ? 'g'
                    : portion.length > 1
                    ? portion.last
                    : null;
                final amount = food.grams != null
                    ? double.parse(food.grams!.decimal)
                    : portion.first == 'nửa'
                    ? 0.5
                    : double.tryParse(portion.first.replaceAll(',', '.'));
                parsed.add((
                  name: food.query,
                  amount: amount,
                  unit: unit,
                  key: candidate(food.query),
                ));
              }
            }
          } on FormatException {
            parsed.clear();
          }
          final cells = <String>[];
          void tally(String key, bool? yes) {
            cells.add(
              yes == null
                  ? ''
                  : yes
                  ? '1'
                  : '0',
            );
            if (yes == null) return;
            total[key] = (total[key] ?? 0) + 1;
            ok[key] = (ok[key] ?? 0) + (yes ? 1 : 0);
          }

          final size = parsed.length == goal.length;
          bool matches(bool Function(int i) check) =>
              size && List.generate(parsed.length, (i) => i).every(check);
          final name = matches(
            (i) => norm(parsed[i].name) == norm(goal[i]['spoken_name'] ?? ''),
          );
          final amount = matches(
            (i) =>
                parsed[i].amount ==
                (goal[i]['quantity'] ?? 0) *
                    (const {'kg': 1000, 'lạng': 100}[goal[i]['unit']] ?? 1),
          );
          final unit = matches(
            (i) =>
                parsed[i].unit ==
                (const {'kg': 'g', 'lạng': 'g'}[goal[i]['unit']] ??
                    goal[i]['unit']),
          );
          final mapped = matches(
            (i) => parsed[i].key != null && parsed[i].key == goal[i]['catalog'],
          );
          final food = !workout;
          tally('count', size);
          tally('foodName', food ? name : null);
          tally(
            'foodAmount',
            food && goal.every((e) => e['quantity'] != null) ? amount : null,
          );
          tally(
            'foodUnit',
            food && goal.every((e) => e['unit'] != null) ? unit : null,
          );
          tally(
            'catalog',
            goal.every((e) => e['catalog'] != null) ? mapped : null,
          );
          tally(
            'multiFood',
            food && goal.length > 1 ? name && amount && unit : null,
          );
          tally(
            'simpleDraft',
            c['simple']
                ? contextOk && mapped && (workout || name && amount && unit)
                : null,
          );
          lines.add([id, ...cells].join(','));
        }
        expect(total['simpleDraft'], 12);
        File(
          'build/voice-lab8060/${mode}_parser.csv',
        ).writeAsStringSync('${lines.join("\n")}\n');
        for (final key in total.keys) {
          // ignore: avoid_print
          print('$mode $key ${ok[key]}/${total[key]}');
        }
      },
      skip: mode == 'synthetic' && !File(path).existsSync(),
    );
  }
}
