import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_initial_timezone.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

import 'progress_confirmation_section_review_test.dart' show SyntheticStore;
import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

const _zone = 'Asia/Ho_Chi_Minh';

class _TimezoneGateway extends ProductGateway {
  bool configured = false;
  ProgressCommand? last;

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    final read = await super.read(scope, range);
    return ProgressReadResult(
      scope: scope,
      snapshot: read.snapshot,
      calendar: configured ? read.calendar : null,
    );
  }

  @override
  Map<String, dynamic> target(ProgressSessionScope scope, ProgressCommand c) {
    last = c;
    return {'timezone': c.data['timezone'], 'version': 1};
  }

  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) async {
    executes++;
    configured = true;
    receipts[command.key] = preview.target;
    if (loseResponse) throw StateError('Lost ACK');
    return ProgressMutationResult(
      ProgressOutcome.applied,
      saved: preview.target,
    );
  }
}

void main() {
  late _TimezoneGateway gateway;
  late ProgressController controller;
  late ProgressDraftSubmission flow;
  late SyntheticStore store;
  late ProgressSessionScope scope;
  late bool current;
  late DateTime now;
  setUp(() async {
    current = true;
    gateway = _TimezoneGateway();
    now = gateway.now;
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => current);
    store = SyntheticStore();
    controller = ProgressController(
      gateway: gateway,
      initialRange: ProgressRange(
        ProgressDate.parse('2026-12-14'),
        ProgressDate.parse('2026-12-15'),
      ),
      idFactory: () => sdkRow,
      clock: () => now,
    );
    await controller.bind(scope);
    flow = ProgressDraftSubmission.forTesting(
      controller: controller,
      gateway: gateway,
      pending: ProgressPendingCoordinator(gateway: gateway, store: store),
      currentScope: () => scope,
      calendarFor: (s) async => gateway.configured ? gateway.calendar(s) : null,
      commandKey: () => sdkKey,
      clock: () => now,
    );
  });
  tearDown(() {
    flow.dispose();
    controller.dispose();
  });

  testWidgets(
    'first setup from empty progress previews, allows editing, then unlocks measurements only on confirm',
    (tester) async {
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressLocalPanel(
                  controller: controller,
                  section: ProgressSection.daily,
                  serverConfirmationAvailable: true,
                  timezoneSetup: () => flow.canSetupTimezone
                      ? ProgressInitialTimezone(
                          key: ValueKey((flow, controller.state)),
                          submission: flow,
                        )
                      : null,
                ),
              ),
            ),
          ),
        );
        Future<void> tap(String text) async {
          final button = find.text(text);
          await tester.ensureVisible(button);
          await tester.pumpAndSettle();
          await tester.tap(button);
          await tester.pumpAndSettle();
        }

        expect(gateway.previews, 0);
        expect(
          find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
          findsNothing,
        );
        await tap('Xem trước múi giờ');
        expect(
          find.text('Việt Nam (UTC+7) · Asia/Ho_Chi_Minh'),
          findsOneWidget,
        );
        expect(gateway.last!.operation, 'preference_set');
        expect(gateway.last!.expectedVersion, 0);
        expect(gateway.last!.timezone, isNull);
        expect(gateway.last!.preferenceVersion, 0);
        await tap('Chỉnh lại');
        await tap('Xem trước múi giờ');
        expect(store.row, isNull);
        expect(gateway.executes, 0);
        await tap('Xác nhận lưu múi giờ');
        expect(gateway.executes, 1);
        expect(store.row, isNull);
        expect(controller.state.canPrepare, isTrue);
        expect(find.byType(ProgressInitialTimezone), findsNothing);
        expect(
          find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
          findsOneWidget,
        );
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await controller.bind(null);
      }
    },
  );

  test(
    'lost response keeps exact pending command, retries blocked, lookup only',
    () async {
      gateway.loseResponse = true;
      final ticket = await flow.prepareTimezone(_zone);
      await expectLater(
        flow.confirmTimezone(ticket, userConfirmed: true),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(store.row!.command.operation, 'preference_set');
      expect(store.row!.expectedTarget, {'timezone': _zone, 'version': 1});
      await expectLater(
        flow.prepareTimezone(_zone),
        throwsA(isA<ProgressSetupPending>()),
      );
      await expectLater(
        flow.confirmTimezone(ticket, userConfirmed: true),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect((await flow.reconcile())?.outcome, ProgressOutcome.applied);
      expect(store.row, isNull);
      expect(gateway.lookups, 1);
      expect(gateway.executes, 1);
      expect(gateway.previews, 1);
      expect(flow.canSetupTimezone, isFalse);
    },
  );

  test(
    'existing preference, expired calendar or another device setup never overwrite',
    () async {
      gateway.configured = true;
      await expectLater(
        flow.prepareTimezone(_zone),
        throwsA(isA<ProgressPendingFailure>()),
      );
      await controller.reload();
      expect(controller.state.canPrepare, isTrue);
      now = now.add(const Duration(minutes: 2));
      expect(controller.state.canPrepare, isFalse);
      expect(flow.canSetupTimezone, isFalse);
      await expectLater(
        flow.prepareTimezone(_zone),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.previews, 0);
      expect(gateway.executes, 0);
    },
  );

  test(
    'stale snapshot, same-owner session replacement and sign-out reject confirmation',
    () async {
      for (final change in ['snapshot', 'session', 'signout']) {
        final ticket = await flow.prepareTimezone(_zone);
        if (change == 'snapshot') {
          await controller.reload();
        } else if (change == 'session') {
          scope = ProgressSessionScope(
            ownerId: sdkOwner,
            isCurrent: () => current,
          );
          await controller.bind(scope);
        } else {
          current = false;
        }
        await expectLater(
          flow.confirmTimezone(ticket, userConfirmed: true),
          throwsA(isA<ProgressPendingFailure>()),
        );
        expect(store.row, isNull);
      }
      expect(gateway.executes, 0);
    },
  );
}
