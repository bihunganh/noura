import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/noura_wrap_text.dart';

void main() {
  Future<RenderParagraph> render(
    WidgetTester tester,
    String text, {
    double scale = 1,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Align(
              child: SizedBox(
                width: 120 * scale,
                child: NouraWrapText(
                  text,
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return tester.renderObject<RenderParagraph>(
      find.descendant(
        of: find.byType(NouraWrapText),
        matching: find.byType(RichText),
      ),
    );
  }

  for (final scale in [1.0, 1.8]) {
    testWidgets(
      'Keeps the final pair together and reads original label at $scale',
      (tester) async {
        const label = 'Đăng nhập bằng email';
        final paragraph = await render(tester, label, scale: scale);
        expect(paragraph.text.toPlainText(), label);
        expect(find.bySemanticsLabel(label), findsOneWidget);
        final boxes = paragraph.getBoxesForSelection(
          TextSelection(
            baseOffset: label.indexOf('bằng'),
            extentOffset: label.length,
          ),
        );
        expect(boxes, isNotEmpty);
        expect(boxes.first.top, greaterThan(0));
        expect(boxes.map((box) => box.top).toSet(), hasLength(1));
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Respects explicit paragraphs, email addresses and short labels',
    (tester) async {
      const label = 'Bạn muốn được gọi là gì?\nGửi đến a@example.org\nỞ lại';
      final paragraph = await render(tester, label);
      expect(paragraph.text.toPlainText(), label);
      expect(
        paragraph.text.toPlainText(includeSemanticsLabels: false),
        'Bạn muốn được gọi là\u00a0gì?\nGửi đến a@example.org\nỞ lại',
      );
    },
  );
}
