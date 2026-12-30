import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/domain/workout.dart';

WorkoutSessionDraft draft({
  String kg = '80',
  String reps = '8',
  bool performed = true,
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
  String date = '2026-12-02',
}) => WorkoutSessionDraft(
  id: 'workout',
  date: WorkoutDate.parse(date),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: DateTime.utc(2026, 12, 2),
  exercises: [
    WorkoutExerciseDraft(
      entryId: 'entry',
      exerciseId: 'exercise',
      displayName: 'Đẩy ngực',
      basisId: 'barbell-total',
      side: WorkoutSide.bilateral,
      mode: mode,
      sets: [
        WorkoutSetInput(
          id: 'set',
          mode: mode,
          kind: WorkoutSetKind.working,
          performed: performed,
          loadText: kg,
          repsText: reps,
        ),
      ],
    ),
  ],
);

class TestStore implements WorkoutCommandStore {
  final values = <String, WorkoutPendingCommand>{};
  bool durable = true, failSave = false, failClear = false, failLoad = false;
  Completer<void>? saveBarrier;
  int saves = 0, clears = 0;
  @override
  bool get isDurable => durable;
  @override
  Future<WorkoutPendingCommand?> load(String ownerId) async {
    if (failLoad) throw StateError('store private details');
    return values[ownerId];
  }

  @override
  Future<void> save(WorkoutPendingCommand pending) async {
    saves++;
    await saveBarrier?.future;
    if (failSave) throw StateError('store private details');
    final old = values[pending.ownerId];
    if (old != null &&
        (old.command.key != pending.command.key ||
            old.command.canonicalJson != pending.command.canonicalJson)) {
      throw StateError('conflict');
    }
    values[pending.ownerId] = pending;
  }

  @override
  Future<void> clear(String ownerId, String key) async {
    clears++;
    if (failClear) throw StateError('cleanup details');
    if (values[ownerId]?.command.key == key) values.remove(ownerId);
  }
}

class TestGateway implements WorkoutSessionGateway {
  TestGateway(this.store);
  final TestStore store;
  final calls = <({WorkoutIdentity identity, WorkoutSaveCommand command})>[];
  final applied = <String, WorkoutSaveResult>{};
  Future<WorkoutSaveResult> Function(WorkoutIdentity, WorkoutSaveCommand)?
  saveHook;
  Future<WorkoutSavedSession> Function(WorkoutIdentity, String)? loadHook;
  WorkoutSavedSession saved(WorkoutSaveCommand command, String owner) =>
      WorkoutSavedSession(
        ownerId: owner,
        draft: command.draft,
        version: command.expectedVersion + 1,
        status: command.status,
      );
  WorkoutSaveResult apply(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) {
    final key = '${identity.ownerId}/${command.key}';
    final old = applied[key];
    final result = WorkoutSaveResult(
      commandKey: command.key,
      saved: old?.saved ?? saved(command, identity.ownerId),
      replayed: old != null,
    );
    applied[key] = result;
    return result;
  }

  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String id) =>
      loadHook?.call(identity, id) ??
      Future.value(
        WorkoutSavedSession(
          ownerId: identity.ownerId,
          draft: draft(),
          version: 1,
          status: WorkoutStatus.completed,
        ),
      );
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) {
    expect(
      store.values[identity.ownerId]?.command.key,
      command.key,
      reason: 'durable ack must precede network',
    );
    calls.add((identity: identity, command: command));
    return saveHook?.call(identity, command) ??
        Future.value(apply(identity, command));
  }
}

void main() {
  late TestStore store;
  late TestGateway gateway;
  late WorkoutSessionController controller;
  const a = WorkoutIdentity('A', 'session-a');
  const b = WorkoutIdentity('B', 'session-b');
  setUp(() {
    store = TestStore();
    gateway = TestGateway(store);
    var id = 0;
    controller = WorkoutSessionController.forTesting(
      gateway: gateway,
      store: store,
      newId: () => 'new-${++id}',
      todayForTimezone: (_) => WorkoutDate.parse('2026-12-02'),
      requestTimeout: const Duration(milliseconds: 300),
    );
  });
  tearDown(() => controller.dispose());
  Future<WorkoutSessionPreview> prepare({String kg = '80'}) async {
    await controller.activate(a);
    expect(controller.edit(draft(kg: kg)), isTrue);
    return controller.preview(target: WorkoutStatus.completed)!;
  }

  test(
    'zero writes until confirm, durable before network, exact receipt and no unsaved edits',
    () async {
      final preview = await prepare();
      expect(gateway.calls, isEmpty);
      expect(store.saves, 0);
      expect(preview.validation.summary!.externalVolumeDecimal, '640.00');
      expect(await controller.confirm(preview), isTrue);
      expect(gateway.calls.length, 1);
      expect(store.values, isEmpty);
      expect(controller.state.phase, WorkoutSessionPhase.saved);
      expect(controller.state.hasUnsavedChanges, isFalse);
      expect(await controller.confirm(preview), isFalse);
    },
  );
  test(
    'editing expires preview including old warning acknowledgement',
    () async {
      final old = await prepare(kg: '300.01');
      expect(old.validation.warnings.single.code, 'load_high');
      controller.edit(draft(kg: '301'));
      expect(await controller.confirm(old), isFalse);
      expect(gateway.calls, isEmpty);
      final next = controller.preview(target: WorkoutStatus.completed)!;
      expect(next.command.key, isNot(old.command.key));
      expect(await controller.confirm(next), isTrue);
    },
  );
  test('hard validation cannot produce a preview or write', () async {
    await controller.activate(a);
    controller.edit(draft(kg: '1000.01', reps: '8.5'));
    expect(controller.preview(target: WorkoutStatus.completed), isNull);
    expect(controller.state.validation!.errors.length, 2);
    expect(gateway.calls, isEmpty);
  });
  test('draft accepts incomplete but not malformed present fields', () async {
    await controller.activate(a);
    controller.edit(draft(kg: '', reps: ''));
    expect(controller.preview(target: WorkoutStatus.completed), isNull);
    final preview = controller.preview(target: WorkoutStatus.draft)!;
    expect(preview.command.payloadJson, contains('"load":null'));
    expect(await controller.confirm(preview), isTrue);
    controller.edit(draft(kg: '12.345', reps: ''));
    expect(controller.preview(target: WorkoutStatus.draft), isNull);
  });
  test(
    'bodyweight null load and raw comma normalize only in command',
    () async {
      await controller.activate(a);
      controller.edit(draft(kg: '12,35', reps: '3'));
      final p = controller.preview(target: WorkoutStatus.completed)!;
      expect(p.command.payloadJson, contains('"load":"12.35"'));
      expect(
        controller.state.draft!.exercises.single.sets.single.loadText,
        '12,35',
      );
      controller.edit(
        draft(kg: '', reps: '12', mode: WorkoutLoadMode.repsOnly),
      );
      expect(
        controller
            .preview(target: WorkoutStatus.completed)!
            .validation
            .summary!
            .externalVolumeDecimal,
        isNull,
      );
    },
  );
  test('double confirm and edits blocked during send', () async {
    final response = Completer<WorkoutSaveResult>();
    gateway.saveHook = (_, _) => response.future;
    final preview = await prepare();
    final first = controller.confirm(preview);
    expect(controller.edit(draft(kg: '1')), isFalse);
    expect(await controller.confirm(preview), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(gateway.calls.length, 1);
    response.complete(gateway.apply(a, preview.command));
    expect(await first, isTrue);
  });
  test(
    'queue failure sends nothing; edits/discard blocked; explicit retry same command',
    () async {
      store.failSave = true;
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.queueFailed);
      expect(gateway.calls, isEmpty);
      expect(controller.discardChanges(), isFalse);
      store.failSave = false;
      expect(await controller.retryPending(), isTrue);
      expect(gateway.calls.single.command.key, p.command.key);
    },
  );
  test(
    'applied then lost response replays same command, exactly one resource',
    () async {
      var first = true;
      gateway.saveHook = (identity, command) async {
        final result = gateway.apply(identity, command);
        if (first) {
          first = false;
          throw StateError('lost response');
        }
        return result;
      };
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      expect(controller.edit(draft(kg: '1')), isFalse);
      expect(store.values.length, 1);
      expect(await controller.retryPending(), isTrue);
      expect(gateway.applied.length, 1);
      expect(gateway.calls.length, 2);
      expect(
        identical(gateway.calls[0].command, gateway.calls[1].command),
        isTrue,
      );
      expect(controller.state.result!.replayed, isTrue);
    },
  );
  test(
    'timeout retains command, ignores late completion, never autosends',
    () async {
      final response = Completer<WorkoutSaveResult>();
      gateway.saveHook = (_, _) => response.future;
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      response.complete(gateway.apply(a, p.command));
      await Future<void>.delayed(Duration.zero);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      expect(gateway.calls.length, 1);
    },
  );
  test('new controller restores pending without sending', () async {
    gateway.saveHook = (_, _) async => throw StateError('unknown');
    final p = await prepare();
    await controller.confirm(p);
    final next = WorkoutSessionController.forTesting(
      gateway: gateway,
      store: store,
      newId: () => 'another',
      todayForTimezone: (_) => WorkoutDate.parse('2026-12-02'),
    );
    addTearDown(next.dispose);
    await next.activate(a);
    expect(next.state.phase, WorkoutSessionPhase.ambiguous);
    expect(gateway.calls.length, 1);
    expect(next.state.pending!.command.key, p.command.key);
  });
  test(
    'cleanup failure retries only cleanup, never repeats acknowledged network mutation',
    () async {
      store.failClear = true;
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.cleanupFailed);
      expect(controller.edit(draft()), isFalse);
      store.failClear = false;
      expect(await controller.retryPending(), isTrue);
      expect(gateway.calls.length, 1);
    },
  );
  test(
    'stale rejection requires reload; failed reload does not unlock stale save',
    () async {
      gateway.saveHook = (_, _) async =>
          throw const WorkoutSaveRejected(stale: true);
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.conflict);
      expect(store.values, isEmpty);
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
      gateway.loadHook = (_, _) async => throw StateError('load failed');
      expect(await controller.open('workout', discardUnsaved: true), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.conflict);
    },
  );
  test(
    'explicit non-applied rejection clears pending and retains edit buffer',
    () async {
      gateway.saveHook = (_, _) async => throw const WorkoutSaveRejected();
      final p = await prepare();
      expect(await controller.confirm(p), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.failed);
      expect(store.values, isEmpty);
      expect(
        controller.state.draft!.exercises.single.sets.single.loadText,
        '80',
      );
      expect(controller.state.message, isNot(contains('private')));
    },
  );
  test(
    'wrong receipt owner/key/version/payload cannot mark saved or clear pending',
    () async {
      for (final bad in ['owner', 'key', 'version', 'payload']) {
        gateway.saveHook = (identity, command) async => WorkoutSaveResult(
          commandKey: bad == 'key' ? 'wrong' : command.key,
          replayed: false,
          saved: WorkoutSavedSession(
            ownerId: bad == 'owner' ? 'B' : identity.ownerId,
            version: bad == 'version' ? 999 : command.expectedVersion + 1,
            status: command.status,
            draft: bad == 'payload' ? draft(kg: '1') : command.draft,
          ),
        );
        // Resolve previous ambiguous synthetic command by a valid explicit replay.
        if (controller.state.pending != null) {
          gateway.saveHook = (i, c) async => gateway.apply(i, c);
          await controller.retryPending();
          gateway.saveHook = (identity, command) async => WorkoutSaveResult(
            commandKey: bad == 'key' ? 'wrong' : command.key,
            replayed: false,
            saved: WorkoutSavedSession(
              ownerId: bad == 'owner' ? 'B' : identity.ownerId,
              version: bad == 'version' ? 999 : command.expectedVersion + 1,
              status: command.status,
              draft: bad == 'payload' ? draft(kg: '1') : command.draft,
            ),
          );
        }
        await controller.activate(a);
        controller.edit(draft());
        final p = controller.preview(target: WorkoutStatus.completed)!;
        expect(await controller.confirm(p), isFalse);
        expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
        expect(store.values['A']!.command.key, p.command.key);
      }
    },
  );
  test(
    'A-B-A drops late read response and hides all previous account state',
    () async {
      final response = Completer<WorkoutSavedSession>();
      gateway.loadHook = (_, _) => response.future;
      await controller.activate(a);
      final loading = controller.open('workout');
      await controller.activate(b);
      expect(controller.state.draft, isNull);
      await controller.activate(const WorkoutIdentity('A', 'new-session'));
      response.complete(
        WorkoutSavedSession(
          ownerId: 'A',
          draft: draft(),
          version: 1,
          status: WorkoutStatus.completed,
        ),
      );
      expect(await loading, isFalse);
      expect(controller.state.draft, isNull);
    },
  );
  test(
    'account change during durable write serializes restore and never sends as another owner',
    () async {
      store.saveBarrier = Completer<void>();
      final p = await prepare();
      final sending = controller.confirm(p);
      await Future<void>.delayed(Duration.zero);
      final bActivation = controller.activate(b);
      final aActivation = controller.activate(
        const WorkoutIdentity('A', 'again'),
      );
      expect(controller.state.draft, isNull);
      store.saveBarrier!.complete();
      await bActivation;
      await aActivation;
      await sending;
      expect(gateway.calls, isEmpty);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      expect(controller.state.pending!.ownerId, 'A');
    },
  );
  test(
    'account change during network leaves original pending for explicit reconciliation',
    () async {
      final response = Completer<WorkoutSaveResult>();
      gateway.saveHook = (_, _) => response.future;
      final p = await prepare();
      final sending = controller.confirm(p);
      await Future<void>.delayed(Duration.zero);
      await controller.activate(b);
      response.complete(gateway.apply(a, p.command));
      expect(await sending, isFalse);
      expect(controller.state.draft, isNull);
      expect(store.values.containsKey('A'), isTrue);
      expect(gateway.calls.single.identity.sessionKey, 'session-a');
      await controller.activate(const WorkoutIdentity('A', 'again'));
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
    },
  );
  test(
    'completed session edits require explicit demotion; discard restores persisted status',
    () async {
      await controller.activate(a);
      expect(await controller.open('workout'), isTrue);
      controller.edit(draft(kg: '81'));
      expect(controller.state.hasUnsavedChanges, isTrue);
      expect(controller.preview(target: WorkoutStatus.draft), isNull);
      expect(controller.state.persisted!.status, WorkoutStatus.completed);
      expect(
        controller.preview(target: WorkoutStatus.draft, confirmDemotion: true),
        isNotNull,
      );
      expect(controller.discardChanges(), isTrue);
      expect(controller.state.hasUnsavedChanges, isFalse);
      expect(
        controller.state.draft!.exercises.single.sets.single.loadText,
        '80',
      );
    },
  );
  test(
    'duplicate creates one ID, edits expire preview; open guards unsaved data',
    () async {
      final p = await prepare();
      expect(controller.duplicateSet('entry', 'set'), isTrue);
      final rows = controller.state.draft!.exercises.single.sets;
      expect(rows.length, 2);
      expect(rows[1].id, isNot(rows[0].id));
      expect(await controller.confirm(p), isFalse);
      expect(await controller.open('workout'), isFalse);
      expect(
        controller.replaceSet(
          'entry',
          WorkoutSetInput(
            id: rows[1].id,
            mode: WorkoutLoadMode.externalTotal,
            kind: WorkoutSetKind.warmup,
            performed: false,
            loadText: '20',
            repsText: '10',
          ),
        ),
        isTrue,
      );
      expect(
        controller.state.draft!.exercises.single.sets[1].performed,
        isFalse,
      );
    },
  );
  test(
    'invalid draft identities, duplicate sets, mode mismatch, caps fail without throwing from preview',
    () async {
      await controller.activate(a);
      final d = draft();
      final e = d.exercises.single;
      controller.edit(d.withExercises([e, e]));
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
      controller.edit(
        d.withExercises([
          e.withSets([
            e.sets.single,
            const WorkoutSetInput(
              id: 'another',
              mode: WorkoutLoadMode.repsOnly,
              kind: WorkoutSetKind.working,
              performed: true,
              repsText: '12',
            ),
          ]),
        ]),
      );
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
      controller.edit(
        d.withExercises([
          e.withSets(
            List.generate(
              101,
              (i) => WorkoutSetInput(
                id: 's$i',
                mode: e.mode,
                kind: WorkoutSetKind.working,
                performed: true,
                loadText: '1',
                repsText: '1',
              ),
            ),
          ),
        ]),
      );
      expect(controller.preview(target: WorkoutStatus.draft), isNull);
      expect(gateway.calls, isEmpty);
    },
  );
  test(
    'historical unchanged date editable; move/future outside window rejected',
    () async {
      gateway.loadHook = (_, _) async => WorkoutSavedSession(
        ownerId: 'A',
        draft: draft(date: '2020-01-01'),
        version: 1,
        status: WorkoutStatus.completed,
      );
      await controller.activate(a);
      await controller.open('workout');
      expect(controller.preview(target: WorkoutStatus.completed), isNotNull);
      controller.edit(draft(date: '2020-01-02'));
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
      controller.edit(draft(date: '2026-12-03'));
      expect(controller.preview(target: WorkoutStatus.completed), isNull);
    },
  );
  test(
    'missing real durable store fails closed; restore failure never enables writes',
    () async {
      store.durable = false;
      await controller.activate(a);
      expect(controller.state.phase, WorkoutSessionPhase.unavailable);
      expect(controller.edit(draft()), isFalse);
      store.durable = true;
      store.failLoad = true;
      await controller.activate(a);
      expect(controller.state.phase, WorkoutSessionPhase.unavailable);
      await controller.activate(null);
      expect(controller.state.phase, WorkoutSessionPhase.locked);
    },
  );
  test(
    'idempotency envelope includes target status and expected version',
    () async {
      final preview = await prepare();
      final original = WorkoutPendingCommand('A', preview.command);
      await store.save(original);
      for (final variant in [
        WorkoutSaveCommand.restore(
          key: preview.command.key,
          draft: draft(),
          expectedVersion: 0,
          status: WorkoutStatus.draft,
          contractVersion: workoutContractVersion,
        ),
        WorkoutSaveCommand.restore(
          key: preview.command.key,
          draft: draft(),
          expectedVersion: 1,
          status: WorkoutStatus.completed,
          contractVersion: workoutContractVersion,
        ),
      ]) {
        expect(variant.payloadJson, preview.command.payloadJson);
        expect(variant.canonicalJson, isNot(preview.command.canonicalJson));
        await expectLater(
          store.save(WorkoutPendingCommand('A', variant)),
          throwsStateError,
        );
        expect(store.values['A']!.command, same(preview.command));
      }
      expect(gateway.calls, isEmpty);
    },
  );

  test(
    'pending restoration rejects unsupported contracts and malformed payloads',
    () {
      expect(
        () => WorkoutSaveCommand.restore(
          key: 'key',
          draft: draft(),
          expectedVersion: 0,
          status: WorkoutStatus.completed,
          contractVersion: 'future-version',
        ),
        throwsFormatException,
      );
      expect(
        () => WorkoutSaveCommand.restore(
          key: 'key',
          draft: draft(kg: '12.345'),
          expectedVersion: 0,
          status: WorkoutStatus.completed,
          contractVersion: workoutContractVersion,
        ),
        throwsFormatException,
      );
    },
  );
}
