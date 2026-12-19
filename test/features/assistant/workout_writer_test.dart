import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/module_actions.dart';
import 'package:noura/features/assistant/application/module_text.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/workout/domain/workout.dart';
import '../workout/workout_workspace_controller_test.dart' as harness;

void main() {
  for (final branch in [
    'confirm',
    'double',
    'cancel',
    'owner switch',
    'edit',
  ]) {
    test(
      'M2 existing controller and synthetic confirmed writer · $branch',
      () async {
        final r = harness.Rig(), w = r.workspace;
        addTearDown(w.dispose);
        await w.bindAuth(harness.auth('A'), harness.a);
        expect(await w.confirm(await r.prepare()), isTrue);
        final original = w.state.editor.persisted!;
        final writes = r.gateway.writes;
        var next = 0, live = true;
        final coordinator = ActionCoordinator(
          () => live,
          (v) => prepareWorkingSet(
            input: v as WorkingSetInput,
            owner: 'A',
            entryId: 'entry',
            workspace: w,
            current: () => live,
            newId: () => 'extra-${++next}',
          ),
        );
        WorkingSetInput sentence(int reps) => parseSetSentence(
          'Thêm hiệp chính 65 kg x $reps lần',
          WorkoutLoadMode.externalTotal,
        );
        await coordinator.review(sentence(8));
        final first = coordinator.preview!;
        expect(first.summary, contains('65.00 kg'));
        expect(r.gateway.writes, writes);
        if (branch == 'owner switch') {
          live = false;
          await w.bindAuth(harness.auth('B'), harness.b);
        }
        if (branch == 'cancel') {
          coordinator.cancel();
          expect(w.state.editor.hasUnsavedChanges, isFalse);
        }
        if (branch == 'edit') await coordinator.review(sentence(7));
        await Future.wait([
          coordinator.confirm(first, warningsAccepted: true),
          if (branch == 'double')
            coordinator.confirm(first, warningsAccepted: true),
        ]);
        if (branch == 'edit') {
          expect(r.gateway.writes, writes);
          await coordinator.confirm(
            coordinator.preview!,
            warningsAccepted: true,
          );
        }
        await coordinator.confirm(first, warningsAccepted: true);
        if (branch == 'owner switch' || branch == 'cancel') {
          expect(r.gateway.writes, writes);
          return;
        }
        expect(coordinator.stage, ActionStage.applied);
        expect(r.gateway.writes, writes + 1);
        final saved = w.state.editor.persisted!;
        expect(saved.version, original.version + 1);
        expect(saved.status, original.status);
        expect(
          saved.draft.exercises.single.sets.length,
          original.draft.exercises.single.sets.length + 1,
        );
        expect(
          saved.draft.exercises.single.sets.last.repsText,
          branch == 'edit' ? '7' : '8',
        );
      },
    );
  }
}
