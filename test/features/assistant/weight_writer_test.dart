import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/module_actions.dart';
import 'package:noura/features/assistant/application/module_text.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/domain/progress.dart';
import '../progress/progress_confirmation_section_review_test.dart'
    show SyntheticStore;
import '../progress/progress_draft_submission_test.dart' show ProductGateway;
import '../progress/progress_sdk_fixtures.dart';

void main() {
  for (final branch in [
    'create',
    'patch',
    'edit',
    'cancel',
    'double',
    'same owner rebind',
    'lost response',
    'stale',
    'future',
  ]) {
    test('M3 synthetic controller and submission · $branch', () async {
      final gateway = ProductGateway();
      if (branch != 'create') {
        gateway.rows[sdkRow] = sdkTarget()..['waist_cm'] = '78.00';
      }
      var active = true;
      final scope = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => active,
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
      var key = 0;
      final submission = ProgressDraftSubmission.forTesting(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(gateway: gateway, store: store),
        currentScope: () => scope,
        calendarFor: (s) async => gateway.calendar(s),
        commandKey: () =>
            '20000000-0000-0000-0000-${(++key).toString().padLeft(12, '0')}',
        clock: () => gateway.now,
      );
      addTearDown(() {
        submission.dispose();
        controller.dispose();
      });
      await controller.bind(scope);
      final actor = ActionCoordinator(
        () => active,
        (input) => prepareWeight(
          input: input as WeightInput,
          owner: sdkOwner,
          controller: controller,
          submission: submission,
          current: () => active,
        ),
      );
      WeightInput input(String kg) => parseWeightSentence(
        'Ghi cân nặng $kg kg ngày ${branch == 'future' ? 7 : 6}/12/2026',
      );
      await actor.review(input('71'));
      expect(gateway.executes, 0);
      expect(store.row, isNull);
      if (branch == 'future') {
        expect(actor.preview, isNull);
        return;
      }
      final first = actor.preview!;
      if (branch == 'cancel') actor.cancel();
      if (branch == 'same owner rebind') active = false;
      if (branch == 'stale') controller.cancelPreview();
      if (branch == 'edit') await actor.review(input('72'));
      gateway.loseResponse = branch == 'lost response';
      await Future.wait([
        actor.confirm(first, warningsAccepted: true),
        if (branch == 'double') actor.confirm(first, warningsAccepted: true),
      ]);
      if (branch == 'edit') {
        expect(gateway.executes, 0);
        await actor.confirm(actor.preview!, warningsAccepted: true);
      }
      await actor.confirm(first, warningsAccepted: true);
      if (['cancel', 'same owner rebind', 'stale'].contains(branch)) {
        expect(gateway.executes, 0);
        return;
      }
      if (branch == 'lost response') {
        expect(actor.stage, ActionStage.unknown);
        expect(store.row, isNotNull);
        expect(
          (await submission.reconcile())?.outcome,
          ProgressOutcome.applied,
        );
      } else {
        expect(actor.stage, ActionStage.applied);
      }
      expect(gateway.executes, 1);
      expect(gateway.receipts.length, 1);
      expect(gateway.rows.length, 1);
      final row = gateway.rows.values.single;
      expect(row['version'], branch == 'create' ? 1 : 2);
      expect(row['waist_cm'], branch == 'create' ? null : '78.00');
      expect(row['weight_kg'], branch == 'edit' ? '72.00' : '71.00');
      expect(store.row, isNull);
    });
  }
}
