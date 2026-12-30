import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_page.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_exercise_card.dart';
import 'package:noura/features/workout/presentation/widgets/workout_history_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';

import '../../helpers/m6_capture.dart';
import 'workout_workspace_controller_test.dart' as harness;

void main() {
  testWidgets('Tập luyện · xem lịch sử, tạo buổi và ghi hiệp trên điện thoại', (
    tester,
  ) async {
    await loadM6Fonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final rig = harness.Rig(), workspace = rig.workspace;
    addTearDown(workspace.dispose);
    final catalog = [
      for (final (id, name, equipment) in [
        ('bench', 'Đẩy ngực với thanh đòn', 'Tổng thanh đòn và bánh tạ (kg)'),
        ('squat', 'Squat với thanh đòn', 'Tổng thanh đòn và bánh tạ (kg)'),
        ('row', 'Kéo tạ đơn một bên', 'Tạ đơn của bên đang ghi (kg)'),
        ('pushup', 'Chống đẩy', 'Chỉ đếm số lần'),
      ])
        WorkoutCatalogOption(
          exerciseId: id,
          displayName: name,
          basisId: 'basis-$id',
          basisLabel: equipment,
          catalogVersion: 'v1',
          mode: id == 'pushup'
              ? WorkoutLoadMode.repsOnly
              : WorkoutLoadMode.externalTotal,
          allowedSides: id == 'row'
              ? const {WorkoutSide.left, WorkoutSide.right}
              : const {WorkoutSide.bilateral},
        ),
    ];
    for (var i = 0; i < 3; i++) {
      final session = WorkoutSession(
        id: 'fixture-session-$i',
        ownerId: 'A',
        date: WorkoutDate.parse(['2026-12-02', '2026-11-30', '2026-11-28'][i]),
        timezoneIana: 'Asia/Ho_Chi_Minh',
        createdAt: DateTime.utc(2026, 12, 2).subtract(Duration(days: i * 2)),
        status: WorkoutStatus.completed,
        exercises: [
          for (final option in catalog.take(2))
            WorkoutExercise(
              entryId: 'entry-$i-${option.exerciseId}',
              exerciseId: option.exerciseId,
              displayName: option.displayName,
              basisId: option.basisId,
              side: WorkoutSide.bilateral,
              mode: option.mode,
              sets: [
                for (var j = 0; j < 3; j++)
                  WorkoutSet(
                    id: 'fixture-$i-${option.exerciseId}-$j',
                    kind: WorkoutSetKind.working,
                    performed: true,
                    reps: 8 - j,
                    load: WorkoutLoad.parse(
                      '${(option == catalog.first ? 60 : 80) - i * 5}',
                    ),
                  ),
              ],
            ),
        ],
      );
      rig.reader.rows.add(session);
    }
    await workspace.bindAuth(harness.auth('A'), harness.a);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: NouraPage(
            title: 'Tập luyện',
            showBackButton: true,
            actions: [
              IconButton(
                tooltip: 'Múi giờ tài khoản',
                onPressed: () {},
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
            child: WorkoutWorkspaceView(
              controller: workspace,
              catalog: catalog,
              exerciseLabels: {
                for (final entry in rig.reader.rows.first.exercises)
                  entry.key: entry.displayName,
              },
              newSessionDefaults: () => WorkoutNewSessionDefaults(
                date: WorkoutDate.parse('2026-12-03'),
                timezoneIana: 'Asia/Ho_Chi_Minh',
              ),
              chooseDate: (_) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(WorkoutHistoryPanel.summaryCardKey), findsOneWidget);
    expect(find.textContaining('fixture-session'), findsNothing);
    expect(find.text('8.190,00 kg·lần'), findsOneWidget);
    expect(
      find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey).hitTestable(),
      findsOneWidget,
    );
    await captureM6(tester, 'workout-history');
    final guide = find.byKey(const Key('workout-beginner-guide'));
    await tester.tap(guide);
    await tester.pumpAndSettle();
    expect(find.text('Hiệp và số lần'), findsOneWidget);
    await captureM6(tester, 'workout-beginner');
    await tester.ensureVisible(find.text('Khám phá bài tập'));
    await tester.tap(find.text('Khám phá bài tập'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: guide, matching: find.text('Chống đẩy')),
      findsOneWidget,
    );
    await Scrollable.ensureVisible(
      tester.element(find.text('Khám phá bài tập')),
      alignment: 0.08,
    );
    await tester.pumpAndSettle();
    await captureM6(tester, 'workout-discover');
    final pushUp = find.descendant(of: guide, matching: find.text('Chống đẩy'));
    await tester.ensureVisible(pushUp);
    await tester.tap(pushUp);
    await tester.pumpAndSettle();
    await Scrollable.ensureVisible(tester.element(pushUp), alignment: 0.23);
    await tester.pumpAndSettle();
    await captureM6(tester, 'workout-illustration');
    await tester.tap(pushUp);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Các kiểu tập và kỷ lục'));
    await tester.tap(find.text('Các kiểu tập và kỷ lục'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: guide, matching: find.text('Tổng khối lượng tập')),
      findsOneWidget,
    );
    await tester.ensureVisible(find.text('Lần đầu ghi buổi tập?'));
    await tester.tap(find.text('Lần đầu ghi buổi tập?'));
    await tester.pumpAndSettle();
    Future<void> tap(Key key) async {
      final target = find.byKey(key);
      if (target.hitTestable().evaluate().isEmpty) {
        await tester.ensureVisible(target);
      }
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(WorkoutWorkspaceFrame.newSessionButtonKey);
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    expect(
      find.byKey(WorkoutSessionEditorPanel.titleFieldKey).hitTestable(),
      findsOneWidget,
    );
    await captureM6(tester, 'workout-new');
    await tap(WorkoutSessionEditorPanel.catalogOptionKey(catalog.first));
    await Scrollable.ensureVisible(
      tester.element(
        find.byKey(WorkoutSessionEditorPanel.catalogOptionKey(catalog.first)),
      ),
      alignment: 0.18,
    );
    await tester.pumpAndSettle();
    await captureM6(tester, 'workout-catalog');
    await tap(WorkoutSessionEditorPanel.addExerciseButtonKey);
    final entry = workspace.state.editor.draft!.exercises.single;
    await tap(WorkoutExerciseCard.addSetButtonKey(entry.entryId));
    final row = workspace.state.editor.draft!.exercises.single.sets.single;
    await tester.enterText(
      find.byKey(WorkoutSetRow.loadFieldKey(row.id)),
      '10',
    );
    await tester.pump();
    await tester.enterText(
      find.byKey(WorkoutSetRow.repsFieldKey(row.id)),
      '10',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(
      workspace.state.editor.draft!.exercises.single.sets.single.repsText,
      '10',
    );
    await tap(WorkoutSetRow.performedToggleKey(row.id));
    expect(
      workspace.state.editor.draft!.exercises.single.sets.single.performed,
      isTrue,
    );
    expect(rig.gateway.writes, 0);
    expect(
      workspace.state.editor.draft!.exercises.single.sets.single.loadText,
      '10',
    );
    expect(find.text('Kg mỗi lần'), findsOneWidget);
    expect(find.text('Số lần'), findsOneWidget);
    expect(find.textContaining('kg·lần'), findsNothing);
    await Scrollable.ensureVisible(
      tester.element(find.byType(WorkoutExerciseCard)),
      alignment: 0.1,
    );
    await tester.pumpAndSettle();
    await captureM6(tester, 'workout-set');
    await tap(WorkoutSessionEditorPanel.completeSessionButtonKey);
    expect(
      find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
      findsOneWidget,
    );
    expect(
      workspace.state.editor.preview!.validation.summary!.externalVolumeDecimal,
      '100.00',
    );
    expect(find.textContaining('kg·lần'), findsNothing);
    expect(rig.gateway.writes, 0);
    // F13: 10 kg vs a daily median of 55 kg, only one confirmation.
    final hint = find.textContaining('Trung vị mức tạ');
    expect(hint, findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    await tap(WorkoutSessionEditorPanel.guardDialogCancelKey);
    expect(rig.gateway.writes, 0);
    expect(hint, findsNothing);
    await tap(WorkoutSessionEditorPanel.completeSessionButtonKey);
    expect(hint, findsOneWidget);
    await tap(WorkoutSessionEditorPanel.guardDialogCancelKey);
    expect(rig.gateway.writes, 0);
    workspace.updateSet(entry.entryId, row.id, loadText: '55');
    await tester.pumpAndSettle();
    await tap(WorkoutSessionEditorPanel.completeSessionButtonKey);
    expect(hint, findsNothing);
    expect(
      find.byKey(WorkoutSessionEditorPanel.saveConfirmDialogKey),
      findsOneWidget,
    );
    await tap(WorkoutSessionEditorPanel.guardDialogCancelKey);
    expect(rig.gateway.writes, 0);
    workspace.updateSet(entry.entryId, row.id, loadText: '10');
    await tester.pumpAndSettle();
    await tap(WorkoutSessionEditorPanel.completeSessionButtonKey);
    expect(hint, findsOneWidget);
    final yes = find.byKey(WorkoutSessionEditorPanel.guardDialogApproveKey);
    await tester.ensureVisible(yes);
    await tester.tap(yes);
    await tester.tap(yes, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(rig.gateway.writes, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
