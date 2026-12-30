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
    'delete and re-enter',
    'stale',
    'failed preview',
    'cancel pending',
    'lost response',
  ]) {
    testWidgets('Daily measurements - $scenario', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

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

      for (int i = 1; i <= 150; i++) {
        final id =
            '30000000-0000-4000-8000-${(i + 1).toString().padLeft(12, '0')}';
        gateway.rows[id] = {
          ...gateway.rows[sdkRow]!,
          'id': id,
          'date': DateTime.utc(
            2026,
            12,
            6 - i,
          ).toIso8601String().split('T').first,
          'deleted': true,
          'weight_kg': null,
          'waist_cm': null,
        };
      }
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
            home: const ProgressPage(showReview: true),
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

      final confirm = find.byKey(const Key('metric-delete-confirm'));
      final cancel = find.byKey(const Key('metric-delete-cancel'));
      final remove = find.byKey(
        ProgressLocalPanel.metricDeleteButtonKey(sdkRow),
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

      expect(controller.state.snapshot!.metrics, hasLength(151));
      checkHidden();
      await press(find.text('Lịch sử số đo'));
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
        gateway.mutateTarget = (t) => t['date'] = '2026-12-05';
      }
      await press(remove);
      expect(gateway.executes, 0);
      checkHidden();
      expect(find.text('Xóa số đo ngày 06/12/2026?'), findsOneWidget);
      expect(find.textContaining('70,50 kg'), findsWidgets);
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
        expect(find.text('Đã xóa số đo.'), findsNothing);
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
      expect(gateway.rows[sdkRow]!['deleted'], true);
      expect(gateway.rows[sdkRow]!['version'], 2);
      expect(find.text('Lịch sử số đo'), findsNothing);
      checkHidden();
      void fill(Key key, String value) =>
          tester.widget<TextField>(find.byKey(key)).controller!.text = value;
      fill(ProgressLocalPanel.metricCreateDateFieldKey, '06/12/2026');
      fill(ProgressLocalPanel.metricCreateWeightFieldKey, '71,25');
      await press(find.byKey(ProgressLocalPanel.metricCreateSubmitKey));
      expect(controller.state.preview, isNull);
      expect(
        gateway.rows.keys.where(
          (id) => gateway.rows[id]!['date'] == '2026-12-06',
        ),
        [sdkRow],
      );
      expect(gateway.executes, 2);
      expect(gateway.rows[sdkRow]!['weight_kg'], '71.25');
      expect(gateway.rows[sdkRow]!['waist_cm'], isNull);
      expect(gateway.rows[sdkRow]!['deleted'], false);
      expect(gateway.rows[sdkRow]!['version'], 3);
      expect(
        gateway.rows.values.where((r) => r['deleted'] == false),
        hasLength(1),
      );
      checkHidden();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
