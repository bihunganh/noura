import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/presentation/food_action_panel.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import 'food_route_test.dart' show Search;
import 'review_assistant_test.dart' show setupCase;

class _Catalog extends Fake implements NutritionFoodGateway {
  _Catalog(this.owner);
  final String owner;
  final queries = <String>[];
  final rows = Search().rows;
  @override
  Future<List<NutritionFood>> search({
    required String ownerId,
    required String query,
    required int offset,
  }) async {
    expect(ownerId, owner);
    expect(offset, 0);
    queries.add(query);
    return rows;
  }
}

void main() {
  for (final voice in [false, true]) {
    for (final food in ['cơm trắng', 'ức gà', 'phở bò']) {
      testWidgets('Food pilot stops before preview · $food · mic $voice', (
        tester,
      ) async {
        final scope = (await setupCase(0)).scope;
        final source = _Catalog(scope.selection.owner);
        var proofRequests = 0;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              nutritionFoodGatewayProvider.overrideWithValue(source),
              foodProofFactoryProvider.overrideWithValue((_) {
                proofRequests++;
                throw StateError('Preview not authorized');
              }),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ReviewAssistantPanel(
                    scope: scope,
                    foodTextPilot: true,
                    foodSpeech: voice,
                  ),
                ),
              ),
            ),
          ),
        );
        Future<void> press(String label) async {
          final f = find.text(label);
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }

        await press('Hỏi về giai đoạn này');
        expect(find.text('Thêm một món vào nhật ký'), findsOneWidget);
        expect(
          find.text('Bạn có thể ghi món sau khi xác nhận.'),
          findsOneWidget,
        );
        await tester.enterText(
          find.byType(TextField),
          'Thêm 150 gram $food vào bữa 2 hôm nay',
        );
        await tester.testTextInput.receiveAction(TextInputAction.send);
        await tester.pumpAndSettle();
        await press('Phân tích câu đã sửa');
        final input = tester
            .widget<FoodActionPanel>(find.byType(FoodActionPanel))
            .input;
        expect(input.grams.decimal, '150.0000');
        expect(input.meal, 2);
        expect(source.queries, isEmpty);
        expect(proofRequests, 0);
        await press('Tìm trong danh mục');
        expect(source.queries, [input.query.split(' ').first]);
        final choices = find.descendant(
          of: find.byType(FoodActionPanel),
          matching: find.byType(ListTile),
        );
        expect(
          choices,
          findsNWidgets(
            food == 'cơm trắng'
                ? 1
                : food == 'ức gà'
                ? 2
                : 0,
          ),
        );
        if (food == 'cơm trắng') {
          final rice = source.rows.singleWhere(
            (v) => v.source?.reference == 'fdc:169757',
          );
          expect(find.text(rice.name), findsOneWidget);
          expect(find.text(rice.source!.preparation), findsNothing);
          expect(
            find.text('Nấu chín, không bổ sung vi chất hay muối'),
            findsOneWidget,
          );
        }
        expect(find.text('Xác nhận ghi nhật ký'), findsNothing);
        expect(
          find.byIcon(Icons.mic_none),
          voice ? findsOneWidget : findsNothing,
        );
        expect(proofRequests, 0);
        await press(voice ? 'Xóa lời nói' : 'Xóa nội dung');
        expect(find.byType(FoodActionPanel), findsNothing);
        expect(proofRequests, 0);
      });
    }
  }
}
