import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1f_food_detail.dart';

import '../../helpers/m6_capture.dart';

void main() {
  for (final dark in [false, true]) {
    for (final compact in [false, true]) {
      final name =
          '8070-${dark ? 'dark' : 'light'}-${compact ? 'narrow' : 'wide'}';
      testWidgets('Recipe nutrition keeps space around the title $name', (
        tester,
      ) async {
        await loadM6Fonts();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = compact
            ? const Size(320, 570)
            : const Size(412, 240);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final title = compact
            ? 'Dinh dưỡng mỗi phần · Ước tính'
            : 'Dinh dưỡng mỗi phần';
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? NouraTheme.dark : NouraTheme.light,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  textScaler: TextScaler.linear(compact ? 1.6 : 1),
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: M61fNutritionCard(
                    summary: title,
                    nutrition: FoodNutrition({
                      'kcal': '77.5',
                      'carb': '0.56',
                      'fat': '5.3',
                      'protein': '6.29',
                    }),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final heading = tester.getRect(find.text(title));
        final ring = tester.getRect(find.byType(M61fMacroRing));
        final card = tester.getRect(find.byType(M61fNutritionCard));
        expect(heading.top - card.top, greaterThanOrEqualTo(16));
        expect(ring.top - heading.bottom, greaterThanOrEqualTo(12));
        final label = tester.getRect(
          find.descendant(
            of: find.byType(M61fMacroRing),
            matching: find.byType(FittedBox),
          ),
        );
        expect(label.height, lessThanOrEqualTo(ring.height * .55));
        expect(label.center.dy, closeTo(ring.center.dy, .01));
        expect(tester.takeException(), isNull);
        await captureM6(tester, name);
      });
    }
  }
}
