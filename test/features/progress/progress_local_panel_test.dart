import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

ProgressDate _d(String value) => ProgressDate.parse(value);
final _defaultRange = ProgressRange(_d('2026-12-01'), _d('2026-12-12'));
final _now = DateTime.utc(2026, 12, 6, 12);

final class _FakeGateway implements ProgressReadGateway {
  _FakeGateway(this.onRead);

  final Future<ProgressReadResult> Function(ProgressSessionScope, ProgressRange)
  onRead;
  int calls = 0;

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) {
    calls++;
    return onRead(scope, range);
  }
}

ProgressReadResult _buildResult(
  ProgressSessionScope scope,
  ProgressRange range, {
  bool withCalendar = true,
  bool empty = false,
  int phaseVersion = 1,
  List<ProgressGoalPhase>? phases,
  List<ProgressDailyMetric>? metrics,
  List<ProgressPhoto>? photos,
  String? revision,
}) {
  return ProgressReadResult(
    scope: scope,
    calendar: withCalendar
        ? ProgressCalendar(
            scope: scope,
            today: _d('2026-12-06'),
            timezone: 'Asia/Ho_Chi_Minh',
            preferenceVersion: 1,
            observedAtUtc: _now,
            expiresAtUtc: _now.add(const Duration(minutes: 4)),
          )
        : null,
    snapshot: ProgressSnapshot(
      ownerId: scope.ownerId,
      range: range,
      revision: revision ?? 'rev-${scope.ownerId}-$phaseVersion',
      phases: empty
          ? const []
          : phases ??
                [
                  ProgressGoalPhase(
                    id: 'phase-1',
                    ownerId: scope.ownerId,
                    range: _defaultRange,
                    name: 'Giai đoạn giảm mỡ',
                    objective: 'Theo dõi tiến trình tháng 12',
                    note: 'Ghi chú ban đầu',
                    version: phaseVersion,
                  ),
                ],
      metrics: empty
          ? const []
          : metrics ??
                [
                  if (range.contains(_d('2026-12-01')))
                    ProgressDailyMetric(
                      id: 'm-2026-12-01',
                      ownerId: scope.ownerId,
                      date: _d('2026-12-01'),
                      timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                      version: 1,
                      weight: ProgressValue.parse('70'),
                      waist: ProgressValue.parse('80'),
                    ),
                  if (range.contains(_d('2026-12-06')))
                    ProgressDailyMetric(
                      id: 'm-2026-12-06',
                      ownerId: scope.ownerId,
                      date: _d('2026-12-06'),
                      timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                      version: 1,
                      weight: ProgressValue.parse('71'),
                      waist: ProgressValue.parse('79'),
                    ),
                ],
      photos: empty ? const [] : (photos ?? const []),
    ),
  );
}

Widget _wrapPanel(
  ProgressController controller, {
  double width = 390,
  double height = 844,
  double textScale = 1.0,
  EdgeInsets viewInsets = EdgeInsets.zero,
  bool? serverConfirmationAvailable,
}) {
  return MaterialApp(
    theme: NouraTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, height),
        textScaler: TextScaler.linear(textScale),
        viewInsets: viewInsets,
      ),
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: SizedBox(
          width: width,
          height: height,
          child: serverConfirmationAvailable == null
              ? ProgressLocalPanel(controller: controller)
              : ProgressLocalPanel(
                  controller: controller,
                  serverConfirmationAvailable: serverConfirmationAvailable,
                ),
        ),
      ),
    ),
  );
}

Future<void> _scrollAndTap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _scrollAndTapSinglePump(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> _scrollAndEnterText(
  WidgetTester tester,
  Finder finder,
  String text,
) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

void main() {
  late ProgressSessionScope scopeA;
  late ProgressSessionScope scopeB;

  setUp(() {
    scopeA = ProgressSessionScope(ownerId: 'account-A', isCurrent: () => true);
    scopeB = ProgressSessionScope(ownerId: 'account-B', isCurrent: () => true);
  });

  testWidgets(
    'phase filter resets to full history, survives offline retry and never follows account A to B',
    (tester) async {
      var offline = false;
      final history = ProgressRange(_d('1900-01-01'), _d('2100-12-31'));
      final controller = ProgressController(
        gateway: _FakeGateway((scope, range) async {
          if (offline) throw StateError('synthetic offline');
          return _buildResult(scope, range);
        }),
        initialRange: history,
        idFactory: () => 'new-metric',
        clock: () => _now,
      );
      try {
        await controller.bind(scopeA);
        expect(await controller.selectPhase('phase-1', 1), isTrue);
        expect(controller.state.range.key, _defaultRange.key);
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: ProgressLocalPanel(
                controller: controller,
                section: ProgressSection.daily,
              ),
            ),
          ),
        );
        final reset = find.byKey(const Key('progress-reset-range'));
        expect(reset, findsOneWidget);
        offline = true;
        await _scrollAndTap(tester, reset);
        expect(controller.state.phase, ProgressViewPhase.failed);
        expect(controller.state.snapshot, isNull);
        offline = false;
        await _scrollAndTap(
          tester,
          find.byKey(ProgressLocalPanel.reloadButtonKey),
        );
        expect(controller.state.range.key, history.key);
        expect(controller.state.phase, ProgressViewPhase.ready);
        expect(controller.state.selectedPhaseId, isNull);
        expect(reset, findsNothing);
        expect(await controller.selectPhase('phase-1', 1), isTrue);
        await controller.bind(scopeB);
        expect(controller.state.range.key, history.key);
        expect(controller.state.snapshot!.ownerId, scopeB.ownerId);
        expect(controller.state.selectedPhaseId, isNull);
      } finally {
        controller.dispose();
      }
    },
  );
  testWidgets(
    'album refresh keeps unfinished measurements only in the same session',
    (tester) async {
      var refreshed = false;
      final controller = ProgressController(
        gateway: _FakeGateway(
          (scope, range) async => _buildResult(
            scope,
            range,
            revision: refreshed ? 'photo-saved' : 'initial',
            photos: [
              if (refreshed)
                ProgressPhoto(
                  id: 'new-photo',
                  ownerId: scope.ownerId,
                  date: _d('2026-12-05'),
                  version: 3,
                  state: ProgressPhotoState.ready,
                ),
            ],
          ),
        ),
        initialRange: _defaultRange,
        idFactory: () => 'new-metric',
        clock: () => _now,
      );
      try {
        await controller.bind(scopeA);
        await tester.pumpWidget(_wrapPanel(controller));
        final date = find.byKey(ProgressLocalPanel.metricCreateDateFieldKey);
        final kg = find.byKey(ProgressLocalPanel.metricCreateWeightFieldKey);
        final waist = find.byKey(ProgressLocalPanel.metricCreateWaistFieldKey);
        await _scrollAndEnterText(tester, date, '2026-12-05');
        await _scrollAndEnterText(tester, kg, '69,5');
        await _scrollAndEnterText(tester, waist, '79.5');
        refreshed = true;
        expect(await controller.refreshSavedPhotos(), isTrue);
        await tester.pump();
        expect(controller.state.snapshot!.photos.single.id, 'new-photo');
        expect(controller.state.preview, isNull);
        expect(find.text('69,5'), findsOneWidget);
        expect(find.text('79.5'), findsOneWidget);
        await _scrollAndTap(
          tester,
          find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
        );
        expect(controller.state.preview!.metric!.date, _d('2026-12-05'));
        expect(controller.state.preview!.metric!.weight!.hundredths, 6950);
        expect(controller.state.preview!.metric!.waist!.hundredths, 7950);
        for (final next in [scopeB, scopeA]) {
          await controller.bind(next);
          await tester.pump();
          expect(controller.state.preview, isNull);
          expect(find.text('69,5'), findsNothing);
          expect(find.text('79.5'), findsNothing);
        }
      } finally {
        controller.dispose();
      }
    },
  );
  testWidgets(
    'manual measurements accept either decimal mark and reject mixed or repeated marks',
    (tester) async {
      final controller = ProgressController(
        gateway: _FakeGateway(
          (scope, range) async => _buildResult(scope, range),
        ),
        initialRange: _defaultRange,
        idFactory: () => 'new-metric',
        clock: () => _now,
      );
      try {
        await controller.bind(scopeA);
        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pumpAndSettle();
        await _scrollAndEnterText(
          tester,
          find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
          '2026-12-05',
        );
        Future<void> prepare(String kg, String cm) async {
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateWeightFieldKey),
            kg,
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateWaistFieldKey),
            cm,
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
          );
        }

        for (final (kg, cm) in [('70,5', '80.25'), ('70.5', '80,25')]) {
          await prepare(kg, cm);
          final metric = controller.state.preview!.metric!;
          expect(metric.weight!.decimal, '70.50');
          expect(metric.waist!.decimal, '80.25');
          expect(find.text('05/12/2026 · 70,50 kg · 80,25 cm'), findsOneWidget);
        }
        for (final (kg, cm) in [
          ('70,5.0', '80'),
          ('71', '80.2,5'),
          ('70,,5', '80'),
          ('71', '80..25'),
          ('70,501', ''),
        ]) {
          await prepare(kg, cm);
          expect(controller.state.draftPhase, ProgressDraftPhase.invalid);
          expect(controller.state.preview, isNull);
          expect(find.textContaining('Số đo chưa hợp lệ.'), findsOneWidget);
        }
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    },
  );

  group('Core view phases and lifecycle', () {
    testWidgets(
      'renders locked, unavailable, loading, failed-reload, empty, ready, '
      'and read-only without auto-loading on mount',
      (tester) async {
        final controllers = <ProgressController>[];
        try {
          // 1. Locked (default) — mount must NOT trigger gateway read
          final loadCompleter = Completer<ProgressReadResult>();
          var failFirst = true;
          final gateway = _FakeGateway((s, r) {
            if (failFirst) {
              failFirst = false;
              return Future<ProgressReadResult>.error(
                StateError('sensitive backend secret'),
              );
            }
            return loadCompleter.future;
          });
          final controller = ProgressController(
            gateway: gateway,
            initialRange: _defaultRange,
            idFactory: () => 'new-id',
            clock: () => _now,
          );
          controllers.add(controller);

          await tester.pumpWidget(_wrapPanel(controller));
          expect(gateway.calls, 0);
          expect(find.byKey(ProgressLocalPanel.lockedKey), findsOneWidget);
          expect(find.byKey(ProgressLocalPanel.writeGateKey), findsOneWidget);
          expect(find.text(controller.state.writeGateLabel), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.phaseCreateFormKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricCreateFormKey),
            findsNothing,
          );

          // 2. Failed + sanitized message + reload
          await controller.bind(scopeA);
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.errorKey), findsOneWidget);
          expect(find.textContaining('sensitive'), findsNothing);
          expect(
            find.text('Chưa tải được tiến trình. Hãy tải lại.'),
            findsOneWidget,
          );

          // Tap reload -> enters loading (completer pending)
          await tester.tap(find.byKey(ProgressLocalPanel.reloadButtonKey));
          await tester.pump();
          expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);
          expect(find.byType(CircularProgressIndicator), findsOneWidget);
          expect(gateway.calls, 2);

          // Complete into ready
          loadCompleter.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.contentKey), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-1')),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricRowKey('m-2026-12-01')),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricRowKey('m-2026-12-06')),
            findsOneWidget,
          );
          expect(controller.state.canCommit, isFalse);

          // 3. Unavailable (null gateway)
          final unavailableController = ProgressController(
            gateway: null,
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(unavailableController);
          await unavailableController.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(unavailableController));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.unavailableKey), findsOneWidget);
          expect(find.text('Chưa kết nối nguồn tiến trình.'), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.metricCreateFormKey),
            findsNothing,
          );

          // 4. Empty WITH calendar -> shows empty notice AND preparation forms
          final emptyCalController = ProgressController(
            gateway: _FakeGateway(
              (s, r) async =>
                  _buildResult(s, r, empty: true, withCalendar: true),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(emptyCalController);
          await emptyCalController.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(emptyCalController));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.emptyKey), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.phaseCreateFormKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricCreateFormKey),
            findsOneWidget,
          );
          expect(
            find.text(emptyCalController.state.writeGateLabel),
            findsOneWidget,
          );

          // 5. Empty WITHOUT calendar -> empty notice, NO forms, read-only notice
          final emptyNoCalController = ProgressController(
            gateway: _FakeGateway(
              (s, r) async =>
                  _buildResult(s, r, empty: true, withCalendar: false),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(emptyNoCalController);
          await emptyNoCalController.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(emptyNoCalController));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.emptyKey), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.readOnlyNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.phaseCreateFormKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricCreateFormKey),
            findsNothing,
          );

          // 6. Ready WITHOUT calendar (read-only) -> shows history, disables preparation, explicit reload
          final readOnlyController = ProgressController(
            gateway: _FakeGateway(
              (s, r) async => _buildResult(s, r, withCalendar: false),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(readOnlyController);
          await readOnlyController.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(readOnlyController));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressLocalPanel.readOnlyNoticeKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-1')),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.metricRowKey('m-2026-12-01')),
            findsOneWidget,
          );
          final createMetricBtn = tester.widget<FilledButton>(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
              matching: find.byType(FilledButton),
            ),
          );
          expect(createMetricBtn.onPressed, isNull);
          final editMetricBtn = tester.widget<OutlinedButton>(
            find.descendant(
              of: find.byKey(
                ProgressLocalPanel.metricEditButtonKey('m-2026-12-01'),
              ),
              matching: find.byType(OutlinedButton),
            ),
          );
          expect(editMetricBtn.onPressed, isNull);
          expect(
            find.byKey(ProgressLocalPanel.reloadButtonKey),
            findsOneWidget,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final c in controllers) {
            c.dispose();
          }
        }
      },
    );

    testWidgets(
      'controller replacement while load/phase-select pending, dispose and late '
      'result never leak or dispose caller controller',
      (tester) async {
        final controllers = <ProgressController>[];
        try {
          final pendingPhaseSelect = Completer<ProgressReadResult>();
          var callsA = 0;
          final controller1 = ProgressController(
            gateway: _FakeGateway((s, r) {
              callsA++;
              if (callsA == 1) return Future.value(_buildResult(s, r));
              return pendingPhaseSelect.future;
            }),
            initialRange: _defaultRange,
            idFactory: () => 'id-1',
            clock: () => _now,
          );
          final controller2 = ProgressController(
            gateway: _FakeGateway(
              (s, r) async => _buildResult(
                s,
                r,
                phases: [
                  ProgressGoalPhase(
                    id: 'phase-b',
                    ownerId: s.ownerId,
                    range: _defaultRange,
                    name: 'Giai đoạn tài khoản B',
                    objective: 'Mục tiêu B',
                    version: 1,
                  ),
                ],
              ),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id-2',
            clock: () => _now,
          );
          controllers.addAll([controller1, controller2]);

          await controller1.bind(scopeA);
          await controller2.bind(scopeB);

          await tester.pumpWidget(_wrapPanel(controller1));
          await tester.pumpAndSettle();

          // Start phase selection on controller1 (in-flight)
          await _scrollAndTapSinglePump(
            tester,
            find.byKey(ProgressLocalPanel.phaseSelectButtonKey('phase-1')),
          );
          expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

          // Replace controller while phase-select is pending
          await tester.pumpWidget(_wrapPanel(controller2));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-b')),
            findsOneWidget,
          );
          expect(find.text('Giai đoạn tài khoản B'), findsOneWidget);
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-1')),
            findsNothing,
          );

          // Complete old controller1 pending result late — must NOT corrupt widget showing controller2
          pendingPhaseSelect.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-b')),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.phaseRowKey('phase-1')),
            findsNothing,
          );

          // Start a pending reload on controller3, then dispose widget before completion
          final lateReload = Completer<ProgressReadResult>();
          var calls3 = 0;
          final controller3 = ProgressController(
            gateway: _FakeGateway((s, r) {
              calls3++;
              if (calls3 == 1) return Future.value(_buildResult(s, r));
              return lateReload.future;
            }),
            initialRange: _defaultRange,
            idFactory: () => 'id-3',
            clock: () => _now,
          );
          controllers.add(controller3);
          await controller3.bind(scopeA);

          await tester.pumpWidget(_wrapPanel(controller3));
          await tester.pumpAndSettle();
          await _scrollAndTapSinglePump(
            tester,
            find.byKey(ProgressLocalPanel.reloadButtonKey),
          );
          expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

          // Unmount panel while reload is still in flight
          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();

          // Complete late result after panel dispose — must not throw, and caller controller still alive!
          lateReload.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();
          expect(controller3.state.phase, ProgressViewPhase.ready);
          expect(controller3.state.snapshot!.ownerId, 'account-A');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final c in controllers) {
            c.dispose();
          }
        }
      },
    );
  });

  group('Phase validation and local preparation', () {
    testWidgets(
      'surfaces inclusive overlap validation from controller, allows next-day '
      'adjacent phase, and handles stale selectPhase conflict with reload',
      (tester) async {
        var phaseVersion = 1;
        final controller = ProgressController(
          gateway: _FakeGateway(
            (s, r) async => _buildResult(s, r, phaseVersion: phaseVersion),
          ),
          initialRange: _defaultRange,
          idFactory: () => 'phase-new',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Inclusive overlap: 2026-12-12 overlaps existing 2026-12-01..2026-12-12
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateStartFieldKey),
            '2026-12-12',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateEndFieldKey),
            '2026-12-20',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
            'Giai đoạn chồng ngày',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateObjectiveFieldKey),
            'Duy trì',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateSubmitKey),
          );

          expect(
            find.byKey(ProgressLocalPanel.controllerMessageKey),
            findsOneWidget,
          );
          expect(
            find.text('Giai đoạn chồng ngày với giai đoạn hiện có.'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsNothing,
          );
          // Preserves user's current-account input after invalid draft
          final nameField = tester.widget<TextField>(
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
          );
          expect(nameField.controller!.text, 'Giai đoạn chồng ngày');

          // Next-day adjacent: 2026-12-13..2026-12-20 succeeds with local preview
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateStartFieldKey),
            '2026-12-13',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateSubmitKey),
          );
          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.previewTitleKey),
            findsOneWidget,
          );
          expect(
            find.text('Giai đoạn chồng ngày · 13/12/2026 – 20/12/2026'),
            findsOneWidget,
          );
          expect(controller.state.snapshot!.phases.length, 1);

          // Stale phase version on selectPhase -> conflict + explicit reload button
          phaseVersion = 2;
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseSelectButtonKey('phase-1')),
          );
          expect(
            find.text('Giai đoạn đổi trong lúc tải. Hãy chọn lại.'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.conflictReloadButtonKey),
            findsOneWidget,
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.conflictReloadButtonKey),
          );
          expect(find.textContaining('v2'), findsWidgets);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });

  group('Daily metrics edit, clear, tombstone restore, warnings & cancel', () {
    testWidgets(
      'same-day edit retains ID, blank keeps value, clear one succeeds, clear '
      'both fails, stale version conflicts, tombstone excluded from live list '
      'and restores explicitly',
      (tester) async {
        final tombstone = ProgressDailyMetric(
          id: 'm-tombstone',
          ownerId: scopeA.ownerId,
          date: _d('2026-12-03'),
          timezoneSnapshot: 'Asia/Ho_Chi_Minh',
          version: 3,
          deleted: true,
        );
        final controller = ProgressController(
          gateway: _FakeGateway(
            (s, r) async => _buildResult(
              s,
              r,
              metrics: [
                ProgressDailyMetric(
                  id: 'm-2026-12-01',
                  ownerId: s.ownerId,
                  date: _d('2026-12-01'),
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  version: 1,
                  weight: ProgressValue.parse('70'),
                  waist: ProgressValue.parse('80'),
                ),
                tombstone,
                ProgressDailyMetric(
                  id: 'm-2026-12-06',
                  ownerId: s.ownerId,
                  date: _d('2026-12-06'),
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  version: 2,
                  weight: ProgressValue.parse('71'),
                  waist: ProgressValue.parse('79'),
                ),
              ],
            ),
          ),
          initialRange: _defaultRange,
          idFactory: () => 'new-metric-id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Tombstone is excluded from visible live rows
          expect(
            find.byKey(ProgressLocalPanel.metricRowKey('m-tombstone')),
            findsNothing,
          );
          expect(
            find.byKey(ProgressLocalPanel.tombstoneRowKey('m-tombstone')),
            findsOneWidget,
          );

          // Open edit for 2026-12-06 (id: m-2026-12-06, version: 2)
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditButtonKey('m-2026-12-06')),
          );
          expect(
            find.byKey(ProgressLocalPanel.metricEditFormKey),
            findsOneWidget,
          );

          // Edit only weight, leave waist blank -> retains ID and keeps waist 79.00
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricEditWeightFieldKey),
            '72,25',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditSubmitKey),
          );
          expect(controller.state.preview, isNotNull);
          expect(controller.state.preview!.metric!.id, 'm-2026-12-06');
          expect(controller.state.preview!.metric!.weight!.decimal, '72.25');
          expect(controller.state.preview!.metric!.waist!.decimal, '79.00');
          expect(find.text('06/12/2026 · 72,25 kg · 79,00 cm'), findsOneWidget);

          // Clear waist only (leave weight blank -> unchanged 71.00)
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricEditWeightFieldKey),
            '',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditClearWaistKey),
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditSubmitKey),
          );
          expect(controller.state.preview!.metric!.id, 'm-2026-12-06');
          expect(controller.state.preview!.metric!.weight!.decimal, '71.00');
          expect(controller.state.preview!.metric!.waist, isNull);
          expect(
            find.text('06/12/2026 · 71,00 kg · Chưa có số đo vòng eo'),
            findsOneWidget,
          );

          // Clear BOTH weight and waist -> controller rejects
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditClearWeightKey),
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditSubmitKey),
          );
          expect(controller.state.draftPhase, ProgressDraftPhase.invalid);
          expect(
            find.text('Bản ghi ngày cần ít nhất một chỉ số.'),
            findsOneWidget,
          );

          // Free-text create on existing tombstone date sends create expectedVersion 0 -> controller rejects with conflict
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
            '2026-12-03',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateWeightFieldKey),
            '70.50',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
          );
          expect(controller.state.draftPhase, ProgressDraftPhase.conflict);
          expect(
            find.text('Bản ghi đã thay đổi. Hãy tải lại.'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.conflictReloadButtonKey),
            findsOneWidget,
          );

          // Explicit restore on tombstone uses tombstone's version (3) and ID
          await _scrollAndTap(
            tester,
            find.byKey(
              ProgressLocalPanel.tombstoneRestoreButtonKey('m-tombstone'),
            ),
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricRestoreWeightFieldKey),
            '70,50',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricRestoreWaistFieldKey),
            '78,25',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricRestoreSubmitKey),
          );
          expect(
            controller.state.preview!.operation,
            ProgressLocalOperation.metricRestore,
          );
          expect(controller.state.preview!.expectedVersion, 3);
          expect(controller.state.preview!.metric!.id, 'm-tombstone');
          expect(controller.state.preview!.metric!.version, 4);
          expect(controller.state.preview!.metric!.weight!.decimal, '70.50');
          expect(controller.state.preview!.metric!.waist!.decimal, '78.25');

          // Stale version conflict primed on controller surfaces conflict message & reload
          controller.prepareMetric(
            date: _d('2026-12-06'),
            operation: ProgressMetricOperation.patch,
            expectedVersion: 1, // stale (actual is 2)
            weight: const ProgressFieldInput.set('71.5'),
          );
          await tester.pumpAndSettle();
          expect(controller.state.draftPhase, ProgressDraftPhase.conflict);
          expect(
            find.text('Bản ghi đã thay đổi. Hãy tải lại.'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.conflictReloadButtonKey),
            findsOneWidget,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );

    testWidgets(
      'local warning preview + cancelPreview, closed save gate and unchanged '
      'snapshot',
      (tester) async {
        final controller = ProgressController(
          gateway: _FakeGateway((s, r) async => _buildResult(s, r)),
          initialRange: _defaultRange,
          idFactory: () => 'new-id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Trigger out-of-typical-range warning (350,01 kg)
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditButtonKey('m-2026-12-06')),
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricEditWeightFieldKey),
            '350.01',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditSubmitKey),
          );

          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.previewWarningsKey),
            findsOneWidget,
          );
          expect(find.text('Kiểm tra lại cân nặng đã nhập.'), findsOneWidget);
          expect(
            find.textContaining(controller.state.writeGateLabel),
            findsWidgets,
          );
          expect(controller.state.canCommit, isFalse);
          expect(progressWritesEnabled, isFalse);

          // Snapshot remains unchanged
          expect(
            controller.state.snapshot!
                .metricOn(_d('2026-12-06'))!
                .weight!
                .decimal,
            '71.00',
          );

          // Cancel preview
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.cancelPreviewButtonKey),
          );
          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsNothing,
          );
          expect(controller.state.preview, isNull);
          expect(
            controller.state.snapshot!
                .metricOn(_d('2026-12-06'))!
                .weight!
                .decimal,
            '71.00',
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });

  group('Comparison and photo metadata only', () {
    testWidgets(
      'computes +1,00 kg / -1,00 cm for 01/12 vs 06/12 and shows missing labels '
      'without fake zero when field/day is missing',
      (tester) async {
        final controller = ProgressController(
          gateway: _FakeGateway(
            (s, r) async => _buildResult(
              s,
              r,
              metrics: [
                ProgressDailyMetric(
                  id: 'm-01',
                  ownerId: s.ownerId,
                  date: _d('2026-12-01'),
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  version: 1,
                  weight: ProgressValue.parse('70'),
                  waist: ProgressValue.parse('80'),
                ),
                ProgressDailyMetric(
                  id: 'm-04',
                  ownerId: s.ownerId,
                  date: _d('2026-12-04'),
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  version: 1,
                  weight: ProgressValue.parse('70.50'),
                  waist: null,
                ),
                ProgressDailyMetric(
                  id: 'm-06',
                  ownerId: s.ownerId,
                  date: _d('2026-12-06'),
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  version: 1,
                  weight: ProgressValue.parse('71'),
                  waist: ProgressValue.parse('79'),
                ),
              ],
            ),
          ),
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // A 01/12 (70kg/80cm) vs A 06/12 (71kg/79cm) => +1,00 kg / -1,00 cm
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
            '2026-12-01',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareSecondDateFieldKey),
            '2026-12-06',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.compareButtonKey),
          );
          expect(
            find.byKey(ProgressLocalPanel.comparisonResultKey),
            findsOneWidget,
          );
          expect(find.text('+1,00 kg'), findsOneWidget);
          expect(find.text('-1,00 cm'), findsOneWidget);

          // Missing waist field on 2026-12-04 => weight delta shown, waist missing label (no fake 0)
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareSecondDateFieldKey),
            '2026-12-04',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.compareButtonKey),
          );
          expect(find.text('+0,50 kg'), findsOneWidget);
          expect(find.text('Chưa đủ dữ liệu so sánh vòng eo'), findsOneWidget);
          expect(find.text('-80,00 cm'), findsNothing);

          // One missing day (2026-12-05 has no record) => both missing labels, no fake 0
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareSecondDateFieldKey),
            '2026-12-05',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.compareButtonKey),
          );
          expect(find.text('Chưa đủ dữ liệu so sánh cân nặng'), findsOneWidget);
          expect(find.text('Chưa đủ dữ liệu so sánh vòng eo'), findsOneWidget);
          expect(find.text('0,00 kg'), findsNothing);
          expect(find.text('0,00 cm'), findsNothing);

          // Neither day has metrics (2026-12-02 vs 2026-12-05)
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
            '2026-12-02',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.compareButtonKey),
          );
          expect(find.text('Chưa đủ dữ liệu so sánh cân nặng'), findsOneWidget);
          expect(find.text('Chưa đủ dữ liệu so sánh vòng eo'), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );

    testWidgets(
      'handles zero, one, and two ready dated photo metadata only with no '
      'Image widgets and controller-checked distinct dates/ready',
      (tester) async {
        final controllers = <ProgressController>[];
        try {
          // Zero photos
          final zeroCtrl = ProgressController(
            gateway: _FakeGateway(
              (s, r) async => _buildResult(s, r, photos: const []),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(zeroCtrl);
          await zeroCtrl.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(zeroCtrl));
          await tester.pumpAndSettle();
          expect(find.byType(Image), findsNothing);
          expect(find.text('Chọn ảnh của hai ngày khác nhau.'), findsOneWidget);

          // One ready photo
          final oneCtrl = ProgressController(
            gateway: _FakeGateway(
              (s, r) async => _buildResult(
                s,
                r,
                photos: [
                  ProgressPhoto(
                    id: 'photo-1',
                    ownerId: s.ownerId,
                    date: _d('2026-12-01'),
                    version: 1,
                    state: ProgressPhotoState.ready,
                  ),
                ],
              ),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(oneCtrl);
          await oneCtrl.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(oneCtrl));
          await tester.pumpAndSettle();
          expect(find.byType(Image), findsNothing);
          expect(
            find.byKey(ProgressLocalPanel.photoRowKey('photo-1')),
            findsOneWidget,
          );
          expect(find.text('Chọn ảnh của hai ngày khác nhau.'), findsOneWidget);

          // Two ready photos on distinct dates + one non-ready photo
          final twoCtrl = ProgressController(
            gateway: _FakeGateway(
              (s, r) async => _buildResult(
                s,
                r,
                photos: [
                  ProgressPhoto(
                    id: 'photo-01',
                    ownerId: s.ownerId,
                    date: _d('2026-12-01'),
                    version: 1,
                    state: ProgressPhotoState.ready,
                  ),
                  ProgressPhoto(
                    id: 'photo-05-uploading',
                    ownerId: s.ownerId,
                    date: _d('2026-12-05'),
                    version: 1,
                    state: ProgressPhotoState.uploading,
                  ),
                  ProgressPhoto(
                    id: 'photo-06',
                    ownerId: s.ownerId,
                    date: _d('2026-12-06'),
                    version: 1,
                    state: ProgressPhotoState.ready,
                  ),
                ],
              ),
            ),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          controllers.add(twoCtrl);
          await twoCtrl.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(twoCtrl));
          await tester.pumpAndSettle();
          expect(find.byType(Image), findsNothing);

          // Select non-ready photo as second -> controller returns empty photoPair
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.photoSelectFirstKey('photo-01')),
          );
          await _scrollAndTap(
            tester,
            find.byKey(
              ProgressLocalPanel.photoSelectSecondKey('photo-05-uploading'),
            ),
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.comparePhotosButtonKey),
          );
          expect(twoCtrl.state.photoPair, isEmpty);
          expect(find.text('Chọn ảnh của hai ngày khác nhau.'), findsOneWidget);

          // Select two ready distinct-date photos -> controller returns pair + metadata notice
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.photoSelectSecondKey('photo-06')),
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.comparePhotosButtonKey),
          );
          expect(twoCtrl.state.photoPair, hasLength(2));
          expect(
            find.text(
              'Đã chọn hai mốc. Tại đây chỉ hiển thị ngày và trạng thái ảnh.',
            ),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressLocalPanel.photoPairResultKey),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          for (final c in controllers) {
            c.dispose();
          }
        }
      },
    );
  });

  group('Account isolation (A -> B -> A)', () {
    testWidgets(
      'account A -> B -> A never preserves A form values in B and clears on '
      'locked/loading',
      (tester) async {
        final controller = ProgressController(
          gateway: _FakeGateway((s, r) async => _buildResult(s, r)),
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Enter private draft values under account A
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
            '2026-12-01',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
            'Secret Phase A',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
            '2026-12-05',
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateWeightFieldKey),
            '73.45',
          );

          // Switch to account B
          await controller.bind(scopeB);
          await tester.pumpAndSettle();

          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
                )
                .controller!
                .text,
            isEmpty,
          );
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
                )
                .controller!
                .text,
            isEmpty,
          );
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
                )
                .controller!
                .text,
            isEmpty,
          );
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.metricCreateWeightFieldKey),
                )
                .controller!
                .text,
            isEmpty,
          );
          expect(find.text('Secret Phase A'), findsNothing);

          // Enter value under B, then sign out (locked) and return to A
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
            'Secret Phase B',
          );
          await controller.bind(null);
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.lockedKey), findsOneWidget);
          expect(find.text('Secret Phase B'), findsNothing);

          await controller.bind(scopeA);
          await tester.pumpAndSettle();
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
                )
                .controller!
                .text,
            isEmpty,
          );
          expect(find.text('Secret Phase B'), findsNothing);
          expect(find.text('Secret Phase A'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });

  group('Responsiveness, keyboard, semantics & anti-double-tap', () {
    testWidgets(
      'scrolls cleanly without overflow at 320/390px x textScale 1.0/1.8 '
      'with keyboard insets and >=48px touch targets',
      (tester) async {
        final controller = ProgressController(
          gateway: _FakeGateway(
            (s, r) async => _buildResult(
              s,
              r,
              photos: [
                ProgressPhoto(
                  id: 'p1',
                  ownerId: s.ownerId,
                  date: _d('2026-12-01'),
                  version: 1,
                  state: ProgressPhotoState.ready,
                ),
                ProgressPhoto(
                  id: 'p2',
                  ownerId: s.ownerId,
                  date: _d('2026-12-06'),
                  version: 1,
                  state: ProgressPhotoState.ready,
                ),
              ],
            ),
          ),
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          controller.prepareMetric(
            date: _d('2026-12-06'),
            operation: ProgressMetricOperation.patch,
            expectedVersion: 1,
            weight: const ProgressFieldInput.set('350.01'),
          );

          for (final width in [320.0, 390.0]) {
            for (final textScale in [1.0, 1.8]) {
              await tester.pumpWidget(
                _wrapPanel(
                  controller,
                  width: width,
                  height: 640,
                  textScale: textScale,
                  viewInsets: const EdgeInsets.only(bottom: 260),
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);

              // Verify key touch targets >= 48px
              for (final key in [
                ProgressLocalPanel.reloadButtonKey,
                ProgressLocalPanel.cancelPreviewButtonKey,
                ProgressLocalPanel.phaseSelectButtonKey('phase-1'),
                ProgressLocalPanel.metricEditButtonKey('m-2026-12-01'),
                ProgressLocalPanel.compareButtonKey,
                ProgressLocalPanel.phaseCreateSubmitKey,
                ProgressLocalPanel.metricCreateSubmitKey,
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
          controller.dispose();
        }
      },
    );

    testWidgets(
      'supports keyboard focus, SemanticsAction.tap for reload/compare/local '
      'preview/cancel, and suppresses overlapping repeated taps',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        final reloadGate = Completer<ProgressReadResult>();
        var calls = 0;
        final gateway = _FakeGateway((s, r) {
          calls++;
          if (calls == 1) return Future.value(_buildResult(s, r));
          if (calls == 2) return reloadGate.future;
          return Future.value(_buildResult(s, r));
        });
        final controller = ProgressController(
          gateway: gateway,
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Keyboard focus & text entry into compare fields
          await tester.ensureVisible(
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
          );
          await tester.tap(
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
          );
          await tester.pumpAndSettle();
          expect(find.byType(DatePickerDialog), findsOneWidget);
          await tester.tap(find.text('Hủy').last);
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(ProgressLocalPanel.compareFirstDateFieldKey),
            '2026-12-01',
          );
          await tester.sendKeyEvent(LogicalKeyboardKey.tab);
          await tester.pumpAndSettle();
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.compareSecondDateFieldKey),
            '2026-12-06',
          );

          // SemanticsAction.tap on compare button
          await tester.ensureVisible(
            find.byKey(ProgressLocalPanel.compareButtonKey),
          );
          await tester.pumpAndSettle();
          final compareBtnFinder = find.descendant(
            of: find.byKey(ProgressLocalPanel.compareButtonKey),
            matching: find.byType(FilledButton),
          );
          final compareNode = tester.getSemantics(compareBtnFinder);
          expect(
            compareNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          compareNode.owner!.performAction(compareNode.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(find.text('+1,00 kg'), findsOneWidget);

          // SemanticsAction.tap on metric create submit (local preview)
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.metricCreateDateFieldKey),
            '2026-12-05',
          );
          final weightInput = find.byKey(
            ProgressLocalPanel.metricCreateWeightFieldKey,
          );
          await tester.ensureVisible(weightInput);
          await tester.tap(weightInput);
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('body-value-type')));
          await tester.pumpAndSettle();
          await tester.enterText(
            find.byKey(const Key('body-value-keyboard')),
            '70.80',
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('body-value-use')));
          await tester.pumpAndSettle();
          expect(
            tester.widget<TextField>(weightInput).controller!.text,
            '70,8',
          );
          await tester.ensureVisible(
            find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
          );
          await tester.pumpAndSettle();
          final createBtnFinder = find.descendant(
            of: find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
            matching: find.byType(FilledButton),
          );
          final createNode = tester.getSemantics(createBtnFinder);
          expect(
            createNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          createNode.owner!.performAction(createNode.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsOneWidget,
          );
          expect(
            find.text('05/12/2026 · 70,80 kg · Chưa có số đo vòng eo'),
            findsOneWidget,
          );

          // SemanticsAction.tap on cancel preview
          await tester.ensureVisible(
            find.byKey(ProgressLocalPanel.cancelPreviewButtonKey),
          );
          await tester.pumpAndSettle();
          final cancelBtnFinder = find.descendant(
            of: find.byKey(ProgressLocalPanel.cancelPreviewButtonKey),
            matching: find.byType(OutlinedButton),
          );
          final cancelNode = tester.getSemantics(cancelBtnFinder);
          expect(
            cancelNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          cancelNode.owner!.performAction(cancelNode.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressLocalPanel.previewSectionKey),
            findsNothing,
          );

          // SemanticsAction.tap on reload + repeated rapid taps must NOT overlap
          await tester.ensureVisible(
            find.byKey(ProgressLocalPanel.reloadButtonKey),
          );
          await tester.pumpAndSettle();
          final reloadBtnFinder = find.descendant(
            of: find.byKey(ProgressLocalPanel.reloadButtonKey),
            matching: find.byType(OutlinedButton),
          );
          final reloadNode = tester.getSemantics(reloadBtnFinder);
          expect(
            reloadNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          reloadNode.owner!.performAction(reloadNode.id, SemanticsAction.tap);
          // Immediate second tap before pumping / while busy
          reloadNode.owner!.performAction(reloadNode.id, SemanticsAction.tap);
          await tester.pump();
          expect(calls, 2);
          expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

          reloadGate.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.contentKey), findsOneWidget);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'suppresses overlapping failed-reload and selectPhase taps, supports '
      'phase edit/delete & metric delete previews, and handles calendar expiry',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        var clock = _now;
        final failedReloadGate = Completer<ProgressReadResult>();
        final selectPhaseGate = Completer<ProgressReadResult>();
        var calls = 0;
        final controller = ProgressController(
          gateway: _FakeGateway((s, r) {
            calls++;
            if (calls == 1) {
              return Future<ProgressReadResult>.error(StateError('fail'));
            }
            if (calls == 2) return failedReloadGate.future;
            if (calls == 3) return selectPhaseGate.future;
            return Future.value(_buildResult(s, r));
          }),
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => clock,
        );
        try {
          await controller.bind(scopeA);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();
          expect(find.byKey(ProgressLocalPanel.errorKey), findsOneWidget);

          // Rapid double tap on failed reload button must only trigger 1 reload
          final failedReloadBtn = find.descendant(
            of: find.byKey(ProgressLocalPanel.reloadButtonKey),
            matching: find.byType(OutlinedButton),
          );
          final failedReloadNode = tester.getSemantics(failedReloadBtn);
          failedReloadNode.owner!.performAction(
            failedReloadNode.id,
            SemanticsAction.tap,
          );
          failedReloadNode.owner!.performAction(
            failedReloadNode.id,
            SemanticsAction.tap,
          );
          await tester.pump();
          expect(calls, 2);

          failedReloadGate.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();

          // Phase edit preview
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseEditButtonKey('phase-1')),
          );
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseEditNameFieldKey),
            'Giai đoạn đã chỉnh',
          );
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseEditSubmitKey),
          );
          expect(
            controller.state.preview!.operation,
            ProgressLocalOperation.phaseEdit,
          );
          expect(controller.state.preview!.goalPhase!.id, 'phase-1');
          expect(
            controller.state.preview!.goalPhase!.name,
            'Giai đoạn đã chỉnh',
          );

          // Phase delete preview
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.phaseDeleteButtonKey('phase-1')),
          );
          expect(
            controller.state.preview!.operation,
            ProgressLocalOperation.phaseDelete,
          );
          expect(controller.state.preview!.goalPhase!.deleted, isTrue);

          // Metric delete preview
          await _scrollAndTap(
            tester,
            find.byKey(
              ProgressLocalPanel.metricDeleteButtonKey('m-2026-12-06'),
            ),
          );
          expect(
            controller.state.preview!.operation,
            ProgressLocalOperation.metricDelete,
          );
          expect(controller.state.preview!.metric!.deleted, isTrue);

          // Clear-intent toggle supports SemanticsAction.tap
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditButtonKey('m-2026-12-06')),
          );
          final clearWaistFinder = find.byKey(
            ProgressLocalPanel.metricEditClearWaistKey,
          );
          await tester.ensureVisible(clearWaistFinder);
          await tester.pumpAndSettle();
          final clearWaistNode = tester.getSemantics(clearWaistFinder);
          expect(
            clearWaistNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          clearWaistNode.owner!.performAction(
            clearWaistNode.id,
            SemanticsAction.tap,
          );
          await tester.pumpAndSettle();
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.metricEditSubmitKey),
          );
          expect(controller.state.preview!.metric!.waist, isNull);

          // Repeated rapid taps on selectPhase must not overlap
          final selectPhaseFinder = find.byKey(
            ProgressLocalPanel.phaseSelectButtonKey('phase-1'),
          );
          await tester.ensureVisible(selectPhaseFinder);
          await tester.pumpAndSettle();
          final selectPhaseNode = tester.getSemantics(selectPhaseFinder);
          selectPhaseNode.owner!.performAction(
            selectPhaseNode.id,
            SemanticsAction.tap,
          );
          selectPhaseNode.owner!.performAction(
            selectPhaseNode.id,
            SemanticsAction.tap,
          );
          await tester.pump();
          expect(calls, 3);
          selectPhaseGate.complete(_buildResult(scopeA, _defaultRange));
          await tester.pumpAndSettle();
          expect(controller.state.selectedPhaseId, 'phase-1');

          // Calendar expiry actively switches mounted panel to read-only and reload works
          clock = _now.add(const Duration(minutes: 5));
          await tester.pump(const Duration(minutes: 5));
          await tester.pumpAndSettle();
          expect(controller.state.canPrepare, isFalse);
          expect(
            find.byKey(ProgressLocalPanel.readOnlyNoticeKey),
            findsOneWidget,
          );

          // Reset clock and reload explicitly
          clock = _now;
          await _scrollAndTap(
            tester,
            find.byKey(ProgressLocalPanel.reloadButtonKey),
          );
          expect(calls, 4);
          expect(controller.state.canPrepare, isTrue);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Same-controller session rebind while UI async op pending (F1/P2)', () {
    for (final sameOwner in [false, true]) {
      testWidgets('rebind to ${sameOwner ? 'same-owner new scope' : 'account B'} while '
          'UI selectPhase is pending unlocks controls, clears old forms, and '
          'ignores stale callbacks', (tester) async {
        final a = ProgressSessionScope(
          ownerId: 'account-A',
          isCurrent: () => true,
        );
        final replacement = ProgressSessionScope(
          ownerId: sameOwner ? 'account-A' : 'account-B',
          isCurrent: () => true,
        );
        final oldSelectGate = Completer<ProgressReadResult>();
        var calls = 0;
        final controller = ProgressController(
          gateway: _FakeGateway((scope, range) {
            calls++;
            if (calls == 2) return oldSelectGate.future;
            return Future.value(_buildResult(scope, range));
          }),
          initialRange: _defaultRange,
          idFactory: () => 'id',
          clock: () => _now,
        );
        try {
          await controller.bind(a);
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Type draft input under A and capture A's reload callback before rebind
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
            'Draft A before selectPhase',
          );
          final staleReloadBtn = tester.widget<OutlinedButton>(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.reloadButtonKey),
              matching: find.byType(OutlinedButton),
            ),
          );
          final staleReloadCallback = staleReloadBtn.onPressed;
          expect(staleReloadCallback, isNotNull);

          // Start UI selectPhase on A and leave its gateway read pending
          await _scrollAndTapSinglePump(
            tester,
            find.byKey(ProgressLocalPanel.phaseSelectButtonKey('phase-1')),
          );
          expect(calls, 2);
          expect(controller.state.phase, ProgressViewPhase.loading);
          expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

          // Rebind SAME controller to replacement session while A's selectPhase is still pending
          await controller.bind(replacement);
          await tester.pumpAndSettle();
          expect(calls, 3);
          expect(controller.state.phase, ProgressViewPhase.ready);
          expect(controller.state.snapshot!.ownerId, replacement.ownerId);
          expect(controller.state.canPrepare, isTrue);

          // Replacement controls are immediately enabled (not stuck behind old A busy flag)
          final reloadBtn = tester.widget<OutlinedButton>(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.reloadButtonKey),
              matching: find.byType(OutlinedButton),
            ),
          );
          expect(reloadBtn.onPressed, isNotNull);

          final selectPhaseBtn = tester.widget<OutlinedButton>(
            find.descendant(
              of: find.byKey(
                ProgressLocalPanel.phaseSelectButtonKey('phase-1'),
              ),
              matching: find.byType(OutlinedButton),
            ),
          );
          expect(selectPhaseBtn.onPressed, isNotNull);

          final createMetricBtn = tester.widget<FilledButton>(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.metricCreateSubmitKey),
              matching: find.byType(FilledButton),
            ),
          );
          expect(createMetricBtn.onPressed, isNotNull);

          // Old A form values were cleared
          final phaseNameField = tester.widget<TextField>(
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
          );
          expect(phaseNameField.controller!.text, isEmpty);

          // Invoking A's captured stale callback must NOT dispatch another read
          staleReloadCallback!();
          await tester.pump();
          expect(calls, 3);
        } finally {
          if (!oldSelectGate.isCompleted) {
            oldSelectGate.complete(_buildResult(a, _defaultRange));
          }
          await tester.pump();
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      });

      testWidgets(
        'A UI reload pending -> ${sameOwner ? 'same-owner new scope' : 'account B'} '
        'ready -> replacement starts new UI reload -> old A completes keeps '
        'replacement loading/busy without extra dispatch until replacement finishes',
        (tester) async {
          final a = ProgressSessionScope(
            ownerId: 'account-A',
            isCurrent: () => true,
          );
          final replacement = ProgressSessionScope(
            ownerId: sameOwner ? 'account-A' : 'account-B',
            isCurrent: () => true,
          );
          final oldAReload = Completer<ProgressReadResult>();
          final newReplacementReload = Completer<ProgressReadResult>();
          var calls = 0;
          final controller = ProgressController(
            gateway: _FakeGateway((scope, range) {
              calls++;
              if (calls == 2) return oldAReload.future;
              if (calls == 4) return newReplacementReload.future;
              return Future.value(_buildResult(scope, range));
            }),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          try {
            await controller.bind(a);
            await tester.pumpWidget(_wrapPanel(controller));
            await tester.pumpAndSettle();
            expect(calls, 1);

            // 1. Start UI reload on A (stays pending)
            await _scrollAndTapSinglePump(
              tester,
              find.byKey(ProgressLocalPanel.reloadButtonKey),
            );
            expect(calls, 2);
            expect(controller.state.phase, ProgressViewPhase.loading);

            // 2. Rebind SAME controller to replacement -> finishes ready
            await controller.bind(replacement);
            await tester.pumpAndSettle();
            expect(calls, 3);
            expect(controller.state.phase, ProgressViewPhase.ready);
            expect(controller.state.canPrepare, isTrue);

            final replacementReloadBtn = tester.widget<OutlinedButton>(
              find.descendant(
                of: find.byKey(ProgressLocalPanel.reloadButtonKey),
                matching: find.byType(OutlinedButton),
              ),
            );
            expect(replacementReloadBtn.onPressed, isNotNull);
            final capturedReplacementReload = replacementReloadBtn.onPressed!;

            // 3. Replacement starts a NEW UI reload (stays pending)
            await _scrollAndTapSinglePump(
              tester,
              find.byKey(ProgressLocalPanel.reloadButtonKey),
            );
            expect(calls, 4);
            expect(controller.state.phase, ProgressViewPhase.loading);
            expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

            // 4. Old A pending read completes while replacement reload is still in flight
            oldAReload.complete(_buildResult(a, _defaultRange));
            await tester.pump();

            // Replacement MUST remain loading/busy with ZERO extra dispatch
            expect(controller.state.phase, ProgressViewPhase.loading);
            expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);
            expect(calls, 4);

            // Stale/repeated invocation while replacement is busy does nothing
            capturedReplacementReload();
            await tester.pump();
            expect(calls, 4);

            // 5. Replacement read completes -> controls restored immediately
            newReplacementReload.complete(
              _buildResult(replacement, _defaultRange),
            );
            await tester.pumpAndSettle();
            expect(controller.state.phase, ProgressViewPhase.ready);
            expect(controller.state.snapshot!.ownerId, replacement.ownerId);
            expect(controller.state.canPrepare, isTrue);

            final restoredReloadBtn = tester.widget<OutlinedButton>(
              find.descendant(
                of: find.byKey(ProgressLocalPanel.reloadButtonKey),
                matching: find.byType(OutlinedButton),
              ),
            );
            expect(restoredReloadBtn.onPressed, isNotNull);
          } finally {
            if (!oldAReload.isCompleted) {
              oldAReload.complete(_buildResult(a, _defaultRange));
            }
            if (!newReplacementReload.isCompleted) {
              newReplacementReload.complete(
                _buildResult(replacement, _defaultRange),
              );
            }
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            controller.dispose();
          }
        },
      );

      testWidgets(
        'A UI selectPhase pending -> ${sameOwner ? 'same-owner new scope' : 'account B'} '
        'ready -> replacement starts new UI selectPhase -> old A completes keeps '
        'replacement loading/busy until replacement selectPhase finishes',
        (tester) async {
          final a = ProgressSessionScope(
            ownerId: 'account-A',
            isCurrent: () => true,
          );
          final replacement = ProgressSessionScope(
            ownerId: sameOwner ? 'account-A' : 'account-B',
            isCurrent: () => true,
          );
          final oldASelect = Completer<ProgressReadResult>();
          final newReplacementSelect = Completer<ProgressReadResult>();
          var calls = 0;
          final controller = ProgressController(
            gateway: _FakeGateway((scope, range) {
              calls++;
              if (calls == 2) return oldASelect.future;
              if (calls == 4) return newReplacementSelect.future;
              return Future.value(_buildResult(scope, range));
            }),
            initialRange: _defaultRange,
            idFactory: () => 'id',
            clock: () => _now,
          );
          try {
            await controller.bind(a);
            await tester.pumpWidget(_wrapPanel(controller));
            await tester.pumpAndSettle();

            // 1. Start UI selectPhase on A (stays pending)
            await _scrollAndTapSinglePump(
              tester,
              find.byKey(ProgressLocalPanel.phaseSelectButtonKey('phase-1')),
            );
            expect(calls, 2);
            expect(controller.state.phase, ProgressViewPhase.loading);

            // 2. Rebind SAME controller to replacement -> finishes ready
            await controller.bind(replacement);
            await tester.pumpAndSettle();
            expect(calls, 3);
            expect(controller.state.phase, ProgressViewPhase.ready);

            // 3. Replacement starts a NEW UI selectPhase (stays pending)
            await _scrollAndTapSinglePump(
              tester,
              find.byKey(ProgressLocalPanel.phaseSelectButtonKey('phase-1')),
            );
            expect(calls, 4);
            expect(controller.state.phase, ProgressViewPhase.loading);
            expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);

            // 4. Old A pending selectPhase completes -> replacement stays loading, no extra call
            oldASelect.complete(_buildResult(a, _defaultRange));
            await tester.pump();
            expect(controller.state.phase, ProgressViewPhase.loading);
            expect(find.byKey(ProgressLocalPanel.loadingKey), findsOneWidget);
            expect(calls, 4);

            // 5. Replacement selectPhase completes -> selectedPhaseId set & controls restored
            newReplacementSelect.complete(
              _buildResult(replacement, _defaultRange),
            );
            await tester.pumpAndSettle();
            expect(controller.state.phase, ProgressViewPhase.ready);
            expect(controller.state.selectedPhaseId, 'phase-1');
            expect(controller.state.snapshot!.ownerId, replacement.ownerId);

            final restoredSelectBtn = tester.widget<OutlinedButton>(
              find.descendant(
                of: find.byKey(
                  ProgressLocalPanel.phaseSelectButtonKey('phase-1'),
                ),
                matching: find.byType(OutlinedButton),
              ),
            );
            expect(restoredSelectBtn.onPressed, isNotNull);
          } finally {
            if (!oldASelect.isCompleted) {
              oldASelect.complete(_buildResult(a, _defaultRange));
            }
            if (!newReplacementSelect.isCompleted) {
              newReplacementSelect.complete(
                _buildResult(replacement, _defaultRange),
              );
            }
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            controller.dispose();
          }
        },
      );
    }
  });

  group('Candidate local preview copy (serverConfirmationAvailable)', () {
    testWidgets(
      'default mode preserves closed writeGateLabel while true mode swaps copy only without enabling writes',
      (tester) async {
        final scope = ProgressSessionScope(
          ownerId: 'owner-copy',
          isCurrent: () => true,
        );
        final gateway = _FakeGateway(
          (s, r) => Future.value(_buildResult(s, r)),
        );
        final controller = ProgressController(
          gateway: gateway,
          initialRange: _defaultRange,
          idFactory: () => 'id-copy',
          clock: () => _now,
        );
        try {
          await controller.bind(scope);
          final callsAfterBind = gateway.calls;
          final closedLabel = controller.state.writeGateLabel;

          // Prepare a local metric preview so both banner and preview notice render.
          expect(
            controller.prepareMetricText(
              dateText: '2026-12-06',
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('70.5'),
              waist: const ProgressFieldInput.unchanged(),
            ),
            isTrue,
          );
          final draft = controller.state.preview!;

          // 1. Default mode (parameter omitted -> false): exact closed writeGateLabel in both spots.
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          expect(controller.state.canCommit, isFalse);
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.writeGateKey),
              matching: find.text(closedLabel),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.previewSectionKey),
              matching: find.text(
                'Chưa lưu (chỉ xem trước cục bộ). $closedLabel',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.text(ProgressLocalPanel.serverConfirmationAvailableCopy),
            findsNothing,
          );

          // 2. serverConfirmationAvailable: true removes misleading closed text in both spots,
          // keeps unsaved status, canCommit == false, and adds no save/confirm button.
          await tester.pumpWidget(
            _wrapPanel(controller, serverConfirmationAvailable: true),
          );
          await tester.pumpAndSettle();

          expect(controller.state.canCommit, isFalse);
          expect(identical(controller.state.preview, draft), isTrue);
          expect(gateway.calls, callsAfterBind);
          expect(find.textContaining(closedLabel), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.writeGateKey),
              matching: find.text(
                ProgressLocalPanel.serverConfirmationAvailableCopy,
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.previewSectionKey),
              matching: find.text(
                ProgressLocalPanel.serverConfirmationAvailableCopy,
              ),
            ),
            findsOneWidget,
          );
          // Preview card exposes only cancel button, no Save/Confirm button.
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.previewSectionKey),
              matching: find.byType(FilledButton),
            ),
            findsNothing,
          );
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.previewSectionKey),
              matching: find.byKey(ProgressLocalPanel.cancelPreviewButtonKey),
            ),
            findsOneWidget,
          );

          // 3. No overflow at 320px/390px and 1.8x textScale with true copy.
          for (final width in [320.0, 390.0]) {
            await tester.pumpWidget(
              _wrapPanel(
                controller,
                width: width,
                textScale: 1.8,
                serverConfirmationAvailable: true,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );

    testWidgets(
      'toggling serverConfirmationAvailable across rebuilds never clears or submits local draft or form input',
      (tester) async {
        final scope = ProgressSessionScope(
          ownerId: 'owner-toggle',
          isCurrent: () => true,
        );
        final gateway = _FakeGateway(
          (s, r) => Future.value(_buildResult(s, r)),
        );
        final controller = ProgressController(
          gateway: gateway,
          initialRange: _defaultRange,
          idFactory: () => 'id-toggle',
          clock: () => _now,
        );
        final flag = ValueNotifier<bool>(false);
        try {
          await controller.bind(scope);
          final callsAfterBind = gateway.calls;
          final closedLabel = controller.state.writeGateLabel;

          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: ValueListenableBuilder<bool>(
                  valueListenable: flag,
                  builder: (context, available, _) => ProgressLocalPanel(
                    controller: controller,
                    serverConfirmationAvailable: available,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Type unsaved phase draft text and prepare a local metric preview.
          await _scrollAndEnterText(
            tester,
            find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
            'Bản nháp chưa lưu',
          );
          expect(
            controller.prepareMetricText(
              dateText: '2026-12-06',
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('71.5'),
              waist: const ProgressFieldInput.unchanged(),
            ),
            isTrue,
          );
          await tester.pumpAndSettle();
          final draft = controller.state.preview!;

          // Toggle false -> true: draft & form input survive, zero persistence calls.
          flag.value = true;
          await tester.pumpAndSettle();
          expect(identical(controller.state.preview, draft), isTrue);
          expect(controller.state.draftPhase, ProgressDraftPhase.preview);
          expect(controller.state.canCommit, isFalse);
          expect(gateway.calls, callsAfterBind);
          expect(find.textContaining(closedLabel), findsNothing);
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
                )
                .controller!
                .text,
            'Bản nháp chưa lưu',
          );

          // Toggle true -> false: draft & form input still survive, closed copy returns.
          flag.value = false;
          await tester.pumpAndSettle();
          expect(identical(controller.state.preview, draft), isTrue);
          expect(controller.state.draftPhase, ProgressDraftPhase.preview);
          expect(controller.state.canCommit, isFalse);
          expect(gateway.calls, callsAfterBind);
          expect(
            find.descendant(
              of: find.byKey(ProgressLocalPanel.writeGateKey),
              matching: find.text(closedLabel),
            ),
            findsOneWidget,
          );
          expect(
            tester
                .widget<TextField>(
                  find.byKey(ProgressLocalPanel.phaseCreateNameFieldKey),
                )
                .controller!
                .text,
            'Bản nháp chưa lưu',
          );
        } finally {
          flag.dispose();
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });
}
