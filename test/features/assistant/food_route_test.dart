import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/food_search.dart';
import 'package:noura/features/assistant/application/voice_food.dart';
import 'package:noura/features/assistant/presentation/food_action_panel.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import 'food_action_test.dart' show catalog, clock;
import 'review_assistant_test.dart' show setupCase;

class Search extends Fake implements NutritionFoodGateway {
  final queries = <String>[];
  final rows =
      (jsonDecode(
                File(
                  'docs/ai/evidence/m1-dev-catalog-6/applied-import.sql',
                ).readAsStringSync().split(r'$j$')[1],
              )
              as List)
          .map(
            (e) => NutritionFood(
              id: nutritionUuid(),
              kind: 'catalog',
              name: e['display_name'] as String,
              estimated: false,
              source: NutritionFoodSource(
                type: 'usda_fdc',
                reference: e['source_reference'] as String,
                version: e['source_version'] as String,
                preparation: e['preparation_state'] as String,
                attribution: e['attribution_text'] as String,
              ),
              per100g: catalog.per100g,
            ),
          )
          .toList();
  @override
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  }) async {
    expect(ownerId, 'A');
    expect(offset, 0);
    queries.add(query);
    return rows;
  }
}

void main() {
  const text = 'Thêm 150 gram cơm trắng vào bữa trưa hôm nay.';
  for (final item in {
    'cơm trắng': 1,
    'ức gà': 2,
    'ức gà chín': 1,
    'ức gà sống': 1,
    'cơm gà': 0,
    'cơm trắ': 0,
    'trắng cơm': 0,
    'phở bò': 0,
  }.entries) {
    test('Published names · ${item.key}', () async {
      final search = Search();
      final input = FoodTranscript.parse(
        text.replaceFirst('cơm trắng', item.key),
        clock,
        chosenMeal: 2,
      ).input!;
      final results = await findCatalogFoods(
        input: input,
        owner: 'A',
        source: search,
        current: () => true,
      );
      expect(results, hasLength(item.value));
      expect(search.queries, [input.query.split(' ').first]);
      if (item.key == 'cơm trắng') {
        expect(results.single.source!.reference, 'fdc:169757');
      }
    });
  }
  test('Late catalog response cannot cross sessions', () async {
    final source = Search();
    final input = FoodTranscript.parse(text, clock, chosenMeal: 2).input!;
    final result = await findCatalogFoods(
      input: input,
      owner: 'A',
      source: source,
      current: () => source.queries.isEmpty,
    );
    expect(source.queries, ['com']);
    expect(result, isEmpty);
  });
  test('An explicit meal cannot be remapped', () {
    expect(FoodTranscript.parse(text, clock).input?.meal, 2);
    expect(FoodTranscript.parse(text, clock, chosenMeal: 3).input, isNull);
    expect(FoodTranscript.parse(text, clock, chosenMeal: 9).input, isNull);
    expect(
      FoodTranscript.parse(
        text.replaceFirst('trưa', '2'),
        clock,
        chosenMeal: 4,
      ).input,
      isNull,
    );
  });
  testWidgets(
    'Review to editable Food, infer named meal and invalidate on edit',
    (tester) async {
      final a = await setupCase(0);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ReviewAssistantPanel(scope: a.scope, showFood: true),
              ),
            ),
          ),
        ),
      );
      Future<void> press(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press('Hỏi về giai đoạn này');
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pumpAndSettle();
      final editor = find.byType(TextField).first;
      expect(tester.widget<TextField>(editor).controller!.text, text);
      await press('Phân tích câu đã sửa');
      expect(find.byType(FoodActionPanel), findsOneWidget);
      expect(
        tester.widget<FoodActionPanel>(find.byType(FoodActionPanel)).input.meal,
        2,
      );
      expect(find.text('Xác nhận ghi nhật ký'), findsNothing);
      await tester.enterText(editor, text.replaceFirst('150', '160'));
      await tester.pumpAndSettle();
      expect(find.byType(FoodActionPanel), findsNothing);
      await press('Phân tích câu đã sửa');
      expect(find.textContaining('Bữa trưa'), findsOneWidget);
      await press('Xóa lời nói');
      expect(tester.widget<TextField>(editor).controller!.text, isEmpty);
      expect(find.textContaining('Bữa trưa'), findsNothing);
    },
  );
  test(
    'R3a proposal only · source equality, locking and M1 receipt ordering',
    () {
      final sql = File(
        'supabase/proposals/m5_food_action_v02.sql',
      ).readAsStringSync();
      final original = File(
        'docs/ai/evidence/m1-dev-catalog-6/applied-import.sql',
      ).readAsStringSync().split(r'$j$')[1];
      expect(sql.split(r'$dev6$')[1], original);
      final rows = jsonDecode(original) as List;
      expect(rows, hasLength(6));
      for (final row in rows) {
        expect(row as Map, hasLength(21));
        for (final field in row.keys) {
          expect(sql, contains('f.$field is not distinct from x.$field'));
        }
      }
      expect(sql.trimRight(), endsWith('rollback;'));
      expect('public.log_food_entry('.allMatches(sql), hasLength(1));
      var pos = -1;
      for (final marker in [
        'pg_advisory_xact_lock',
        'select * into existing',
        'set closed=true',
        'if ticket.closed is true',
        'ticket.source_digest is distinct from digest',
        'public.log_food_entry(',
        'Missing bound receipt',
        'set applied=true',
      ]) {
        final next = sql.indexOf(marker);
        expect(next, greaterThan(pos), reason: marker);
        pos = next;
      }
    },
  );
}
