import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'package:noura/features/progress_review/presentation/review_nutrition_format.dart';
import 'review_test_support.dart';

void main() {
  Future<ReviewNutrition> nutrition(Map<String, String> totals) async {
    final i = input(0), rows = i['nutrition'] as List;
    rows.first['saved_totals'] = totals;
    rows.last['saved_totals'] = {for (final k in totals.keys) k: '0.0000'};
    final source = MockReviewSource(i),
        c = ReviewController(MockReviewSource(i));
    addTearDown(c.dispose);
    await c.select(source.selection);
    return c.nutrition.value!;
  }

  test(
    'D5 totals use exact two-place half-up, including carry and zero',
    () async {
      final saved = {
        'kcal': '1.0049',
        'protein': '1.0050',
        'carb': '999.9999',
        'fat': '0.0000',
      };
      final n = await nutrition(saved);
      expect(n.totalText, {
        'kcal': '1.00',
        'protein': '1.01',
        'carb': '1000.00',
        'fat': '0.00',
      });
      expect(n.totals.toJson(), saved);
      expect(n.adherence, isNull);
    },
  );

  test(
    'D2/D5 mean rounds exact ratio once; four-place values stay unchanged',
    () async {
      final saved = {
        'kcal': '1.0099',
        'protein': '2.0100',
        'carb': '0.0199',
        'fat': '0.0000',
      };
      final n = await nutrition(saved);
      expect(n.loggedDays, 2);
      expect(n.selectedDays, 3);
      expect(n.averageText, {
        'kcal': '0.50',
        'protein': '1.01',
        'carb': '0.01',
        'fat': '0.00',
      });
      // Rounding 0.50495 to four places first would wrongly show 0.51 in UI.
      expect(n.averageDisplay!['kcal'], '0.5050');
      expect(n.totals.toJson(), saved);
    },
  );

  test('D2/D3 zero logged days keeps average and adherence null', () async {
    final c = ReviewController(mock(1));
    addTearDown(c.dispose);
    await c.select(mock(1).selection);
    expect(c.nutrition.value!.averageText, isNull);
    expect(c.nutrition.value!.adherence, isNull);
    expect(c.nutrition.value!.totalText.values, everyElement('0.00'));
  });

  Future<void> show(WidgetTester tester, ReviewController c) async {
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage(controller: c, choices: const {}),
      ),
    );
  }

  testWidgets(
    'D3/D5 screen uses two places for all nutrients and reports missing goal history',
    (tester) async {
      final c = ReviewController(mock(0));
      addTearDown(c.dispose);
      await c.select(mock(0).selection);
      await show(tester, c);
      expect(find.text('Tổng kcal: 3000.00'), findsOneWidget);
      expect(
        find.text('Tổng protein/carb/fat (g): 150.00 / 300.00 / 60.00'),
        findsOneWidget,
      );
      expect(
        find.text('Trung bình trên 2 ngày có log: 1500.00 kcal'),
        findsOneWidget,
      );
      expect(
        find.text(
          'TB protein/carb/fat (g), mẫu số 2 ngày: 75.00 / 150.00 / 30.00',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Bám mục tiêu: chưa đọc được lịch sử mục tiêu.'),
        findsOneWidget,
      );
      expect(find.text('-0.50 kg'), findsOneWidget);
      expect(c.nutrition.value!.totals.toJson()['kcal'], '3000.0000');
    },
  );

  testWidgets(
    'D4 ready domains remain visible for each pending or failed domain',
    (tester) async {
      for (final domain in ['nutrition', 'workout', 'progress']) {
        final source = TestSource(mock(0)), gate = Completer<void>();
        Future<void> wait(String name) async {
          if (name == domain) {
            await gate.future;
            throw StateError('synthetic domain failure');
          }
        }

        source.onNutrition = (r) async {
          await wait('nutrition');
          return source.base.nutrition(r);
        };
        source.onWorkout = (r) async {
          await wait('workout');
          return source.base.workout(r);
        };
        source.onProgress = (r) async {
          await wait('progress');
          return source.base.progress(r);
        };
        final c = ReviewController(source);
        final selected = c.select(mock(0).selection);
        await show(tester, c);
        await tester.pumpAndSettle();
        expect(find.text('Đang tải'), findsOneWidget);
        void readyDomainsVisible() {
          if (domain != 'nutrition') {
            expect(find.text('Tổng kcal: 3000.00'), findsOneWidget);
            expect(
              find.textContaining('mock-v00-nutrition • '),
              findsOneWidget,
            );
          }
          if (domain != 'workout') {
            expect(find.text('Buổi đã ghi hoàn tất: 1'), findsOneWidget);
            expect(find.textContaining('mock-v00-workout • '), findsOneWidget);
          }
          if (domain != 'progress') {
            expect(find.text('-0.50 kg'), findsOneWidget);
            expect(find.textContaining('mock-v00-progress • '), findsOneWidget);
          }
        }

        readyDomainsVisible();
        gate.complete();
        await selected;
        await tester.pumpAndSettle();
        expect(
          find.text('Không tải được dữ liệu đầy đủ; thử lại lựa chọn'),
          findsOneWidget,
        );
        readyDomainsVisible();
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      }
    },
  );
}
