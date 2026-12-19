import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_confirmation_section.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

import 'progress_confirmation_section_review_test.dart' show SyntheticStore;
import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

String sectionId(ProductGateway gateway) =>
    gateway.phases.isEmpty ? sdkRow : '30000000-0000-0000-0000-000000000002';

void main() {
  for (final scenario in [
    'new then edit',
    'lost response',
    'expired session',
    'warning',
    'phase',
    'changed target',
  ]) {
    testWidgets('Manual save • $scenario', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = ProductGateway();
      final store = SyntheticStore();
      final scope = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => true,
      );
      var serial = 0;
      final controller = ProgressController(
        gateway: gateway,
        initialRange: ProgressRange(
          ProgressDate.parse('2026-11-01'),
          ProgressDate.parse('2026-12-31'),
        ),
        idFactory: () => sectionId(gateway),
        clock: () => gateway.now,
      );
      await controller.bind(scope);
      final flow = ProgressDraftSubmission.forTesting(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(gateway: gateway, store: store),
        currentScope: () => scope,
        calendarFor: (s) async => gateway.calendar(s),
        commandKey: () =>
            '20000000-0000-0000-0000-${(++serial).toString().padLeft(12, '0')}',
        clock: () => gateway.now,
      );
      try {
        final key = GlobalKey<ProgressConfirmationSectionState>();
        var section = scenario == 'phase'
            ? ProgressSection.phases
            : ProgressSection.daily;
        var reviewed = false;
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: StatefulBuilder(
                  builder: (context, update) => Column(
                    children: [
                      ProgressLocalPanel(
                        section: section,
                        controller: controller,
                        serverConfirmationAvailable: true,
                        onSaveManual: (draft) =>
                            key.currentState!.saveManual(draft),
                        onSelectSection: (s) => update(() => section = s),
                        onReview: () => reviewed = true,
                      ),
                      ProgressConfirmationSection(
                        key: key,
                        controller: controller,
                        submission: flow,
                        compact: true,
                        showRecovery: false,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        TextEditingController field(Key k) =>
            tester.widget<TextField>(find.byKey(k)).controller!;
        Future<void> tap(Finder finder) async {
          await Scrollable.ensureVisible(
            tester.element(finder),
            alignment: 0.35,
          );
          await tester.pumpAndSettle();
          await tester.tap(finder);
          await tester.pumpAndSettle();
        }

        if (scenario == 'phase') {
          field(ProgressLocalPanel.phaseCreateStartFieldKey).text =
              '02/12/2026';
          field(ProgressLocalPanel.phaseCreateEndFieldKey).text = '07/12/2026';
          field(ProgressLocalPanel.phaseCreateObjectiveFieldKey).text =
              'Tăng sức mạnh';
          final create = find.byKey(ProgressLocalPanel.phaseCreateSubmitKey);
          await tap(create);
          expect(find.textContaining('Nhập tên và mục tiêu'), findsOneWidget);
          expect(gateway.executes, 0);
          field(ProgressLocalPanel.phaseCreateNameFieldKey).text =
              'Tập tháng 12';
          await tap(create);
          expect(gateway.executes, 1);
          expect(controller.state.selectedPhaseId, sdkRow);
          expect(controller.state.range.key, '2026-12-02/2026-12-07');
          expect(find.text('Đang diễn ra'), findsOneWidget);
          expect(
            find.text('Bạn chưa có số đo trong giai đoạn này.'),
            findsOneWidget,
          );
          await tap(find.byKey(const Key('progress-phase-review')));
          expect(reviewed, isTrue);
          await tap(find.byKey(ProgressLocalPanel.phaseEditButtonKey(sdkRow)));
          field(ProgressLocalPanel.phaseEditNameFieldKey).text = 'Tên mới';
          await tap(find.byKey(ProgressLocalPanel.phaseEditSubmitKey));
          expect(gateway.executes, 2);
          expect(controller.state.selectedPhaseVersion, 2);
          expect(controller.state.snapshot!.phases.single.name, 'Tên mới');
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          await tap(find.byKey(const Key('progress-reset-range')));
          field(ProgressLocalPanel.phaseCreateStartFieldKey).text =
              '08/12/2026';
          field(ProgressLocalPanel.phaseCreateEndFieldKey).text = '07/12/2026';
          field(ProgressLocalPanel.phaseCreateNameFieldKey).text =
              'Thử trùng ngày';
          field(ProgressLocalPanel.phaseCreateObjectiveFieldKey).text =
              'Tăng sức mạnh';
          await tap(create);
          expect(
            find.textContaining('Ngày bắt đầu phải trước'),
            findsOneWidget,
          );
          field(ProgressLocalPanel.phaseCreateStartFieldKey).text =
              '03/12/2026';
          await tap(create);
          expect(find.textContaining('chồng ngày'), findsOneWidget);
          expect(gateway.executes, 2);
          await tap(find.text('Xem chi tiết'));
          expect(controller.state.selectedPhaseId, sdkRow);
          await tap(find.text('Ghi số đo đầu tiên'));
          expect(section, ProgressSection.daily);
        }
        const weight = ProgressLocalPanel.metricCreateWeightFieldKey;
        const waist = ProgressLocalPanel.metricCreateWaistFieldKey;
        final save = find.byKey(ProgressLocalPanel.metricCreateSubmitKey);
        field(weight).text = scenario == 'warning' ? '12,50' : '71,25';
        if (scenario == 'lost response') gateway.loseResponse = true;
        if (scenario == 'changed target') {
          gateway.mutateTarget = (r) => r['weight_kg'] = '99.00';
        }
        final waiting = Completer<void>();
        gateway.beforePreview = () => waiting.future;
        final act = tester.widget<NouraPrimaryButton>(save).onPressed!;
        act();
        act();
        await tester.pump();
        expect(gateway.executes, scenario == 'phase' ? 2 : 0);
        expect(gateway.previews, scenario == 'phase' ? 3 : 1);
        expect(find.byKey(ProgressLocalPanel.previewSectionKey), findsNothing);
        expect(
          find.byKey(ProgressConfirmationSection.confirmButtonKey),
          findsNothing,
        );
        if (scenario == 'expired session') await controller.bind(null);
        waiting.complete();
        await tester.pumpAndSettle();
        if (scenario == 'expired session') {
          expect(gateway.executes, 0);
          expect(find.text('71,25'), findsNothing);
          return;
        }
        if (scenario == 'changed target') {
          expect(gateway.executes, 0);
          expect(field(weight).text, '71,25');
          expect(store.row, isNull);
          return;
        }
        if (scenario == 'warning') {
          expect(gateway.executes, 0);
          expect(
            find.byKey(
              ProgressConfirmationSection.warningToggleKey('weight_check'),
            ),
            findsOneWidget,
          );
          await tap(
            find.byKey(ProgressConfirmationSection.cancelTicketButtonKey),
          );
          expect(controller.state.preview, isNull);
          expect(field(weight).text, '12,50');
          expect(gateway.executes, 0);
          return;
        }
        if (scenario == 'lost response') {
          expect(field(weight).text, '71,25');
          expect(controller.state.preview, isNull);
          expect(store.row, isNotNull);
          expect(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
            findsNothing,
          );
          await tap(find.byKey(ProgressConfirmationSection.reconcileButtonKey));
          expect(gateway.lookups, 1);
          expect(store.row, isNull);
        }
        expect(gateway.executes, 1 + (scenario == 'phase' ? 2 : 0));
        expect(gateway.rows.values.single['date'], '2026-12-06');
        expect(gateway.rows.values.single['weight_kg'], '71.25');
        expect(controller.state.snapshot!.metrics.single.version, 1);
        if (scenario == 'phase') {
          expect(controller.state.selectedPhaseVersion, 2);
        }
        if (scenario == 'new then edit') {
          await tap(find.byKey(const Key('progress-add-measurement')));
          expect(find.text('Lưu thay đổi'), findsOneWidget);
          expect(field(weight).text, '71,25');
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          await tap(save);
          expect(gateway.executes, 1);
          expect(find.text('Số đo chưa thay đổi.'), findsOneWidget);
          await tester.pump(const Duration(seconds: 5));
          await tester.pumpAndSettle();
          field(waist).text = '78,50';
          await tap(save);
          expect(gateway.executes, 2);
          expect(gateway.rows.length, 1);
          expect(gateway.rows.values.single['weight_kg'], '71.25');
          expect(gateway.rows[sdkRow]!['waist_cm'], '78.50');
          expect(gateway.rows[sdkRow]!['version'], 2);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        flow.dispose();
        controller.dispose();
      }
    });
  }
}
