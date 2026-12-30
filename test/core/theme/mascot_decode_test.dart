import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';

void main() {
  for (final dpr in [1.0, 2.625, 3.0, 4.0]) {
    testWidgets('mascot decode covers physical pixels at $dpr', (tester) async {
      for (final width in [76.0, 260.0, 290.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(390, 840),
                devicePixelRatio: dpr,
              ),
              child: Center(
                child: NouraMascotStage(
                  asset: NouraMascotAssets.mainHero,
                  maxWidth: width,
                  height: width,
                  semanticLabel: 'Linh vật NOURA',
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final image = tester.widget<Image>(
          find.byKey(const ValueKey(NouraMascotAssets.mainHero)),
        );
        expect(image.fit, BoxFit.contain);
        expect(image.semanticLabel, 'Linh vật NOURA');
        if (width * dpr <= 1024) {
          final resize = image.image as ResizeImage;
          expect(resize.width, greaterThanOrEqualTo(width * dpr));
          expect(resize.width, lessThan(width * dpr + 64));
          expect(resize.height, isNull);
        } else {
          expect(image.image, isA<AssetImage>());
        }
        expect(tester.takeException(), isNull);
      }
    });
  }
}
