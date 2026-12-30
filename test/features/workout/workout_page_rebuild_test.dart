import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_page.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_host_panel.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';

import 'workout_workspace_controller_test.dart' as harness;

void main() {
  testWidgets(
    'Draft edits update Back protection without rebuilding the workout shell',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            workoutWorkspaceProvider.overrideWithValue(rig.workspace),
            // Isolate the outer page from any SDK and catalog notifications.
            workoutHostControllerProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            theme: NouraTheme.light,
            home: const WorkoutPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutConnectedHostPanel), findsOneWidget);
      expect(
        await rig.workspace.createSession(
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          title: 'QA',
        ),
        isTrue,
      );
      await tester.pumpAndSettle();
      var pages = 0, hosts = 0, edits = 0;
      void countEdit() => edits++;
      rig.workspace.addListener(countEdit);
      final previous = debugOnRebuildDirtyWidget;
      try {
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          previous?.call(element, builtOnce);
          if (element.widget is NouraPage) pages++;
          if (element.widget is WorkoutConnectedHostPanel) hosts++;
        };
        for (var i = 1; i <= 20; i++) {
          expect(rig.workspace.setTitle('QA${'x' * i}'), isTrue);
          await tester.pump();
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
        rig.workspace.removeListener(countEdit);
      }
      debugPrint(
        'QA edits=20 notifications=$edits pageBuilds=$pages hostBuilds=$hosts',
      );
      expect(edits, greaterThanOrEqualTo(20));
      expect(rig.workspace.state.editor.draft!.title, 'QA${'x' * 20}');
      expect(rig.workspace.state.requiresDiscardConfirmation, isTrue);
      expect(rig.gateway.writes, 0);
      expect(pages, 0);
      expect(hosts, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
