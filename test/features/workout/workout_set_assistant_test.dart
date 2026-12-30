import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_assistant.dart';

import 'workout_workspace_controller_test.dart' as harness;

void main() {
  Widget screen(Widget child) => MaterialApp(
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
  Finder field() => find.descendant(
    of: find.byType(WorkoutSetAssistant),
    matching: find.byType(TextField),
  );

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  for (final mode in WorkoutLoadMode.values) {
    testWidgets('Local set helper validates mode and inserts once · $mode', (
      tester,
    ) async {
      final staged = <WorkingSetInput>[];
      final reps = mode == WorkoutLoadMode.repsOnly;
      await tester.pumpWidget(
        screen(
          WorkoutSetAssistant(
            mode: mode,
            onDraft: (input) {
              staged.add(input);
              return true;
            },
          ),
        ),
      );
      await tap(tester, find.text('Trợ lý ghi hiệp'));
      await tester.enterText(field(), reps ? '60 kg x 8 lần' : '12 lần');
      await tap(tester, find.text('Thêm vào bản nháp'));
      expect(staged, isEmpty);
      await tester.enterText(
        field(),
        reps ? '12 lần' : 'Thêm hiệp chính 60,5 kg x 8 lần',
      );
      await tester.pumpAndSettle();
      final add = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Thêm vào bản nháp'),
          )
          .onPressed!;
      add();
      add();
      await tester.pumpAndSettle();
      expect(staged.single.mode, mode);
      expect(staged.single.load?.decimal, reps ? null : '60.50');
      expect(staged.single.reps, reps ? 12 : 8);
      expect(field(), findsNothing);
      await tap(tester, find.text('Trợ lý ghi hiệp'));
      await tester.enterText(field(), 'Thêm hiệp chính 10 lần');
      await tap(tester, find.text('Hủy nhập'));
      expect(field(), findsNothing);
      expect(staged, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'New workout accepts a set in the chosen exercise only and never saves',
    (tester) async {
      final rig = harness.Rig(), w = rig.workspace;
      addTearDown(w.dispose);
      await w.bindAuth(harness.auth('A'), harness.a);
      final row = WorkoutCatalogOption(
        exerciseId: 'row',
        displayName: 'Kéo tạ đơn',
        catalogVersion: 'catalog-1',
        basisId: 'single',
        basisLabel: 'Tạ đơn',
        mode: WorkoutLoadMode.externalTotal,
        allowedSides: const {WorkoutSide.left, WorkoutSide.right},
      );
      expect(
        await w.createSession(
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          title: 'Buổi mới',
        ),
        isTrue,
      );
      expect(w.addExercise(row, WorkoutSide.left), isTrue);
      expect(w.addExercise(row, WorkoutSide.right), isTrue);
      expect(w.state.editor.persisted, isNull);
      expect(w.state.editor.hasUnsavedChanges, isTrue);
      Widget panel(bool save) => screen(
        WorkoutSessionEditorPanel(
          controller: w,
          catalog: [row],
          chooseDate: (_) async => null,
          saveAvailable: save,
        ),
      );
      await tester.pumpWidget(panel(false));
      expect(find.byType(WorkoutSetAssistant), findsNothing);
      await tester.pumpWidget(panel(true));
      await tester.pumpAndSettle();
      if (!const bool.fromEnvironment('NOURA_M5_MODULE_TEXT')) {
        expect(find.byType(WorkoutSetAssistant), findsNothing);
        expect(rig.gateway.writes, 0);
        return;
      }
      expect(find.byType(WorkoutSetAssistant), findsNWidgets(2));
      await tap(tester, find.text('Trợ lý ghi hiệp').last);
      await tester.enterText(field(), '12,5 kg x 8 lần');
      await tap(tester, find.text('Thêm vào bản nháp'));
      final draft = w.state.editor.draft!;
      expect(draft.title, 'Buổi mới');
      expect(draft.exercises.first.sets, isEmpty);
      expect(draft.exercises.last.side, WorkoutSide.right);
      final set = draft.exercises.last.sets.single;
      expect(set.loadText, '12.50');
      expect(set.repsText, '8');
      expect(set.kind, WorkoutSetKind.working);
      expect(set.performed, isTrue);
      expect(w.state.editor.pending, isNull);
      expect(w.state.editor.preview, isNull);
      expect(w.state.editor.persisted, isNull);
      expect(rig.gateway.writes, 0);
      await tap(tester, find.text('Trợ lý ghi hiệp').first);
      await tester.enterText(field(), '10 kg x 9 lần');
      final stale = tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Thêm vào bản nháp'),
          )
          .onPressed!;
      expect(w.setTitle('Buổi đã sửa'), isTrue);
      stale();
      await tester.pumpAndSettle();
      expect(w.state.editor.draft!.exercises.first.sets, isEmpty);
      expect(field(), findsNothing);
      expect(rig.gateway.writes, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
