import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_page.dart';

void main() {
  for (final title in [
    'Chào buổi tối, Minh!',
    'Chào buổi sáng, Nguyễn Ngọc Minh Hương!',
    'Nhật ký bữa ăn',
  ]) {
    for (final width in [320.0, 390.0]) {
      for (final scale in [1.0, 1.3, 1.5, 1.8]) {
        testWidgets('UX01 $title at $width × $scale', (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = Size(width, 740);
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width, 740),
                  textScaler: TextScaler.linear(scale),
                  padding: const EdgeInsets.only(top: 24),
                ),
                child: NouraPage(
                  title: title,
                  fitIconBarTitle: true,
                  actions: [
                    if (title.startsWith('Nhật'))
                      IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
                    IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.refresh),
                    ),
                  ],
                  child: const SizedBox.shrink(),
                ),
              ),
            ),
          );
          final bar = tester.getRect(find.byType(AppBar));
          final label = tester.getRect(find.text(title));
          expect(label.top, greaterThanOrEqualTo(bar.top + 24));
          expect(label.bottom, lessThanOrEqualTo(bar.bottom));
          final firstAction = tester.getRect(find.byType(IconButton).first);
          expect(label.right, lessThanOrEqualTo(firstAction.left));
          expect(tester.takeException(), isNull);
        });
      }
    }
  }
}
