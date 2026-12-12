import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/mock_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'review_test_support.dart';

void main() {
  test(
    'average counts distinct days and rounds exact half only for display',
    () async {
      final i = input(0), rows = i['nutrition'] as List;
      rows.add({...rows.first as Map, 'id': 'second-log-same-day'});
      for (final row in rows) {
        row['saved_totals'] = {
          'kcal': '0.0000',
          'protein': '0.0000',
          'carb': '0.0000',
          'fat': '0.0000',
        };
      }
      rows.first['saved_totals']['kcal'] = '0.0001';
      final source = MockReviewSource(i),
          c = ReviewController(MockReviewSource(i));
      addTearDown(c.dispose);
      await c.select(source.selection);
      final n = c.nutrition.value!;
      expect(n.loggedDays, 2);
      expect(n.totals.values['kcal']!.units, BigInt.one);
      expect(n.averageDisplay!['kcal'], '0.0001');
      expect(n.totals.toJson()['kcal'], '0.0001');
    },
  );

  test('missing one metric field and wrong photo ID are not filled', () async {
    final i = input(4);
    (i['metrics'] as List)[1]['waist_hundredths'] = null;
    final source = MockReviewSource(i),
        c = ReviewController(MockReviewSource(i));
    addTearDown(c.dispose);
    final s = source.selection;
    await c.select(
      ReviewSelection(
        owner: s.owner,
        range: s.range,
        firstDate: s.firstDate,
        secondDate: s.secondDate,
        firstPhotoId: 'missing-photo',
        secondPhotoId: s.secondPhotoId,
      ),
    );
    expect(c.progress.value!.comparison!.weightDelta, -50);
    expect(c.progress.value!.comparison!.waistDelta, isNull);
    expect(c.progress.value!.photos, isEmpty);
  });

  test('mock cannot claim complete outside declared fixture window', () async {
    for (final dates in [
      ('2026-11-30', '2026-12-04'),
      ('2026-12-04', '2026-12-05'),
    ]) {
      // R05 deliberately contains decoy rows outside its complete range.
      final c = ReviewController(mock(4));
      await c.select(
        ReviewSelection(
          owner: 'A',
          range: ProgressRange(
            ProgressDate.parse(dates.$1),
            ProgressDate.parse(dates.$2),
          ),
        ),
      );
      expect(c.nutrition.status, ReviewStatus.unavailable);
      expect(c.workout.status, ReviewStatus.unavailable);
      expect(c.progress.status, ReviewStatus.unavailable);
      expect(c.nutrition.value, isNull);
      c.dispose();
    }
  });

  test('mock preserves phase tombstone and rejects deleted selection', () {
    final i = input(0);
    (i['phase'] as Map)['deleted'] = true;
    expect(() => MockReviewSource(i).selection, throwsFormatException);
  });

  test(
    'synchronous clear/replacement and disposed controller prevent source reads',
    () async {
      for (final action in ['clear', 'replace']) {
        final source = TestSource(mock(0));
        final started = <String>[];
        source.onNutrition = (r) {
          started.add('${r.selection.owner}:nutrition');
          return mock(5).nutrition(r);
        };
        source.onWorkout = (r) {
          started.add('${r.selection.owner}:workout');
          return mock(5).workout(r);
        };
        source.onProgress = (r) {
          started.add('${r.selection.owner}:progress');
          return mock(5).progress(r);
        };
        final c = ReviewController(source);
        var changed = false;
        Future<void>? replacement;
        c.addListener(() {
          if (changed) {
            return;
          }
          changed = true;
          if (action == 'clear') {
            c.clear();
          }
          if (action == 'replace') {
            replacement = c.select(mock(5).selection);
          }
        });
        await c.select(mock(0).selection);
        if (replacement != null) {
          await replacement;
        }
        expect(
          started.where((v) => v.startsWith('A:')),
          isEmpty,
          reason: action,
        );
        if (action == 'replace') {
          expect(c.selection!.owner, 'B');
        }
        c.dispose();
        final count = started.length;
        await c.select(mock(0).selection);
        expect(started.length, count);
      }
    },
  );

  testWidgets(
    'reverse endpoints show chronological delta direction and PR units',
    (tester) async {
      final source = mock(0), s = source.selection;
      final c = ReviewController(source);
      addTearDown(c.dispose);
      tester.view.physicalSize = const Size(1100, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await c.select(
        ReviewSelection(
          owner: 'A',
          range: s.range,
          firstDate: s.secondDate,
          secondDate: s.firstDate,
          firstPhotoId: 'p3',
          secondPhotoId: 'p1',
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: ProgressReviewPage(controller: c, choices: const {}),
        ),
      );
      expect(find.text('Mốc so sánh: 2026-12-01 → 2026-12-03'), findsOneWidget);
      expect(find.text('-0.50 kg'), findsOneWidget);
      expect(find.textContaining('10.00 kg × 10 reps'), findsOneWidget);
      expect(c.progress.value!.photos.map((v) => v.id), ['p1', 'p3']);
    },
  );

  for (final domain in ['nutrition', 'workout', 'progress']) {
    for (final fail in [false, true]) {
      test(
        'late $domain ${fail ? 'error' : 'success'} cannot replace B',
        () async {
          final source = TestSource(mock(0)), gate = Completer<void>();
          Future<void> wait(ReviewRequest r, String name) async {
            if (r.selection.owner == 'A' && domain == name) {
              await gate.future;
              if (fail) {
                throw StateError('late synthetic failure');
              }
            }
          }

          source.onNutrition = (r) async {
            await wait(r, 'nutrition');
            return (r.selection.owner == 'A' ? mock(0) : mock(5)).nutrition(r);
          };
          source.onWorkout = (r) async {
            await wait(r, 'workout');
            return (r.selection.owner == 'A' ? mock(0) : mock(5)).workout(r);
          };
          source.onProgress = (r) async {
            await wait(r, 'progress');
            return (r.selection.owner == 'A' ? mock(0) : mock(5)).progress(r);
          };
          final c = ReviewController(source);
          addTearDown(c.dispose);
          final old = c.select(mock(0).selection);
          await c.select(mock(5).selection);
          gate.complete();
          await old;
          expect(c.nutrition.status, ReviewStatus.empty);
          expect(c.workout.status, ReviewStatus.empty);
          expect(c.progress.status, ReviewStatus.empty);
          expect(c.nutrition.value!.loggedDays, 0);
          expect(c.workout.value!.sessionCount, 0);
          expect(c.progress.value!.photos, isEmpty);
        },
      );
    }
  }

  testWidgets('loaded A values disappear while all B domains are pending', (
    tester,
  ) async {
    final source = TestSource(mock(0)), gate = Completer<void>();
    source.onNutrition = (r) async {
      if (r.selection.owner == 'B') {
        await gate.future;
      }
      return (r.selection.owner == 'A' ? mock(0) : mock(5)).nutrition(r);
    };
    source.onWorkout = (r) async {
      if (r.selection.owner == 'B') {
        await gate.future;
      }
      return (r.selection.owner == 'A' ? mock(0) : mock(5)).workout(r);
    };
    source.onProgress = (r) async {
      if (r.selection.owner == 'B') {
        await gate.future;
      }
      return (r.selection.owner == 'A' ? mock(0) : mock(5)).progress(r);
    };
    final c = ReviewController(source);
    addTearDown(c.dispose);
    tester.view.physicalSize = const Size(1100, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await c.select(mock(0).selection);
    await tester.pumpWidget(
      MaterialApp(
        home: ProgressReviewPage(
          controller: c,
          choices: {'B': mock(5).selection},
        ),
      ),
    );
    expect(find.text('Tổng kcal: 3000.00'), findsOneWidget);
    expect(find.text('-0.50 kg'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'B'));
    expect(c.nutrition.value, isNull);
    expect(c.workout.value, isNull);
    expect(c.progress.value, isNull);
    await tester.pump();
    expect(find.text('Đang tải'), findsNWidgets(3));
    expect(find.text('Tổng kcal: 3000.00'), findsNothing);
    expect(find.text('-0.50 kg'), findsNothing);
    expect(find.textContaining('p1 •'), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ngày có log: 0/3 ngày'), findsOneWidget);
  });
}
