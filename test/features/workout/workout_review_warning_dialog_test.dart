import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_review_warning_dialog.dart';

void main() {
  Widget wrap(Widget child, {double textScale = 1.0}) {
    return MaterialApp(
      theme: NouraTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );
  }

  const sampleWarnings = <WorkoutIssue>[
    WorkoutIssue(
      'volume_high',
      WorkoutIssueScope.session,
      'session-1',
      'Tải ngoài vượt 50000 kg·rep mỗi buổi; hãy kiểm tra.',
    ),
    WorkoutIssue(
      'exercise_sets_high',
      WorkoutIssueScope.exercise,
      'noura-ex-bench-barbell-v1',
      'Vượt 10 hiệp chính mỗi bài; hãy kiểm tra.',
    ),
    WorkoutIssue(
      'load_high',
      WorkoutIssueScope.set,
      'set-301',
      'Tải ngoài vượt 300 kg; hãy kiểm tra.',
    ),
  ];

  testWidgets(
    'renders all scopes, reasons and non-bypass note without technical IDs',
    (tester) async {
      var editCount = 0;
      var confirmCount = 0;

      await tester.pumpWidget(
        wrap(
          WorkoutReviewWarningDialog(
            warnings: sampleWarnings,
            onEdit: () => editCount++,
            onConfirm: () => confirmCount++,
          ),
        ),
      );

      expect(find.text('Buổi tập'), findsOneWidget);
      expect(find.text('Bài tập'), findsOneWidget);
      expect(find.text('Hiệp'), findsOneWidget);
      expect(find.textContaining('session-1'), findsNothing);
      expect(find.textContaining('noura-ex-bench-barbell-v1'), findsNothing);
      expect(find.textContaining('set-301'), findsNothing);
      expect(
        find.text('Tải ngoài vượt 50000 kg·lần mỗi buổi; hãy kiểm tra.'),
        findsOneWidget,
      );
      expect(
        find.text('Vượt 10 hiệp chính mỗi bài; hãy kiểm tra.'),
        findsOneWidget,
      );
      expect(find.text('Tải ngoài vượt 300 kg; hãy kiểm tra.'), findsOneWidget);
      expect(
        find.textContaining('không bỏ qua lỗi nhập liệu bắt buộc'),
        findsOneWidget,
      );

      // No callbacks on initial build.
      expect(editCount, 0);
      expect(confirmCount, 0);

      await tester.ensureVisible(
        find.byKey(WorkoutReviewWarningDialog.editButtonKey),
      );
      await tester.tap(find.byKey(WorkoutReviewWarningDialog.editButtonKey));
      await tester.ensureVisible(
        find.byKey(WorkoutReviewWarningDialog.confirmButtonKey),
      );
      await tester.tap(find.byKey(WorkoutReviewWarningDialog.confirmButtonKey));
      await tester.pump();

      expect(editCount, 1);
      expect(confirmCount, 1);
    },
  );

  testWidgets('busy=true locks both actions and preserves button height', (
    tester,
  ) async {
    var editCount = 0;
    var confirmCount = 0;

    await tester.pumpWidget(
      wrap(
        WorkoutReviewWarningDialog(
          warnings: sampleWarnings,
          busy: true,
          onEdit: () => editCount++,
          onConfirm: () => confirmCount++,
        ),
      ),
    );

    final editFinder = find.byKey(WorkoutReviewWarningDialog.editButtonKey);
    final confirmFinder = find.byKey(
      WorkoutReviewWarningDialog.confirmButtonKey,
    );
    await tester.ensureVisible(editFinder);
    await tester.tap(editFinder);
    await tester.ensureVisible(confirmFinder);
    await tester.tap(confirmFinder);
    await tester.pump();

    expect(editCount, 0);
    expect(confirmCount, 0);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(tester.getSize(editFinder).height, greaterThanOrEqualTo(52));
    expect(tester.getSize(confirmFinder).height, greaterThanOrEqualTo(52));
  });

  testWidgets('scrolls cleanly at 320/390 widths and 1.8 text scale', (
    tester,
  ) async {
    final manyWarnings = [
      ...sampleWarnings,
      for (var i = 1; i <= 4; i++)
        WorkoutIssue(
          'reps_high',
          WorkoutIssueScope.set,
          'set-extra-$i',
          'Số lần vượt 30; hãy kiểm tra.',
        ),
    ];

    for (final scenario in [
      (size: const Size(390, 844), scale: 1.0),
      (size: const Size(320, 640), scale: 1.0),
      (size: const Size(320, 640), scale: 1.8),
      (size: const Size(390, 844), scale: 1.8),
    ]) {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = scenario.size;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var confirmed = 0;
      await tester.pumpWidget(
        wrap(
          WorkoutReviewWarningDialog(
            warnings: manyWarnings,
            onEdit: () {},
            onConfirm: () => confirmed++,
          ),
          textScale: scenario.scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final confirmFinder = find.byKey(
        WorkoutReviewWarningDialog.confirmButtonKey,
      );
      await tester.ensureVisible(confirmFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(confirmFinder).height, greaterThanOrEqualTo(48));

      await tester.tap(confirmFinder);
      await tester.pump();
      expect(confirmed, 1);
    }
  });

  testWidgets('exposes readable Vietnamese semantics for actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        wrap(
          WorkoutReviewWarningDialog(
            warnings: sampleWarnings,
            onEdit: () {},
            onConfirm: () {},
          ),
        ),
      );

      expect(
        tester
            .getSemantics(find.byKey(WorkoutReviewWarningDialog.editButtonKey))
            .label,
        contains('Quay lại chỉnh sửa'),
      );
      expect(
        tester
            .getSemantics(
              find.byKey(WorkoutReviewWarningDialog.confirmButtonKey),
            )
            .label,
        contains('Xác nhận vẫn lưu'),
      );
    } finally {
      handle.dispose();
    }
  });
}
