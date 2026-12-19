import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/module_actions.dart';
import 'package:noura/features/assistant/application/module_text.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/workout/application/workout_draft_editor.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/domain/workout.dart';

import '../progress/progress_confirmation_section_review_test.dart'
    show SyntheticStore;
import '../progress/progress_draft_submission_test.dart' show ProductGateway;
import '../progress/progress_sdk_fixtures.dart';
import '../workout/workout_workspace_controller_test.dart' as harness;

void main() {
  test(
    'W-11 W-12 • appending reps preserves the other exercise and existing sets',
    () {
      final original = harness.draft();
      final second = WorkoutExerciseDraft(
        entryId: 'bodyweight',
        exerciseId: 'pushup',
        displayName: 'Chống đẩy',
        basisId: 'bw',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.repsOnly,
        sets: const [],
      );
      final multi = original.withExercises([...original.exercises, second]);
      final before = multi.editFingerprint;
      var serial = 0;
      final editor = WorkoutDraftEditor(newId: () => 'added-${++serial}');
      WorkoutSessionDraft add(WorkoutSessionDraft d, int n) => appendWorkingSet(
        d,
        'bodyweight',
        parseSetSentence('Ghi working set $n reps', WorkoutLoadMode.repsOnly),
        editor,
      );
      final first = add(multi, 5);
      final next = add(first, 12);
      expect(multi.editFingerprint, before);
      expect(next.exercises.first.toJson(), original.exercises.single.toJson());
      final rows = next.exercises.last.sets;
      expect(rows.map((r) => r.id), ['added-1', 'added-2']);
      expect(rows.map((r) => r.repsText), ['5', '12']);
      for (final row in rows) {
        expect(row.loadText, isEmpty);
        expect(row.mode, WorkoutLoadMode.repsOnly);
        expect(row.kind, WorkoutSetKind.working);
        expect(row.performed, isTrue);
      }
    },
  );
  for (final foreign in [false, true]) {
    test(
      foreign
          ? 'W-14 • reject a session outside the bound owner'
          : 'W-13 • preserve the high load warning and discard without a write',
      () async {
        final rig = harness.Rig(), w = rig.workspace;
        addTearDown(w.dispose);
        await w.bindAuth(harness.auth('A'), harness.a);
        expect(await w.confirm(await rig.prepare()), isTrue);
        final before = w.state.editor.persisted!;
        final writes = rig.gateway.writes;
        final result = prepareWorkingSet(
          input: parseSetSentence(
            'Thêm hiệp chính 301 kg x 8 lần',
            WorkoutLoadMode.externalTotal,
          ),
          owner: foreign ? 'B' : 'A',
          entryId: 'entry',
          workspace: w,
          current: () => true,
          newId: () => 'extra',
        );
        if (foreign) {
          await expectLater(result, throwsStateError);
        } else {
          final ticket = await result;
          expect(ticket.warnings.any((w) => w.contains('300 kg')), isTrue);
          ticket.discard();
        }
        expect(rig.gateway.writes, writes);
        expect(w.state.editor.persisted!.version, before.version);
        expect(w.state.editor.pending, isNull);
        expect(w.state.editor.hasUnsavedChanges, isFalse);
      },
    );
  }
  test(
    'M-14 • a deleted day cannot become a new weight or a restore',
    () async {
      final gateway = ProductGateway();
      gateway.rows[sdkRow] = sdkTarget(version: 2)
        ..['deleted'] = true
        ..['weight_kg'] = null;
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
      final submission = ProgressDraftSubmission.forTesting(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(gateway: gateway, store: store),
        currentScope: () => scope,
        calendarFor: (s) async => gateway.calendar(s),
        commandKey: () => throw StateError('unexpected command'),
        clock: () => gateway.now,
      );
      addTearDown(() {
        submission.dispose();
        controller.dispose();
      });
      await controller.bind(scope);
      final input = parseWeightSentence('Ghi cân nặng 71 kg ngày 6/12/2026');
      expect(controller.state.snapshot!.metricOn(input.day)!.deleted, isTrue);
      expect(controller.state.canPrepare, isTrue);
      await expectLater(
        prepareWeight(
          input: input,
          owner: sdkOwner,
          controller: controller,
          submission: submission,
          current: () => true,
        ),
        throwsStateError,
      );
      expect(gateway.previews, 0);
      expect(gateway.executes, 0);
      expect(controller.state.preview, isNull);
      expect(store.row, isNull);
    },
  );
}
