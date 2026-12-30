import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_page.dart';
import 'package:noura/core/widgets/noura_scene_background.dart';
import 'package:noura/features/shell/presentation/noura_responsive_frame.dart';

void main() {
  for (final theme in [NouraTheme.light, NouraTheme.dark]) {
    testWidgets(
      'Frame and page remain opaque across resizing in ${theme.brightness}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        for (final width in [360.0, 900.0, 360.0]) {
          tester.view.physicalSize = Size(width, 720);
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: const NouraResponsiveFrame(
                child: NouraPage(
                  title: 'Ngày',
                  scrollable: true,
                  child: Text('Món ăn'),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final frame = find.byKey(const ValueKey('noura-responsive-frame'));
          final decoration =
              tester.widget<Container>(frame).decoration! as BoxDecoration;
          expect(decoration.color, theme.scaffoldBackgroundColor);
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            decoration.color,
          );
          expect(find.byType(NouraSceneBackground), findsNothing);
          final outer = find
              .ancestor(of: frame, matching: find.byType(DecoratedBox))
              .first;
          final canvas =
              tester.widget<DecoratedBox>(outer).decoration as BoxDecoration;
          expect(canvas.color, width > 480 ? isNotNull : isNull);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
