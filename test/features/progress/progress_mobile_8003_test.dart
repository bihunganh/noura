import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_host_binding.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';

import '../../helpers/m6_capture.dart';
import 'progress_confirmation_section_review_test.dart' show SyntheticStore;
import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

class _Auth extends AuthController {
  @override
  AuthViewState build() => const AuthViewState(
    session: AuthSessionState(
      status: AuthStatus.signedInComplete,
      userId: sdkOwner,
    ),
  );
}

class _Source extends ChangeNotifier implements ProgressHostSessionSource {
  @override
  final ProgressSessionScope scope = ProgressSessionScope(
    ownerId: sdkOwner,
    isCurrent: () => true,
  );
}

void main() {
  testWidgets(
    'Mobile Progress separates daily measurements and phase management',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await loadM6Fonts();
      final source = _Source();
      final gateway = ProductGateway();
      gateway.rows[sdkRow] = {
        'id': sdkRow,
        'owner_id': sdkOwner,
        'date': '2026-12-06',
        'timezone_snapshot': 'UTC',
        'version': 1,
        'deleted': false,
        'weight_kg': '70.50',
        'waist_cm': '79.25',
      };
      for (final (i, readings) in [
        ('71.20', '80.50'),
        ('71.00', '80.25'),
        ('71.10', '80.00'),
        ('70.65', '79.50'),
        ('70.80', '79.75'),
      ].indexed) {
        final id = '30000000-0000-4000-8000-00000000000${i + 2}';
        gateway.rows[id] = {
          ...gateway.rows[sdkRow]!,
          'id': id,
          'date': '2026-12-0${i + 1}',
          'weight_kg': readings.$1,
          'waist_cm': readings.$2,
        };
      }
      final controller = ProgressController(
        gateway: gateway,
        initialRange: ProgressRange(
          ProgressDate.parse('2026-12-01'),
          ProgressDate.parse('2026-12-06'),
        ),
        clock: () => gateway.now,
        idFactory: () => throw StateError('No new record'),
      );
      final submission = ProgressDraftSubmission.forTesting(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(
          gateway: gateway,
          store: SyntheticStore(),
        ),
        currentScope: () => source.scope,
        calendarFor: (s) async => gateway.calendar(s),
        commandKey: () => throw StateError('No new command'),
        clock: () => gateway.now,
      );
      addTearDown(() {
        submission.dispose();
        controller.dispose();
        source.dispose();
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authControllerProvider.overrideWith(_Auth.new),
            progressControllerProvider.overrideWithValue(controller),
            progressHostSessionSourceProvider.overrideWithValue(source),
            progressDraftSubmissionProvider.overrideWithValue(submission),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: const ProgressPage(showReview: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final daily = find.byKey(ProgressLocalPanel.metricCreateFormKey);
      final phase = find.byKey(ProgressLocalPanel.phaseCreateFormKey);
      expect(daily, findsNothing);
      expect(phase, findsNothing);
      expect(find.text('70,50 kg'), findsOneWidget);
      expect(find.text('79,25 cm'), findsOneWidget);
      expect(find.text('Xem tổng kết giai đoạn'), findsOneWidget);
      expect(find.text('Xác nhận lưu tiến trình'), findsNothing);
      expect(find.text('Kiểm tra lần lưu trước'), findsNothing);
      expect(find.text('Xem yêu cầu lưu đang chờ'), findsNothing);
      await captureM6(tester, 'progress');
      Future<void> tapKey(String name) async {
        final target = find.byKey(Key(name));
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapKey('progress-recovery-menu');
      expect(find.text('Kiểm tra lần lưu trước'), findsOneWidget);
      expect(find.text('Xem yêu cầu lưu đang chờ'), findsOneWidget);
      await tapKey('progress-recovery-menu');
      if (const bool.fromEnvironment('NOURA_M5_MODULE_TEXT')) {
        await tapKey('measurement-sentence-toggle');
        final field = find.byKey(const Key('measurement-sentence'));
        await tester.enterText(field, 'Mình vừa cân được 70 ký rưỡi.');
        await tester.pumpAndSettle();
        await tapKey('measurement-sentence-fill');
        expect(find.textContaining('Bạn đã ghi số đo này'), findsOneWidget);
        await tester.enterText(field, 'Hôm nay vòng eo mình là 80 phân.');
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(tester.element(field), alignment: 0.35);
        await tester.pumpAndSettle();
        await captureM6(tester, 'progress-sentence');
        await tapKey('measurement-sentence-fill');
        expect(
          tester
              .widget<TextField>(
                find.byKey(ProgressLocalPanel.metricEditWaistFieldKey),
              )
              .controller!
              .text,
          '80,00',
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(ProgressLocalPanel.metricEditWeightFieldKey),
              )
              .controller!
              .text,
          isEmpty,
        );
        expect(controller.state.preview, isNull);
        expect(gateway.executes, 0);
        await captureM6(tester, 'progress-sentence-review');
        final cancel = find.byKey(ProgressLocalPanel.metricEditCancelKey);
        await tester.ensureVisible(cancel);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
      }
      await tapKey('progress-add-measurement');
      expect(daily, findsOneWidget);
      await captureM6(tester, 'progress-input');
      await tapKey('progress-tab-comparison');
      await tapKey('progress-compare-extremes');
      expect(controller.state.comparison?.start.value, '2026-12-01');
      expect(controller.state.comparison?.end.value, '2026-12-06');
      expect(find.byKey(ProgressLocalPanel.photoSectionKey), findsNothing);
      // A shared table header, or one labelled before/after pair per
      // measurement for narrow viewports and the wide Flutter test font.
      final cards = find.byKey(const Key('progress-comparison-cards'));
      final headings = cards.evaluate().isEmpty ? 1 : 2;
      for (final heading in ['Trước', 'Sau', 'Thay đổi']) {
        expect(find.text(heading), findsNWidgets(headings));
      }
      expect(find.text('Cân nặng (kg)'), findsOneWidget);
      expect(find.text('Vòng eo (cm)'), findsOneWidget);
      expect(find.text('-1,25'), findsOneWidget);
      await tester.ensureVisible(find.text('So sánh hai mốc'));
      await tester.pumpAndSettle();
      await captureM6(tester, 'progress-comparison');
      await tapKey('progress-tab-photos');
      expect(
        find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
        findsNothing,
      );
      await captureM6(tester, 'progress-photos');
      await tapKey('progress-tab-phases');
      await tester.pumpAndSettle();
      expect(phase, findsOneWidget);
      expect(daily, findsNothing);
      expect(gateway.executes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
