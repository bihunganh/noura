// Local synthetic benchmark only. Never export text, audio, or exception details.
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

const _root = 'build/voice-lab8062';
const _folder = String.fromEnvironment('GROQ_TEST_FOLDER', defaultValue: _root);
typedef _Row = Map<String, dynamic>;

dynamic _read(String path) => jsonDecode(File(path).readAsStringSync());
String _normal(String s) =>
    foldVietnamese(s).replaceAll(RegExp('[^a-z0-9]+'), ' ').trim();
final _catalog = catalogFixture();
final _foods = [
  ..._read('data/food_catalog/m6/batch_01.json')['retained'] as List,
  for (final i in [1, 2, 3])
    ..._read('data/food_catalog/m6/batch_0$i.json')['additions'] as List,
];

// Mirror the existing offline catalog probe. This is not a live search.
String? _candidate(String query) {
  final key = _normal(diaryFoodLookup(query));
  final hits = _foods.where((row) {
    final name = _normal(row['display_name']);
    return name == key || name.startsWith('$key ');
  });
  return hits.length == 1 ? hits.single['catalog_key'] : null;
}

// Each metric requires all items in order. Null means no applicable ground
// truth. A parser rejection is a miss on each applicable end-to-end metric.
_Row _score(_Row row, _Row reference) {
  final items = (reference['items'] as List).cast<_Row>();
  final expected = items.first;
  final workout = reference['intent'] == 'log_workout';
  final mapped = items.every((item) => item['catalog'] != null);
  final weighted = workout && expected['weight_kg'] != null;
  final explicitSets = workout && expected['sets'] != null;
  final complete =
      mapped &&
      reference['date_reference'] != null &&
      (workout
          ? explicitSets && (!weighted || expected['load_mode'] != null)
          : reference['meal'] != null &&
                items.every(
                  (i) => const {'g', 'kg', 'lạng'}.contains(i['unit']),
                ));
  final score = <String, dynamic>{
    'id': row['id'],
    'model': row['model'],
    'prompt': row['prompt'],
    'parsed': false,
    'reason': null,
    'name': workout && !mapped ? null : false,
    'amount': false,
    'unit': !workout || weighted ? false : null,
    'catalog': mapped ? false : null,
    'context': false,
    'draft': complete ? false : null,
    'reps': workout ? false : null,
    'sets': explicitSets ? false : null,
    'weight': weighted ? false : null,
  };
  final text = row['actual'];
  if (row['status'] != 200 || text is! String || text.trim().isEmpty) {
    return score..['reason'] = 'no_transcript';
  }
  try {
    final question = draftClarification(
      text,
      workout: workout,
      workoutNames: _catalog.map((o) => o.displayName),
    );
    if (question != null) return score..['reason'] = 'clarification';
    if (workout) {
      final groups = parseWorkoutSentence(text, _catalog);
      if (groups.length != items.length) return score..['reason'] = 'count';
      final g = groups.single;
      final match = g.option.exerciseId == expected['catalog'];
      final reps = g.reps == expected['reps'];
      final sets = explicitSets
          ? !g.inferredCount && g.count == expected['sets']
          : g.inferredCount;
      final factor = expected['load_mode'] == 'per_side' ? 2 : 1;
      final weight = weighted
          ? g.load?.hundredths == expected['weight_kg'] * 100 * factor
          : g.load == null;
      final context =
          mentionsWorkoutToday(text) ==
          (reference['date_reference'] == 'today');
      score.addAll({
        'parsed': true,
        'context': context,
        'name': mapped ? match : null,
        'catalog': mapped ? match : null,
        'reps': reps,
        'sets': explicitSets ? sets : null,
        'weight': weighted ? weight : null,
        'amount': reps && sets && weight,
        'unit': weighted ? g.load != null : null,
        'draft': complete ? context && match && reps && sets && weight : null,
      });
    } else {
      // Two defaults distinguish an omitted date or meal from one explicitly
      // spoken, even when the spoken value equals a normal editor default.
      DiaryFoodSentence parse(int meal, String day) => DiaryFoodSentence.parse(
        text,
        today: DateTime(2026, 12, 18),
        defaultDay: day,
        defaultMeal: meal,
      );
      final result = parse(1, '2026-12-16');
      if (result.items.length != items.length) {
        return score..['reason'] = 'count';
      }
      final other = parse(2, '2026-12-15');
      final day = result.day == other.day ? result.day : null;
      final meal = result.meal == other.meal ? result.meal : null;
      final context =
          day ==
              const {
                'today': '2026-12-18',
                'yesterday': '2026-12-17',
              }[reference['date_reference']] &&
          meal ==
              const {
                'breakfast': 1,
                'lunch': 2,
                'dinner': 3,
                'snack': 0,
              }[reference['meal']];
      var name = true, amount = true, unit = true, catalog = true;
      for (final (i, item) in result.items.indexed) {
        final goal = items[i];
        final portion = (item.portion ?? '').split(' ');
        final value = item.grams != null
            ? num.parse(item.grams!.decimal)
            : portion.first == 'nửa'
            ? 0.5
            : num.tryParse(portion.first.replaceAll(',', '.'));
        final measure = item.grams != null
            ? 'g'
            : portion.length == 2
            ? portion.last
            : null;
        final scale = const {'kg': 1000, 'lạng': 100}[goal['unit']];
        name = name && _normal(item.query) == _normal(goal['spoken_name']);
        amount = amount && value == goal['quantity'] * (scale ?? 1);
        unit = unit && measure == (scale == null ? goal['unit'] : 'g');
        catalog = catalog && _candidate(item.query) == goal['catalog'];
      }
      score.addAll({
        'parsed': true,
        'context': context,
        'name': name,
        'amount': amount,
        'unit': unit,
        'catalog': mapped ? catalog : null,
        'draft': complete ? context && name && amount && unit && catalog : null,
      });
    }
  } on WorkoutNameQuestion {
    score['reason'] = 'exercise_choice';
  } on FormatException {
    score['reason'] = 'parser';
  }
  return score;
}

void main() {
  test('Score allowlisted synthetic Groq responses without copying text', () {
    if (!const {_root, '$_root/piper'}.contains(_folder)) {
      fail('Unexpected synthetic folder');
    }
    final cases = {
      for (final row
          in (_read('tool/voice_eval/groq_cases.json') as List).cast<_Row>())
        row['id']: row,
    };
    final lines = File('$_folder/output.ndjson').readAsLinesSync();
    final scores = <_Row>[];
    final seen = <Object>{};
    final hashes = <String, String>{};
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final row = jsonDecode(line) as _Row;
      final id = row['id'],
          model = row['model'],
          prompt = row['prompt'],
          hash = row['sha256'];
      final reference = cases[id];
      if (reference == null ||
          !const {
            'whisper-large-v3',
            'whisper-large-v3-turbo',
          }.contains(model) ||
          !const {'off', 'on'}.contains(prompt) ||
          hash is! String ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(hash) ||
          hashes.putIfAbsent(id, () => hash) != hash ||
          !seen.add((id, model, prompt))) {
        fail('Unexpected synthetic sample, duplicate or mismatched audio');
      }
      scores.add(_score(row, reference));
    }
    expect(scores, isNotEmpty);
    File('$_folder/scored.json').writeAsStringSync('${jsonEncode(scores)}\n');
  });
}
