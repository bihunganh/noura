import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';

import 'workout_workspace_controller_test.dart' as harness;

void main() {
  for (final android in [false, true]) {
    testWidgets(
      'WRK-BACK ${android ? "Android" : "toolbar"}: preserve, explain, allow explicit discard',
      (tester) async {
        final rig = harness.Rig();
        addTearDown(rig.workspace.dispose);
        await rig.workspace.bindAuth(harness.auth('A'), harness.a);
        final nav = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              workoutWorkspaceProvider.overrideWithValue(rig.workspace),
              workoutHostControllerProvider.overrideWithValue(null),
            ],
            child: MaterialApp(
              navigatorKey: nav,
              theme: NouraTheme.light,
              home: const Scaffold(body: Text('QA home')),
            ),
          ),
        );
        nav.currentState!.push<void>(
          MaterialPageRoute<void>(builder: (_) => const WorkoutPage()),
        );
        await tester.pumpAndSettle();
        expect(find.byType(WorkoutPage), findsOneWidget);
        expect(
          await rig.workspace.createSession(
            date: WorkoutDate.parse('2026-12-03'),
            timezoneIana: 'Asia/Ho_Chi_Minh',
            title: 'QA back',
          ),
          isTrue,
        );
        await tester.pumpAndSettle();
        final draft = rig.workspace.state.editor.draft;
        expect(draft, isNotNull);
        expect(rig.workspace.state.requiresDiscardConfirmation, isTrue);
        Future<void> back() async {
          if (android) {
            await tester.binding.handlePopRoute();
          } else {
            await tester.tap(find.byTooltip('Quay lại'));
          }
          await tester.pumpAndSettle();
        }

        await back();
        expect(find.byType(WorkoutPage), findsOneWidget);
        expect(rig.workspace.state.editor.draft, same(draft));
        expect(rig.workspace.state.editor.draft!.title, 'QA back');
        expect(rig.gateway.writes, 0);
        expect(
          find.descendant(
            of: find.byType(SnackBar),
            matching: find.textContaining('Lịch sử'),
          ),
          findsOneWidget,
        );
        expect(await rig.workspace.showHistory(), isFalse);
        expect(rig.workspace.state.editor.draft, same(draft));
        expect(await rig.workspace.showHistory(discardUnsaved: true), isTrue);
        await tester.pumpAndSettle();
        expect(rig.workspace.state.requiresDiscardConfirmation, isFalse);
        await back();
        expect(find.text('QA home'), findsOneWidget);
        expect(find.byType(WorkoutPage), findsNothing);
        expect(rig.gateway.writes, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
