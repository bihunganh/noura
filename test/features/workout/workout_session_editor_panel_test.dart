import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_exercise_card.dart';
import 'package:noura/features/workout/presentation/widgets/workout_review_warning_dialog.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';

import 'workout_server_preview_test.dart' as protocol;
import 'workout_workspace_controller_test.dart' as harness;

class _EditorGateway extends protocol.ConfirmedGateway {
  _EditorGateway() : super(() => DateTime.utc(2026, 12, 3));

  final stored = <String, WorkoutSavedSession>{};
  Completer<void>? saveGate;
  int saveConfirmedCalls = 0;

  @override
  Future<WorkoutSavedSession> load(
    WorkoutIdentity identity,
    String sessionId,
  ) async {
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
    final result = await super.saveConfirmed(identity, command, confirmation);
    stored[command.draft.id] = result.saved;
    return result;
  }
}

WorkoutCatalogOption _barbellBench({
  String exerciseId = 'noura-ex-bench-barbell-v1',
  String displayName = 'Đẩy ngực với thanh đòn',
  String catalogVersion = 'catalog-1',
  String basisId = 'barbell-total-v1',
  String basisLabel = 'Thanh đòn (tổng tải)',
  bool retired = false,
}) => WorkoutCatalogOption(
  exerciseId: exerciseId,
  displayName: displayName,
  catalogVersion: catalogVersion,
  basisId: basisId,
  basisLabel: basisLabel,
  mode: WorkoutLoadMode.externalTotal,
  allowedSides: const {WorkoutSide.bilateral},
  retired: retired,
);

WorkoutCatalogOption _unilateralRow() => WorkoutCatalogOption(
  exerciseId: 'noura-ex-row-dumbbell-v1',
  displayName: 'Kéo tạ đơn một bên',
  catalogVersion: 'catalog-1',
  basisId: 'dumbbell-single-v1',
  basisLabel: 'Tạ đơn 1 tay',
  mode: WorkoutLoadMode.externalTotal,
  allowedSides: const {WorkoutSide.left, WorkoutSide.right},
);

WorkoutCatalogOption _pushupReps() => WorkoutCatalogOption(
  exerciseId: 'noura-ex-pushup-reps-v1',
  displayName: 'Chống đẩy',
  catalogVersion: 'catalog-1',
  basisId: 'bodyweight-floor-v1',
  basisLabel: 'Tự trọng trên sàn',
  mode: WorkoutLoadMode.repsOnly,
  allowedSides: const {WorkoutSide.bilateral},
);

void main() {
  Widget wrap(
    Widget child, {
    double textScale = 1.0,
    List<NavigatorObserver> observers = const [],
  }) {
    return MaterialApp(
      theme: NouraTheme.light,
      navigatorObservers: observers,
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

  ({
    harness.Store store,
    _EditorGateway gateway,
    harness.Reader reader,
    WorkoutWorkspaceController workspace,
  })
  makeRig() {
    final store = harness.Store();
    final gateway = _EditorGateway();
    final reader = harness.Reader();
    var ids = 0;
    final editor = WorkoutSessionController(
      gateway: gateway,
      store: store,
      newId: () => 'id-${++ids}',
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

  Future<void> createCleanSession(
    WorkoutWorkspaceController workspace, {
    String title = '',
  }) async {
    final ok = await workspace.createSession(
      date: WorkoutDate.parse('2026-12-03'),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      title: title,
    );
    expect(ok, isTrue);
  }

  testWidgets(
    'discard approval must not discard a newer edit during route removal',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace, title: 'Before approval');
      bool? accepted;
      final observer = _OnOwnedDialogRemoved(() {
        scheduleMicrotask(() {
          accepted = rig.workspace.setTitle('Newer edit');
        });
      });
      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: const [],
            chooseDate: (_) async => null,
          ),
          observers: [observer],
        ),
      );
      final button = find.byKey(
        WorkoutSessionEditorPanel.discardEditsButtonKey,
      );
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(accepted, isNotNull);
      if (accepted!) {
        expect(rig.workspace.state.editor.draft?.title, 'Newer edit');
      } else {
        expect(rig.workspace.state.editor.draft, isNull);
      }
      expect(rig.gateway.saveConfirmedCalls, 0);
    },
  );

  testWidgets(
    'preserves title cursor on set rebuilds and resets on auth change with same session ID',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(
        WorkoutSessionDraft(
          id: 'same-id',
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.utc(2026, 12, 3),
          title: 'Buổi A',
          exercises: [
            _barbellBench()
                .createEntry(entryId: 'entry-1', side: WorkoutSide.bilateral)
                .withSets(const [
                  WorkoutSetInput(
                    id: 'set-1',
                    mode: WorkoutLoadMode.externalTotal,
                    kind: WorkoutSetKind.working,
                    performed: true,
                    loadText: '80',
                    repsText: '8',
                  ),
                ]),
          ],
        ),
      );

      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [_barbellBench()],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final titleFinder = find.byKey(WorkoutSessionEditorPanel.titleFieldKey);
      final titleController = tester.widget<TextField>(titleFinder).controller!;
      expect(titleController.text, 'Buổi A');
      titleController.selection = const TextSelection.collapsed(offset: 3);

      // Edit a set row -> rebuilds panel; title cursor must stay at offset 3.
      await tester.enterText(
        find.byKey(WorkoutSetRow.loadFieldKey('set-1')),
        '82,5',
      );
      await tester.pump();
      expect(
        rig.workspace.state.editor.draft!.exercises.first.sets.first.loadText,
        '82,5',
      );
      expect(titleController.text, 'Buổi A');
      expect(
        titleController.selection,
        const TextSelection.collapsed(offset: 3),
      );

      // Account switches A -> B and B opens a draft with the SAME session ID.
      await rig.workspace.bindAuth(harness.auth('B'), harness.b);
      await rig.workspace.begin(
        WorkoutSessionDraft(
          id: 'same-id',
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.utc(2026, 12, 3),
          title: 'Buổi của B',
          exercises: const [],
        ),
      );
      await tester.pumpAndSettle();
      expect(titleController.text, 'Buổi của B');
      expect(
        titleController.selection,
        TextSelection.collapsed(offset: 'Buổi của B'.length),
      );
    },
  );

  testWidgets(
    'catalog selector isolates equal names, enforces allowed sides, hides retired, handles empty and basis revision fallback',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace);

      // 1. Empty catalog explains unavailability without faking entries.
      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: const [],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutSessionEditorPanel.emptyCatalogKey),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkoutSessionEditorPanel.addExerciseButtonKey),
        findsNothing,
      );

      // 2. Non-retired catalog with equal display names, unilateral sides, retired option.
      final benchBarbell = _barbellBench(
        exerciseId: 'ex-bench-barbell',
        displayName: 'Đẩy ngực',
        basisId: 'barbell-v1',
        basisLabel: 'Thanh đòn chuẩn',
      );
      final benchMachine = _barbellBench(
        exerciseId: 'ex-bench-machine',
        displayName: 'Đẩy ngực',
        basisId: 'machine-v1',
        basisLabel: 'Máy đẩy ngực',
      );
      final retiredOption = _barbellBench(
        exerciseId: 'ex-retired',
        displayName: 'Bài tập đã ngưng',
        basisId: 'old-basis',
        basisLabel: 'Cơ sở cũ',
        retired: true,
      );
      final uniRow = _unilateralRow();

      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [benchBarbell, benchMachine, retiredOption, uniRow],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Retired option is hidden; equal display names remain distinct.
      expect(find.text('Bài tập đã ngưng'), findsNothing);
      expect(find.text('Đẩy ngực'), findsNWidgets(2));
      expect(
        find.byKey(WorkoutSessionEditorPanel.catalogOptionKey(benchBarbell)),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkoutSessionEditorPanel.catalogOptionKey(benchMachine)),
        findsOneWidget,
      );

      // Select unilateral option -> only left/right sides shown (not bilateral).
      final uniFinder = find.byKey(
        WorkoutSessionEditorPanel.catalogOptionKey(uniRow),
      );
      await tester.ensureVisible(uniFinder);
      await tester.tap(uniFinder);
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutSessionEditorPanel.catalogSideKey(WorkoutSide.left)),
        findsOneWidget,
      );
      expect(
        find.byKey(WorkoutSessionEditorPanel.catalogSideKey(WorkoutSide.right)),
        findsOneWidget,
      );
      expect(
        find.byKey(
          WorkoutSessionEditorPanel.catalogSideKey(WorkoutSide.bilateral),
        ),
        findsNothing,
      );

      // Add button stays disabled until a side is selected.
      final addBtn = find.byKey(WorkoutSessionEditorPanel.addExerciseButtonKey);
      await tester.ensureVisible(addBtn);
      await tester.tap(addBtn);
      await tester.pump();
      expect(rig.workspace.state.editor.draft!.exercises, isEmpty);

      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.catalogSideKey(WorkoutSide.left)),
      );
      await tester.pump();
      await tester.tap(addBtn);
      await tester.pumpAndSettle();

      expect(rig.workspace.state.editor.draft!.exercises, hasLength(1));
      expect(
        rig.workspace.state.editor.draft!.exercises.single.side,
        WorkoutSide.left,
      );

      // 3. Basis label falls back to historical basisId when catalogVersion mismatches.
      final historicalEntry = WorkoutExerciseDraft(
        entryId: 'hist-entry',
        exerciseId: 'ex-bench-barbell',
        displayName: 'Đẩy ngực',
        basisId: 'barbell-v1',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
        catalogVersion: 'catalog-old-v0',
        sets: const [],
      );
      await rig.workspace.begin(
        WorkoutSessionDraft(
          id: 'hist-session',
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          createdAt: DateTime.utc(2026, 12, 3),
          exercises: [historicalEntry],
        ),
        discardUnsaved: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Cơ sở lưu trữ: barbell-v1'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(WorkoutExerciseCard),
          matching: find.text('Thanh đòn chuẩn'),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'gating obeys editorFields caps, row actions work, and missing field snapshot fails closed',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace);
      final bench = _barbellBench();
      rig.workspace.addExercise(bench, WorkoutSide.bilateral);
      final entryId =
          rig.workspace.state.editor.draft!.exercises.single.entryId;

      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [bench],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Add set, update, duplicate, remove set.
      final addSetFinder = find.byKey(
        WorkoutExerciseCard.addSetButtonKey(entryId),
      );
      await tester.ensureVisible(addSetFinder);
      await tester.tap(addSetFinder);
      await tester.pumpAndSettle();
      final firstSetId =
          rig.workspace.state.editor.draft!.exercises.single.sets.single.id;

      await tester.enterText(
        find.byKey(WorkoutSetRow.loadFieldKey(firstSetId)),
        '80',
      );
      await tester.enterText(
        find.byKey(WorkoutSetRow.repsFieldKey(firstSetId)),
        '8',
      );
      await tester.ensureVisible(
        find.byKey(WorkoutSetRow.duplicateButtonKey(firstSetId)),
      );
      await tester.tap(
        find.byKey(WorkoutSetRow.duplicateButtonKey(firstSetId)),
      );
      await tester.pumpAndSettle();
      expect(
        rig.workspace.state.editor.draft!.exercises.single.sets,
        hasLength(2),
      );

      final secondSetId =
          rig.workspace.state.editor.draft!.exercises.single.sets[1].id;
      await tester.ensureVisible(
        find.byKey(WorkoutSetRow.deleteButtonKey(secondSetId)),
      );
      await tester.tap(find.byKey(WorkoutSetRow.deleteButtonKey(secondSetId)));
      await tester.pumpAndSettle();
      expect(
        rig.workspace.state.editor.draft!.exercises.single.sets,
        hasLength(1),
      );

      // 100-set per-exercise cap disables addSet & duplicateSet via editorFields.canAddSets.
      final hundredSets = [
        for (var i = 0; i < 100; i++)
          WorkoutSetInput(
            id: 'cap-set-$i',
            mode: WorkoutLoadMode.externalTotal,
            kind: WorkoutSetKind.working,
            performed: true,
            loadText: '40',
            repsText: '5',
          ),
      ];
      rig.workspace.edit(
        rig.workspace.state.editor.draft!.withExercises([
          rig.workspace.state.editor.draft!.exercises.single.withSets(
            hundredSets,
          ),
        ]),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutSessionEditorPanel.setCapNoticeKey(entryId)),
        findsOneWidget,
      );
      await tester.ensureVisible(addSetFinder);
      await tester.tap(addSetFinder);
      await tester.pump();
      expect(
        rig.workspace.state.editor.draft!.exercises.single.sets,
        hasLength(100),
      );

      // 50-exercise cap disables catalog addExercise via editorFields.canAddExercise.
      final fiftyEntries = [
        for (var i = 0; i < 50; i++)
          bench.createEntry(entryId: 'e-$i', side: WorkoutSide.bilateral),
      ];
      rig.workspace.edit(
        rig.workspace.state.editor.draft!.withExercises(fiftyEntries),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutSessionEditorPanel.exerciseCapNoticeKey),
        findsOneWidget,
      );

      // Duplicate entryId omits field snapshot -> renders disabled recoverable placeholder.
      final duplicateEntries = [
        bench.createEntry(entryId: 'dup-entry', side: WorkoutSide.bilateral),
        bench.createEntry(entryId: 'dup-entry', side: WorkoutSide.bilateral),
      ];
      rig.workspace.edit(
        rig.workspace.state.editor.draft!.withExercises(duplicateEntries),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(
          WorkoutSessionEditorPanel.missingEntryFieldsKey('dup-entry'),
        ),
        findsNWidgets(2),
      );
      expect(find.byType(WorkoutExerciseCard), findsNothing);
    },
  );

  testWidgets(
    'stale chooseDate is discarded after context change; fresh chooseDate updates date',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace, title: 'Ban đầu');

      Completer<WorkoutDate?>? pendingDate;
      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [_barbellBench()],
            chooseDate: (_) {
              pendingDate = Completer<WorkoutDate?>();
              return pendingDate!.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open chooser, mutate title while chooser is open -> stale date ignored.
      await tester.tap(find.byKey(WorkoutSessionEditorPanel.dateButtonKey));
      await tester.pump();
      rig.workspace.setTitle('Đã sửa trong lúc chọn ngày');
      await tester.pump();
      pendingDate!.complete(WorkoutDate.parse('2026-12-01'));
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.date.value, '2026-12-03');

      // Clean chooser applies the chosen date.
      await tester.tap(find.byKey(WorkoutSessionEditorPanel.dateButtonKey));
      await tester.pump();
      pendingDate!.complete(WorkoutDate.parse('2026-12-01'));
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.date.value, '2026-12-01');
      expect(find.text('Ngày tập: 01/12/2026'), findsOneWidget);
    },
  );

  testWidgets(
    'complete/draft preview requires explicit confirm, cancel writes 0, double-click writes 1, warnings reuse WorkoutReviewWarningDialog',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace, title: 'Buổi đẩy');
      final bench = _barbellBench();
      rig.workspace.addExercise(bench, WorkoutSide.bilateral);
      final entryId =
          rig.workspace.state.editor.draft!.exercises.single.entryId;
      rig.workspace.addSet(entryId);
      final setId =
          rig.workspace.state.editor.draft!.exercises.single.sets.single.id;

      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [bench, _pushupReps()],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Blank row on complete -> prepareSave returns null and reveals errors, 0 writes.
      final completeBtn = find.byKey(
        WorkoutSessionEditorPanel.completeSessionButtonKey,
      );
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.text('Nhập tổng tải ngoài (kg).'), findsOneWidget);
      expect(find.text('Nhập số lần thực hiện.'), findsOneWidget);
      expect(rig.gateway.saveConfirmedCalls, 0);

      // 2. Valid clean set (no warnings) -> opens explicit _SaveConfirmDialog.
      rig.workspace.updateSet(
        entryId,
        setId,
        loadText: '80',
        repsText: '8',
        performed: true,
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(
        find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
        findsOneWidget,
      );
      expect(find.textContaining('640.00 kg·rep'), findsOneWidget);
      expect(rig.gateway.saveConfirmedCalls, 0);

      // Cancel calls cancelPreview and performs 0 writes.
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogCancelKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.ready);
      expect(rig.gateway.saveConfirmedCalls, 0);

      // Explicit confirm closes dialog before sending and double-click sends only 1 write.
      final saveGate = Completer<void>();
      rig.gateway.saveGate = saveGate;
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pump();
      // Dialog already closed before save finishes.
      expect(
        find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
        findsNothing,
      );
      // Tapping complete again while saving does not trigger a second write.
      await tester.tap(completeBtn, warnIfMissed: false);
      await tester.pump();
      saveGate.complete();
      await tester.pumpAndSettle();
      expect(rig.gateway.saveConfirmedCalls, 1);
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saved);

      // 3. Removing last performed row does not silently convert completed session.
      rig.workspace.removeSet(entryId, setId);
      await tester.pumpAndSettle();
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Cần ít nhất một hiệp đã thực hiện hợp lệ.'),
        findsOneWidget,
      );
      expect(rig.gateway.saveConfirmedCalls, 1);

      // 4. Server-reviewed warning (>300kg) presents WorkoutReviewWarningDialog.
      rig.workspace.addSet(entryId);
      final warnSetId =
          rig.workspace.state.editor.draft!.exercises.single.sets.single.id;
      rig.workspace.updateSet(
        entryId,
        warnSetId,
        loadText: '300.01',
        repsText: '5',
        performed: true,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutReviewWarningDialog), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(WorkoutReviewWarningDialog),
          matching: find.text('Tải ngoài vượt 300 kg; hãy kiểm tra.'),
        ),
        findsOneWidget,
      );

      final warnConfirmBtn = find.byKey(
        WorkoutReviewWarningDialog.confirmButtonKey,
      );
      await tester.ensureVisible(warnConfirmBtn);
      await tester.pumpAndSettle();
      await tester.tap(warnConfirmBtn);
      await tester.pumpAndSettle();
      expect(rig.gateway.saveConfirmedCalls, 2);
      expect(rig.workspace.state.editor.phase, WorkoutSessionPhase.saved);
    },
  );

  testWidgets(
    'nonempty exercise removal, demotion approval, and discard edits require guarded confirmation',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      final bench = _barbellBench();

      // Seed a persisted completed session and open it.
      final persistedDraft = WorkoutSessionDraft(
        id: 'sess-completed',
        date: WorkoutDate.parse('2026-12-03'),
        timezoneIana: 'Asia/Ho_Chi_Minh',
        createdAt: DateTime.utc(2026, 12, 3),
        title: 'Buổi hoàn thành',
        exercises: [
          bench
              .createEntry(entryId: 'entry-c', side: WorkoutSide.bilateral)
              .withSets(const [
                WorkoutSetInput(
                  id: 'set-c1',
                  mode: WorkoutLoadMode.externalTotal,
                  kind: WorkoutSetKind.working,
                  performed: true,
                  loadText: '80',
                  repsText: '8',
                ),
              ]),
        ],
      );
      rig.gateway.stored['sess-completed'] = WorkoutSavedSession(
        ownerId: 'A',
        draft: persistedDraft,
        version: 1,
        status: WorkoutStatus.completed,
      );
      await rig.workspace.openSession('sess-completed');

      await tester.pumpWidget(
        wrap(
          WorkoutSessionEditorPanel(
            controller: rig.workspace,
            catalog: [bench],
            chooseDate: (_) async => null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Demotion to draft requires separate demotion approval BEFORE prepareSave.
      final saveDraftBtn = find.byKey(
        WorkoutSessionEditorPanel.saveDraftButtonKey,
      );
      await tester.ensureVisible(saveDraftBtn);
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();
      expect(
        find.text('Chuyển buổi đã hoàn thành về bản nháp?'),
        findsOneWidget,
      );
      expect(rig.gateway.previews, 0);

      // Cancel demotion -> 0 previews, 0 writes.
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogCancelKey),
      );
      await tester.pumpAndSettle();
      expect(rig.gateway.previews, 0);
      expect(rig.gateway.saveConfirmedCalls, 0);

      // Approve demotion -> prepares preview -> explicit confirm saves as draft.
      await tester.ensureVisible(saveDraftBtn);
      await tester.tap(saveDraftBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.gateway.previews, 1);
      expect(
        find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.gateway.saveConfirmedCalls, 1);
      expect(rig.workspace.state.editor.persisted!.status, WorkoutStatus.draft);

      // 2. Removing nonempty exercise requires confirmation and only edits buffer.
      final removeBtn = find.byKey(
        WorkoutSessionEditorPanel.removeExerciseButtonKey('entry-c'),
      );
      await tester.ensureVisible(removeBtn);
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();
      expect(
        find.textContaining('chưa xóa dữ liệu trên máy chủ'),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogCancelKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.exercises, hasLength(1));

      await tester.ensureVisible(removeBtn);
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.exercises, isEmpty);
      expect(rig.workspace.state.editor.hasUnsavedChanges, isTrue);

      // 3. Guarded discard restores persisted draft.
      final discardBtn = find.byKey(
        WorkoutSessionEditorPanel.discardEditsButtonKey,
      );
      await tester.ensureVisible(discardBtn);
      await tester.tap(discardBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey),
      );
      await tester.pumpAndSettle();
      expect(rig.workspace.state.editor.draft!.exercises, hasLength(1));
      expect(rig.workspace.state.editor.hasUnsavedChanges, isFalse);
    },
  );

  testWidgets(
    'auth logout masks inputs and removes ONLY owned preview route without popping unrelated route on top',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace, title: 'Riêng tư của A');
      final bench = _barbellBench();
      rig.workspace.addExercise(bench, WorkoutSide.bilateral);
      final entryId =
          rig.workspace.state.editor.draft!.exercises.single.entryId;
      rig.workspace.addSet(entryId);
      final setId =
          rig.workspace.state.editor.draft!.exercises.single.sets.single.id;
      rig.workspace.updateSet(
        entryId,
        setId,
        loadText: '300.01',
        repsText: '5',
        performed: true,
      );

      final navKey = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navKey,
          theme: NouraTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: WorkoutSessionEditorPanel(
                controller: rig.workspace,
                catalog: [bench],
                chooseDate: (_) async => null,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open server-reviewed warning dialog (owned DialogRoute).
      final completeBtn = find.byKey(
        WorkoutSessionEditorPanel.completeSessionButtonKey,
      );
      await tester.ensureVisible(completeBtn);
      await tester.tap(completeBtn);
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutReviewWarningDialog), findsOneWidget);

      // Push an UNRELATED route on top of our owned preview route.
      unawaited(
        navKey.currentState!.push<void>(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: Center(
                child: Text(
                  'Unrelated Top Route',
                  key: Key('unrelated-top-route'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('unrelated-top-route')), findsOneWidget);

      // Sign out while both routes exist -> must remove ONLY our owned route.
      await rig.workspace.bindAuth(
        const AuthSessionState(status: AuthStatus.signedOut),
        null,
      );
      await tester.pumpAndSettle();

      // Unrelated top route was NOT popped.
      expect(find.byKey(const Key('unrelated-top-route')), findsOneWidget);

      // Pop the unrelated route -> previous owner's preview dialog is already gone,
      // and editor inputs are masked.
      navKey.currentState!.pop();
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutReviewWarningDialog), findsNothing);
      expect(
        find.byKey(WorkoutSessionEditorPanel.maskedStateKey),
        findsOneWidget,
      );
      expect(find.text('Riêng tư của A'), findsNothing);
      expect(rig.gateway.saveConfirmedCalls, 0);
    },
  );

  testWidgets(
    'standalone pending locks controls; supports 320/390 widths, 1.8 text scale, 48px targets and semantics actions',
    (tester) async {
      final rig = makeRig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await createCleanSession(rig.workspace, title: 'Buổi kiểm tra đáp ứng');
      final bench = _barbellBench();
      final pushup = _pushupReps();
      rig.workspace.addExercise(bench, WorkoutSide.bilateral);
      final entryId =
          rig.workspace.state.editor.draft!.exercises.single.entryId;
      rig.workspace.addSet(entryId);
      final setId =
          rig.workspace.state.editor.draft!.exercises.single.sets.single.id;
      rig.workspace.updateSet(
        entryId,
        setId,
        loadText: '80',
        repsText: '8',
        performed: true,
      );

      // 1. Responsive 320/390 widths and 1.0/1.8 text scales with >= 48px touch targets.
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

        await tester.pumpWidget(
          wrap(
            WorkoutSessionEditorPanel(
              controller: rig.workspace,
              catalog: [bench, pushup],
              chooseDate: (_) async => null,
            ),
            textScale: scenario.scale,
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        for (final key in [
          WorkoutSessionEditorPanel.dateButtonKey,
          WorkoutSessionEditorPanel.catalogOptionKey(bench),
          WorkoutSessionEditorPanel.addExerciseButtonKey,
          WorkoutSessionEditorPanel.completeSessionButtonKey,
          WorkoutSessionEditorPanel.saveDraftButtonKey,
          WorkoutSessionEditorPanel.discardEditsButtonKey,
        ]) {
          final finder = find.byKey(key);
          await tester.ensureVisible(finder);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(tester.getSize(finder).height, greaterThanOrEqualTo(48));
        }
      }

      // 2. Real SemanticsAction.tap enabled vs locked (standalone pending/saving).
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          wrap(
            WorkoutSessionEditorPanel(
              controller: rig.workspace,
              catalog: [bench, pushup],
              chooseDate: (_) async => null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        final benchSem = tester.getSemantics(
          find.byKey(WorkoutSessionEditorPanel.catalogOptionKey(bench)),
        );
        expect(
          benchSem.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );
        benchSem.owner!.performAction(benchSem.id, SemanticsAction.tap);
        await tester.pumpAndSettle();

        final addExSem = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutSessionEditorPanel.addExerciseButtonKey),
            matching: find.byType(OutlinedButton),
          ),
        );
        expect(
          addExSem.getSemanticsData().hasAction(SemanticsAction.tap),
          isTrue,
        );

        // Enter saving phase standalone -> all fields/actions locked & semantics tap false.
        final preview = await rig.workspace.prepareSave(
          target: WorkoutStatus.completed,
        );
        final saveGate = Completer<void>();
        rig.gateway.saveGate = saveGate;
        final saving = rig.workspace.confirm(preview!);
        await tester.pump();

        expect(
          find.byKey(WorkoutSessionEditorPanel.standaloneStatusKey),
          findsOneWidget,
        );
        expect(
          tester
              .widget<TextField>(
                find.byKey(WorkoutSessionEditorPanel.titleFieldKey),
              )
              .enabled,
          isFalse,
        );
        final lockedBenchSem = tester.getSemantics(
          find.byKey(WorkoutSessionEditorPanel.catalogOptionKey(bench)),
        );
        final lockedCompleteSem = tester.getSemantics(
          find.descendant(
            of: find.byKey(WorkoutSessionEditorPanel.completeSessionButtonKey),
            matching: find.byType(FilledButton),
          ),
        );
        expect(
          lockedBenchSem.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );
        expect(
          lockedCompleteSem.getSemanticsData().hasAction(SemanticsAction.tap),
          isFalse,
        );

        saveGate.complete();
        await saving;
        await tester.pumpAndSettle();
      } finally {
        handle.dispose();
      }
    },
  );
}

class _OnOwnedDialogRemoved extends NavigatorObserver {
  _OnOwnedDialogRemoved(this.callback);
  final VoidCallback callback;
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (route is DialogRoute<bool>) callback();
    super.didRemove(route, previousRoute);
  }
}
