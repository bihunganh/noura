import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/data/sqlite_workout_command_store.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'workout_domain_test.dart' as fixtures;
import 'workout_server_preview_test.dart' as protocol;

const a = WorkoutIdentity('A', 'auth-a');
const b = WorkoutIdentity('B', 'auth-b');
AuthSessionState auth(
  String owner, {
  AuthStatus status = AuthStatus.signedInComplete,
}) => AuthSessionState(status: status, userId: owner);
WorkoutSessionDraft draft({String id = 'session'}) {
  final d = protocol.versionedDraft(kg: '80');
  return WorkoutSessionDraft(
    id: id,
    date: d.date,
    timezoneIana: d.timezoneIana,
    createdAt: d.createdAt,
    exercises: d.exercises,
  );
}

class Store extends protocol.CodecStore {
  bool failClear = false, failRead = false, failSave = false;
  @override
  Future<void> save(WorkoutPendingCommand pending) async {
    if (failSave) throw StateError('synthetic queue failure');
    return super.save(pending);
  }

  @override
  Future<void> clear(String owner, String key) async {
    if (failClear) throw StateError('synthetic cleanup failure');
    return super.clear(owner, key);
  }

  @override
  Future<WorkoutPendingCommand?> load(String owner) async {
    if (failRead) throw StateError('synthetic read failure');
    return super.load(owner);
  }
}

class Reader implements WorkoutHistoryGateway {
  int calls = 0;
  bool fail = false;
  final rows = <WorkoutSession>[];
  final wait = <String, Completer<void>>{};
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) async {
    calls++;
    final gate = wait.remove(identity.ownerId);
    final sessions = rows
        .where((s) => s.ownerId == identity.ownerId && scope.contains(s))
        .toList();
    if (gate != null) await gate.future;
    if (fail) throw StateError('synthetic history failure');
    return WorkoutHistoryPage(
      ownerId: identity.ownerId,
      scopeKey: scope.canonicalKey,
      snapshotId: 'fixture-snapshot',
      requestCursor: cursor,
      nextCursor: null,
      totalSessions: sessions.length,
      sessions: sessions,
    );
  }
}

class StaleGateway extends protocol.ConfirmedGateway {
  StaleGateway() : super(() => DateTime.utc(2026, 12, 3));
  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async => throw const WorkoutSaveRejected(stale: true);
}

class DelayedGateway extends protocol.ConfirmedGateway {
  DelayedGateway() : super(() => DateTime.utc(2026, 12, 3));
  final gate = Completer<void>();
  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async {
    await gate.future;
    return super.saveConfirmed(identity, command, confirmation);
  }
}

class Rig {
  Rig({
    WorkoutCommandStore? store,
    protocol.ConfirmedGateway? gateway,
    Reader? reader,
    bool recentOnly = false,
  }) {
    this.store = store ?? Store();
    this.gateway =
        gateway ?? protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3));
    this.reader = reader ?? Reader();
    editor = WorkoutSessionController(
      gateway: this.gateway,
      store: this.store,
      newId: () => 'command-${++ids}',
      todayForTimezone: (_) => WorkoutDate.parse('2026-12-03'),
      clock: () => DateTime.utc(2026, 12, 3),
    );
    workspace = WorkoutWorkspaceController(
      editor: editor,
      history: WorkoutHistoryController(gateway: this.reader),
      recentOnly: recentOnly,
    );
  }
  late final WorkoutCommandStore store;
  late final protocol.ConfirmedGateway gateway;
  late final Reader reader;
  late final WorkoutSessionController editor;
  late final WorkoutWorkspaceController workspace;
  int ids = 0;
  Future<WorkoutSessionPreview> prepare() async {
    await workspace.begin(draft());
    return (await workspace.prepareSave(target: WorkoutStatus.completed))!;
  }
}

void main() {
  test(
    'profile/auth gate requires matching session binding and never trusts user ID alone',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      for (final status in AuthStatus.values.where(
        (s) => s != AuthStatus.signedInComplete,
      )) {
        await r.workspace.bindAuth(auth('A', status: status), a);
        expect(r.workspace.state.phase, WorkoutWorkspacePhase.locked);
      }
      await r.workspace.bindAuth(auth('A'), null);
      await r.workspace.bindAuth(auth('B'), a);
      expect(r.reader.calls, 0);
      expect(r.workspace.state.editor.draft, isNull);
      await r.workspace.bindAuth(auth('A'), a);
      expect(r.workspace.state.phase, WorkoutWorkspacePhase.ready);
      expect(r.reader.calls, 1);
    },
  );

  test(
    'same binding notification preserves unsaved edits; new same-owner binding clears them',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      await r.workspace.begin(draft());
      await r.workspace.bindAuth(auth('A'), a);
      expect(r.workspace.state.editor.draft, isNotNull);
      expect(r.workspace.state.requiresDiscardConfirmation, isTrue);
      await r.workspace.bindAuth(
        auth('A'),
        const WorkoutIdentity('A', 'refreshed-session'),
      );
      expect(r.workspace.state.editor.draft, isNull);
    },
  );

  test(
    'new session and navigation require explicit discard and cancel preview',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      expect(await r.workspace.showHistory(), isFalse);
      expect(await r.workspace.begin(draft(id: 'other')), isFalse);
      expect(await r.workspace.showHistory(discardUnsaved: true), isTrue);
      expect(await r.workspace.confirm(preview), isFalse);
      expect(r.gateway.writes, 0);
      expect(await r.workspace.begin(draft(id: 'other')), isTrue);
      expect(r.workspace.state.editor.draft!.id, 'other');
    },
  );

  test(
    'prepare performs no write; explicit confirmation saves then refreshes history exactly once',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      expect(preview.confirmation, isNotNull);
      expect(r.gateway.writes, 0);
      final before = r.reader.calls;
      final first = r.workspace.confirm(preview);
      expect(r.workspace.state.canNavigate, isFalse);
      expect(r.workspace.state.history.sessions, isEmpty);
      expect(await r.workspace.confirm(preview), isFalse);
      expect(await first, isTrue);
      expect(r.gateway.writes, 1);
      expect(r.gateway.legacyWrites, 0);
      expect(r.reader.calls, before + 1);
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.saved);
      expect(await r.store.load('A'), isNull);
      expect(await r.workspace.begin(draft(id: 'new-after-save')), isTrue);
    },
  );

  test(
    'unknown save locks history/new/open/filter and retry replays original command',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      r.gateway.loseResponse = true;
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      expect(await r.workspace.confirm(preview), isFalse);
      final pending = r.workspace.state.editor.pending!;
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.ambiguous);
      expect(r.workspace.state.tab, WorkoutWorkspaceTab.editor);
      expect(await r.workspace.showHistory(discardUnsaved: true), isFalse);
      expect(
        await r.workspace.begin(draft(id: 'other'), discardUnsaved: true),
        isFalse,
      );
      expect(
        await r.workspace.openSession('session', discardUnsaved: true),
        isFalse,
      );
      final count = r.reader.calls;
      await r.workspace.refreshHistory(
        scope: WorkoutHistoryScope(exerciseId: 'bench'),
      );
      expect(r.reader.calls, count);
      expect(await r.workspace.retryPending(), isTrue);
      expect(r.workspace.state.editor.result!.commandKey, pending.command.key);
      expect(r.workspace.state.editor.result!.replayed, isTrue);
      expect(r.gateway.receipts.length, 1);
      expect(r.reader.calls, count + 1);
    },
  );

  test(
    'cleanup failure blocks history; retry only clears queue without resubmission',
    () async {
      final store = Store()..failClear = true;
      final r = Rig(store: store);
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      final count = r.reader.calls;
      expect(await r.workspace.confirm(preview), isFalse);
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.cleanupFailed);
      expect(r.reader.calls, count);
      expect(await r.workspace.showHistory(discardUnsaved: true), isFalse);
      store.failClear = false;
      expect(await r.workspace.retryPending(), isTrue);
      expect(r.gateway.writes, 1);
      expect(r.reader.calls, count + 1);
    },
  );

  test(
    'restored pending never auto-retries and old no-confirmation rows stay blocked',
    () async {
      final store = Store();
      final r = Rig(store: store);
      await r.workspace.bindAuth(auth('A'), a);
      r.gateway.loseResponse = true;
      await r.workspace.confirm(await r.prepare());
      final bytes = store.rows['A'];
      r.workspace.dispose();
      final restored = Rig(store: store, gateway: r.gateway);
      addTearDown(restored.workspace.dispose);
      await restored.workspace.bindAuth(
        auth('A'),
        const WorkoutIdentity('A', 'restart'),
      );
      expect(
        restored.workspace.state.editor.phase,
        WorkoutSessionPhase.ambiguous,
      );
      expect(restored.reader.calls, 0);
      expect(r.gateway.writes, 1);
      expect(store.rows['A'], bytes);
      expect(await restored.workspace.retryPending(), isTrue);
      final command = WorkoutSaveCommand.restore(
        key: 'legacy',
        draft: fixturesDraft(),
        expectedVersion: 0,
        status: WorkoutStatus.completed,
        contractVersion: workoutContractVersion,
      );
      await store.save(WorkoutPendingCommand('B', command));
      await restored.workspace.bindAuth(auth('B'), b);
      expect(
        restored.workspace.state.editor.phase,
        WorkoutSessionPhase.legacyPending,
      );
      expect(await restored.workspace.retryPending(), isFalse);
      expect(await store.load('B'), isNotNull);
    },
  );

  test(
    'auth switch masks all old rows immediately and A-B-A drops outstanding read',
    () async {
      final reader = Reader()
        ..rows.addAll([
          fixtures.session([
            fixtures.exercise('e', [fixtures.row('s', '80', 8)]),
          ], owner: 'A'),
        ]);
      final gate = Completer<void>();
      reader.wait['A'] = gate;
      final r = Rig(reader: reader);
      addTearDown(r.workspace.dispose);
      final old = r.workspace.bindAuth(auth('A'), a);
      await Future<void>.delayed(Duration.zero);
      final next = r.workspace.bindAuth(auth('B'), b);
      expect(r.workspace.state.history.sessions, isEmpty);
      expect(r.workspace.state.editor.draft, isNull);
      await next;
      await r.workspace.bindAuth(
        auth('A'),
        const WorkoutIdentity('A', 'new-a'),
      );
      expect(r.workspace.state.history.sessions.single.ownerId, 'A');
      gate.complete();
      await old;
      expect(r.workspace.state.history.sessions.single.ownerId, 'A');
      final out = r.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );
      expect(r.workspace.state.phase, WorkoutWorkspacePhase.locked);
      expect(r.workspace.state.history.sessions, isEmpty);
      await out;
    },
  );

  test(
    'queue read failure has explicit recovery without inventing an empty queue',
    () async {
      final store = Store()..failRead = true;
      final r = Rig(store: store);
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      expect(r.workspace.state.phase, WorkoutWorkspacePhase.unavailable);
      expect(r.reader.calls, 0);
      expect(await r.workspace.begin(draft()), isFalse);
      store.failRead = false;
      await r.workspace.retryRestore();
      expect(r.workspace.state.phase, WorkoutWorkspacePhase.ready);
      expect(r.reader.calls, 1);
    },
  );

  test(
    'history refresh failure cannot turn a confirmed save into an ambiguous mutation',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      r.reader.fail = true;
      expect(await r.workspace.confirm(preview), isTrue);
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.saved);
      expect(r.workspace.state.history.phase, WorkoutHistoryPhase.failed);
      expect(await r.store.load('A'), isNull);
    },
  );

  test(
    'host rejects local-only testing controller before it can enable a legacy write path',
    () {
      final editor = WorkoutSessionController.forTesting(
        gateway: protocol.ConfirmedGateway(() => DateTime.utc(2026, 12, 3)),
        store: Store(),
        newId: () => 'key',
        todayForTimezone: (_) => WorkoutDate.parse('2026-12-03'),
      );
      final history = WorkoutHistoryController(gateway: Reader());
      expect(
        () => WorkoutWorkspaceController(editor: editor, history: history),
        throwsArgumentError,
      );
      editor.dispose();
      history.dispose();
    },
  );

  test(
    'queue failure makes zero network writes and history stays locked until explicit retry',
    () async {
      final store = Store()..failSave = true;
      final r = Rig(store: store);
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final count = r.reader.calls;
      expect(await r.workspace.confirm(await r.prepare()), isFalse);
      expect(r.gateway.writes, 0);
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.queueFailed);
      expect(r.workspace.state.history.summary, isNull);
      expect(await r.workspace.showHistory(discardUnsaved: true), isFalse);
      store.failSave = false;
      expect(await r.workspace.retryPending(), isTrue);
      expect(r.gateway.writes, 1);
      expect(r.reader.calls, count + 1);
    },
  );

  test(
    'new pending discovered on begin is retained instead of overwritten',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final preview = await r.prepare();
      await r.store.save(
        WorkoutPendingCommand(
          'A',
          preview.command,
          confirmation: preview.confirmation,
        ),
      );
      expect(
        await r.workspace.begin(draft(id: 'different'), discardUnsaved: true),
        isFalse,
      );
      expect(
        r.workspace.state.editor.pending!.command.key,
        preview.command.key,
      );
      expect(r.workspace.state.tab, WorkoutWorkspaceTab.editor);
      expect(r.gateway.writes, 0);
    },
  );

  test(
    'conflict permits only explicit reload of the current session',
    () async {
      final r = Rig(gateway: StaleGateway());
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      expect(await r.workspace.confirm(await r.prepare()), isFalse);
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.conflict);
      expect(
        await r.workspace.begin(draft(id: 'new'), discardUnsaved: true),
        isFalse,
      );
      expect(
        await r.workspace.openSession('different', discardUnsaved: true),
        isFalse,
      );
      expect(await r.workspace.openSession('session'), isFalse);
      expect(
        await r.workspace.openSession('session', discardUnsaved: true),
        isTrue,
      );
      expect(r.workspace.state.editor.persisted!.version, 1);
    },
  );

  test(
    'dispose masks data and ignores outstanding reads without closing caller store',
    () async {
      final reader = Reader();
      final gate = Completer<void>();
      reader.wait['A'] = gate;
      final r = Rig(reader: reader);
      var notifications = 0;
      r.workspace.addListener(() => notifications++);
      final bind = r.workspace.bindAuth(auth('A'), a);
      await Future<void>.delayed(Duration.zero);
      r.workspace.dispose();
      final before = notifications;
      gate.complete();
      await bind;
      expect(notifications, before);
      expect(r.workspace.state.phase, WorkoutWorkspacePhase.locked);
      expect(await r.store.load('A'), isNull);
    },
  );

  test(
    'auth change during save retains A pending and never publishes A receipt to B',
    () async {
      final gateway = DelayedGateway();
      final r = Rig(gateway: gateway);
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      final save = r.workspace.confirm(await r.prepare());
      await Future<void>.delayed(Duration.zero);
      expect(await r.store.load('A'), isNotNull);
      await r.workspace.bindAuth(auth('B'), b);
      final count = r.reader.calls;
      gateway.gate.complete();
      expect(await save, isFalse);
      expect(r.workspace.state.editor.result, isNull);
      expect(r.reader.calls, count);
      expect(await r.store.load('A'), isNotNull);
      await r.workspace.bindAuth(
        auth('A'),
        const WorkoutIdentity('A', 'next-a'),
      );
      expect(r.workspace.state.editor.phase, WorkoutSessionPhase.ambiguous);
      expect(await r.workspace.retryPending(), isTrue);
      expect(r.workspace.state.editor.result!.replayed, isTrue);
      expect(gateway.receipts.length, 1);
    },
  );

  test(
    'navigation awaiting an old history read cannot report success for a new owner',
    () async {
      final r = Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(auth('A'), a);
      await r.workspace.openSession('session');
      final gate = Completer<void>();
      r.reader.wait['A'] = gate;
      final show = r.workspace.showHistory();
      await Future<void>.delayed(Duration.zero);
      await r.workspace.bindAuth(auth('B'), b);
      gate.complete();
      expect(await show, isFalse);
      expect(r.workspace.state.editor.draft, isNull);
    },
  );

  test(
    'file-backed SQLite survives workspace disposal and replays after reopen',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp('noura-workspace-');
      final path = '${dir.path}/pending.db';
      SqliteWorkoutCommandStore open() => SqliteWorkoutCommandStore(
        open: () => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 1,
            onConfigure: SqliteWorkoutCommandStore.configure,
            onCreate: (db, _) => SqliteWorkoutCommandStore.createSchema(db),
          ),
        ),
      );
      var store = open();
      final r = Rig(store: store);
      await r.workspace.bindAuth(auth('A'), a);
      r.gateway.loseResponse = true;
      await r.workspace.confirm(await r.prepare());
      final original = (await store.load('A'))!.command.canonicalJson;
      r.workspace.dispose();
      await store.close();
      store = open();
      final resumed = Rig(store: store, gateway: r.gateway);
      try {
        await resumed.workspace.bindAuth(
          auth('A'),
          const WorkoutIdentity('A', 'restored'),
        );
        expect(
          resumed.workspace.state.editor.pending!.command.canonicalJson,
          original,
        );
        expect(r.gateway.writes, 1);
        expect(await resumed.workspace.retryPending(), isTrue);
        expect(await store.load('A'), isNull);
        expect(r.gateway.receipts.length, 1);
      } finally {
        resumed.workspace.dispose();
        await store.close();
        await databaseFactoryFfi.deleteDatabase(path);
        await dir.delete();
      }
    },
  );
}

WorkoutSessionDraft fixturesDraft() {
  final d = draft();
  return d.withExercises([
    for (final e in d.exercises)
      WorkoutExerciseDraft(
        entryId: e.entryId,
        exerciseId: e.exerciseId,
        displayName: e.displayName,
        basisId: e.basisId,
        side: e.side,
        mode: e.mode,
        sets: e.sets,
      ),
  ]);
}
