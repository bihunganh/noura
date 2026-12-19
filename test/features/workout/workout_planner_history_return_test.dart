import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/planner/analytics.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/history.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';

import 'workout_history_controller_test.dart' as fixtures;
import 'workout_workspace_controller_test.dart' as harness;
import 'workout_workspace_view_test.dart' as host;

class _Book extends PlanBook {
  _Book() : super('A', clock: DateTime(2026, 12, 3)) {
    ready = true;
  }
  @override
  Future<void> saveLive(String sessionId) async {}
}

void main() {
  test('Elapsed time keeps seconds across minute and hour boundaries', () {
    expect(trainingElapsed(59), '59 giây');
    expect(trainingElapsed(60), '1 phút');
    expect(trainingElapsed(135), '2 phút 15 giây');
    expect(trainingElapsed(3600), '1 giờ');
    expect(trainingElapsed(3661), '1 giờ 1 phút 1 giây');
  });
  for (final scenario in ['new', 'completed', 'pending']) {
    testWidgets(
      'Planner History from $scenario editor respects discard and pending guards',
      (t) async {
        final book = _Book();
        final rig = harness.Rig();
        addTearDown(book.dispose);
        addTearDown(rig.workspace.dispose);
        rig.reader.rows.add(fixtures.session('timed'));
        book.live('timed')['seconds'] = 135;
        await rig.workspace.bindAuth(harness.auth('A'), harness.a);
        if (scenario == 'new') {
          await rig.workspace.begin(harness.draft());
        } else {
          rig.gateway.loseResponse = scenario == 'pending';
          final preview = await rig.prepare();
          expect(await rig.workspace.confirm(preview), scenario == 'completed');
        }
        await t.pumpWidget(BookScope(book: book, child: host.view(rig)));
        await t.pumpAndSettle();
        final draft = rig.workspace.state.editor.draft;
        final writes = rig.gateway.writes;
        const back = WorkoutWorkspaceFrame.historyTabKey;
        if (scenario == 'pending') {
          expect(rig.workspace.state.editor.pending, isNotNull);
          expect(
            await rig.workspace.showHistory(discardUnsaved: true),
            isFalse,
          );
          await t.pumpAndSettle();
          expect(rig.workspace.state.tab, WorkoutWorkspaceTab.editor);
          expect(find.byType(TrainingHistory), findsNothing);
        } else {
          await host.tap(t, back);
          if (scenario == 'new') {
            await host.tap(t, WorkoutWorkspaceFrame.confirmDialogCancelKey);
            expect(rig.workspace.state.editor.draft, same(draft));
            expect(find.byType(TrainingHistory), findsNothing);
            await host.tap(t, back);
            await host.tap(t, WorkoutWorkspaceFrame.confirmDialogApproveKey);
          }
          expect(rig.workspace.state.tab, WorkoutWorkspaceTab.history);
          expect(find.byType(TrainingHistory), findsOneWidget);
          expect(find.textContaining('2 phút 15 giây'), findsNWidgets(2));
          expect(find.textContaining('3 phút'), findsNothing);
        }
        expect(rig.gateway.writes, writes);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets(
    'History details restore the selected week and day only within the session',
    (t) async {
      final book = _Book();
      final rig = harness.Rig();
      addTearDown(book.dispose);
      addTearDown(rig.workspace.dispose);
      rig.reader.rows.add(fixtures.session('session', date: '2026-12-02'));
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await t.pumpWidget(BookScope(book: book, child: host.view(rig)));
      await t.pumpAndSettle();
      const history = Key('training-tab-3');
      await host.tap(t, history);
      Future<void> select(Finder finder) async {
        await t.ensureVisible(finder);
        await t.tap(finder);
        await t.pumpAndSettle();
      }

      await select(find.widgetWithText(ChoiceChip, 'Tuần'));
      final chip = find.widgetWithText(FilterChip, '02/12');
      await select(chip);
      await select(
        find.byWidgetPredicate(
          (w) => w is ListTile && w.trailing is PopupMenuButton<String>,
        ),
      );
      expect(rig.workspace.state.editor.persisted?.draft.id, 'session');
      await host.tap(t, WorkoutWorkspaceFrame.historyTabKey);
      expect(find.text('30/11/2026 – 06/12/2026'), findsOneWidget);
      expect(t.widget<FilterChip>(chip).selected, isTrue);
      await rig.workspace.bindAuth(harness.auth('B'), harness.b);
      await t.pumpAndSettle();
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await t.pumpAndSettle();
      await host.tap(t, history);
      expect(find.text('Tháng 12/2026'), findsOneWidget);
      expect(t.widget<FilterChip>(chip).selected, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
