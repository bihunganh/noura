import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_sentence_panel.dart';
import 'workout_library_8007_test.dart' show catalogFixture;
import 'workout_workspace_controller_test.dart' as h;

Future<h.Rig> fresh() async {
  final r = h.Rig();
  addTearDown(r.workspace.dispose);
  await r.workspace.bindAuth(h.auth('A'), h.a);
  expect(
    await r.workspace.createSession(
      date: WorkoutDate.parse('2026-12-03'),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      title: 'QA',
    ),
    isTrue,
  );
  return r;
}

void main() {
  for (final preview in [false, true]) {
    testWidgets('G1 retain sentence on rename, preview=$preview', (t) async {
      final r = await fresh();
      await t.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: WorkoutSessionEditorPanel(
                  controller: r.workspace,
                  catalog: catalogFixture(),
                  saveAvailable: true,
                  chooseDate: (_) async => null,
                ),
              ),
            ),
          ),
        ),
      );
      final field = find.byKey(const Key('workout-draft-sentence'));
      if (!const bool.fromEnvironment('NOURA_M5_MODULE_TEXT')) {
        expect(field, findsNothing);
        await t.pumpWidget(const SizedBox.shrink());
        return;
      }
      const sample = 'Barbell Curl 10kg x 10';
      await t.ensureVisible(field);
      await t.enterText(field, sample);
      await t.pumpAndSettle();
      if (preview) {
        final parse = find.byKey(const Key('workout-draft-parse'));
        await t.ensureVisible(parse);
        await t.tap(parse);
        await t.pumpAndSettle();
        expect(find.byKey(WorkoutSentencePanel.applyKey), findsOneWidget);
      }
      String value() => t
          .widget<EditableText>(
            find.descendant(of: field, matching: find.byType(EditableText)),
          )
          .controller
          .text;
      expect(value(), sample);
      final title = find.byKey(WorkoutSessionEditorPanel.titleFieldKey);
      await t.ensureVisible(title);
      for (final s in ['T', 'Ta', 'Tay', 'Tay 1']) {
        await t.enterText(title, s);
        await t.pump();
        expect(r.workspace.state.editor.draft!.title, s);
        expect(value(), sample, reason: 'sentence after title $s');
        if (preview) {
          expect(find.byKey(WorkoutSentencePanel.applyKey), findsOneWidget);
        }
      }
      final previous = r.workspace.state.editor.draft!;
      await r.workspace.bindAuth(h.auth('B'), h.b);
      expect(await r.workspace.begin(previous), isTrue);
      await t.pumpAndSettle();
      expect(value(), isEmpty);
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      expect(r.gateway.writes, 0);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
