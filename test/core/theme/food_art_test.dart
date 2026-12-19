import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/catalog_art.dart';

import '../../helpers/m6_capture.dart';

void main() {
  testWidgets('mobile food art renders all six dishes and fallback', (
    tester,
  ) async {
    await loadM6Fonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(440, 765);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    const titles = [
      'Ức gà sống',
      'Ức gà nướng',
      'Trứng luộc',
      'Cơm trắng',
      'Chuối chín',
      'Dầu ô liu',
    ];
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Center(
            child: Wrap(
              alignment: WrapAlignment.center,
              runSpacing: 22,
              spacing: 12,
              children: [
                for (final title in titles)
                  SizedBox(
                    width: 168,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FoodIllustration(title, size: 150),
                        const SizedBox(height: 6),
                        Text(title, textAlign: TextAlign.center),
                      ],
                    ),
                  ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    for (final title in [...titles, 'Món khác'])
                      FoodIllustration(title),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final tiles = find.byType(FoodIllustration);
    expect(tiles, findsNWidgets(13));
    expect(tester.getSize(tiles.first), const Size.square(150));
    expect(tester.getSize(tiles.last), const Size.square(60));
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'nutrition-food-art');
  });
}
