import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/exercise_art.dart';

import '../../helpers/m6_capture.dart';

void main() {
  testWidgets(
    'mobile exercise art renders the four catalog poses and fallback',
    (tester) async {
      await loadM6Fonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(380, 570);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      const titles = [
        'Đẩy ngực với thanh đòn',
        'Squat với thanh đòn',
        'Kéo tạ đơn một bên',
        'Chống đẩy',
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
                          ExerciseIllustration(title, size: 150),
                          const SizedBox(height: 6),
                          Text(title, textAlign: TextAlign.center),
                        ],
                      ),
                    ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      for (final title in [...titles, 'Bài khác'])
                        ExerciseIllustration(title),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final tiles = find.byType(ExerciseIllustration);
      expect(tiles, findsNWidgets(9));
      expect(tester.getSize(tiles.first), const Size.square(150));
      expect(tester.getSize(tiles.last), const Size.square(60));
      expect(tester.takeException(), isNull);
      await captureM6(tester, 'workout-exercise-art');
    },
  );
}
