// Codex review regressions. Keep failing expectations until the UI fix passes;
// no network/SDK/storage and no change to Antigravity's returned artifacts.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';

ProgressDate _date(String value) => ProgressDate.parse(value);
final _range = ProgressRange(_date('2026-12-01'), _date('2026-12-12'));
final _now = DateTime.utc(2026, 12, 6, 12);

final class _Gateway implements ProgressReadGateway {
  _Gateway(this.readResult);
  final Future<ProgressReadResult> Function(ProgressSessionScope, ProgressRange)
  readResult;
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) => readResult(scope, range);
}

ProgressReadResult _result(ProgressSessionScope scope, ProgressRange range) =>
    ProgressReadResult(
      scope: scope,
      calendar: ProgressCalendar(
        scope: scope,
        today: _date('2026-12-06'),
        timezone: 'UTC',
        preferenceVersion: 1,
        observedAtUtc: _now,
        expiresAtUtc: _now.add(const Duration(minutes: 4)),
      ),
      snapshot: ProgressSnapshot(
        ownerId: scope.ownerId,
        range: range,
        revision: 'revision-${scope.ownerId}',
        phases: [
          ProgressGoalPhase(
            id: 'phase',
            ownerId: scope.ownerId,
            range: range,
            name: 'Theo dõi',
            objective: 'Ghi nhận',
            version: 1,
          ),
        ],
        metrics: const [],
        photos: const [],
      ),
    );

void main() {
  for (final sameOwner in [false, true]) {
    testWidgets(
      'new ${sameOwner ? 'same-owner session' : 'account B'} can act while old A UI reload is pending',
      (tester) async {
        final a = ProgressSessionScope(ownerId: 'A', isCurrent: () => true);
        final replacement = ProgressSessionScope(
          ownerId: sameOwner ? 'A' : 'B',
          isCurrent: () => true,
        );
        final oldRequest = Completer<ProgressReadResult>();
        var calls = 0;
        final controller = ProgressController(
          gateway: _Gateway((scope, range) {
            calls++;
            return calls == 2
                ? oldRequest.future
                : Future.value(_result(scope, range));
          }),
          initialRange: _range,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(a);
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(body: ProgressLocalPanel(controller: controller)),
            ),
          );
          await tester.pumpAndSettle();
          final reload = find.byKey(ProgressLocalPanel.reloadButtonKey);
          await tester.ensureVisible(reload);
          await tester.tap(reload);
          await tester.pump();
          expect(calls, 2);
          expect(controller.state.phase, ProgressViewPhase.loading);

          // A's pending Future remains open; only the controller's session is
          // rebound. The replacement read has already completed successfully.
          await controller.bind(replacement);
          await tester.pump();
          expect(controller.state.phase, ProgressViewPhase.ready);
          expect(controller.state.snapshot!.ownerId, replacement.ownerId);
          expect(controller.state.canPrepare, isTrue);
          final button = tester.widget<OutlinedButton>(
            find.descendant(of: reload, matching: find.byType(OutlinedButton)),
          );
          expect(
            button.onPressed,
            isNotNull,
            reason:
                'A completed replacement session must not inherit the old UI busy flag.',
          );
        } finally {
          if (!oldRequest.isCompleted) oldRequest.complete(_result(a, _range));
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  }
}
