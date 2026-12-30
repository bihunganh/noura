import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';

void main() {
  Widget wrap(
    Widget child, {
    double textScale = 1.0,
    EdgeInsets padding = const EdgeInsets.all(16),
  }) {
    return MaterialApp(
      theme: NouraTheme.light,
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(padding: padding, child: child),
            ),
          ),
        ),
      ),
    );
  }

  WorkoutSetValidation validEmptyDraft({
    String id = 'set-1',
    WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
    WorkoutSetKind kind = WorkoutSetKind.working,
    bool performed = true,
  }) {
    return WorkoutSetInput(
      id: id,
      mode: mode,
      kind: kind,
      performed: performed,
    ).validate(requireComplete: false);
  }

  testWidgets('keeps empty fields empty and fires no callbacks on build', (
    tester,
  ) async {
    var calls = 0;
    const input = WorkoutSetInput(
      id: 's-empty',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
    );

    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: input,
          validation: validEmptyDraft(id: 's-empty'),
          label: 'Hiệp 1',
          onLoadChanged: (_) => calls++,
          onRepsChanged: (_) => calls++,
          onKindChanged: (_) => calls++,
          onPerformedChanged: (_) => calls++,
          onDuplicate: () => calls++,
          onDelete: () => calls++,
        ),
      ),
    );

    final loadField = tester.widget<TextField>(
      find.byKey(WorkoutSetRow.loadFieldKey('s-empty')),
    );
    final repsField = tester.widget<TextField>(
      find.byKey(WorkoutSetRow.repsFieldKey('s-empty')),
    );
    expect(loadField.controller!.text, '');
    expect(repsField.controller!.text, '');
    expect(calls, 0);
    await tester.tap(find.byKey(WorkoutSetRow.loadFieldKey('s-empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Đóng'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    await tester.tap(find.byKey(WorkoutSetRow.repsFieldKey('s-empty')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12 reps'));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(repsField.controller!.text, '12');
  });

  testWidgets('emits exact callback payloads and duplicate fires once', (
    tester,
  ) async {
    String? loadChanged;
    String? repsChanged;
    WorkoutSetKind? kindChanged;
    bool? performedChanged;
    var duplicateCount = 0;
    var deleteCount = 0;

    const input = WorkoutSetInput(
      id: 'set-a1',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '80',
      repsText: '8',
    );

    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: input,
          validation: input.validate(),
          label: 'Hiệp 1',
          onLoadChanged: (v) => loadChanged = v,
          onRepsChanged: (v) => repsChanged = v,
          onKindChanged: (v) => kindChanged = v,
          onPerformedChanged: (v) => performedChanged = v,
          onDuplicate: () => duplicateCount++,
          onDelete: () => deleteCount++,
        ),
      ),
    );

    await tester.enterText(
      find.byKey(WorkoutSetRow.loadFieldKey('set-a1')),
      '82,5',
    );
    await tester.enterText(
      find.byKey(WorkoutSetRow.repsFieldKey('set-a1')),
      '10',
    );
    await tester.tap(find.byKey(WorkoutSetRow.kindToggleKey('set-a1')));
    await tester.tap(find.byKey(WorkoutSetRow.performedToggleKey('set-a1')));
    await tester.tap(find.byTooltip('Nhân bản hiệp'));
    await tester.tap(find.byTooltip('Xóa hiệp'));
    await tester.pump();

    expect(loadChanged, '82,5');
    expect(repsChanged, '10');
    expect(kindChanged, WorkoutSetKind.warmup);
    expect(performedChanged, isFalse);
    expect(duplicateCount, 1);
    expect(deleteCount, 1);
  });

  testWidgets('preserves cursor on same-text rebuild and refreshes on replace', (
    tester,
  ) async {
    var callbackCount = 0;
    var currentInput = const WorkoutSetInput(
      id: 'set-cursor',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '80.5',
      repsText: '10',
    );
    late StateSetter rebuildParent;

    await tester.pumpWidget(
      wrap(
        StatefulBuilder(
          builder: (context, setState) {
            rebuildParent = setState;
            return WorkoutSetRow(
              input: currentInput,
              validation: currentInput.validate(),
              label: 'Hiệp 1',
              onLoadChanged: (_) => callbackCount++,
              onRepsChanged: (_) => callbackCount++,
              onKindChanged: (_) => callbackCount++,
              onPerformedChanged: (_) => callbackCount++,
              onDuplicate: () => callbackCount++,
              onDelete: () => callbackCount++,
            );
          },
        ),
      ),
    );

    final loadFinder = find.byKey(WorkoutSetRow.loadFieldKey('set-cursor'));
    final loadController = tester.widget<TextField>(loadFinder).controller!;
    loadController.selection = const TextSelection.collapsed(offset: 2);

    // Parent rebuild with identical loadText preserves cursor and fires nothing.
    rebuildParent(() {
      currentInput = const WorkoutSetInput(
        id: 'set-cursor',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.warmup,
        performed: true,
        loadText: '80.5',
        repsText: '10',
      );
    });
    await tester.pump();
    expect(loadController.text, '80.5');
    expect(loadController.selection, const TextSelection.collapsed(offset: 2));
    expect(callbackCount, 0);

    // Caller replaces text externally; displayed value updates without callbacks.
    rebuildParent(() {
      currentInput = const WorkoutSetInput(
        id: 'set-cursor',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.working,
        performed: true,
        loadText: '90.00',
        repsText: '5',
      );
    });
    await tester.pump();
    expect(loadController.text, '90.00');
    expect(
      tester
          .widget<TextField>(
            find.byKey(WorkoutSetRow.repsFieldKey('set-cursor')),
          )
          .controller!
          .text,
      '5',
    );
    expect(callbackCount, 0);
  });

  testWidgets('repsOnly hides load field, states volume N/A, surfaces error', (
    tester,
  ) async {
    const cleanInput = WorkoutSetInput(
      id: 'bw-1',
      mode: WorkoutLoadMode.repsOnly,
      kind: WorkoutSetKind.working,
      performed: true,
      repsText: '12',
    );

    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: cleanInput,
          validation: cleanInput.validate(),
          label: 'Chống đẩy • Hiệp 1',
          onLoadChanged: (_) {},
          onRepsChanged: (_) {},
          onKindChanged: (_) {},
          onPerformedChanged: (_) {},
          onDuplicate: () {},
          onDelete: () {},
        ),
      ),
    );

    expect(find.byKey(WorkoutSetRow.loadFieldKey('bw-1')), findsNothing);
    expect(find.byKey(WorkoutSetRow.repsFieldKey('bw-1')), findsOneWidget);
    expect(find.textContaining('Không áp dụng'), findsOneWidget);

    // If caller passes a contract load error in repsOnly mode, surface it.
    const invalidBw = WorkoutSetInput(
      id: 'bw-1',
      mode: WorkoutLoadMode.repsOnly,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '10',
      repsText: '12',
    );
    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: invalidBw,
          validation: invalidBw.validate(),
          label: 'Chống đẩy • Hiệp 1',
          onLoadChanged: (_) {},
          onRepsChanged: (_) {},
          onKindChanged: (_) {},
          onPerformedChanged: (_) {},
          onDuplicate: () {},
          onDelete: () {},
        ),
      ),
    );
    expect(find.byKey(WorkoutSetRow.loadFieldKey('bw-1')), findsNothing);
    expect(find.text('Hiệp tự trọng không có tải ngoài.'), findsOneWidget);
  });

  testWidgets('renders only contract-supplied errors and warnings', (
    tester,
  ) async {
    // Malformed raw text with a clean validation object shows no local errors.
    const malformedInput = WorkoutSetInput(
      id: 's-raw',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '12.345',
      repsText: '8.5',
    );
    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: malformedInput,
          validation: validEmptyDraft(id: 's-raw'),
          label: 'Hiệp 1',
          onLoadChanged: (_) {},
          onRepsChanged: (_) {},
          onKindChanged: (_) {},
          onPerformedChanged: (_) {},
          onDuplicate: () {},
          onDelete: () {},
        ),
      ),
    );
    expect(find.text('Nhập kg với tối đa 2 chữ số thập phân.'), findsNothing);
    expect(find.text('Số lần phải là số nguyên từ 1 đến 1000.'), findsNothing);

    // Passing contract validation displays both field errors.
    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: malformedInput,
          validation: malformedInput.validate(),
          label: 'Hiệp 1',
          onLoadChanged: (_) {},
          onRepsChanged: (_) {},
          onKindChanged: (_) {},
          onPerformedChanged: (_) {},
          onDuplicate: () {},
          onDelete: () {},
        ),
      ),
    );
    expect(find.text('Nhập kg với tối đa 2 chữ số thập phân.'), findsOneWidget);
    expect(
      find.text('Số lần phải là số nguyên từ 1 đến 1000.'),
      findsOneWidget,
    );

    // Passing warning fixture (300,01 kg, 31 reps) displays both warning texts.
    const warnInput = WorkoutSetInput(
      id: 's-warn',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '300.01',
      repsText: '31',
    );
    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: warnInput,
          validation: warnInput.validate(),
          label: 'Hiệp 2',
          onLoadChanged: (_) {},
          onRepsChanged: (_) {},
          onKindChanged: (_) {},
          onPerformedChanged: (_) {},
          onDuplicate: () {},
          onDelete: () {},
        ),
      ),
    );
    expect(find.text('Tải ngoài vượt 300 kg; hãy kiểm tra.'), findsOneWidget);
    expect(find.text('Số lần vượt 30; hãy kiểm tra.'), findsOneWidget);
  });

  testWidgets('enabled=false blocks all interactive controls', (tester) async {
    var calls = 0;
    const input = WorkoutSetInput(
      id: 's-lock',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.working,
      performed: true,
      loadText: '80',
      repsText: '8',
    );

    await tester.pumpWidget(
      wrap(
        WorkoutSetRow(
          input: input,
          validation: input.validate(),
          enabled: false,
          label: 'Hiệp khóa',
          onLoadChanged: (_) => calls++,
          onRepsChanged: (_) => calls++,
          onKindChanged: (_) => calls++,
          onPerformedChanged: (_) => calls++,
          onDuplicate: () => calls++,
          onDelete: () => calls++,
        ),
      ),
    );

    expect(
      tester
          .widget<TextField>(find.byKey(WorkoutSetRow.loadFieldKey('s-lock')))
          .enabled,
      isFalse,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(WorkoutSetRow.repsFieldKey('s-lock')))
          .enabled,
      isFalse,
    );

    await tester.tap(find.byKey(WorkoutSetRow.kindToggleKey('s-lock')));
    await tester.tap(find.byKey(WorkoutSetRow.performedToggleKey('s-lock')));
    await tester.tap(find.byKey(WorkoutSetRow.duplicateButtonKey('s-lock')));
    await tester.tap(find.byKey(WorkoutSetRow.deleteButtonKey('s-lock')));
    await tester.pump();

    expect(calls, 0);
  });

  testWidgets('adapts at 320/390 widths and 1.8 text scale with 48px targets', (
    tester,
  ) async {
    const input = WorkoutSetInput(
      id: 's-resp',
      mode: WorkoutLoadMode.externalTotal,
      kind: WorkoutSetKind.warmup,
      performed: false,
      loadText: '300.01',
      repsText: '31',
    );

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
          WorkoutSetRow(
            input: input,
            validation: input.validate(),
            label: 'Đẩy ngực với thanh đòn • Hiệp 1',
            onLoadChanged: (_) {},
            onRepsChanged: (_) {},
            onKindChanged: (_) {},
            onPerformedChanged: (_) {},
            onDuplicate: () {},
            onDelete: () {},
          ),
          textScale: scenario.scale,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      for (final key in [
        WorkoutSetRow.kindToggleKey('s-resp'),
        WorkoutSetRow.performedToggleKey('s-resp'),
        WorkoutSetRow.duplicateButtonKey('s-resp'),
        WorkoutSetRow.deleteButtonKey('s-resp'),
      ]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
    }
  });

  testWidgets(
    'screen reader can activate both toggles exactly once, only when enabled',
    (tester) async {
      final handle = tester.ensureSemantics();
      try {
        const input = WorkoutSetInput(
          id: 's-talkback',
          mode: WorkoutLoadMode.externalTotal,
          kind: WorkoutSetKind.working,
          performed: true,
        );
        var kindCalls = 0;
        var performedCalls = 0;
        for (final enabled in [true, false]) {
          await tester.pumpWidget(
            wrap(
              WorkoutSetRow(
                input: input,
                validation: input.validate(requireComplete: false),
                label: 'Hiệp 1',
                enabled: enabled,
                onLoadChanged: (_) {},
                onRepsChanged: (_) {},
                onKindChanged: (value) {
                  expect(value, WorkoutSetKind.warmup);
                  kindCalls++;
                },
                onPerformedChanged: (value) {
                  expect(value, isFalse);
                  performedCalls++;
                },
                onDuplicate: () {},
                onDelete: () {},
              ),
            ),
          );
          final kind = tester.getSemantics(
            find.byKey(WorkoutSetRow.kindToggleKey(input.id)),
          );
          final performed = tester.getSemantics(
            find.byKey(WorkoutSetRow.performedToggleKey(input.id)),
          );
          expect(
            kind.getSemanticsData().hasAction(SemanticsAction.tap),
            enabled,
          );
          expect(
            performed.getSemanticsData().hasAction(SemanticsAction.tap),
            enabled,
          );
          if (enabled) {
            kind.owner!.performAction(kind.id, SemanticsAction.tap);
            performed.owner!.performAction(performed.id, SemanticsAction.tap);
            await tester.pump();
          }
        }
        expect(kindCalls, 1);
        expect(performedCalls, 1);
      } finally {
        handle.dispose();
      }
    },
  );

  testWidgets('exposes readable Vietnamese semantics for toggles and actions', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    try {
      const input = WorkoutSetInput(
        id: 's-sem',
        mode: WorkoutLoadMode.externalTotal,
        kind: WorkoutSetKind.warmup,
        performed: false,
        loadText: '20',
        repsText: '10',
      );

      await tester.pumpWidget(
        wrap(
          WorkoutSetRow(
            input: input,
            validation: input.validate(),
            label: 'Hiệp 1',
            onLoadChanged: (_) {},
            onRepsChanged: (_) {},
            onKindChanged: (_) {},
            onPerformedChanged: (_) {},
            onDuplicate: () {},
            onDelete: () {},
          ),
        ),
      );

      expect(find.bySemanticsLabel('Loại hiệp: Khởi động'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Trạng thái thực hiện: Chưa thực hiện'),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Nhân bản hiệp'), findsOneWidget);
      expect(find.bySemanticsLabel('Xóa hiệp'), findsOneWidget);
    } finally {
      handle.dispose();
    }
  });
}
