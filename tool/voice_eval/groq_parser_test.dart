// Reference text only. No audio, network, backend, or saved drafts.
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

void main() {
  final cases =
      (jsonDecode(File('tool/voice_eval/groq_cases.json').readAsStringSync())
              as List)
          .cast<Map<String, dynamic>>();
  final catalog = catalogFixture();
  test('30 grouped references with 10 PoC rows first', () {
    const groups = {
      'simple_food': 8,
      'multi_food': 6,
      'everyday_portion': 4,
      'complex_number': 4,
      'workout_vi': 4,
      'workout_mixed': 4,
    };
    expect(
      cases.map((row) => row['id']),
      List.generate(30, (i) => 'G${(i + 1).toString().padLeft(2, '0')}'),
    );
    expect(cases.map((row) => row['transcript']).toSet(), hasLength(30));
    for (final entry in groups.entries) {
      expect(
        cases.where((r) => r['category'] == entry.key),
        hasLength(entry.value),
      );
    }
  });

  for (final row in cases) {
    final id = row['id'] as String;
    final sentence = row['transcript'] as String;
    final workout = row['intent'] == 'log_workout';
    final items = (row['items'] as List).cast<Map<String, dynamic>>();
    test('$id ${row['category']} reference text', () {
      expect(
        draftClarification(
          sentence,
          workout: workout,
          workoutNames: catalog.map((o) => o.displayName),
        ),
        isNull,
      );
      if (workout) {
        final expected = items.single;
        List<WorkoutSentenceGroup> parse() =>
            parseWorkoutSentence(sentence, catalog);
        late WorkoutSentenceGroup group;
        if (id == 'G08') {
          // Simulate the user choosing a listed variant. The original
          // ambiguous utterance must not count as a first-try draft.
          expect(expected['catalog'], isNull);
          try {
            parse();
            fail('Expected a choice of chest press variants');
          } on WorkoutNameQuestion catch (question) {
            expect(question.choices.length, greaterThan(1));
            final choice = question.choices.singleWhere(
              (o) => o.exerciseId == 'noura-ex-bench-barbell-v1',
            );
            group = parseWorkoutSentence(
              sentence,
              catalog,
              selections: {question.clause: choice},
            ).single;
            expect(group.option, same(choice));
          }
        } else {
          group = parse().single;
          if (id == 'G10') {
            // Known catalog discrepancy. The production squat alias suggests
            // a barbell although the utterance did not specify equipment.
            // Preserve null in the reference for first-draft scoring.
            expect(expected['catalog'], isNull);
            expect(group.option.exerciseId, 'noura-ex-squat-barbell-v1');
          } else {
            expect(group.option.exerciseId, expected['catalog']);
          }
        }
        expect(
          mentionsWorkoutToday(sentence),
          row['date_reference'] == 'today',
        );
        expect(group.inferredCount, expected['sets'] == null);
        if (!group.inferredCount) expect(group.count, expected['sets']);
        expect(group.reps, expected['reps']);
        final factor = expected['load_mode'] == 'per_side' ? 2 : 1;
        expect(
          group.load?.hundredths,
          expected['weight_kg'] == null
              ? null
              : expected['weight_kg'] * factor * 100,
        );
        return;
      }

      final result = DiaryFoodSentence.parse(
        sentence,
        today: DateTime(2026, 12, 18),
        defaultDay: '2026-12-16',
        defaultMeal: row['meal'] == 'dinner' ? 1 : 3,
      );
      expect(
        result.day,
        const {
          'today': '2026-12-18',
          'yesterday': '2026-12-17',
          null: '2026-12-16',
        }[row['date_reference']],
      );
      expect(
        result.meal,
        const {
          'breakfast': 1,
          'lunch': 2,
          'dinner': 3,
          'snack': 0,
          null: 3,
        }[row['meal']],
      );
      expect(result.items, hasLength(items.length));
      for (final (i, item) in result.items.indexed) {
        final expected = items[i];
        expect(item.query, foldVietnamese(expected['spoken_name']));
        final factor = const {
          'kg': 1000,
          'lạng': 100,
          'g': 1,
        }[expected['unit']];
        if (factor != null) {
          expect(item.grams?.decimal, isNotNull);
          expect(num.parse(item.grams!.decimal), expected['quantity'] * factor);
          expect(item.portion, isNull);
        } else {
          expect(item.grams, isNull);
          expect(item.portion, '${expected['quantity']} ${expected['unit']}');
        }
      }
    });
  }
}
