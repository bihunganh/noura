import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/action_coordinator.dart';
import 'package:noura/features/assistant/application/module_actions.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/application/workout_draft_editor.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/progress/domain/progress.dart';

void main() {
  for (final input in <AssistantAction>[
    FoodInput(
      query: 'cơm',
      quantity: '150',
      day: '2026-12-12',
      today: DateTime(2026, 12, 12),
      meal: 2,
    ),
    WorkingSetInput(
      repetitions: '8',
      mode: WorkoutLoadMode.externalTotal,
      load: WorkoutLoad.parse('80'),
    ),
    WeightInput(ProgressDate.parse('2026-12-12'), '70.50'),
  ]) {
    for (final scenario in [
      'confirm',
      'edit',
      'cancel',
      'stale',
      'denied',
      'timeout',
      'duplicate',
      'new session',
      'warnings',
    ]) {
      test('Local coordinator ${input.runtimeType} · $scenario', () async {
        var live = true, valid = true, count = 0;
        final coordinator = ActionCoordinator(() => live, (v) async {
          if (scenario == 'denied') throw StateError('Denied');
          return PreparedAction(
            input: v,
            summary: 'test',
            warnings: ['warning'],
            valid: () => valid,
            submit: () async {
              count++;
              if (scenario == 'timeout') throw StateError('unknown');
              return true;
            },
            discard: () {},
          );
        });
        await coordinator.review(input);
        expect(count, 0);
        if (scenario == 'denied') {
          expect(coordinator.stage, ActionStage.rejected);
          return;
        }
        final p = coordinator.preview!;
        if (scenario == 'cancel') coordinator.cancel();
        if (scenario == 'stale') valid = false;
        if (scenario == 'new session') live = false;
        if (scenario == 'edit') {
          await coordinator.review(input);
          await coordinator.confirm(p, warningsAccepted: true);
          expect(count, 0);
          await coordinator.confirm(
            coordinator.preview!,
            warningsAccepted: true,
          );
        }
        await Future.wait([
          for (var n = 0; n < (scenario == 'duplicate' ? 2 : 1); n++)
            coordinator.confirm(p, warningsAccepted: scenario != 'warnings'),
        ]);
        expect(
          count,
          {'confirm', 'edit', 'timeout', 'duplicate'}.contains(scenario)
              ? 1
              : 0,
        );
        if (scenario == 'timeout') {
          expect(coordinator.stage, ActionStage.unknown);
          expect(coordinator.editable, isFalse);
        }
      });
    }
  }
  test('M2 appends one performed working set to selected entry only', () {
    final editor = WorkoutDraftEditor(newId: () => 'new');
    WorkoutExerciseDraft exercise(String id) => WorkoutExerciseDraft(
      entryId: id,
      exerciseId: id,
      displayName: id,
      basisId: 'base',
      side: WorkoutSide.bilateral,
      mode: WorkoutLoadMode.externalTotal,
      sets: [],
    );
    final d = WorkoutSessionDraft(
      id: 's',
      date: WorkoutDate.parse('2026-12-12'),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      createdAt: DateTime.utc(2026),
      exercises: [exercise('a'), exercise('b')],
    );
    final v = WorkingSetInput(
      repetitions: '8',
      mode: WorkoutLoadMode.externalTotal,
      load: WorkoutLoad.parse('80'),
    );
    final next = appendWorkingSet(d, 'a', v, editor);
    expect(d.exercises.first.sets, isEmpty);
    expect(next.exercises.last, d.exercises.last);
    final set = next.exercises.first.sets.single;
    expect(set.kind, WorkoutSetKind.working);
    expect(set.performed, isTrue);
    expect(set.loadText, '80.00');
    expect(set.repsText, '8');
  });
}
