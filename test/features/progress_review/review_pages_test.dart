import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'package:noura/features/progress_review/presentation/review_pages.dart';

import 'review_test_support.dart';

void main() {
  testWidgets('Review limits each page and handles a shorter replacement', (
    tester,
  ) async {
    Widget show(int count) => MaterialApp(
      home: Scaffold(
        body: ReviewPages(
          items: List.generate(count, (i) => i + 1),
          buildPage: (rows) =>
              Column(children: [for (final row in rows) Text('Mục $row')]),
        ),
      ),
    );
    await tester.pumpWidget(show(121));
    expect(find.textContaining('Mục '), findsNWidgets(6));
    expect(find.text('Trang 1/21'), findsOneWidget);
    await tester.tap(find.byTooltip('Trang sau'));
    await tester.pumpAndSettle();
    expect(find.text('Mục 7'), findsOneWidget);
    expect(find.text('Mục 1'), findsNothing);
    await tester.pumpWidget(show(2));
    expect(find.text('Mục 1'), findsOneWidget);
    expect(find.byTooltip('Trang sau'), findsNothing);
  });

  testWidgets('Review blocks repeating a refresh until all sources return', (
    tester,
  ) async {
    final base = mock(0);
    final source = TestSource(base);
    final c = ReviewController(source);
    addTearDown(c.dispose);
    await c.select(base.selection);
    final hold = Completer<void>();
    int calls = 0;
    source.onProgress = (request) async {
      calls++;
      await hold.future;
      return base.progress(request);
    };
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage.connected(
          controller: c,
          controls: const SizedBox.shrink(),
          onSelect: c.select,
        ),
      ),
    );
    IconButton refresh() =>
        tester.widget(find.widgetWithIcon(IconButton, Icons.refresh_rounded));
    final tap = refresh().onPressed!;
    tap();
    tap();
    await tester.pump();
    expect(calls, 1);
    expect(refresh().onPressed, isNull);
    hold.complete();
    await tester.pumpAndSettle();
    expect(refresh().onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Review preserves photo numbers and two distinct days across pages',
    (tester) async {
      tester.view.physicalSize = const Size(320, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = input(0);
      data['selected_photo_ids'] = [null, null];
      data['photos'] = [
        for (int i = 0; i < 12; i++)
          {
            'id': 'photo$i',
            'date': i < 8 ? '2026-12-01' : '2026-12-03',
            'version': 1,
            'state': 'ready',
            'owner': 'A',
          },
      ];
      final source = MockReviewSource(data);
      final c = ReviewController(source);
      addTearDown(c.dispose);
      await c.select(source.selection);
      ReviewSelection? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 780),
              textScaler: TextScaler.linear(1.4),
            ),
            child: ProgressReviewPage.connected(
              controller: c,
              controls: const SizedBox.shrink(),
              onSelect: (s) => choice = s,
            ),
          ),
        ),
      );
      final title = tester.renderObject<RenderParagraph>(
        find.text('Tổng kết giai đoạn'),
      );
      expect(title.didExceedMaxLines, isFalse);
      final next = find.byTooltip('Trang sau');
      await tester.scrollUntilVisible(next, 300);
      expect(find.byType(FilterChip), findsNWidgets(6));
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.text('01/12/2026 • ảnh 1'));
      await tap(next);
      expect(find.text('Đã chọn 1/2 mốc'), findsOneWidget);
      final same = tester.widget<FilterChip>(
        find.widgetWithText(FilterChip, '01/12/2026 • ảnh 7'),
      );
      expect(same.onSelected, isNull);
      await tap(find.text('03/12/2026 • ảnh 1'));
      await tap(find.text('So sánh hai mốc đã chọn'));
      expect(choice?.firstPhotoId, 'photo0');
      expect(choice?.secondPhotoId, 'photo8');
      expect(tester.takeException(), isNull);
    },
  );
}
