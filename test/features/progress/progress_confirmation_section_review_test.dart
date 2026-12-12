import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_confirmation_section.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

// Synthetic widget scheduling port only. isDurable is the interface marker used
// by the existing loopback-only test hook, NOT file/Android persistence evidence.
class SyntheticStore implements ProgressPendingStore {
  ProgressPendingCommand? row;
  @override
  bool get isDurable => true;
  @override
  Future<ProgressPendingCommand?> load(String backend, String ownerId) async =>
      row?.backend == backend && row?.ownerId == ownerId ? row : null;
  @override
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || row != null) throw const ProgressPendingFailure();
    row = pending;
  }

  @override
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() ||
        !identical(row, pending) ||
        progressCanonicalJson(saved) !=
            progressCanonicalJson(pending.expectedTarget)) {
      throw const ProgressPendingFailure();
    }
    row = null;
  }
}

void main() {
  for (final scenario in [
    'confirmDuringReload',
    'recoveryDuringReload',
    'confirmThenNewForm',
  ]) {
    final recovery = scenario == 'recoveryDuringReload';
    final sequential = scenario == 'confirmThenNewForm';
    testWidgets(
      '$scenario: old success must not describe a newer prepared form as saved',
      (tester) async {
        final gateway = ProductGateway()..rows[sdkRow] = sdkTarget(version: 1);
        final scope = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => true,
        );
        final controller = ProgressController(
          gateway: gateway,
          initialRange: ProgressRange(
            ProgressDate.parse('2026-12-01'),
            ProgressDate.parse('2026-12-31'),
          ),
          idFactory: () => sdkRow,
          clock: () => gateway.now,
        );
        final store = SyntheticStore();
        var keys = 0;
        final flow = ProgressDraftSubmission.forTesting(
          controller: controller,
          gateway: gateway,
          pending: ProgressPendingCoordinator(gateway: gateway, store: store),
          currentScope: () => scope,
          calendarFor: (s) async => gateway.calendar(s),
          commandKey: () =>
              '20000000-0000-0000-0000-${(++keys).toString().padLeft(12, '0')}',
          clock: () => gateway.now,
        );
        try {
          await controller.bind(scope);
          bool draft(String value, int version) => controller.prepareMetric(
            date: ProgressDate.parse('2026-12-06'),
            operation: ProgressMetricOperation.patch,
            expectedVersion: version,
            weight: ProgressFieldInput.set(value),
            waist: const ProgressFieldInput.unchanged(),
          );
          expect(draft('71', 1), isTrue);
          if (recovery) {
            final ticket = await flow.prepare();
            gateway.loseResponse = true;
            await expectLater(
              flow.confirm(
                ticket,
                userConfirmed: true,
                acknowledgedWarnings: [],
              ),
              throwsA(isA<ProgressPendingFailure>()),
            );
            gateway.loseResponse = false;
            controller.cancelPreview();
            await controller.reload();
          }
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProgressConfirmationSection(
                    controller: controller,
                    submission: flow,
                  ),
                ),
              ),
            ),
          );
          if (!recovery) {
            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsOneWidget,
            );
          }
          var armed = true;
          void prepareNewer() {
            if (armed &&
                controller.state.phase == ProgressViewPhase.ready &&
                controller.state.preview == null &&
                (recovery ? gateway.lookups == 1 : gateway.executes == 1)) {
              armed = false;
              expect(draft('72', 2), isTrue);
            }
          }

          if (!sequential) controller.addListener(prepareNewer);
          final button = recovery
              ? ProgressConfirmationSection.reconcileButtonKey
              : ProgressConfirmationSection.confirmButtonKey;
          await tester.ensureVisible(find.byKey(button));
          await tester.tap(find.byKey(button));
          await tester.pumpAndSettle();
          if (!sequential) controller.removeListener(prepareNewer);
          if (sequential) {
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsOneWidget,
            );
            prepareNewer();
            await tester.pumpAndSettle();
          }
          expect(armed, isFalse);
          expect(controller.state.preview!.metric!.weight!.decimal, '72.00');
          expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');
          expect(gateway.executes, 1);
          expect(
            find.text(
              recovery
                  ? 'Đã đối chiếu: thay đổi tiến trình đã được lưu trên máy chủ.'
                  : 'Đã lưu thay đổi tiến trình thành công.',
            ),
            findsNothing,
            reason:
                'The delivered UI still shows applied success for an older operation over a newer unsaved form.',
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          flow.dispose();
          controller.dispose();
        }
      },
    );
  }
}
