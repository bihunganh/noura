import 'dart:async';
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
  for (final scenario in [
    'delete once',
    'stale',
    'failed preview',
    'cancel pending',
    'lost response',
  ]) {
    testWidgets('Goal phase - $scenario', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final source = _Source();
      final gateway = ProductGateway();
      gateway.phases[sdkRow] = {
        'id': sdkRow,
        'owner_id': sdkOwner,
        'start_date': '2026-12-01',
        'end_date': '2026-12-06',
        'name': 'QA phase',
        'objective': 'QA',
        'note': '',
        'version': 1,
        'deleted': false,
      };
      var serial = 0;
      final controller = ProgressController(
        gateway: gateway,
        initialRange: ProgressRange(
          ProgressDate.parse('2026-07-01'),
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
        commandKey: () =>
            '20000000-0000-0000-0000-${(++serial).toString().padLeft(12, '0')}',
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
            home: const ProgressPage(showReview: true, sectionName: "phases"),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      final confirm = find.byKey(const Key('phase-delete-confirm'));
      final cancel = find.byKey(const Key('phase-delete-cancel'));
      final remove = find.byKey(
        ProgressLocalPanel.phaseDeleteButtonKey(sdkRow),
      );
      void checkHidden() {
        expect(
          find.byKey(ProgressLocalPanel.tombstoneSectionKey),
          findsNothing,
        );
        expect(find.text('Số đo đã xóa'), findsNothing);
        expect(find.byKey(ProgressLocalPanel.previewSectionKey), findsNothing);
        expect(find.text('Kiểm tra trước khi lưu'), findsNothing);
        expect(find.text('Xác nhận lưu'), findsNothing);
        expect(find.text('Đến bước xác nhận'), findsNothing);
      }

      expect(controller.state.snapshot!.phases, hasLength(1));
      checkHidden();

      final pending = Completer<void>();
      if (scenario == 'cancel pending') {
        gateway.beforePreview = () => pending.future;
        await tester.ensureVisible(remove);
        await tester.tap(remove);
        await tester.pump(const Duration(milliseconds: 500));
        await tester.pump(const Duration(milliseconds: 500));
        expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
        await tester.tap(cancel);
        pending.complete();
        await tester.pumpAndSettle();
        expect(controller.state.preview, isNull);
        expect(gateway.executes, 0);
        return;
      }
      if (scenario == 'failed preview') {
        gateway.mutateTarget = (t) => t['end_date'] = '2026-12-05';
      }
      await press(remove);
      expect(gateway.executes, 0);
      checkHidden();
      expect(find.text('Xóa giai đoạn?'), findsOneWidget);
      expect(find.textContaining('QA phase'), findsWidgets);
      if (scenario == 'failed preview') {
        expect(confirm, findsNothing);
        await press(cancel);
        expect(controller.state.preview, isNull);
        expect(gateway.executes, 0);
        return;
      }
      if (scenario == 'stale') {
        final old = tester.widget<FilledButton>(confirm).onPressed!;
        await controller.reload();
        await tester.pumpAndSettle();
        old();
        await tester.pumpAndSettle();
        expect(gateway.executes, 0);
        expect(confirm, findsNothing);
        return;
      }
      if (scenario == 'lost response') {
        gateway.loseResponse = true;
        await press(confirm);
        expect(gateway.executes, 1);
        expect(controller.state.preview, isNull);
        expect(find.text('Đã xóa giai đoạn.'), findsNothing);
        expect(find.text('Kiểm tra trạng thái'), findsWidgets);
        checkHidden();
        return;
      }
      await press(cancel);
      expect(controller.state.preview, isNull);
      expect(gateway.executes, 0);
      await press(remove);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(gateway.executes, 0);
      expect(controller.state.preview, isNull);
      await press(remove);
      final doDelete = tester.widget<FilledButton>(confirm).onPressed!;
      doDelete();
      doDelete();
      await tester.pumpAndSettle();
      expect(gateway.executes, 1);
      expect(gateway.phases[sdkRow]!['deleted'], true);
      expect(gateway.phases[sdkRow]!['version'], 2);
      expect(find.text('Lịch sử số đo'), findsNothing);
      checkHidden();
    });
  }
}
