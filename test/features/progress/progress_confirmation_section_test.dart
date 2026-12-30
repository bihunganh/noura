import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_draft_submission.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/sqlite_progress_pending_store.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_confirmation_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_sdk_fixtures.dart';

final _range = ProgressRange(
  ProgressDate.parse('2026-12-01'),
  ProgressDate.parse('2026-12-31'),
);

final class _SyntheticDurableStore implements ProgressPendingStore {
  final Map<String, ProgressPendingCommand> rows = {};
  Future<void> Function()? afterRetire;

  String _key(String backend, String ownerId) => '$backend|$ownerId';

  @override
  bool get isDurable => true;

  @override
  Future<ProgressPendingCommand?> load(String backend, String ownerId) async =>
      rows[_key(backend, ownerId)];

  @override
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) throw const ProgressPendingFailure();
    final key = _key(pending.backend, pending.ownerId);
    if (rows.containsKey(key)) throw const ProgressPendingFailure();
    rows[key] = pending;
  }

  @override
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  }) async {
    if (!isCurrent()) throw const ProgressPendingFailure();
    final key = _key(pending.backend, pending.ownerId);
    final existing = rows[key];
    if (existing == null || existing.command.key != pending.command.key) {
      throw const ProgressPendingFailure();
    }
    rows.remove(key);
    await afterRetire?.call();
  }
}

final class _RealZonePendingStore implements ProgressPendingStore {
  _RealZonePendingStore(this.inner, this.realZone);

  final SqliteProgressPendingStore inner;
  final Zone realZone;
  Completer<void>? _nextIo;

  Future<void> expectIo() {
    final c = realZone.run(Completer<void>.new);
    _nextIo = c;
    return c.future;
  }

  @override
  bool get isDurable => inner.isDurable;

  Future<T> _run<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    realZone.run(() {
      action().then(
        (value) {
          completer.complete(value);
          final io = _nextIo;
          _nextIo = null;
          if (io != null && !io.isCompleted) io.complete();
        },
        onError: (Object error, StackTrace stack) {
          completer.completeError(error, stack);
          final io = _nextIo;
          _nextIo = null;
          if (io != null && !io.isCompleted) io.complete();
        },
      );
    });
    return completer.future;
  }

  @override
  Future<ProgressPendingCommand?> load(String backend, String ownerId) =>
      _run(() => inner.load(backend, ownerId));

  @override
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  }) => _run(() => inner.stage(pending, isCurrent: isCurrent));

  @override
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  }) => _run(() => inner.retireApplied(pending, saved, isCurrent: isCurrent));
}

final class _TestSubmissionGateway
    implements ProgressReadGateway, ProgressMutationGateway {
  @override
  String get backend => 'http://127.0.0.1:8139';

  final DateTime now = DateTime.utc(2026, 12, 6, 12);
  final Map<String, Map<String, dynamic>> rows = {};
  final Map<String, Map<String, dynamic>> receipts = {};

  int reads = 0;
  int previews = 0;
  int executes = 0;
  int lookups = 0;

  bool failPreviewWithRawSecret = false;
  bool returnUnknownOnExecute = false;
  bool loseExecuteResponse = false;
  ProgressOutcome? forcedLookupOutcome;

  Future<void> Function(ProgressSessionScope, ProgressCommand)? beforePreview;
  Future<void> Function(ProgressSessionScope, ProgressCommand)? beforeExecute;
  Future<void> Function(ProgressSessionScope, ProgressCommand)? beforeLookup;
  Future<ProgressReadResult> Function(ProgressSessionScope, ProgressRange)?
  customRead;

  ProgressCalendar calendar(ProgressSessionScope scope) => ProgressCalendar(
    scope: scope,
    today: ProgressDate.parse('2026-12-06'),
    timezone: 'UTC',
    preferenceVersion: 1,
    observedAtUtc: now,
    expiresAtUtc: now.add(const Duration(minutes: 4)),
  );

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    reads++;
    if (customRead != null) return customRead!(scope, range);
    return ProgressReadResult(
      scope: scope,
      calendar: calendar(scope),
      snapshot: ProgressSnapshot(
        ownerId: scope.ownerId,
        range: range,
        revision: 'rev-$reads-$executes-${scope.ownerId}',
        phases: const [],
        metrics: [
          for (final r in rows.values)
            if (r['owner_id'] == scope.ownerId &&
                range.contains(ProgressDate.parse(r['date'] as String)))
              decodeProgressMetric(r, scope.ownerId),
        ],
        photos: const [],
      ),
    );
  }

  Map<String, dynamic> _target(ProgressSessionScope scope, ProgressCommand c) {
    final previous = rows[c.data['id']];
    final deleted = c.operation == 'metric_delete';
    return {
      'id': c.data['id'],
      'owner_id': scope.ownerId,
      'date': c.data['date'],
      'timezone_snapshot': previous?['timezone_snapshot'] ?? c.timezone,
      'version': c.expectedVersion + 1,
      'deleted': deleted,
      'weight_kg': deleted ? null : c.data['weight_kg'],
      'waist_cm': deleted ? null : c.data['waist_cm'],
    };
  }

  @override
  Future<ProgressReply> preview(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    previews++;
    await beforePreview?.call(scope, command);
    if (failPreviewWithRawSecret) {
      throw StateError('Bearer super-secret-jwt-token-999 backend stack');
    }
    final t = _target(scope, command);
    return ProgressServerPreview(
      command: command,
      ownerId: scope.ownerId,
      target: t,
      warnings: progressTargetWarnings(t, command),
      previewId: sdkPreviewId,
      secret: sdkSecret,
      issuedAt: now,
      expiresAt: now.add(const Duration(minutes: 4)),
    );
  }

  @override
  void validatePreview(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) {
    if (!scope.isCurrent() || preview.ownerId != scope.ownerId) {
      throw const ProgressPendingFailure();
    }
  }

  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) async {
    executes++;
    await beforeExecute?.call(scope, command);
    final t = preview.target;
    rows[t['id'] as String] = t;
    receipts[command.key] = t;
    if (loseExecuteResponse) {
      throw StateError('Bearer lost-response-secret-token');
    }
    if (returnUnknownOnExecute) {
      return ProgressMutationResult(ProgressOutcome.unknown);
    }
    return ProgressMutationResult(ProgressOutcome.applied, saved: t);
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    lookups++;
    await beforeLookup?.call(scope, command);
    if (forcedLookupOutcome != null) {
      final outcome = forcedLookupOutcome!;
      return ProgressMutationResult(
        outcome,
        saved: outcome == ProgressOutcome.applied
            ? receipts[command.key]
            : null,
      );
    }
    final saved = receipts[command.key];
    return ProgressMutationResult(
      saved == null ? ProgressOutcome.notFound : ProgressOutcome.applied,
      saved: saved,
      replayed: saved != null,
    );
  }
}

Widget _wrapSection(
  ProgressController controller,
  ProgressDraftSubmission submission, {
  double width = 390,
  double height = 844,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: NouraTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, height),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ProgressConfirmationSection(
              controller: controller,
              submission: submission,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late _TestSubmissionGateway gateway;
  late _SyntheticDurableStore store;
  late ProgressPendingCoordinator pending;
  late ProgressController controller;
  late ProgressSessionScope activeScope;
  late bool scopeACurrent;
  late int idSeq;
  late int keySeq;
  late int calendarCalls;

  ProgressDraftSubmission makeSubmission({
    required ProgressController targetController,
    bool closed = false,
  }) {
    Future<ProgressCalendar?> calendarFor(ProgressSessionScope s) async {
      calendarCalls++;
      return gateway.calendar(s);
    }

    String nextKey() {
      keySeq++;
      return '20000000-0000-0000-0000-${keySeq.toString().padLeft(12, '0')}';
    }

    if (closed) {
      return ProgressDraftSubmission(
        controller: targetController,
        gateway: gateway,
        pending: pending,
        currentScope: () => activeScope,
        calendarFor: calendarFor,
        commandKey: nextKey,
        clock: () => gateway.now,
      );
    }
    return ProgressDraftSubmission.forTesting(
      controller: targetController,
      gateway: gateway,
      pending: pending,
      currentScope: () => activeScope,
      calendarFor: calendarFor,
      commandKey: nextKey,
      clock: () => gateway.now,
    );
  }

  ProgressController makeController({ProgressReadGateway? customGateway}) =>
      ProgressController(
        gateway: customGateway ?? gateway,
        initialRange: _range,
        clock: () => gateway.now,
        idFactory: () =>
            '30000000-0000-0000-0000-${(++idSeq).toString().padLeft(12, '0')}',
      );

  bool prepareMetricDraft(
    ProgressController target,
    String day,
    String weight, {
    String? waist,
    int version = 0,
  }) => target.prepareMetric(
    date: ProgressDate.parse(day),
    operation: version == 0
        ? ProgressMetricOperation.create
        : ProgressMetricOperation.patch,
    expectedVersion: version,
    weight: ProgressFieldInput.set(weight),
    waist: waist == null
        ? const ProgressFieldInput.unchanged()
        : ProgressFieldInput.set(waist),
  );

  setUp(() {
    gateway = _TestSubmissionGateway();
    store = _SyntheticDurableStore();
    pending = ProgressPendingCoordinator(gateway: gateway, store: store);
    scopeACurrent = true;
    activeScope = ProgressSessionScope(
      ownerId: sdkOwner,
      isCurrent: () => scopeACurrent,
    );
    idSeq = 0;
    keySeq = 0;
    calendarCalls = 0;
    controller = makeController();
  });

  for (final correct in [false, true]) {
    testWidgets('F13 compact weight · cancel then correct=$correct', (
      tester,
    ) async {
      final submission = makeSubmission(targetController: controller);
      try {
        for (var day = 1; day <= 3; day++) {
          final id = '30000000-0000-0000-0000-00000000001$day';
          gateway.rows[id] = {
            ...sdkTarget(weight: '${66 + 2 * day}.00'),
            'id': id,
            'date': '2026-12-0$day',
          };
        }
        await controller.bind(activeScope);
        final key = GlobalKey<ProgressConfirmationSectionState>();
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressConfirmationSection(
                  key: key,
                  compact: true,
                  controller: controller,
                  submission: submission,
                ),
              ),
            ),
          ),
        );
        Future<void> request(String kg) async {
          expect(prepareMetricDraft(controller, '2026-12-06', kg), isTrue);
          await tester.pumpAndSettle();
          final draft = controller.state.preview!;
          await Future.wait([
            key.currentState!.saveManual(draft),
            key.currentState!.saveManual(draft),
          ]);
          await tester.pumpAndSettle();
        }

        final hint = find.byKey(const Key('weight-history-note'));
        await request('90');
        expect(hint, findsOneWidget);
        expect((gateway.previews, gateway.executes), (1, 0));
        final cancel = find.byKey(
          ProgressConfirmationSection.cancelTicketButtonKey,
        );
        await tester.ensureVisible(cancel);
        await tester.tap(cancel);
        await tester.pumpAndSettle();
        expect(hint, findsNothing);
        expect(gateway.executes, 0);
        expect(store.rows, isEmpty);
        await request(correct ? '71' : '90');
        if (!correct) {
          expect(hint, findsOneWidget);
          expect(gateway.executes, 0);
          final confirm = find.byKey(
            ProgressConfirmationSection.confirmButtonKey,
          );
          await tester.ensureVisible(confirm);
          await tester.tap(confirm);
          await tester.tap(confirm, warnIfMissed: false);
          await tester.pumpAndSettle();
        }
        expect(hint, findsNothing);
        expect((gateway.previews, gateway.executes), (2, 1));
        expect(
          controller.state.snapshot!
              .metricOn(ProgressDate.parse('2026-12-06'))!
              .weight!
              .decimal,
          correct ? '71.00' : '90.00',
        );
        expect(store.rows, isEmpty);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        submission.dispose();
        controller.dispose();
      }
    });
  }
  group('Closed gate and controller read phases', () {
    testWidgets(
      'closed gate displays writeGateLabel, keeps local preview unsaved, omits '
      'all server actions, and triggers zero callbacks or I/O',
      (tester) async {
        final closedSubmission = makeSubmission(
          targetController: controller,
          closed: true,
        );
        try {
          await controller.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);

          await tester.pumpWidget(_wrapSection(controller, closedSubmission));
          await tester.pumpAndSettle();

          expect(closedSubmission.isEnabled, isFalse);
          expect(controller.state.canCommit, isFalse);
          expect(
            find.byKey(ProgressConfirmationSection.writeGateKey),
            findsOneWidget,
          );
          expect(find.text(controller.state.writeGateLabel), findsOneWidget);
          expect(
            find.byKey(ProgressConfirmationSection.localUnsavedNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.cancelTicketButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            findsNothing,
          );
          expect(
            (
              calendarCalls,
              keySeq,
              gateway.previews,
              gateway.executes,
              gateway.lookups,
              store.rows.length,
            ),
            (0, 0, 0, 0, 0, 0),
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          closedSubmission.dispose();
          controller.dispose();
        }
      },
    );

    testWidgets(
      'renders locked, unavailable, loading, empty, failed states and '
      'sanitizes raw backend exceptions',
      (tester) async {
        final loadGate = Completer<ProgressReadResult>();
        final submission = makeSubmission(targetController: controller);
        final offlineController = ProgressController(
          gateway: null,
          initialRange: _range,
          clock: () => gateway.now,
          idFactory: () => '30000000-0000-0000-0000-000000000099',
        );
        final offlineSub = makeSubmission(targetController: offlineController);
        try {
          // 1. Locked (default)
          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.stateNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            findsNothing,
          );

          // 2. Loading
          gateway.customRead = (s, r) => loadGate.future;
          final bindFuture = controller.bind(activeScope);
          await tester.pump();
          expect(
            find.byKey(ProgressConfirmationSection.loadingKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            findsNothing,
          );

          // 3. Failed
          loadGate.completeError(StateError('private-read-secret'));
          await bindFuture;
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.stateNoticeKey),
            findsOneWidget,
          );
          expect(find.textContaining('private-read-secret'), findsNothing);

          // 4. Empty (enabled, no draft yet)
          gateway.customRead = null;
          await controller.bind(activeScope);
          await tester.pumpAndSettle();
          expect(controller.state.phase, ProgressViewPhase.empty);
          expect(
            find.byKey(ProgressConfirmationSection.noDraftNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            findsOneWidget,
          );

          // 5. Generic error on raw backend exception during prepare()
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);
          await tester.pumpAndSettle();
          gateway.failPreviewWithRawSecret = true;
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.statusMessageKey),
            findsOneWidget,
          );
          expect(find.textContaining('super-secret-jwt'), findsNothing);
          expect(find.textContaining('Bearer'), findsNothing);

          // 6. Unavailable
          await offlineController.bind(activeScope);
          await tester.pumpWidget(_wrapSection(offlineController, offlineSub));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.stateNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
            findsNothing,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          offlineSub.dispose();
          offlineController.dispose();
          controller.dispose();
        }
      },
    );
  });

  group('Explicit prepare, cancel, confirm, warnings, changed form, double tap', () {
    testWidgets(
      'explicit prepare -> cancel discards ticket without staging, and '
      'explicit prepare -> confirm saves and reloads',
      (tester) async {
        final submission = makeSubmission(targetController: controller);
        try {
          await controller.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);

          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();

          // No auto-prepare or auto-confirm on form entry/mount
          expect((gateway.previews, gateway.executes), (0, 0));
          expect(
            find.byKey(ProgressConfirmationSection.prepareCardKey),
            findsOneWidget,
          );

          // Explicit prepare
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect((gateway.previews, gateway.executes), (1, 0));
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.ticketTitleKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.ticketSummaryKey),
            findsOneWidget,
          );
          expect(store.rows, isEmpty);

          // Explicit cancel discards ticket without staging/executing
          await tester.tap(
            find.byKey(ProgressConfirmationSection.cancelTicketButtonKey),
          );
          await tester.pumpAndSettle();
          expect(gateway.executes, 0);
          expect(store.rows, isEmpty);
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.prepareCardKey),
            findsOneWidget,
          );
          expect(
            find.text('Đã hủy xác nhận. Thay đổi chưa được lưu.'),
            findsOneWidget,
          );

          // Explicit prepare again + explicit confirm saves via coordinator
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect(gateway.previews, 2);

          await tester.tap(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          expect(gateway.executes, 1);
          expect(store.rows, isEmpty);
          expect(controller.state.snapshot!.metrics, hasLength(1));
          expect(
            controller.state.snapshot!.metrics.single.weight!.decimal,
            '70.00',
          );
          expect(
            find.text('Đã lưu thay đổi tiến trình thành công.'),
            findsOneWidget,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          controller.dispose();
        }
      },
    );

    testWidgets(
      'requires exact warning acknowledgements (including SemanticsAction.tap) '
      'and invalidates ticket when local form changes',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        final submission = makeSubmission(targetController: controller);
        try {
          await controller.bind(activeScope);
          // Out-of-typical-range values produce both weight_check & waist_check
          expect(
            prepareMetricDraft(controller, '2026-12-06', '27', waist: '251'),
            isTrue,
          );

          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();

          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.warningsSectionKey),
            findsOneWidget,
          );

          // Confirm disabled before acknowledging both warnings
          FilledButton confirmBtn() => tester.widget<FilledButton>(
            find.descendant(
              of: find.byKey(ProgressConfirmationSection.confirmButtonKey),
              matching: find.byType(FilledButton),
            ),
          );
          expect(confirmBtn().onPressed, isNull);

          // Changing local form invalidates existing ticket and requires a new ticket
          expect(
            prepareMetricDraft(controller, '2026-12-06', '28', waist: '252'),
            isTrue,
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.prepareCardKey),
            findsOneWidget,
          );

          // Prepare fresh ticket for edited draft
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect(gateway.previews, 2);
          expect(confirmBtn().onPressed, isNull);

          // Check waist_check FIRST, then weight_check via SemanticsAction.tap
          final waistToggle = find.byKey(
            ProgressConfirmationSection.warningToggleKey('waist_check'),
          );
          final waistNode = tester.getSemantics(waistToggle);
          expect(
            waistNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          waistNode.owner!.performAction(waistNode.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(confirmBtn().onPressed, isNull);

          final weightToggle = find.byKey(
            ProgressConfirmationSection.warningToggleKey('weight_check'),
          );
          await tester.tap(weightToggle);
          await tester.pumpAndSettle();
          expect(confirmBtn().onPressed, isNotNull);

          // Confirm passes warnings in exact server order ['weight_check', 'waist_check']
          await tester.ensureVisible(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          expect(gateway.executes, 1);
          expect(
            controller.state.snapshot!.metrics.single.weight!.decimal,
            '28.00',
          );
          expect(
            controller.state.snapshot!.metrics.single.waist!.decimal,
            '252.00',
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          controller.dispose();
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'suppresses double taps while prepare and confirm are pending',
      (tester) async {
        final previewGate = Completer<void>();
        final executeGate = Completer<void>();
        final submission = makeSubmission(targetController: controller);
        try {
          await controller.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);

          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();

          // Double tap on prepare
          gateway.beforePreview = (_, _) => previewGate.future;
          final prepBtnFinder = find.descendant(
            of: find.byKey(ProgressConfirmationSection.prepareButtonKey),
            matching: find.byType(FilledButton),
          );
          final prepCallback = tester
              .widget<FilledButton>(prepBtnFinder)
              .onPressed!;
          prepCallback();
          prepCallback();
          await tester.pump();
          expect(gateway.previews, 1);
          expect(tester.widget<FilledButton>(prepBtnFinder).onPressed, isNull);

          previewGate.complete();
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsOneWidget,
          );

          // Double tap on confirm
          gateway.beforeExecute = (_, _) => executeGate.future;
          final confirmBtnFinder = find.descendant(
            of: find.byKey(ProgressConfirmationSection.confirmButtonKey),
            matching: find.byType(FilledButton),
          );
          final confirmCallback = tester
              .widget<FilledButton>(confirmBtnFinder)
              .onPressed!;
          confirmCallback();
          confirmCallback();
          await tester.pump();
          expect(gateway.executes, 1);
          expect(
            tester.widget<FilledButton>(confirmBtnFinder).onPressed,
            isNull,
          );

          executeGate.complete();
          await tester.pumpAndSettle();
          expect(gateway.executes, 1);
          expect(controller.state.snapshot!.metrics, hasLength(1));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          controller.dispose();
        }
      },
    );
  });

  group('Session rebind (A->B & same-owner), busy ownership, and lifecycle', () {
    for (final sameOwner in [false, true]) {
      testWidgets(
        'same-controller rebind (${sameOwner ? 'same-owner new session' : 'A -> B'}) '
        'while A prepare is pending unlocks replacement immediately and stale A '
        'finally cannot clear replacement busy state',
        (tester) async {
          final aPreviewGate = Completer<void>();
          final bPreviewGate = Completer<void>();
          final submission = makeSubmission(targetController: controller);
          try {
            await controller.bind(activeScope);
            expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);

            await tester.pumpWidget(_wrapSection(controller, submission));
            await tester.pumpAndSettle();

            // Start pending prepare on A
            gateway.beforePreview = (s, _) =>
                identical(s, activeScope) && gateway.previews == 1
                ? aPreviewGate.future
                : bPreviewGate.future;
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pump();
            expect(gateway.previews, 1);

            // Rebind SAME controller to B or same-owner replacement scope while A is still pending
            scopeACurrent = false;
            final replacementScope = ProgressSessionScope(
              ownerId: sameOwner ? sdkOwner : sdkOther,
              isCurrent: () => true,
            );
            activeScope = replacementScope;
            await controller.bind(replacementScope);
            expect(prepareMetricDraft(controller, '2026-12-06', '72'), isTrue);
            await tester.pumpAndSettle();

            // Replacement is immediately interactive (NOT stuck behind A's busy state)
            final prepBtnFinder = find.descendant(
              of: find.byKey(ProgressConfirmationSection.prepareButtonKey),
              matching: find.byType(FilledButton),
            );
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNotNull,
            );

            // Replacement starts its own pending prepare
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pump();
            expect(gateway.previews, 2);
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNull,
            );

            // Stale A completes -> its catch/finally MUST NOT clear replacement's busy state or show A's error
            aPreviewGate.complete();
            await tester.pump();
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNull,
            );
            expect(
              find.byKey(ProgressConfirmationSection.statusMessageKey),
              findsNothing,
            );
            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsNothing,
            );

            // Replacement completes -> shows replacement's ticket
            bPreviewGate.complete();
            await tester.pumpAndSettle();
            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsOneWidget,
            );
            expect(find.textContaining('72,00 kg'), findsOneWidget);
          } finally {
            if (!aPreviewGate.isCompleted) aPreviewGate.complete();
            if (!bPreviewGate.isCompleted) bPreviewGate.complete();
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            submission.dispose();
            controller.dispose();
          }
        },
      );
    }

    testWidgets(
      'stale confirm completion after A -> B rebind never announces success '
      'and cannot clear B busy operation',
      (tester) async {
        final aExecuteGate = Completer<void>();
        final bPreviewGate = Completer<void>();
        final submission = makeSubmission(targetController: controller);
        try {
          await controller.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);

          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();

          // Prepare ticket on A
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsOneWidget,
          );

          // Start pending confirm on A
          gateway.beforeExecute = (_, _) => aExecuteGate.future;
          await tester.tap(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.pump();
          expect(gateway.executes, 1);

          // Rebind SAME controller to B while A confirm is pending
          scopeACurrent = false;
          final scopeB = ProgressSessionScope(
            ownerId: sdkOther,
            isCurrent: () => true,
          );
          activeScope = scopeB;
          await controller.bind(scopeB);
          expect(prepareMetricDraft(controller, '2026-12-06', '73'), isTrue);
          await tester.pumpAndSettle();

          // B starts its own pending prepare
          gateway.beforePreview = (_, _) => bPreviewGate.future;
          final prepBtnFinder = find.descendant(
            of: find.byKey(ProgressConfirmationSection.prepareButtonKey),
            matching: find.byType(FilledButton),
          );
          expect(
            tester.widget<FilledButton>(prepBtnFinder).onPressed,
            isNotNull,
          );
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pump();
          expect(tester.widget<FilledButton>(prepBtnFinder).onPressed, isNull);

          // Stale A confirm finishes late -> MUST NOT show success or clear B busy
          aExecuteGate.complete();
          await tester.pump();
          expect(tester.widget<FilledButton>(prepBtnFinder).onPressed, isNull);
          expect(
            find.textContaining('Đã lưu thay đổi tiến trình thành công'),
            findsNothing,
          );
          expect(
            find.byKey(ProgressConfirmationSection.statusMessageKey),
            findsNothing,
          );

          // B completes cleanly
          bPreviewGate.complete();
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsOneWidget,
          );
          expect(find.textContaining('73,00 kg'), findsOneWidget);
        } finally {
          if (!aExecuteGate.isCompleted) aExecuteGate.complete();
          if (!bPreviewGate.isCompleted) bPreviewGate.complete();
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          controller.dispose();
        }
      },
    );

    testWidgets(
      'controller/submission replacement and unmount detach without disposing '
      'caller and ignore late completions',
      (tester) async {
        final lateGate = Completer<void>();
        final ctrl2 = makeController();
        final sub1 = makeSubmission(targetController: controller);
        final sub2 = makeSubmission(targetController: ctrl2);
        try {
          await controller.bind(activeScope);
          await ctrl2.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70'), isTrue);
          expect(prepareMetricDraft(ctrl2, '2026-12-06', '75'), isTrue);

          await tester.pumpWidget(_wrapSection(controller, sub1));
          await tester.pumpAndSettle();

          gateway.beforePreview = (_, _) => lateGate.future;
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pump();
          expect(gateway.previews, 1);

          // Swap to ctrl2/sub2 while sub1 prepare is pending
          gateway.beforePreview = null;
          await tester.pumpWidget(_wrapSection(ctrl2, sub2));
          await tester.pumpAndSettle();
          expect(find.textContaining('75,00 kg'), findsOneWidget);

          // Complete old sub1 late -> must not corrupt ctrl2/sub2
          lateGate.complete();
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsNothing,
          );
          expect(find.textContaining('75,00 kg'), findsOneWidget);

          // Start pending on sub2 then unmount before completion
          final unmountGate = Completer<void>();
          gateway.beforePreview = (_, _) => unmountGate.future;
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pump();
          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();

          unmountGate.complete();
          await tester.pump();

          // Caller-owned controllers/submissions remain alive (not disposed)
          expect(sub1.isEnabled, isTrue);
          expect(sub2.isEnabled, isTrue);
          await controller.reload();
          await ctrl2.reload();
          expect(controller.state.phase, ProgressViewPhase.empty);
        } finally {
          if (!lateGate.isCompleted) lateGate.complete();
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          sub1.dispose();
          sub2.dispose();
          ctrl2.dispose();
          controller.dispose();
        }
      },
    );
  });

  group('Unknown response, lookup-only recovery (real SQLite), & responsiveness', () {
    testWidgets(
      'unknown response and notFound keep pending without re-executing; '
      'reconcile recovers applied via lookup only across real SQLite reopen',
      (tester) async {
        sqfliteFfiInit();
        final realZone = Zone.root;
        final tempDir = Directory.systemTemp.createTempSync(
          'noura-confirm-ui-SYNTHETIC-',
        );
        final dbPath = '${tempDir.path}/pending.db';

        Future<Database> openDb() => databaseFactoryFfiNoIsolate.openDatabase(
          dbPath,
          options: OpenDatabaseOptions(
            version: 1,
            onConfigure: SqliteProgressPendingStore.configure,
            onCreate: (db, _) => SqliteProgressPendingStore.createSchema(db),
          ),
        );

        var realStore = SqliteProgressPendingStore(open: openDb);
        var storeBridge = _RealZonePendingStore(realStore, realZone);
        var realPending = ProgressPendingCoordinator(
          gateway: gateway,
          store: storeBridge,
        );
        var realSubmission = ProgressDraftSubmission.forTesting(
          controller: controller,
          gateway: gateway,
          pending: realPending,
          currentScope: () => activeScope,
          calendarFor: (s) async => gateway.calendar(s),
          commandKey: () =>
              '20000000-0000-0000-0000-${(++keySeq).toString().padLeft(12, '0')}',
          clock: () => gateway.now,
        );

        try {
          await controller.bind(activeScope);
          expect(prepareMetricDraft(controller, '2026-12-06', '70.50'), isTrue);
          await tester.pumpWidget(_wrapSection(controller, realSubmission));
          await tester.pumpAndSettle();

          // 1. Prepare and confirm with unknown response (real SQLite stages pending)
          final prepareLoadIo = storeBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.runAsync(() => prepareLoadIo);
          await tester.pumpAndSettle();
          expect(gateway.previews, 1);
          expect(
            find.byKey(ProgressConfirmationSection.confirmationCardKey),
            findsOneWidget,
          );

          await tester.ensureVisible(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.pumpAndSettle();
          gateway.returnUnknownOnExecute = true;
          final stageIo = storeBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.confirmButtonKey),
          );
          await tester.runAsync(() => stageIo);
          await tester.pumpAndSettle();

          expect((gateway.executes, gateway.lookups), (1, 0));
          expect(
            find.textContaining('Chưa rõ thay đổi đã được lưu chưa'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            findsOneWidget,
          );

          // 2. Reopen SQLite store to simulate restart; lookup returns notFound -> must NOT delete pending or claim safe retry
          await tester.runAsync(() => realStore.close());
          realSubmission.dispose();
          realStore = SqliteProgressPendingStore(open: openDb);
          storeBridge = _RealZonePendingStore(realStore, realZone);
          realPending = ProgressPendingCoordinator(
            gateway: gateway,
            store: storeBridge,
          );
          realSubmission = ProgressDraftSubmission.forTesting(
            controller: controller,
            gateway: gateway,
            pending: realPending,
            currentScope: () => activeScope,
            calendarFor: (s) async => gateway.calendar(s),
            commandKey: () =>
                '20000000-0000-0000-0000-${(++keySeq).toString().padLeft(12, '0')}',
            clock: () => gateway.now,
          );

          await tester.pumpWidget(_wrapSection(controller, realSubmission));
          await tester.pumpAndSettle();

          await tester.ensureVisible(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          gateway.forcedLookupOutcome = ProgressOutcome.notFound;
          final notFoundLoadIo = storeBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
          );
          await tester.runAsync(() => notFoundLoadIo);
          await tester.pumpAndSettle();

          expect((gateway.executes, gateway.lookups), (1, 1));
          expect(
            find.textContaining('Chưa tìm thấy kết quả lưu'),
            findsOneWidget,
          );
          expect(
            await tester.runAsync(
              () => realStore.load(gateway.backend, sdkOwner),
            ),
            isNotNull,
          );

          // 3. Subsequent reconcile returns applied -> retires pending, reloads snapshot, NEVER calls execute again
          await tester.ensureVisible(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();
          gateway.forcedLookupOutcome = null;
          final appliedLoadIo = storeBridge.expectIo();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.reconcileButtonKey),
          );
          await tester.runAsync(() => appliedLoadIo);
          final retireIo = storeBridge.expectIo();
          await tester.pump();
          await tester.runAsync(() => retireIo);
          await tester.pumpAndSettle();

          expect((gateway.executes, gateway.lookups), (1, 2));
          expect(
            find.textContaining('Đã kiểm tra và xác nhận thay đổi đã được lưu'),
            findsOneWidget,
          );
          expect(
            await tester.runAsync(
              () => realStore.load(gateway.backend, sdkOwner),
            ),
            isNull,
          );
          expect(controller.state.snapshot!.metrics, hasLength(1));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          realSubmission.dispose();
          controller.dispose();
          await tester.runAsync(() => realStore.close());
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        }
      },
    );

    testWidgets(
      'renders without overflow at 320/390px and 1.8x textScale with >=48px targets',
      (tester) async {
        final submission = makeSubmission(targetController: controller);
        try {
          await controller.bind(activeScope);
          expect(
            prepareMetricDraft(controller, '2026-12-06', '27', waist: '251'),
            isTrue,
          );

          await tester.pumpWidget(_wrapSection(controller, submission));
          await tester.pumpAndSettle();
          await tester.tap(
            find.byKey(ProgressConfirmationSection.prepareButtonKey),
          );
          await tester.pumpAndSettle();

          for (final width in [320.0, 390.0]) {
            for (final textScale in [1.0, 1.8]) {
              await tester.pumpWidget(
                _wrapSection(
                  controller,
                  submission,
                  width: width,
                  height: 740,
                  textScale: textScale,
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              for (final key in [
                ProgressConfirmationSection.warningToggleKey('weight_check'),
                ProgressConfirmationSection.confirmButtonKey,
                ProgressConfirmationSection.cancelTicketButtonKey,
                ProgressConfirmationSection.reconcileButtonKey,
              ]) {
                final finder = find.byKey(key);
                await tester.ensureVisible(finder);
                await tester.pumpAndSettle();
                final size = tester.getSize(finder);
                expect(
                  size.height,
                  greaterThanOrEqualTo(48.0),
                  reason: '$key height at $width / $textScale',
                );
                expect(
                  size.width,
                  greaterThanOrEqualTo(48.0),
                  reason: '$key width at $width / $textScale',
                );
              }
            }
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          submission.dispose();
          controller.dispose();
        }
      },
    );
  });

  group(
    'CUI-F1/P2 stale applied completion and newer form/ticket/busy preservation',
    () {
      testWidgets(
        'legitimate confirm and reconcile show success when no newer form exists '
        'and clear obsolete success as soon as a newer form is prepared',
        (tester) async {
          final submission = makeSubmission(targetController: controller);
          try {
            gateway.rows[sdkRow] = sdkTarget(version: 1);
            await controller.bind(activeScope);
            expect(
              prepareMetricDraft(controller, '2026-12-06', '71', version: 1),
              isTrue,
            );

            await tester.pumpWidget(_wrapSection(controller, submission));
            await tester.pumpAndSettle();

            // 1. Legitimate confirm shows success when no newer form exists
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pumpAndSettle();

            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');
            expect(gateway.executes, 1);
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsOneWidget,
            );

            // Preparing a newer form clears the old confirm success banner
            expect(
              prepareMetricDraft(controller, '2026-12-06', '72', version: 2),
              isTrue,
            );
            await tester.pumpAndSettle();
            expect(controller.state.preview!.metric!.weight!.decimal, '72.00');
            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');
            expect(gateway.executes, 1);
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsNothing,
            );

            // 2. Legitimate reconcile shows recovered success when no newer form exists
            final ticket72 = await submission.prepare();
            gateway.loseExecuteResponse = true;
            await expectLater(
              submission.confirm(
                ticket72,
                userConfirmed: true,
                acknowledgedWarnings: const [],
              ),
              throwsA(isA<ProgressPendingFailure>()),
            );
            gateway.loseExecuteResponse = false;
            controller.cancelPreview();
            await controller.reload();
            await tester.pumpAndSettle();

            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(ProgressConfirmationSection.reconcileButtonKey),
            );
            await tester.pumpAndSettle();

            expect(gateway.executes, 2);
            expect(gateway.lookups, 1);
            expect(gateway.rows[sdkRow]!['weight_kg'], '72.00');
            expect(
              find.text('Đã kiểm tra và xác nhận thay đổi đã được lưu.'),
              findsOneWidget,
            );

            // Preparing a newer form clears the old recovery success banner
            expect(
              prepareMetricDraft(controller, '2026-12-06', '73', version: 3),
              isTrue,
            );
            await tester.pumpAndSettle();
            expect(controller.state.preview!.metric!.weight!.decimal, '73.00');
            expect(
              find.text('Đã kiểm tra và xác nhận thay đổi đã được lưu.'),
              findsNothing,
            );
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            submission.dispose();
            controller.dispose();
          }
        },
      );

      testWidgets(
        'newer server ticket and warning acknowledgement survive a stale old '
        'confirm completion without showing old success',
        (tester) async {
          final retireGate = Completer<void>();
          final submission = makeSubmission(targetController: controller);
          try {
            gateway.rows[sdkRow] = sdkTarget(version: 1);
            await controller.bind(activeScope);
            expect(
              prepareMetricDraft(controller, '2026-12-06', '71', version: 1),
              isTrue,
            );

            await tester.pumpWidget(_wrapSection(controller, submission));
            await tester.pumpAndSettle();

            // Prepare & start confirm for 71, pausing right after retireApplied
            // clears the pending row so a newer form can prepare a real ticket.
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            store.afterRetire = () => retireGate.future;
            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pump();
            expect(gateway.executes, 1);
            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');
            expect(store.rows, isEmpty);

            // Newer form with two server warnings arrives while old confirm is in flight
            expect(
              prepareMetricDraft(
                controller,
                '2026-12-06',
                '27',
                waist: '251',
                version: 1,
              ),
              isTrue,
            );
            await tester.pumpAndSettle();

            // Obtain newer server ticket and tick weight_check warning
            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsOneWidget,
            );
            expect(find.textContaining('27,00 kg'), findsOneWidget);

            final weightToggle = find.byKey(
              ProgressConfirmationSection.warningToggleKey('weight_check'),
            );
            await tester.ensureVisible(weightToggle);
            await tester.pumpAndSettle();
            await tester.tap(weightToggle);
            await tester.pumpAndSettle();

            bool weightIsChecked() =>
                find
                    .descendant(
                      of: weightToggle,
                      matching: find.byIcon(Icons.check_box_rounded),
                    )
                    .evaluate()
                    .length ==
                1;
            FilledButton confirmBtn() => tester.widget<FilledButton>(
              find.descendant(
                of: find.byKey(ProgressConfirmationSection.confirmButtonKey),
                matching: find.byType(FilledButton),
              ),
            );
            expect(weightIsChecked(), isTrue);
            expect(confirmBtn().onPressed, isNull);

            // Old confirm now completes -> MUST NOT clear newer ticket,
            // MUST NOT clear weight_check acknowledgement, and MUST NOT announce old success.
            store.afterRetire = null;
            retireGate.complete();
            await tester.pumpAndSettle();

            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsOneWidget,
            );
            expect(find.textContaining('27,00 kg'), findsOneWidget);
            expect(weightIsChecked(), isTrue);
            expect(confirmBtn().onPressed, isNull);
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsNothing,
            );
            expect(gateway.executes, 1);
            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');

            // Ticking only the remaining waist_check enables confirm, proving
            // weight_check acknowledgement truly survived the stale completion.
            final waistToggle = find.byKey(
              ProgressConfirmationSection.warningToggleKey('waist_check'),
            );
            await tester.ensureVisible(waistToggle);
            await tester.pumpAndSettle();
            await tester.tap(waistToggle);
            await tester.pumpAndSettle();
            expect(confirmBtn().onPressed, isNotNull);
          } finally {
            if (!retireGate.isCompleted) retireGate.complete();
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            submission.dispose();
            controller.dispose();
          }
        },
      );

      testWidgets(
        'newer busy prepare operation survives a stale old confirm completion',
        (tester) async {
          final retireGate = Completer<void>();
          final newerPrepareGate = Completer<void>();
          final submission = makeSubmission(targetController: controller);
          try {
            gateway.rows[sdkRow] = sdkTarget(version: 1);
            await controller.bind(activeScope);
            expect(
              prepareMetricDraft(controller, '2026-12-06', '71', version: 1),
              isTrue,
            );

            await tester.pumpWidget(_wrapSection(controller, submission));
            await tester.pumpAndSettle();

            // Start confirm for 71 paused after pending row retirement
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pumpAndSettle();
            store.afterRetire = () => retireGate.future;
            await tester.ensureVisible(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pumpAndSettle();
            await tester.tap(
              find.byKey(ProgressConfirmationSection.confirmButtonKey),
            );
            await tester.pump();
            expect(gateway.executes, 1);
            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');

            // Newer draft 72 arrives and starts its own pending prepare operation
            expect(
              prepareMetricDraft(controller, '2026-12-06', '72', version: 1),
              isTrue,
            );
            await tester.pumpAndSettle();
            gateway.beforePreview = (_, _) => newerPrepareGate.future;
            final prepBtnFinder = find.descendant(
              of: find.byKey(ProgressConfirmationSection.prepareButtonKey),
              matching: find.byType(FilledButton),
            );
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNotNull,
            );
            await tester.tap(
              find.byKey(ProgressConfirmationSection.prepareButtonKey),
            );
            await tester.pump();
            expect(gateway.previews, 2);
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNull,
            );

            // Stale old confirm finishes -> MUST NOT clear newer busy state or show old success
            store.afterRetire = null;
            retireGate.complete();
            await tester.pump();
            expect(
              tester.widget<FilledButton>(prepBtnFinder).onPressed,
              isNull,
            );
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsNothing,
            );
            expect(
              find.byKey(ProgressConfirmationSection.statusMessageKey),
              findsNothing,
            );

            // Newer prepare completes cleanly and renders the 72,00 kg ticket
            gateway.beforePreview = null;
            newerPrepareGate.complete();
            await tester.pumpAndSettle();
            expect(
              find.byKey(ProgressConfirmationSection.confirmationCardKey),
              findsOneWidget,
            );
            expect(find.textContaining('72,00 kg'), findsOneWidget);
            expect(
              find.text('Đã lưu thay đổi tiến trình thành công.'),
              findsNothing,
            );
            expect(gateway.executes, 1);
            expect(gateway.rows[sdkRow]!['weight_kg'], '71.00');
          } finally {
            if (!retireGate.isCompleted) retireGate.complete();
            if (!newerPrepareGate.isCompleted) newerPrepareGate.complete();
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            submission.dispose();
            controller.dispose();
          }
        },
      );
    },
  );
}
