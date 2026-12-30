import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_exercise_card.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';

void main() {
  Widget wrap(Widget child, {double textScale = 1.0}) {
    return MaterialApp(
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

  Map<String, WorkoutSetValidation> validateAll(
    List<WorkoutSetInput> sets, {
    bool requireComplete = true,
  }) => {
    for (final s in sets) s.id: s.validate(requireComplete: requireComplete),
  };

  WorkoutExerciseDraft benchDraft(List<WorkoutSetInput> sets) =>
      WorkoutExerciseDraft(
        entryId: 'entry-bench-1',
        exerciseId: 'noura-ex-bench-barbell-v1',
        displayName: 'Đẩy ngực với thanh đòn',
        basisId: 'barbell-total-v1',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
        sets: sets,
      );

  testWidgets('forwards stable set IDs and exact payloads across two rows', (
    tester,
  ) async {
    final loadEvents = <(String, String)>[];
    final repsEvents = <(String, String)>[];
    final kindEvents = <(String, WorkoutSetKind)>[];
    final performedEvents = <(String, bool)>[];
    final duplicateEvents = <String>[];
    final deleteEvents = <String>[];
    var addCount = 0;

    final sets = [
      const WorkoutSetInput(
        id: 'set-1',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.warmup,
        performed: true,
        loadText: '20',
        repsText: '10',
      ),
      const WorkoutSetInput(
        id: 'set-2',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.working,
        performed: false,
        loadText: '80',
        repsText: '8',
      ),
    ];

    await tester.pumpWidget(
      wrap(
        WorkoutExerciseCard(
          input: benchDraft(sets),
          basisLabel: 'Thanh đòn (tổng tải)',
          validations: validateAll(sets),
          onLoadChanged: (id, raw) => loadEvents.add((id, raw)),
          onRepsChanged: (id, raw) => repsEvents.add((id, raw)),
          onKindChanged: (id, kind) => kindEvents.add((id, kind)),
          onPerformedChanged: (id, performed) =>
              performedEvents.add((id, performed)),
          onDuplicate: duplicateEvents.add,
          onDelete: deleteEvents.add,
          onAddSet: () => addCount++,
        ),
      ),
    );

    // Zero mutations on initial build.
    expect(loadEvents, isEmpty);
    expect(repsEvents, isEmpty);
    expect(kindEvents, isEmpty);
    expect(performedEvents, isEmpty);
    expect(duplicateEvents, isEmpty);
    expect(deleteEvents, isEmpty);
    expect(addCount, 0);

    // Header metadata, convention and stable row keys.
    expect(find.text('Đẩy ngực với thanh đòn'), findsOneWidget);
    expect(find.text('Thanh đòn (tổng tải)'), findsOneWidget);
    expect(find.text('Mức tạ mỗi lần'), findsOneWidget);
    expect(find.text('Hai bên'), findsOneWidget);
    await tester.tap(find.text('Mức tạ mỗi lần'));
    await tester.pumpAndSettle();
    expect(find.textContaining('tính cả thanh và bánh tạ'), findsOneWidget);
    expect(find.textContaining('10 kg × 10 lần'), findsOneWidget);
    expect(find.byKey(const ValueKey('set-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('set-2')), findsOneWidget);
    expect(find.text('Hiệp 1'), findsOneWidget);
    expect(find.text('Hiệp 2'), findsOneWidget);
    expect(find.text('Set 1'), findsNothing);
    expect(find.text('Set 2'), findsNothing);
    expect(find.text('Reps'), findsNWidgets(2));

    await tester.enterText(
      find.byKey(WorkoutSetRow.loadFieldKey('set-1')),
      '25,5',
    );
    await tester.ensureVisible(
      find.byKey(WorkoutSetRow.kindToggleKey('set-1')),
    );
    await tester.tap(find.byKey(WorkoutSetRow.kindToggleKey('set-1')));
    await tester.ensureVisible(
      find.byKey(WorkoutSetRow.deleteButtonKey('set-1')),
    );
    await tester.tap(find.byKey(WorkoutSetRow.deleteButtonKey('set-1')));

    await tester.ensureVisible(find.byKey(WorkoutSetRow.repsFieldKey('set-2')));
    await tester.enterText(
      find.byKey(WorkoutSetRow.repsFieldKey('set-2')),
      '10',
    );
    await tester.ensureVisible(
      find.byKey(WorkoutSetRow.performedToggleKey('set-2')),
    );
    await tester.tap(find.byKey(WorkoutSetRow.performedToggleKey('set-2')));
    await tester.ensureVisible(
      find.byKey(WorkoutSetRow.duplicateButtonKey('set-2')),
    );
    await tester.tap(find.byKey(WorkoutSetRow.duplicateButtonKey('set-2')));
    final addFinder = find.byKey(
      WorkoutExerciseCard.addSetButtonKey('entry-bench-1'),
    );
    await tester.ensureVisible(addFinder);
    await tester.tap(addFinder);
    await tester.pump();

    expect(loadEvents, [('set-1', '25,5')]);
    expect(repsEvents, [('set-2', '10')]);
    expect(kindEvents, [('set-1', WorkoutSetKind.working)]);
    expect(performedEvents, [('set-2', true)]);
    expect(duplicateEvents, ['set-2']);
    expect(deleteEvents, ['set-1']);
    expect(addCount, 1);
    // Card does not locally duplicate rows; still renders 2 rows.
    expect(find.byType(WorkoutSetRow), findsNWidgets(2));
  });

  testWidgets('enabled=false locks every row control and Thêm hiệp button', (
    tester,
  ) async {
    var calls = 0;
    final sets = [
      const WorkoutSetInput(
        id: 'set-locked',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.working,
        performed: true,
        loadText: '80',
        repsText: '8',
      ),
    ];

    await tester.pumpWidget(
      wrap(
        WorkoutExerciseCard(
          input: benchDraft(sets),
          basisLabel: 'Thanh đòn (tổng tải)',
          validations: validateAll(sets),
          enabled: false,
          onLoadChanged: (_, _) => calls++,
          onRepsChanged: (_, _) => calls++,
          onKindChanged: (_, _) => calls++,
          onPerformedChanged: (_, _) => calls++,
          onDuplicate: (_) => calls++,
          onDelete: (_) => calls++,
          onAddSet: () => calls++,
        ),
      ),
    );

    expect(
      tester
          .widget<TextField>(
            find.byKey(WorkoutSetRow.loadFieldKey('set-locked')),
          )
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(
            find.byKey(WorkoutSetRow.repsFieldKey('set-locked')),
          )
          .enabled,
      isFalse,
    );

    await tester.tap(find.byKey(WorkoutSetRow.kindToggleKey('set-locked')));
    await tester.tap(
      find.byKey(WorkoutSetRow.performedToggleKey('set-locked')),
    );
    await tester.tap(
      find.byKey(WorkoutSetRow.duplicateButtonKey('set-locked')),
    );
    await tester.tap(find.byKey(WorkoutSetRow.deleteButtonKey('set-locked')));
    final addFinder = find.byKey(
      WorkoutExerciseCard.addSetButtonKey('entry-bench-1'),
    );
    await tester.ensureVisible(addFinder);
    await tester.tap(addFinder);
    await tester.pump();

    expect(calls, 0);
  });

  testWidgets('empty set list shows empty guidance and interactive Thêm hiệp', (
    tester,
  ) async {
    var addCount = 0;

    await tester.pumpWidget(
      wrap(
        WorkoutExerciseCard(
          input: benchDraft(const []),
          basisLabel: 'Thanh đòn (tổng tải)',
          validations: const {},
          onLoadChanged: (_, _) {},
          onRepsChanged: (_, _) {},
          onKindChanged: (_, _) {},
          onPerformedChanged: (_, _) {},
          onDuplicate: (_) {},
          onDelete: (_) {},
          onAddSet: () => addCount++,
        ),
      ),
    );

    expect(find.byType(WorkoutSetRow), findsNothing);
    expect(find.textContaining('Chưa có hiệp nào'), findsOneWidget);
    expect(find.text('Thêm hiệp'), findsOneWidget);

    await tester.tap(
      find.byKey(WorkoutExerciseCard.addSetButtonKey('entry-bench-1')),
    );
    await tester.pump();
    expect(addCount, 1);
  });

  testWidgets('renders reps-only mode, basisLabel and unilateral sides', (
    tester,
  ) async {
    final bwSets = [
      const WorkoutSetInput(
        id: 'bw-set-1',
        mode: WorkoutLoadMode.repsOnly,
        kind: WorkoutSetKind.working,
        performed: true,
        repsText: '12',
      ),
    ];
    final bwDraft = WorkoutExerciseDraft(
      entryId: 'entry-pushup',
      exerciseId: 'noura-ex-pushup-reps-v1',
      displayName: 'Chống đẩy',
      basisId: 'bodyweight-floor-v1',
      side: WorkoutSide.bilateral,
      mode: WorkoutLoadMode.repsOnly,
      sets: bwSets,
    );

    await tester.pumpWidget(
      wrap(
        WorkoutExerciseCard(
          input: bwDraft,
          basisLabel: 'Trọng lượng cơ thể',
          validations: validateAll(bwSets),
          onLoadChanged: (_, _) {},
          onRepsChanged: (_, _) {},
          onKindChanged: (_, _) {},
          onPerformedChanged: (_, _) {},
          onDuplicate: (_) {},
          onDelete: (_) {},
          onAddSet: () {},
        ),
      ),
    );

    expect(find.text('Chống đẩy'), findsOneWidget);
    expect(find.text('Trọng lượng cơ thể'), findsOneWidget);
    expect(find.text('Tự trọng — chỉ đếm số lần'), findsOneWidget);
    expect(find.text('Hai bên'), findsOneWidget);
    expect(find.byKey(WorkoutSetRow.loadFieldKey('bw-set-1')), findsNothing);
    expect(find.byKey(WorkoutSetRow.repsFieldKey('bw-set-1')), findsOneWidget);
    expect(find.textContaining('Không áp dụng'), findsWidgets);

    // Unilateral left/right labels.
    for (final sideCase in [
      (side: WorkoutSide.left, label: 'Trái', text: 'bên trái'),
      (side: WorkoutSide.right, label: 'Phải', text: 'bên phải'),
    ]) {
      final rowSets = [
        const WorkoutSetInput(
          id: 'uni-1',
          mode: WorkoutLoadMode.externalTotal,
          kind: WorkoutSetKind.working,
          performed: true,
          loadText: '20',
          repsText: '10',
        ),
      ];
      final uniDraft = WorkoutExerciseDraft(
        entryId: 'entry-${sideCase.side.name}',
        exerciseId: 'noura-ex-row-dumbbell-v1',
        displayName: 'Kéo tạ đơn một bên',
        basisId: 'dumbbell-single-v1',
        side: sideCase.side,
        mode: WorkoutLoadMode.externalTotal,
        sets: rowSets,
      );
      await tester.pumpWidget(
        wrap(
          WorkoutExerciseCard(
            input: uniDraft,
            basisLabel: 'Tạ đơn 1 tay',
            validations: validateAll(rowSets),
            onLoadChanged: (_, _) {},
            onRepsChanged: (_, _) {},
            onKindChanged: (_, _) {},
            onPerformedChanged: (_, _) {},
            onDuplicate: (_) {},
            onDelete: (_) {},
            onAddSet: () {},
          ),
        ),
      );
      expect(find.text(sideCase.label), findsOneWidget);
      await tester.tap(find.text('Mức tạ mỗi lần'));
      await tester.pumpAndSettle();
      expect(find.textContaining(sideCase.text), findsOneWidget);
      await tester.tap(find.text('Mức tạ mỗi lần'));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('recovers safely on missing validation without hiding errors', (
    tester,
  ) async {
    var deletedId = '';
    final sets = [
      const WorkoutSetInput(
        id: 'set-valid-warn',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.working,
        performed: true,
        loadText: '300.01',
        repsText: '8.5',
      ),
      const WorkoutSetInput(
        id: 'set-missing-val',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.warmup,
        performed: false,
        loadText: '20',
        repsText: '10',
      ),
    ];

    // Supply validation only for the first set; omit the second.
    final partialValidations = {sets[0].id: sets[0].validate()};

    await tester.pumpWidget(
      wrap(
        WorkoutExerciseCard(
          input: benchDraft(sets),
          basisLabel: 'Thanh đòn (tổng tải)',
          validations: partialValidations,
          onLoadChanged: (_, _) {},
          onRepsChanged: (_, _) {},
          onKindChanged: (_, _) {},
          onPerformedChanged: (_, _) {},
          onDuplicate: (_) {},
          onDelete: (id) => deletedId = id,
          onAddSet: () {},
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    // Valid row still renders all caller-supplied errors and warnings.
    expect(find.byKey(const ValueKey('set-valid-warn')), findsOneWidget);
    expect(
      find.text('Số lần phải là số nguyên từ 1 đến 1000.'),
      findsOneWidget,
    );
    expect(find.text('Tải ngoài vượt 300 kg; hãy kiểm tra.'), findsOneWidget);

    // Missing-validation set is not hidden and renders disabled placeholder.
    expect(
      find.byKey(WorkoutExerciseCard.missingValidationKey('set-missing-val')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('set-missing-val')), findsNothing);
    expect(find.textContaining('set-missing-val'), findsNothing);
    expect(find.text('Hiệp 2'), findsOneWidget);
    expect(find.textContaining('tạm khóa'), findsOneWidget);

    // Valid row remains interactive.
    await tester.tap(
      find.byKey(WorkoutSetRow.deleteButtonKey('set-valid-warn')),
    );
    await tester.pump();
    expect(deletedId, 'set-valid-warn');
  });

  testWidgets('preserves state on reorder with stable keys and no crossover', (
    tester,
  ) async {
    var callbacks = 0;
    const setA = WorkoutSetInput(
      id: 'set-a',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '80.5',
      repsText: '8',
    );
    const setB = WorkoutSetInput(
      id: 'set-b',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '85',
      repsText: '5',
    );

    var ordered = [setA, setB];
    late StateSetter setParentState;

    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            setParentState = setState;
            return WorkoutExerciseCard(
              input: benchDraft(ordered),
              basisLabel: 'Thanh đòn (tổng tải)',
              validations: validateAll(ordered),
              onLoadChanged: (_, _) => callbacks++,
              onRepsChanged: (_, _) => callbacks++,
              onKindChanged: (_, _) => callbacks++,
              onPerformedChanged: (_, _) => callbacks++,
              onDuplicate: (_) => callbacks++,
              onDelete: (_) => callbacks++,
              onAddSet: () => callbacks++,
            );
          },
        ),
      ),
    );

    final loadAController = tester
        .widget<TextField>(find.byKey(WorkoutSetRow.loadFieldKey('set-a')))
        .controller!;
    loadAController.selection = const TextSelection.collapsed(offset: 2);

    // Reorder [setA, setB] -> [setB, setA].
    setParentState(() {
      ordered = [setB, setA];
    });
    await tester.pump();

    final afterLoadAController = tester
        .widget<TextField>(find.byKey(WorkoutSetRow.loadFieldKey('set-a')))
        .controller!;
    final afterLoadBController = tester
        .widget<TextField>(find.byKey(WorkoutSetRow.loadFieldKey('set-b')))
        .controller!;
    expect(afterLoadAController, same(loadAController));
    expect(afterLoadAController.text, '80.5');
    expect(
      afterLoadAController.selection,
      const TextSelection.collapsed(offset: 2),
    );
    expect(afterLoadBController.text, '85');
    expect(
      tester.widget<WorkoutSetRow>(find.byKey(const ValueKey('set-b'))).label,
      'Hiệp 1',
    );
    expect(
      tester.widget<WorkoutSetRow>(find.byKey(const ValueKey('set-a'))).label,
      'Hiệp 2',
    );
    expect(callbacks, 0);
  });

  testWidgets('supports 320/390 widths, 1.8 text scale and 48px tap targets', (
    tester,
  ) async {
    final sets = [
      const WorkoutSetInput(
        id: 'resp-1',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.working,
        performed: true,
        loadText: '300.01',
        repsText: '31',
      ),
    ];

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
          WorkoutExerciseCard(
            input: benchDraft(sets),
            basisLabel: 'Thanh đòn (tổng tải bao gồm thanh)',
            validations: validateAll(sets),
            onLoadChanged: (_, _) {},
            onRepsChanged: (_, _) {},
            onKindChanged: (_, _) {},
            onPerformedChanged: (_, _) {},
            onDuplicate: (_) {},
            onDelete: (_) {},
            onAddSet: () {},
          ),
          textScale: scenario.scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      final addFinder = find.byKey(
        WorkoutExerciseCard.addSetButtonKey('entry-bench-1'),
      );
      await tester.ensureVisible(addFinder);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(tester.getSize(addFinder).height, greaterThanOrEqualTo(48));

      for (final key in [
        WorkoutSetRow.kindToggleKey('resp-1'),
        WorkoutSetRow.performedToggleKey('resp-1'),
        WorkoutSetRow.duplicateButtonKey('resp-1'),
        WorkoutSetRow.deleteButtonKey('resp-1'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    }
  });

  testWidgets(
    'exposes semantic tap actions and distinguishes repeated display names',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        final leftSets = [
          const WorkoutSetInput(
            id: 'set-left-1',
            mode: WorkoutLoadMode.externalTotal,
            kind: WorkoutSetKind.working,
            performed: false,
            loadText: '20',
            repsText: '10',
          ),
        ];
        final rightSets = [
          const WorkoutSetInput(
            id: 'set-right-1',
            mode: WorkoutLoadMode.externalTotal,
            kind: WorkoutSetKind.working,
            performed: true,
            loadText: '20',
            repsText: '10',
          ),
        ];

        final leftDraft = WorkoutExerciseDraft(
          entryId: 'entry-left',
          exerciseId: 'noura-ex-row-dumbbell-v1',
          displayName: 'Kéo tạ đơn một bên',
          basisId: 'dumbbell-single-v1',
          side: WorkoutSide.left,
          mode: WorkoutLoadMode.externalTotal,
          sets: leftSets,
        );
        final rightDraft = WorkoutExerciseDraft(
          entryId: 'entry-right',
          exerciseId: 'noura-ex-row-dumbbell-v1',
          displayName: 'Kéo tạ đơn một bên',
          basisId: 'dumbbell-single-v1',
          side: WorkoutSide.right,
          mode: WorkoutLoadMode.externalTotal,
          sets: rightSets,
        );

        final kindCalls = <(String, WorkoutSetKind)>[];
        final performedCalls = <(String, bool)>[];
        final duplicateCalls = <String>[];
        final deleteCalls = <String>[];
        var leftAddCalls = 0;

        for (final enabled in [true, false]) {
          await tester.pumpWidget(
            wrap(
              Column(
                children: [
                  WorkoutExerciseCard(
                    input: leftDraft,
                    basisLabel: 'Tạ đơn 1 tay',
                    validations: validateAll(leftSets),
                    enabled: enabled,
                    onLoadChanged: (_, _) {},
                    onRepsChanged: (_, _) {},
                    onKindChanged: (id, kind) => kindCalls.add((id, kind)),
                    onPerformedChanged: (id, value) =>
                        performedCalls.add((id, value)),
                    onDuplicate: duplicateCalls.add,
                    onDelete: deleteCalls.add,
                    onAddSet: () => leftAddCalls++,
                  ),
                  const SizedBox(height: 16),
                  WorkoutExerciseCard(
                    input: rightDraft,
                    basisLabel: 'Tạ đơn 1 tay',
                    validations: validateAll(rightSets),
                    enabled: enabled,
                    onLoadChanged: (_, _) {},
                    onRepsChanged: (_, _) {},
                    onKindChanged: (_, _) {},
                    onPerformedChanged: (_, _) {},
                    onDuplicate: (_) {},
                    onDelete: (_) {},
                    onAddSet: () {},
                  ),
                ],
              ),
            ),
          );

          // Repeated display names stay distinguishable in semantics context.
          final leftRowGroup = tester.getSemantics(
            find.byKey(WorkoutExerciseCard.setRowContainerKey('set-left-1')),
          );
          final rightRowGroup = tester.getSemantics(
            find.byKey(WorkoutExerciseCard.setRowContainerKey('set-right-1')),
          );
          expect(leftRowGroup.label, contains('Trái'));
          expect(leftRowGroup.label, isNot(contains('entry-left')));
          expect(leftRowGroup.label, isNot(contains('set-left-1')));
          expect(rightRowGroup.label, contains('Phải'));
          expect(rightRowGroup.label, isNot(contains('entry-right')));
          expect(rightRowGroup.label, isNot(contains('set-right-1')));
          expect(leftRowGroup.label, isNot(equals(rightRowGroup.label)));

          // Verify real SemanticsAction.tap on card + child row controls.
          final addButtonSemantics = tester.getSemantics(
            find.descendant(
              of: find.byKey(WorkoutExerciseCard.addSetButtonKey('entry-left')),
              matching: find.byType(OutlinedButton),
            ),
          );
          final kindSemantics = tester.getSemantics(
            find.byKey(WorkoutSetRow.kindToggleKey('set-left-1')),
          );
          final performedSemantics = tester.getSemantics(
            find.byKey(WorkoutSetRow.performedToggleKey('set-left-1')),
          );
          final duplicateSemantics = tester.getSemantics(
            find.byKey(WorkoutSetRow.duplicateButtonKey('set-left-1')),
          );
          final deleteSemantics = tester.getSemantics(
            find.byKey(WorkoutSetRow.deleteButtonKey('set-left-1')),
          );

          for (final node in [
            addButtonSemantics,
            kindSemantics,
            performedSemantics,
            duplicateSemantics,
            deleteSemantics,
          ]) {
            expect(
              node.getSemanticsData().hasAction(SemanticsAction.tap),
              enabled,
            );
          }

          if (enabled) {
            addButtonSemantics.owner!.performAction(
              addButtonSemantics.id,
              SemanticsAction.tap,
            );
            kindSemantics.owner!.performAction(
              kindSemantics.id,
              SemanticsAction.tap,
            );
            performedSemantics.owner!.performAction(
              performedSemantics.id,
              SemanticsAction.tap,
            );
            duplicateSemantics.owner!.performAction(
              duplicateSemantics.id,
              SemanticsAction.tap,
            );
            deleteSemantics.owner!.performAction(
              deleteSemantics.id,
              SemanticsAction.tap,
            );
            await tester.pump();
          }
        }

        expect(leftAddCalls, 1);
        expect(kindCalls, [('set-left-1', WorkoutSetKind.warmup)]);
        expect(performedCalls, [('set-left-1', true)]);
        expect(duplicateCalls, ['set-left-1']);
        expect(deleteCalls, ['set-left-1']);
      } finally {
        handle.dispose();
      }
    },
  );
}
