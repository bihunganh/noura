import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_history_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';

import 'workout_server_preview_test.dart' as protocol;
import 'workout_workspace_controller_test.dart' as harness;

class _OnDialogPop extends NavigatorObserver {
  VoidCallback? callback;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is DialogRoute) callback?.call();
  }
}

class _ControllableStore extends harness.Store {
  Completer<void>? readGate;

  @override
  Future<WorkoutPendingCommand?> load(String owner) async {
    final gate = readGate;
    readGate = null;
    if (gate != null) await gate.future;
    return super.load(owner);
  }
}

class _TrackingGateway extends protocol.ConfirmedGateway {
  _TrackingGateway() : super(() => DateTime.utc(2026, 12, 3));

  bool failNextSave = false;
  bool staleNextSave = false;
  Completer<void>? saveGate;
  int loadCalls = 0;
  String? lastLoadedId;
  int saveConfirmedCalls = 0;
  final stored = <String, WorkoutSavedSession>{};

  @override
  Future<WorkoutSavedSession> load(
    WorkoutIdentity identity,
    String sessionId,
  ) async {
    loadCalls++;
    lastLoadedId = sessionId;
    return stored[sessionId] ?? super.load(identity, sessionId);
  }

  @override
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  ) async {
    saveConfirmedCalls++;
    final gate = saveGate;
    saveGate = null;
    if (gate != null) await gate.future;
    if (staleNextSave) {
      staleNextSave = false;
      throw const WorkoutSaveRejected(stale: true);
    }
    if (failNextSave) {
      failNextSave = false;
      throw StateError('synthetic transport drop');
    }
    return super.saveConfirmed(identity, command, confirmation);
  }
}

WorkoutSession _completedSession({
  required String id,
  required String ownerId,
  String date = '2026-12-02',
  String loadKg = '80',
}) {
  return WorkoutSession(
    id: id,
    ownerId: ownerId,
    date: WorkoutDate.parse(date),
    timezoneIana: 'Asia/Ho_Chi_Minh',
    createdAt: DateTime.utc(2026, 12, 2, 10),
    status: WorkoutStatus.completed,
    exercises: [
      WorkoutExercise(
        entryId: 'entry-1',
        exerciseId: 'noura-ex-bench-barbell-v1',
        displayName: 'Đẩy ngực với thanh đòn',
        basisId: 'barbell-total-v1',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
        sets: [
          WorkoutSet(
            id: 'set-1',
            kind: WorkoutSetKind.working,
            performed: true,
            reps: 8,
            load: WorkoutLoad.parse(loadKg),
          ),
        ],
      ),
    ],
  );
}

WorkoutSessionDraft _editedDraft(WorkoutSessionDraft base, String nextLoad) {
  final firstEx = base.exercises.first;
  final firstSet = firstEx.sets.first;
  return base.withExercises([
    firstEx.withSets([
      WorkoutSetInput(
        id: firstSet.id,
        mode: firstSet.mode,
        kind: firstSet.kind,
        performed: firstSet.performed,
        loadText: nextLoad,
        repsText: firstSet.repsText,
      ),
    ]),
  ]);
}

void main() {
  Widget wrap(
    Widget child, {
    double textScale = 1.0,
    List<NavigatorObserver> observers = const [],
  }) {
    return MaterialApp(
      navigatorObservers: observers,
      theme: NouraTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> seedSavedSession(
    _TrackingGateway gateway,
    harness.Reader reader, {
    required WorkoutIdentity identity,
    required String sessionId,
  }) async {
    final saved = WorkoutSavedSession(
      ownerId: identity.ownerId,
      draft: harness.draft(id: sessionId),
      version: 1,
      status: WorkoutStatus.completed,
    );
    gateway.stored[sessionId] = saved;
    reader.rows.add(
      _completedSession(id: sessionId, ownerId: identity.ownerId),
    );
  }

  ({
    _ControllableStore store,
    _TrackingGateway gateway,
    harness.Reader reader,
    WorkoutWorkspaceController workspace,
  })
  makeWorkspace() {
    final store = _ControllableStore();
    final gateway = _TrackingGateway();
    final reader = harness.Reader();
    var ids = 0;
    final editor = WorkoutSessionController(
      gateway: gateway,
      store: store,
      newId: () => 'cmd-${++ids}',
      todayForTimezone: (_) => WorkoutDate.parse('2026-12-03'),
      clock: () => DateTime.utc(2026, 12, 3),
    );
    final history = WorkoutHistoryController(gateway: reader);
    final workspace = WorkoutWorkspaceController(
      editor: editor,
      history: history,
    );
    return (
      store: store,
      gateway: gateway,
      reader: reader,
      workspace: workspace,
    );
  }

  testWidgets(
    'global phases locked/restoring/unavailable suppress old bodies and retryRestore recovers',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await seedSavedSession(
        rig.gateway,
        rig.reader,
        identity: harness.a,
        sessionId: 'sess-a1',
      );
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);

      var editorBuilds = 0;
      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (context, state, controller) {
              editorBuilds++;
              return Text('EDITOR:${state.editor.draft?.id}');
            },
            onNewSession: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutHistoryPanel), findsOneWidget);
      expect(editorBuilds, 0);

      // Open session so editor has mounted data before global phase transitions.
      await rig.workspace.openSession('sess-a1');
      await tester.pumpAndSettle();
      expect(find.text('EDITOR:sess-a1'), findsOneWidget);

      // 1. Restoring suppresses both editor and history, never shows zeros.
      final restoreGate = Completer<void>();
      rig.store.readGate = restoreGate;
      final rebind = rig.workspace.bindAuth(harness.auth('B'), harness.b);
      await tester.pump();
      expect(find.byKey(WorkoutWorkspaceFrame.restoringKey), findsOneWidget);
      expect(find.text('EDITOR:sess-a1'), findsNothing);
      expect(find.byType(WorkoutHistoryPanel), findsNothing);
      restoreGate.complete();
      await rebind;
      await tester.pumpAndSettle();

      // 2. Locked suppresses both editor and history.
      await rig.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutWorkspaceFrame.lockedKey), findsOneWidget);
      expect(find.byType(WorkoutHistoryPanel), findsNothing);
      expect(find.textContaining('EDITOR:'), findsNothing);

      // 3. Unavailable suppresses both bodies and retryRestore recovers.
      rig.store.failRead = true;
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutWorkspaceFrame.unavailableKey), findsOneWidget);
      expect(find.byType(WorkoutHistoryPanel), findsNothing);
      expect(find.textContaining('EDITOR:'), findsNothing);

      rig.store.failRead = false;
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.retryRestoreButtonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutWorkspaceFrame.unavailableKey), findsNothing);
      expect(find.byType(WorkoutHistoryPanel), findsOneWidget);
    },
  );

  testWidgets(
    'caller owns controller lifecycle across replacement and unmount',
    (tester) async {
      final rig1 = makeWorkspace();
      final rig2 = makeWorkspace();
      addTearDown(rig1.workspace.dispose);
      addTearDown(rig2.workspace.dispose);

      await rig1.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig2.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );

      var activeController = rig1.workspace;
      late StateSetter swapState;

      await tester.pumpWidget(
        wrap(
          StatefulBuilder(
            builder: (context, setState) {
              swapState = setState;
              return WorkoutWorkspaceFrame(
                controller: activeController,
                exerciseLabels: const {},
                editorBuilder: (context, state, controller) =>
                    const Text('EDITOR'),
                onNewSession: () {},
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutHistoryPanel), findsOneWidget);

      // Replace controller via didUpdateWidget.
      swapState(() {
        activeController = rig2.workspace;
      });
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutWorkspaceFrame.lockedKey), findsOneWidget);

      // Old controller must remain alive and detached from the frame.
      await rig1.workspace.begin(harness.draft(id: 'draft-still-alive'));
      await tester.pump();
      expect(find.byKey(WorkoutWorkspaceFrame.lockedKey), findsOneWidget);
      expect(rig1.workspace.state.editor.draft?.id, 'draft-still-alive');

      // Unmount must not dispose rig2.workspace either.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await rig2.workspace.bindAuth(harness.auth('B'), harness.b);
      expect(rig2.workspace.state.phase, WorkoutWorkspacePhase.ready);
    },
  );

  testWidgets(
    'history refresh retries, openSession passes stable ID and switches to editor',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await seedSavedSession(
        rig.gateway,
        rig.reader,
        identity: harness.a,
        sessionId: 'sess-stable-42',
      );
      rig.reader.fail = true;
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);

      const exKey = (
        exerciseId: 'noura-ex-bench-barbell-v1',
        basisId: 'barbell-total-v1',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
      );

      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {exKey: 'Đẩy ngực với thanh đòn'},
            editorBuilder: (context, state, controller) =>
                Text('OPENED:${state.editor.draft?.id}'),
            onNewSession: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(WorkoutHistoryPanel.failedKey), findsOneWidget);

      // Retry delegates to controller.refreshHistory().
      rig.reader.fail = false;
      await tester.tap(find.byKey(WorkoutHistoryPanel.retryButtonKey));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(WorkoutHistoryPanel.prCardKey(exKey)),
          matching: find.text('Đẩy ngực với thanh đòn'),
        ),
        findsOneWidget,
      );

      // Opening a history row calls openSession(id) with stable ID.
      final sessionFinder = find.byKey(
        WorkoutHistoryPanel.sessionCardKey('sess-stable-42'),
      );
      await tester.ensureVisible(sessionFinder);
      await tester.tap(sessionFinder);
      await tester.pumpAndSettle();

      expect(rig.gateway.lastLoadedId, 'sess-stable-42');
      expect(find.text('OPENED:sess-stable-42'), findsOneWidget);
    },
  );

  testWidgets(
    'unsaved discard dialog supports cancel and approve, and blocks onNewSession',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);

      var newSessionCalls = 0;
      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (context, state, controller) =>
                Text('DRAFT:${state.editor.draft?.id}'),
            onNewSession: () => newSessionCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Clean state permits onNewSession exactly once per tap.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
      await tester.pump();
      expect(newSessionCalls, 1);

      // Begin unsaved draft -> onNewSession disabled + notice shown.
      await rig.workspace.begin(harness.draft(id: 'unsaved-1'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutWorkspaceFrame.unsavedNoticeKey),
        findsOneWidget,
      );
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
      await tester.pump();
      expect(newSessionCalls, 1);

      // Switching to history asks for explicit discard -> Cancel preserves draft.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogCancelKey),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogCancelKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.tab, WorkoutWorkspaceTab.editor);
      expect(rig.workspace.state.requiresDiscardConfirmation, isTrue);

      // Switching again -> Approve discards and moves to history.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.tab, WorkoutWorkspaceTab.history);
      expect(rig.workspace.state.requiresDiscardConfirmation, isFalse);
      expect(find.byType(WorkoutHistoryPanel), findsOneWidget);
    },
  );

  testWidgets(
    'controller change while discard dialog is open invalidates old answer',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(harness.draft(id: 'sess-unsaved'));

      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (context, state, controller) => Text(
              'LOAD:${state.editor.draft?.exercises.first.sets.first.loadText}',
            ),
            onNewSession: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open discard confirmation dialog.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogApproveKey),
        findsOneWidget,
      );

      // Account switches to B and starts a new draft while A's dialog is open.
      await rig.workspace.bindAuth(harness.auth('B'), harness.b);
      await rig.workspace.begin(harness.draft(id: 'b-fresh-draft'));
      await tester.pump();

      // Approving the stale dialog must NOT discard B's draft or switch tabs.
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.tab, WorkoutWorkspaceTab.editor);
      expect(rig.workspace.state.editor.draft?.id, 'b-fresh-draft');
      expect(rig.workspace.state.requiresDiscardConfirmation, isTrue);

      // Also verify unmount while dialog is open detaches temporary listener cleanly.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      rig.workspace.edit(_editedDraft(rig.workspace.state.editor.draft!, '95'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'pending phases block navigation, render editor read-only, and enforce retry rules',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);

      var editorTaps = 0;
      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (context, state, controller) => ElevatedButton(
              key: const Key('fake-editor-action'),
              onPressed: () => editorTaps++,
              child: const Text('Sửa trong editor'),
            ),
            onNewSession: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Helper to prepare server preview on current draft.
      Future<WorkoutSessionPreview> beginAndPrepare(String id) async {
        await rig.workspace.begin(harness.draft(id: id));
        final preview = await rig.workspace.prepareSave(
          target: WorkoutStatus.completed,
        );
        expect(preview, isNotNull);
        return preview!;
      }

      // 1. Saving phase (delayed gateway): editor read-only, no retry button.
      final p1 = await beginAndPrepare('sess-saving');
      final saveGate = Completer<void>();
      rig.gateway.saveGate = saveGate;
      final savingFuture = rig.workspace.confirm(p1);
      await tester.pump();
      expect(find.byKey(WorkoutWorkspaceFrame.statusBannerKey), findsOneWidget);
      expect(
        find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey),
        findsNothing,
      );
      final readOnlyWrapper = tester.widget<ExcludeFocus>(
        find.byKey(WorkoutWorkspaceFrame.editorReadOnlyWrapperKey),
      );
      expect(readOnlyWrapper.excluding, isTrue);
      await tester.tap(
        find.byKey(const Key('fake-editor-action')),
        warnIfMissed: false,
      );
      expect(editorTaps, 0);
      saveGate.complete();
      await savingFuture;
      await tester.pumpAndSettle();

      // 2. Ambiguous phase: retry button calls retryPending() and succeeds.
      await rig.workspace.showHistory();
      final p2 = await beginAndPrepare('sess-ambig');
      rig.gateway.failNextSave = true;
      expect(await rig.workspace.confirm(p2), isFalse);
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.ambiguous);
      expect(
        find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey),
        findsOneWidget,
      );
      expect(find.text('Gửi lại lần lưu trước'), findsOneWidget);
      // Never leak command keys/tokens/owner IDs in banner copy.
      expect(find.textContaining('cmd-'), findsNothing);
      expect(find.textContaining('auth-a'), findsNothing);
      // Tapping retryPending locks while awaiting and sends only one request.
      final retryGate = Completer<void>();
      rig.gateway.saveGate = retryGate;
      final savesBeforeAmbigRetry = rig.gateway.saveConfirmedCalls;
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey));
      await tester.pump();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saving);
      expect(
        find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey),
        findsNothing,
      );
      retryGate.complete();
      await tester.pumpAndSettle();
      expect(rig.gateway.saveConfirmedCalls, savesBeforeAmbigRetry + 1);
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saved);

      // 3. QueueFailed phase: retry button resolves after store recovers.
      await rig.workspace.showHistory();
      final p3 = await beginAndPrepare('sess-qfail');
      rig.store.failSave = true;
      expect(await rig.workspace.confirm(p3), isFalse);
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.queueFailed);
      expect(find.text('Thử lưu lại'), findsOneWidget);
      rig.store.failSave = false;
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey));
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saved);

      // 4. CleanupFailed phase: retry performs cleanup ONLY, no extra save call.
      await rig.workspace.showHistory();
      final p4 = await beginAndPrepare('sess-cleanup');
      rig.store.failClear = true;
      expect(await rig.workspace.confirm(p4), isFalse);
      await tester.pumpAndSettle();
      expect(
        rig.workspace.state.editor.phase,
        WorkoutSessionPhase.cleanupFailed,
      );
      expect(find.text('Hoàn tất trên máy'), findsOneWidget);
      final savesBeforeCleanupRetry = rig.gateway.saveConfirmedCalls;
      rig.store.failClear = false;
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey));
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saved);
      expect(rig.gateway.saveConfirmedCalls, savesBeforeCleanupRetry);

      // 5. LegacyPending phase: NO retry/resend/clear/reset button.
      final legacyDraft = WorkoutSessionDraft(
        id: 'legacy-1',
        date: WorkoutDate.parse('2026-12-03'),
        timezoneIana: 'Asia/Ho_Chi_Minh',
        createdAt: DateTime.utc(2026, 12, 3),
        exercises: [
          WorkoutExerciseDraft(
            entryId: 'e1',
            exerciseId: 'ex-a',
            displayName: 'Đẩy ngực',
            basisId: 'basis-a',
            side: WorkoutSide.bilateral,
            mode: WorkoutLoadMode.externalTotal,
            sets: const [
              WorkoutSetInput(
                id: 's1',
                mode: WorkoutLoadMode.externalTotal,
                kind: WorkoutSetKind.working,
                performed: true,
                loadText: '80',
                repsText: '8',
              ),
            ],
          ),
        ],
      );
      final legacyCommand = WorkoutSaveCommand.restore(
        key: 'legacy-key',
        draft: legacyDraft,
        expectedVersion: 0,
        status: WorkoutStatus.completed,
        contractVersion: workoutContractVersion,
      );
      await rig.store.save(WorkoutPendingCommand('A', legacyCommand));
      await rig.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );
      await rig.workspace.bindAuth(
        harness.auth('A'),
        const WorkoutIdentity('A', 'auth-a-2'),
      );
      await tester.pumpAndSettle();
      expect(
        rig.workspace.state.editor.phase,
        WorkoutSessionPhase.legacyPending,
      );
      expect(
        find.byKey(WorkoutWorkspaceFrame.retryPendingButtonKey),
        findsNothing,
      );
      expect(
        find.byKey(WorkoutWorkspaceFrame.conflictReloadButtonKey),
        findsNothing,
      );
      expect(
        tester
            .widget<ExcludeFocus>(
              find.byKey(WorkoutWorkspaceFrame.editorReadOnlyWrapperKey),
            )
            .excluding,
        isTrue,
      );
    },
  );

  testWidgets(
    'conflict reloads current session only after explicit discard confirmation',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await seedSavedSession(
        rig.gateway,
        rig.reader,
        identity: harness.a,
        sessionId: 'sess-conflict',
      );
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.openSession('sess-conflict');
      rig.workspace.edit(
        _editedDraft(rig.workspace.state.editor.draft!, '92.5'),
      );
      final preview = await rig.workspace.prepareSave(
        target: WorkoutStatus.completed,
      );
      rig.gateway.staleNextSave = true;
      expect(await rig.workspace.confirm(preview!), isFalse);

      var newCalls = 0;
      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (context, state, controller) => Text(
              'CONFLICT_LOAD:'
              '${state.editor.draft?.exercises.first.sets.first.loadText}',
            ),
            onNewSession: () => newCalls++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.conflict);
      expect(
        find.byKey(WorkoutWorkspaceFrame.conflictReloadButtonKey),
        findsOneWidget,
      );
      // History tab and new session button remain blocked in conflict.
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey));
      await tester.pump();
      expect(newCalls, 0);
      expect(rig.workspace.state.tab, WorkoutWorkspaceTab.editor);

      // Cancel reload keeps conflict state.
      final loadsBefore = rig.gateway.loadCalls;
      final savesBefore = rig.gateway.saveConfirmedCalls;
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.conflictReloadButtonKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogCancelKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.conflict);
      expect(rig.gateway.loadCalls, loadsBefore);

      // Approve reload invokes openSession(currentDraft.id, discardUnsaved: true).
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.conflictReloadButtonKey),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogApproveKey),
      );
      await tester.pumpAndSettle();

      expect(rig.gateway.loadCalls, loadsBefore + 1);
      expect(rig.gateway.lastLoadedId, 'sess-conflict');
      expect(rig.gateway.saveConfirmedCalls, savesBefore);
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.ready);
      expect(find.text('CONFLICT_LOAD:80'), findsOneWidget);
    },
  );

  testWidgets('editor remains read-only while new-session queue is restoring', (
    tester,
  ) async {
    final rig = makeWorkspace();
    addTearDown(rig.workspace.dispose);
    await rig.workspace.bindAuth(harness.auth('A'), harness.a);
    await tester.pumpWidget(
      wrap(
        WorkoutWorkspaceFrame(
          controller: rig.workspace,
          exerciseLabels: const {},
          editorBuilder: (_, state, controller) => const Text('EDITOR'),
          onNewSession: () {},
        ),
      ),
    );
    final gate = Completer<void>();
    rig.store.readGate = gate;
    final begin = rig.workspace.begin(harness.draft(id: 'new'));
    await tester.pump();
    final wrapper = tester.widget<ExcludeFocus>(
      find.byKey(WorkoutWorkspaceFrame.editorReadOnlyWrapperKey),
    );
    final wasReadOnly = wrapper.excluding;
    gate.complete();
    await begin;
    await tester.pumpAndSettle();
    expect(wasReadOnly, isTrue);
  });

  testWidgets(
    'dialog completion never silently discards an accepted newer edit',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(harness.draft());
      final original = rig.workspace.state.editor.draft!;
      bool? editAccepted;
      final observer = _OnDialogPop()
        ..callback = () {
          scheduleMicrotask(() {
            editAccepted = rig.workspace.edit(_editedDraft(original, '120'));
          });
        };
      await tester.pumpWidget(
        wrap(
          WorkoutWorkspaceFrame(
            controller: rig.workspace,
            exerciseLabels: const {},
            editorBuilder: (_, state, controller) => const Text('EDITOR'),
            onNewSession: () {},
          ),
          observers: [observer],
        ),
      );
      await tester.tap(find.byKey(WorkoutWorkspaceFrame.historyTabKey));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutWorkspaceFrame.confirmDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(editAccepted, isNotNull);
      if (editAccepted!) {
        expect(rig.workspace.state.tab, WorkoutWorkspaceTab.editor);
        expect(
          rig.workspace.state.editor.draft!.exercises.first.sets.first.loadText,
          '120',
        );
      } else {
        expect(rig.workspace.state.tab, WorkoutWorkspaceTab.history);
      }
    },
  );

  testWidgets(
    'supports 320/390 widths, 1.8 text scale, 48px targets and semantics actions',
    (tester) async {
      final rig = makeWorkspace();
      addTearDown(rig.workspace.dispose);
      await seedSavedSession(
        rig.gateway,
        rig.reader,
        identity: harness.a,
        sessionId: 'sess-resp',
      );
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);

      // 1. Responsive & 48px touch targets across 320/390 and 1.0/1.8 scales.
      for (final scenario in [
        (size: const Size(390, 844), scale: 1.0),
        (size: const Size(320, 740), scale: 1.0),
        (size: const Size(320, 740), scale: 1.8),
        (size: const Size(390, 844), scale: 1.8),
      ]) {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = scenario.size;
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await rig.workspace.showHistory(discardUnsaved: true);
        await tester.pumpWidget(
          wrap(
            WorkoutWorkspaceFrame(
              controller: rig.workspace,
              exerciseLabels: const {},
              editorBuilder: (context, state, controller) =>
                  const Text('Nội dung trình chỉnh sửa buổi tập'),
              onNewSession: () {},
            ),
            textScale: scenario.scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final key in [WorkoutWorkspaceFrame.newSessionButtonKey]) {
          final size = tester.getSize(find.byKey(key));
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));
        }

        expect(find.byKey(WorkoutWorkspaceFrame.historyTabKey), findsNothing);
        // Editor view with unsaved notice + discard dialog at narrow/scaled viewport.
        await rig.workspace.begin(harness.draft(id: 'resp-unsaved'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final back = find.byKey(WorkoutWorkspaceFrame.historyTabKey);
        expect(tester.getSize(back).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(back).width, greaterThanOrEqualTo(48));
        await tester.tap(back);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final cancelFinder = find.byKey(
          WorkoutWorkspaceFrame.confirmDialogCancelKey,
        );
        await tester.ensureVisible(cancelFinder);
        await tester.pumpAndSettle();
        expect(tester.getSize(cancelFinder).height, greaterThanOrEqualTo(48));
        await tester.tap(cancelFinder);
        await tester.pumpAndSettle();
      }

      // 2. Actionable SemanticsAction.tap checks (enabled vs disabled).
      final handle = tester.ensureSemantics();
      try {
        var newCalls = 0;
        await rig.workspace.showHistory(discardUnsaved: true);
        await tester.pumpWidget(
          wrap(
            WorkoutWorkspaceFrame(
              controller: rig.workspace,
              exerciseLabels: const {},
              editorBuilder: (context, state, controller) =>
                  const Text('EDITOR'),
              onNewSession: () => newCalls++,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // On clean history, the only navigation shortcut starts a workout.
        expect(find.byKey(WorkoutWorkspaceFrame.historyTabKey), findsNothing);
        final newOnHistory = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey),
            matching: find.byType(FilledButton),
          ),
        );
        expect(
          newOnHistory.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        newOnHistory.owner!.performAction(newOnHistory.id, SemanticsAction.tap);
        await tester.pump();
        expect(newCalls, 1);

        // On unsaved editor: historyTab HAS tap; newSession has NO tap.
        await rig.workspace.begin(harness.draft(id: 'sem-unsaved'));
        await tester.pumpAndSettle();
        final historyOnEditor = tester.getSemantics(
          find.byKey(WorkoutWorkspaceFrame.historyTabKey),
        );
        final newOnUnsaved = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey),
            matching: find.byType(FilledButton),
          ),
        );
        expect(
          historyOnEditor.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        expect(
          newOnUnsaved.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );

        // On unavailable: retryRestore HAS tap and recovers via performAction.
        rig.store.failRead = true;
        await rig.workspace.bindAuth(
          const AuthSessionState(status: AuthStatus.signedOut),
          null,
        );
        await rig.workspace.bindAuth(harness.auth('A'), harness.a);
        await tester.pumpAndSettle();
        rig.store.failRead = false;
        final retryRestoreSem = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutWorkspaceFrame.retryRestoreButtonKey),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(
          retryRestoreSem.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        retryRestoreSem.owner!.performAction(
          retryRestoreSem.id,
          SemanticsAction.tap,
        );
        await tester.pumpAndSettle();
        expect(rig.workspace.state.phase, WorkoutWorkspacePhase.ready);
      } finally {
        handle.dispose();
      }
    },
  );
}
