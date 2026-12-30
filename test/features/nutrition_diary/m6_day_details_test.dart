import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1b_energy_card.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1b_meal_section.dart';
import 'nutrition_diary_controller_test.dart' show day, diaryRow;

void main() {
  testWidgets(
    'Expanded diary rows distinguish reported zero fiber from missing data',
    (tester) async {
      final entries = [
        NutritionDiarySnapshot.fromRow({
          ...diaryRow(id: 'egg'),
          'source_kind_snapshot': 'catalog',
          'source_reference_snapshot': 'fdc:173424',
          'source_version_snapshot': 'SR Legacy, April 2018',
          'quantity_grams': '50',
        }),
        NutritionDiarySnapshot.fromRow(diaryRow(id: 'custom')),
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: SingleChildScrollView(
                child: SizedBox(
                  width: 320,
                  child: M61bMealSection(
                    title: 'Bữa sáng',
                    icon: Icons.breakfast_dining,
                    entries: entries,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.textContaining('Chất xơ'), findsNothing);
      for (final entry in entries) {
        final target = find.byKey(Key('diary-entry-${entry.id}'));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: target,
            matching: find.text(
              entry.id == 'egg' ? 'Chất xơ 0 g' : 'Chất xơ chưa có số liệu',
            ),
          ),
          findsOneWidget,
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final compact in [false, true]) {
    testWidgets(
      'day nutrients across snack and private entry, compact=$compact',
      (tester) async {
        final data = NutritionDiaryDay.fromSnapshots(day, [
          NutritionDiarySnapshot.fromRow({
            ...diaryRow(id: 'egg'),
            'meal_kind': 'snack',
            'meal_number': null,
            'source_kind_snapshot': 'catalog',
            'source_reference_snapshot': 'fdc:173424',
            'source_version_snapshot': 'SR Legacy, April 2018',
            'quantity_grams': '50',
          }),
          NutritionDiarySnapshot.fromRow(diaryRow(id: 'custom')),
        ]);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
                child: SingleChildScrollView(
                  child: SizedBox(
                    width: 320,
                    child: M61bEnergyCard(
                      day: data,
                      goal: null,
                      notice: null,
                      compact: compact,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(find.text('1/2 món có số liệu'), findsOneWidget);
        final toggle = find.byKey(const Key('nutrition-details-toggle'));
        expect(find.text('Cholesterol'), findsNothing);
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(find.text('Cholesterol'), findsOneWidget);
        expect(find.text('1/2 món'), findsWidgets);
        expect(find.text('246,8 kcal'), findsWidgets);
        final mineral = find.text('Khoáng chất');
        await tester.ensureVisible(mineral);
        await tester.tap(mineral);
        await tester.pumpAndSettle();
        expect(find.text('Natri'), findsOneWidget);
        expect(find.text('62 mg'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
