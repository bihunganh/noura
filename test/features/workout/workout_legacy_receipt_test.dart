import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'workout_server_preview_test.dart' as protocol;

class _Lookup extends protocol.ConfirmedGateway
    implements WorkoutReceiptGateway {
  _Lookup() : super(() => DateTime.utc(2026, 12, 2));
  WorkoutSaveResult? result;
  bool fail = false;
  int reads = 0;
  Completer<void>? gate;
  @override
  Future<WorkoutSaveResult?> lookupAppliedReceipt(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async {
    reads++;
    await gate?.future;
    if (fail) throw StateError('PRIVATE');
    return result;
  }
}

void main() {
  for (final scenario in [
    'absent',
    'applied',
    'mismatch',
    'network',
    'auth switch',
    'double click',
  ]) {
    test('legacy read-only reconciliation: $scenario', () async {
      final d = protocol.versionedDraft(kg: '80'),
          e = protocol.versionedDraft(kg: '80').exercises.single;
      final draft = WorkoutSessionDraft(
        id: d.id,
        date: d.date,
        timezoneIana: d.timezoneIana,
        createdAt: d.createdAt,
        exercises: [
          WorkoutExerciseDraft(
            entryId: e.entryId,
            exerciseId: e.exerciseId,
            displayName: e.displayName,
            basisId: e.basisId,
            side: e.side,
            mode: e.mode,
            sets: e.sets,
          ),
        ],
      );
      final cmd = WorkoutSaveCommand.restore(
        key: 'legacy',
        draft: draft,
        expectedVersion: 0,
        status: WorkoutStatus.completed,
        contractVersion: workoutContractVersion,
      );
      final store = protocol.CodecStore();
      await store.save(WorkoutPendingCommand('A', cmd));
      final before = store.rows['A'];
      final gateway = _Lookup();
      if (scenario != 'absent') {
        gateway.result = WorkoutSaveResult(
          commandKey: cmd.key,
          replayed: true,
          saved: WorkoutSavedSession(
            ownerId: scenario == 'mismatch' ? 'B' : 'A',
            draft: draft,
            version: 1,
            status: WorkoutStatus.completed,
          ),
        );
      }
      gateway.fail = scenario == 'network';
      if (scenario == 'auth switch' || scenario == 'double click') {
        gateway.gate = Completer<void>();
      }
      final controller = WorkoutSessionController(
        gateway: gateway,
        store: store,
        newId: () => throw StateError('Must not allocate a new key'),
        todayForTimezone: (_) => d.date,
      );
      addTearDown(controller.dispose);
      await controller.activate(const WorkoutIdentity('A', 'session-A'));
      expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
      final pending = controller.reconcileLegacyPending();
      if (scenario == 'auth switch') {
        await controller.activate(const WorkoutIdentity('B', 'session-B'));
      }
      if (scenario == 'double click') {
        expect(await controller.reconcileLegacyPending(), isFalse);
      }
      gateway.gate?.complete();
      expect(
        await pending,
        scenario == 'applied' || scenario == 'double click',
      );
      expect(gateway.reads, 1);
      expect(gateway.previews, 0);
      expect(gateway.writes, 0);
      expect(gateway.legacyWrites, 0);
      if (scenario == 'applied' || scenario == 'double click') {
        expect(store.rows.containsKey('A'), isFalse);
        expect(controller.state.phase, WorkoutSessionPhase.saved);
      } else {
        expect(store.rows['A'], before);
        if (scenario == 'auth switch') {
          expect(controller.state.draft, isNull);
        } else {
          expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
        }
      }
    });
  }
}
