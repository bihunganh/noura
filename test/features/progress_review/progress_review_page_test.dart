import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'review_test_support.dart';

void main() {
  testWidgets(
    'Vietnamese connected summary preserves covered days, units and deltas',
    (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final source = mock(0), c = ReviewController(source);
      addTearDown(c.dispose);
      await c.select(source.selection);
      await tester.pumpWidget(
        MaterialApp(
          home: ProgressReviewPage.connected(
            controller: c,
            controls: const SizedBox.shrink(),
            onSelect: c.select,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Đã ghi nhật ký 2/3 ngày'), findsOneWidget);
      expect(find.text('Trung bình trên 2 ngày đã ghi'), findsOneWidget);
      expect(find.text('1.500,00 kcal'), findsOneWidget);
      expect(find.text('Tổng năng lượng · 3.000,00 kcal'), findsOneWidget);
      expect(find.textContaining('DỮ LIỆU MOCK'), findsNothing);
      await tester.scrollUntilVisible(
        find.textContaining('100,00 kg·lần'),
        220,
      );
      expect(find.textContaining('10,00 kg × 10 lần'), findsOneWidget);
      expect(find.text('Tổng khối lượng tập'), findsOneWidget);
      expect(find.text('100,00 kg × 10 lần'), findsNothing);
      await tester.scrollUntilVisible(find.text('Cân nặng · -0,50 kg'), 220);
      expect(find.textContaining('69,50 kg'), findsOneWidget);
      expect(find.text('Trước'), findsOneWidget);
      expect(find.text('Sau'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
  Future<void> show(
    WidgetTester tester,
    ReviewController c,
    Map<String, ReviewSelection> choices,
  ) async {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage(controller: c, choices: choices),
      ),
    );
  }

  if (const bool.fromEnvironment('NOURA_LOCAL_TIMING')) {
    for (var run = 0; run <= 30; run++) {
      testWidgets('NF04 review $run', (tester) async {
        final c = ReviewController(mock(0));
        addTearDown(c.dispose);
        await show(tester, c, {'Chọn': mock(0).selection});
        final watch = Stopwatch()..start();
        await tester.tap(find.text('Chọn'));
        await tester.pumpAndSettle();
        watch.stop();
        expect(
          find.text('Trung bình trên 2 ngày có log: 1500.00 kcal'),
          findsOneWidget,
        );
        debugPrint('NF04,review,$run,${watch.elapsedMicroseconds}');
      });
    }
  }
  for (var i = 0; i < 6; i++) {
    testWidgets('R0${i + 1}: mock labels, denominator, missing states', (
      tester,
    ) async {
      final source = mock(i), c = ReviewController(mock(i));
      addTearDown(c.dispose);
      await show(tester, c, {'Chọn': source.selection});
      await tester.tap(find.text('Chọn'));
      await tester.pumpAndSettle();
      expect(
        find.text('DỮ LIỆU MOCK • chưa tích hợp dữ liệu thật'),
        findsOneWidget,
      );
      expect(
        find.text('Ngày có log: ${i == 1 || i == 5 ? 0 : 2}/3 ngày'),
        findsOneWidget,
      );
      if (i == 1 || i == 5) {
        expect(find.text('Chưa có dữ liệu để tính trung bình'), findsOneWidget);
      } else {
        expect(
          find.text('Trung bình trên 2 ngày có log: 1500.00 kcal'),
          findsOneWidget,
        );
      }
      if (i == 2 || i == 5) {
        expect(find.text('Buổi đã ghi hoàn tất: 0'), findsOneWidget);
      }
      if (i == 3 || i == 5) {
        expect(find.text('Chưa đủ cặp ảnh đúng mốc đã chọn'), findsOneWidget);
      }
      if (i == 3) {
        expect(find.text('Chưa đủ dữ liệu so sánh cân nặng'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('switch user drops A immediately; late A never reappears', (
    tester,
  ) async {
    final source = TestSource(mock(0));
    final late = Completer<ReviewRead<List<NutritionDiarySnapshot>>>();
    ReviewRequest? old;
    source.onNutrition = (r) {
      if (r.selection.owner == 'A') {
        old = r;
        return late.future;
      }
      return mock(5).nutrition(r);
    };
    source.onWorkout = (r) =>
        r.selection.owner == 'A' ? mock(0).workout(r) : mock(5).workout(r);
    source.onProgress = (r) =>
        r.selection.owner == 'A' ? mock(0).progress(r) : mock(5).progress(r);
    final controller = ReviewController(source);
    addTearDown(controller.dispose);
    await show(tester, controller, {
      'A': mock(0).selection,
      'B': mock(5).selection,
    });
    await tester.tap(find.widgetWithText(OutlinedButton, 'A'));
    await tester.pump();
    expect(find.text('Đang tải'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'B'));
    await tester.pumpAndSettle();
    late.complete(await mock(0).nutrition(old!));
    await tester.pumpAndSettle();
    expect(find.text('User mock: B'), findsOneWidget);
    expect(find.text('Tổng kcal: 0.00'), findsOneWidget);
    expect(find.text('Tổng kcal: 3000.00'), findsNothing);
  });

  testWidgets(
    'custom selection changes shared range and one-day missing labels',
    (tester) async {
      final source = mock(0), c = ReviewController(mock(0));
      addTearDown(c.dispose);
      final date = source.selection.range.start;
      await show(tester, c, {
        'Phase': source.selection,
        'Một ngày': ReviewSelection(
          owner: 'A',
          range: ProgressRange(date, date),
        ),
      });
      await tester.tap(find.text('Phase'));
      await tester.pumpAndSettle();
      expect(find.text('Ngày có log: 2/3 ngày'), findsOneWidget);
      await tester.tap(find.text('Một ngày'));
      await tester.pumpAndSettle();
      expect(find.text('Khoảng ngày tùy chọn'), findsOneWidget);
      expect(find.text('Ngày có log: 1/1 ngày'), findsOneWidget);
      expect(
        find.text('Cần hai ngày khác nhau để so sánh cân nặng'),
        findsOneWidget,
      );
      expect(find.text('Ngày có log: 2/3 ngày'), findsNothing);
    },
  );

  testWidgets(
    'unavailable distinct from empty; retry recovers; narrow layout scrolls',
    (tester) async {
      final source = TestSource(mock(0));
      source.onNutrition = (_) async =>
          throw StateError('synthetic transport failure');
      final controller = ReviewController(source);
      addTearDown(controller.dispose);
      await show(tester, controller, {'Thử lại': mock(0).selection});
      tester.view.physicalSize = const Size(390, 844);
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(
        find.text('Không tải được dữ liệu đầy đủ; thử lại lựa chọn'),
        findsOneWidget,
      );
      expect(find.text('Tổng kcal: 0.00'), findsNothing);
      source.onNutrition = null;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Tổng kcal: 3000.00'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Chỉ số và ảnh'), 250);
      expect(tester.takeException(), isNull);
    },
  );
}
