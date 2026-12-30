import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_pending_recovery_section.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

class _Store implements ProgressPendingStore {
  ProgressPendingCommand? row;
  int loads = 0;
  @override
  bool get isDurable => true;
  @override
  Future<ProgressPendingCommand?> load(String backend, String ownerId) async {
    loads++;
    return row?.backend == backend && row?.ownerId == ownerId ? row : null;
  }

  @override
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || row != null) throw const ProgressPendingFailure();
    row = pending;
  }

  @override
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent() || row?.command.key != pending.command.key) {
      throw const ProgressPendingFailure();
    }
    row = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late ProductGateway gateway;
  late ProgressController controller;
  late ProgressDraftSubmission flow;
  late ProgressSessionScope scope;
  late _Store store;
  var current = true, closed = false;
  var ids = 0;
  void close() {
    if (closed) return;
    closed = true;
    flow.dispose();
    controller.dispose();
  }

  Future<void> cleanup(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    close();
  }

  setUp(() async {
    current = true;
    closed = false;
    ids = 0;
    gateway = ProductGateway();
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => current);
    store = _Store();
    final command = sdkCommand();
    store.row = ProgressPendingCommand(
      backend: gateway.backend,
      ownerId: sdkOwner,
      command: command,
      expectedTarget: sdkTarget(),
    );
    controller = ProgressController(
      gateway: gateway,
      initialRange: ProgressRange(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-31'),
      ),
      clock: () => gateway.now,
      idFactory: () {
        ids++;
        return '30000000-0000-0000-0000-000000000099';
      },
    );
    await controller.bind(scope);
    flow = ProgressDraftSubmission.forTesting(
      controller: controller,
      gateway: gateway,
      pending: ProgressPendingCoordinator(gateway: gateway, store: store),
      currentScope: () => scope,
      calendarFor: (s) async => gateway.calendar(s),
      commandKey: () => throw StateError('No new command key allowed'),
      clock: () => gateway.now,
    );
  });
  tearDown(close);
  Widget screen() => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: ProgressPendingRecoverySection(
          controller: controller,
          submission: flow,
        ),
      ),
    ),
  );
  Future<void> press(WidgetTester tester, Key key) async {
    await tester.ensureVisible(find.byKey(key));
    await tester.tap(find.byKey(key));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'mount does no journal/network work; review and cancel keep original pending',
    (tester) async {
      await tester.pumpWidget(screen());
      expect(
        (store.loads, gateway.lookups, gateway.previews, gateway.executes),
        (0, 0, 0, 0),
      );
      await press(tester, ProgressPendingRecoverySection.reviewKey);
      expect(find.text('Lưu chỉ số ngày'), findsOneWidget);
      expect(find.textContaining('06/12/2026 · 70,00 kg'), findsOneWidget);
      expect(gateway.executes, 0);
      expect(store.row, isNotNull);
      await press(tester, ProgressPendingRecoverySection.cancelKey);
      expect(
        find.byKey(ProgressPendingRecoverySection.confirmKey),
        findsNothing,
      );
      expect(store.row!.command.key, sdkKey);
      expect(gateway.executes, 0);
      await cleanup(tester);
    },
  );
  testWidgets(
    'explicit re-confirm persists once and reloads original target without generating IDs',
    (tester) async {
      await tester.pumpWidget(screen());
      await press(tester, ProgressPendingRecoverySection.reviewKey);
      await press(tester, ProgressPendingRecoverySection.confirmKey);
      expect(gateway.executes, 1);
      expect(store.row, isNull);
      expect(ids, 0);
      expect(
        controller.state.snapshot!.metrics.single.weight!.decimal,
        '70.00',
      );
      expect(
        find.byKey(ProgressPendingRecoverySection.confirmKey),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Đã xác minh và lưu thao tác gốc.'), findsOneWidget);
      await cleanup(tester);
    },
  );
  testWidgets('double confirmation while busy sends once', (tester) async {
    final entered = Completer<void>(), release = Completer<void>();
    gateway.beforeExecute = () async {
      entered.complete();
      await release.future;
    };
    await tester.pumpWidget(screen());
    await press(tester, ProgressPendingRecoverySection.reviewKey);
    final button = find.byKey(ProgressPendingRecoverySection.confirmKey);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pump();
    await entered.future;
    await tester.tap(button);
    await tester.pump();
    expect(gateway.executes, 1);
    release.complete();
    await tester.pumpAndSettle();
    expect(gateway.executes, 1);
    expect(store.row, isNull);
    await cleanup(tester);
  });
  testWidgets(
    'same-owner replacement while preview waits cannot paint a confirmation',
    (tester) async {
      final entered = Completer<void>(), release = Completer<void>();
      gateway.beforePreview = () async {
        entered.complete();
        await release.future;
      };
      await tester.pumpWidget(screen());
      await tester.tap(find.byKey(ProgressPendingRecoverySection.reviewKey));
      await tester.pump();
      await entered.future;
      current = false;
      scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => true);
      await controller.bind(scope);
      await tester.pump();
      release.complete();
      await tester.pumpAndSettle();
      expect(
        find.byKey(ProgressPendingRecoverySection.confirmKey),
        findsNothing,
      );
      expect(store.row, isNotNull);
      expect(gateway.executes, 0);
      expect(tester.takeException(), isNull);
      await cleanup(tester);
    },
  );
  testWidgets(
    'controller reload invalidates reviewed proof before a later click',
    (tester) async {
      await tester.pumpWidget(screen());
      await press(tester, ProgressPendingRecoverySection.reviewKey);
      await controller.reload();
      await tester.pumpAndSettle();
      expect(
        find.byKey(ProgressPendingRecoverySection.confirmKey),
        findsNothing,
      );
      expect(gateway.executes, 0);
      expect(store.row, isNotNull);
      await cleanup(tester);
    },
  );
  test(
    'new local form after review cannot be cleared by old recovery',
    () async {
      final ticket = await flow.prepareRecovery();
      controller.prepareMetric(
        date: ProgressDate.parse('2026-12-05'),
        operation: ProgressMetricOperation.create,
        expectedVersion: 0,
        weight: const ProgressFieldInput.set('71'),
        waist: const ProgressFieldInput.unchanged(),
      );
      await expectLater(
        flow.confirmRecovery(
          ticket,
          userConfirmed: true,
          acknowledgedWarnings: [],
        ),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 0);
      expect(store.row, isNotNull);
      expect(controller.state.preview, isNotNull);
    },
  );
  test(
    'closed production gate blocks renewed recovery before store or RPC',
    () async {
      final closedFlow = ProgressDraftSubmission(
        controller: controller,
        gateway: gateway,
        pending: ProgressPendingCoordinator(gateway: gateway, store: store),
        currentScope: () => scope,
        calendarFor: (_) => throw StateError('No context I/O'),
        commandKey: () => throw StateError('No new key'),
      );
      await expectLater(
        closedFlow.prepareRecovery(),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(
        (store.loads, gateway.lookups, gateway.previews, gateway.executes),
        (0, 0, 0, 0),
      );
      closedFlow.dispose();
    },
  );
  testWidgets('unusual original value requires new warning acknowledgement', (
    tester,
  ) async {
    final command = sdkCommand(
      data: {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': '600.00'},
    );
    store.row = ProgressPendingCommand(
      backend: gateway.backend,
      ownerId: sdkOwner,
      command: command,
      expectedTarget: sdkTarget(weight: '600.00'),
    );
    await tester.pumpWidget(screen());
    await press(tester, ProgressPendingRecoverySection.reviewKey);
    final button = find.byKey(ProgressPendingRecoverySection.confirmKey);
    expect(tester.widget<NouraPrimaryButton>(button).onPressed, isNull);
    expect(gateway.executes, 0);
    await tester.ensureVisible(find.byType(CheckboxListTile));
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await press(tester, ProgressPendingRecoverySection.confirmKey);
    expect(gateway.executes, 1);
    expect(store.row, isNull);
    await cleanup(tester);
  });
}
