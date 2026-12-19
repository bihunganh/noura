import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/core/widgets/noura_inline_message.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_deletion_section.dart';

import 'progress_controller_test.dart' as fixtures;
import 'progress_photo_deletion_controller_test.dart'
    show DeletionMedia, DeletionPort;
import 'progress_photo_journal_test.dart' show photoTestBackend, photoTestId;

class _DeletionHarness {
  _DeletionHarness._({
    required this.port,
    required this.images,
    required this.bindings,
    required this.reader,
    required this.progress,
    required this.media,
    required this.scope,
    required this.activeRef,
  });

  final DeletionPort port;
  final DeletionMedia images;
  final ProgressMediaSnapshotBindings bindings;
  final fixtures.Gateway reader;
  final ProgressController progress;
  final ProgressPrivateMediaController media;
  ProgressSessionScope scope;
  final ValueNotifier<ProgressSessionScope?> activeRef;
  final List<ProgressPhotoDeletionController> _controllers = [];
  bool _disposed = false;

  ProgressSessionScope? get active => activeRef.value;
  set active(ProgressSessionScope? value) => activeRef.value = value;

  static Future<_DeletionHarness> create({
    List<(int, String)> photoSpecs = const [
      (3, '2026-12-01'),
      (4, '2026-12-06'),
      (6, '2026-12-06'),
    ],
  }) async {
    final port = DeletionPort();
    final images = DeletionMedia();
    final bindings = ProgressMediaSnapshotBindings();
    final activeRef = ValueNotifier<ProgressSessionScope?>(null);

    ProgressSessionScope makeScope(int owner) {
      late ProgressSessionScope created;
      created = ProgressSessionScope(
        ownerId: photoTestId(owner),
        isCurrent: () => identical(activeRef.value, created),
      );
      return created;
    }

    final initialScope = makeScope(1);
    activeRef.value = initialScope;

    final reader = fixtures.Gateway((s, r) async {
      final base = fixtures.result(s, r);
      return ProgressReadResult(
        scope: s,
        calendar: base.calendar,
        snapshot: ProgressSnapshot(
          ownerId: s.ownerId,
          range: r,
          revision: base.snapshot.revision,
          phases: base.snapshot.phases,
          metrics: base.snapshot.metrics,
          photos: [
            for (final pair in photoSpecs)
              ProgressPhoto(
                id: photoTestId(pair.$1),
                ownerId: s.ownerId,
                date: ProgressDate.parse(pair.$2),
                version: 3,
                state: ProgressPhotoState.ready,
              ),
          ],
        ),
      );
    });

    final progress = ProgressController(
      gateway: bindings.track(reader),
      initialRange: fixtures.range,
      idFactory: () => photoTestId(90),
      clock: () => fixtures.now,
    );
    await progress.bind(initialScope);

    final media = ProgressPrivateMediaController(gateway: images);
    media.bind(initialScope, progress.state.snapshot);

    return _DeletionHarness._(
      port: port,
      images: images,
      bindings: bindings,
      reader: reader,
      progress: progress,
      media: media,
      scope: initialScope,
      activeRef: activeRef,
    );
  }

  ProgressSessionScope makeScope(int owner) {
    late ProgressSessionScope created;
    created = ProgressSessionScope(
      ownerId: photoTestId(owner),
      isCurrent: () => identical(activeRef.value, created),
    );
    return created;
  }

  ProgressPhotoDeleteIntent intent({int owner = 1, int photo = 3}) =>
      ProgressPhotoDeleteIntent(
        backend: photoTestBackend,
        ownerId: photoTestId(owner),
        photoId: photoTestId(photo),
        expectedVersion: 3,
        commandId: photoTestId(101),
      );

  ProgressPhotoDeletionController createController({bool production = false}) {
    final created = production
        ? ProgressPhotoDeletionController(
            progress: progress,
            media: media,
            bindings: bindings,
            port: port,
            currentScope: () => activeRef.value,
          )
        : ProgressPhotoDeletionController.forTesting(
            progress: progress,
            media: media,
            bindings: bindings,
            port: port,
            currentScope: () => activeRef.value,
          );
    _controllers.add(created);
    return created;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final c in _controllers.reversed) {
      c.dispose();
    }
    media.dispose();
    progress.dispose();
    activeRef.dispose();
  }
}

Widget _wrapSection(
  Widget child, {
  double width = 390,
  double textScale = 1.0,
}) => MaterialApp(
  theme: NouraTheme.light,
  builder: (context, inner) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(textScale)),
    child: inner!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      child: Center(
        child: SizedBox(width: width, child: child),
      ),
    ),
  ),
);

Future<void> _tapSelectorAndChoose(
  WidgetTester tester,
  String optionLabel,
) async {
  await tester.ensureVisible(
    find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
  );
  final field = tester.widget<InputDecorator>(
    find.descendant(
      of: find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
      matching: find.byType(InputDecorator),
    ),
  );
  expect(field.decoration.floatingLabelBehavior, FloatingLabelBehavior.always);
  await tester.tap(find.byKey(ProgressPhotoDeletionSection.selectorFieldKey));
  await tester.pumpAndSettle();
  final option = find.text(optionLabel).last;
  await tester.ensureVisible(option);
  await tester.tap(option);
  await tester.pumpAndSettle();
}

void main() {
  group('1. Closed gate & zero auto actions', () {
    testWidgets(
      'default production controller renders exact closed-gate label and omits active controls with zero callbacks',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final controller = harness.createController(production: true);
          expect(progressWritesEnabled, isFalse);
          expect(controller.state.phase, ProgressPhotoDeletionPhase.locked);

          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: controller)),
          );
          await tester.pump();

          expect(
            find.byKey(ProgressPhotoDeletionSection.closedGateKey),
            findsOneWidget,
          );
          expect(find.text('Hiện chưa thể xóa ảnh riêng tư.'), findsOneWidget);
          expect(find.text(controller.writeGateLabel), findsNothing);
          expect(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.selectedCardKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.pendingCardKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
            findsNothing,
          );
          expect(harness.port.inspections, 0);
          expect(harness.port.submits, 0);
          expect(harness.port.lookups, 0);
          expect(harness.images.calls, 0);
          expect(harness.media.state.choices.length, 3);
        } finally {
          harness.dispose();
        }
      },
    );

    testWidgets(
      'enabled mount, parent rebuild, and controller refresh perform zero automatic IO and stay withheld until explicit check',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final controller = harness.createController();
          var buildTicks = 0;
          late StateSetter rebuildParent;

          await tester.pumpWidget(
            _wrapSection(
              StatefulBuilder(
                builder: (context, setState) {
                  rebuildParent = setState;
                  buildTicks++;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('tick-$buildTicks'),
                      ProgressPhotoDeletionSection(controller: controller),
                    ],
                  );
                },
              ),
            ),
          );
          await tester.pump();

          rebuildParent(() {});
          await tester.pump();
          controller.refreshBinding();
          await tester.pump();

          expect(buildTicks, greaterThanOrEqualTo(2));
          expect(controller.state.phase, ProgressPhotoDeletionPhase.needsCheck);
          expect(harness.port.inspections, 0);
          expect(harness.port.submits, 0);
          expect(harness.port.lookups, 0);
          expect(harness.images.calls, 0);
          expect(
            find.byKey(ProgressPhotoDeletionSection.needsCheckNoticeKey),
            findsOneWidget,
          );
          expect(find.textContaining('tạm ẩn'), findsOneWidget);
          expect(find.textContaining('không đồng nghĩa'), findsOneWidget);
          expect(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
            findsNothing,
          );
        } finally {
          harness.dispose();
        }
      },
    );
  });

  group(
    '2. Explicit inspect, select, same-date, empty, failure, cancel, confirm, pending/null, deleted, duplicate taps',
    () {
      testWidgets(
        'inspect DB failure keeps photos withheld until explicit retry succeeds and duplicate inspect taps dispatch once',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final controller = harness.createController();
            final inspectCompleter = Completer<ProgressPhotoDeleteIntent?>();
            final inspectStarted = Completer<void>();
            harness.port.inspect = (s) {
              inspectStarted.complete();
              return inspectCompleter.future;
            };

            await tester.pumpWidget(
              _wrapSection(
                ProgressPhotoDeletionSection(controller: controller),
              ),
            );
            await tester.pump();

            final checkButton = find.byKey(
              ProgressPhotoDeletionSection.checkPendingButtonKey,
            );
            await tester.tap(checkButton);
            await tester.pump();
            await inspectStarted.future;

            // Duplicate tap while in flight must not dispatch again.
            await tester.tap(checkButton, warnIfMissed: false);
            await tester.pump();
            expect(harness.port.inspections, 1);
            expect(
              find.byKey(ProgressPhotoDeletionSection.busyNoticeKey),
              findsOneWidget,
            );

            inspectCompleter.completeError(StateError('SYNTHETIC_DB_ERR'));
            await tester.pumpAndSettle();

            expect(controller.state.phase, ProgressPhotoDeletionPhase.failed);
            expect(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
              findsOneWidget,
            );
            final failedBanner = tester.widget<NouraInlineMessage>(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
            );
            expect(failedBanner.tone, NouraMessageTone.error);
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
              findsNothing,
            );

            // Explicit retry succeeds.
            harness.port.inspect = null;
            await tester.tap(checkButton);
            await tester.pumpAndSettle();

            expect(harness.port.inspections, 2);
            expect(controller.state.phase, ProgressPhotoDeletionPhase.idle);
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
              findsOneWidget,
            );
            expect(harness.port.submits + harness.port.lookups, 0);
            expect(harness.images.calls, 0);
          } finally {
            harness.dispose();
          }
        },
      );

      testWidgets(
        'empty metadata snapshot renders empty state and no selector',
        (tester) async {
          final harness = await _DeletionHarness.create(photoSpecs: const []);
          try {
            final controller = harness.createController();
            await tester.pumpWidget(
              _wrapSection(
                ProgressPhotoDeletionSection(controller: controller),
              ),
            );
            await tester.pump();

            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            );
            await tester.pumpAndSettle();

            expect(
              find.byKey(ProgressPhotoDeletionSection.emptyChoicesKey),
              findsOneWidget,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
              findsNothing,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectedCardKey),
              findsNothing,
            );
          } finally {
            harness.dispose();
          }
        },
      );

      testWidgets(
        'same-date photos render distinct labels, selection changes target without auto-submit, and cancel clears locally',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final controller = harness.createController();
            await tester.pumpWidget(
              _wrapSection(
                ProgressPhotoDeletionSection(controller: controller),
              ),
            );
            await tester.pump();

            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            );
            await tester.pumpAndSettle();

            final firstSameDate = '06/12/2026 · ${photoTestId(4)}';
            final secondSameDate = '06/12/2026 · ${photoTestId(6)}';
            expect(firstSameDate, isNot(secondSameDate));

            // Open selector and confirm both same-date items are distinguishable.
            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
            );
            await tester.pumpAndSettle();
            expect(find.text(firstSameDate), findsAtLeastNWidgets(1));
            expect(find.text(secondSameDate), findsAtLeastNWidgets(1));

            // Select first same-date photo; must NOT auto-confirm.
            await tester.tap(find.text(firstSameDate).last);
            await tester.pumpAndSettle();

            expect(harness.port.submits, 0);
            expect(harness.images.calls, 0);
            expect(find.byType(Image), findsNothing);
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectedCardKey),
              findsOneWidget,
            );
            expect(
              find.descendant(
                of: find.byKey(ProgressPhotoDeletionSection.selectedTargetKey),
                matching: find.text(firstSameDate),
              ),
              findsOneWidget,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.localHideNoticeKey),
              findsOneWidget,
            );
            expect(find.textContaining('xóa hoàn toàn'), findsNothing);
            expect(
              find.textContaining('thu hồi quyền truy cập'),
              findsOneWidget,
            );
            expect(
              find.textContaining(
                'ảnh đã được gỡ khỏi kho lưu trữ của ứng dụng',
              ),
              findsOneWidget,
            );
            expect(
              find.textContaining('bản sao lưu, dữ liệu còn ở nhà cung cấp'),
              findsOneWidget,
            );

            // Change target to second same-date photo.
            await _tapSelectorAndChoose(tester, secondSameDate);
            expect(harness.port.submits, 0);
            expect(
              find.descendant(
                of: find.byKey(ProgressPhotoDeletionSection.selectedTargetKey),
                matching: find.text(secondSameDate),
              ),
              findsOneWidget,
            );

            // Cancel selection locally without submit.
            await tester.ensureVisible(
              find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
            );
            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
            );
            await tester.pumpAndSettle();

            expect(harness.port.submits, 0);
            expect(controller.state.selected, isNull);
            expect(
              find.byKey(ProgressPhotoDeletionSection.selectedCardKey),
              findsNothing,
            );
          } finally {
            harness.dispose();
          }
        },
      );

      testWidgets(
        'inline confirm, duplicate tap guard, pending/null reconciliation, and verified deleted flow',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final controller = harness.createController();
            final submitCompleter = Completer<ProgressPhotoDeleteResult>();
            final submitStarted = Completer<void>();
            harness.port.submitWork = (s, i) {
              submitStarted.complete();
              return submitCompleter.future;
            };

            await tester.pumpWidget(
              _wrapSection(
                ProgressPhotoDeletionSection(controller: controller),
              ),
            );
            await tester.pump();

            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            );
            await tester.pumpAndSettle();

            await _tapSelectorAndChoose(
              tester,
              '01/12/2026 · ${photoTestId(3)}',
            );

            final confirmButton = find.byKey(
              ProgressPhotoDeletionSection.confirmButtonKey,
            );
            await tester.ensureVisible(confirmButton);
            await tester.tap(confirmButton);
            await tester.pump();
            await submitStarted.future;

            // Busy confirm omits cancel and ignores duplicate taps.
            expect(
              find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
              findsNothing,
            );
            await tester.tap(confirmButton, warnIfMissed: false);
            await tester.pump();
            expect(harness.port.submits, 1);

            // Complete as pending (NOT verified deleted).
            final intent = harness.port.pending[harness.scope.ownerId]!;
            submitCompleter.complete(
              harness.port.reply(intent, deleted: false),
            );
            await tester.pumpAndSettle();

            expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
            expect(
              find.byKey(ProgressPhotoDeletionSection.pendingCardKey),
              findsOneWidget,
            );
            final pendingBanner = tester.widget<NouraInlineMessage>(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
            );
            expect(pendingBanner.tone, NouraMessageTone.warning);
            expect(pendingBanner.message, isNot(contains('Đã xác minh')));

            // First reconcile returns null -> stays pending without resubmitting.
            final savedIntent = harness.port.pending.remove(
              harness.scope.ownerId,
            )!;
            final reconcileButton = find.byKey(
              ProgressPhotoDeletionSection.reconcileButtonKey,
            );
            await tester.ensureVisible(reconcileButton);
            await tester.tap(reconcileButton);
            await tester.pumpAndSettle();

            expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
            expect(harness.port.submits, 1);
            expect(harness.port.lookups, 1);
            final stillPendingBanner = tester.widget<NouraInlineMessage>(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
            );
            expect(stillPendingBanner.tone, NouraMessageTone.warning);

            // Second reconcile uses Completer to verify duplicate reconcile guard -> deleted.
            harness.port.pending[harness.scope.ownerId] = savedIntent;
            final lookupCompleter = Completer<ProgressPhotoDeleteResult>();
            final lookupStarted = Completer<void>();
            harness.port.lookupWork = (s, i) {
              lookupStarted.complete();
              return lookupCompleter.future;
            };

            await tester.tap(reconcileButton);
            await tester.pump();
            await lookupStarted.future;
            await tester.tap(reconcileButton, warnIfMissed: false);
            await tester.pump();
            expect(harness.port.lookups, 2);
            expect(harness.port.submits, 1);

            lookupCompleter.complete(
              harness.port.reply(savedIntent, deleted: true),
            );
            await tester.pumpAndSettle();

            expect(controller.state.phase, ProgressPhotoDeletionPhase.deleted);
            final successBanner = tester.widget<NouraInlineMessage>(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
            );
            expect(successBanner.tone, NouraMessageTone.success);
            expect(successBanner.message, startsWith('Đã xác minh'));
            expect(harness.port.submits, 1);
            expect(
              find.byKey(ProgressPhotoDeletionSection.pendingCardKey),
              findsNothing,
            );
          } finally {
            harness.dispose();
          }
        },
      );
    },
  );

  group(
    '3. Rebind A->B, same-owner new session, owned popup vs unrelated dialog, late futures, replacement/unmount',
    () {
      for (final sameOwner in [false, true]) {
        testWidgets(
          'rebind (${sameOwner ? 'same-owner new session' : 'A->B'}) prevents late completion from unlocking new busy op or showing old success',
          (tester) async {
            final harness = await _DeletionHarness.create();
            try {
              final controller = harness.createController();
              await tester.pumpWidget(
                _wrapSection(
                  ProgressPhotoDeletionSection(controller: controller),
                ),
              );
              await tester.pump();

              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              );
              await tester.pumpAndSettle();

              await _tapSelectorAndChoose(
                tester,
                '01/12/2026 · ${photoTestId(3)}',
              );

              final oldConfirm = Completer<ProgressPhotoDeleteResult>();
              final oldStarted = Completer<void>();
              harness.port.submitWork = (s, i) {
                oldStarted.complete();
                return oldConfirm.future;
              };

              await tester.ensureVisible(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              );
              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              );
              await tester.pump();
              await oldStarted.future;
              final oldIntent = harness.port.pending[harness.scope.ownerId]!;

              // Switch to new session (A->B or same-owner new session).
              final nextScope = harness.makeScope(sameOwner ? 1 : 2);
              harness.active = nextScope;
              controller.refreshBinding();
              await tester.pump();
              await harness.progress.bind(nextScope);
              await tester.pump();

              // Start new inspect in new session.
              final newInspect = Completer<ProgressPhotoDeleteIntent?>();
              final newInspectStarted = Completer<void>();
              harness.port.inspect = (s) {
                newInspectStarted.complete();
                return newInspect.future;
              };
              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              );
              await tester.pump();
              await newInspectStarted.future;
              expect(controller.state.isBusy, isTrue);

              // Late old completion resolves as deleted: must NOT unlock or paint success.
              oldConfirm.complete(harness.port.reply(oldIntent, deleted: true));
              await tester.pump();

              expect(controller.state.isBusy, isTrue);
              expect(
                find.byKey(ProgressPhotoDeletionSection.busyNoticeKey),
                findsOneWidget,
              );
              expect(
                find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
                findsNothing,
              );
              expect(find.textContaining('Đã xác minh'), findsNothing);

              // Finish new inspect cleanly.
              newInspect.complete(sameOwner ? oldIntent : null);
              await tester.pumpAndSettle();
              expect(find.textContaining('Đã xác minh'), findsNothing);
              expect(
                controller.state.phase,
                sameOwner
                    ? ProgressPhotoDeletionPhase.pending
                    : ProgressPhotoDeletionPhase.idle,
              );
            } finally {
              harness.dispose();
            }
          },
        );
      }

      testWidgets(
        'rebind disposes only obsolete selector popup without closing an unrelated open dialog',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final controller = harness.createController();
            final activeController =
                ValueNotifier<ProgressPhotoDeletionController>(controller);
            const unrelatedDialogTitle = 'Hộp thoại không liên quan đang mở';
            final uniqueOption = '01/12/2026 · ${photoTestId(3)}';

            try {
              await tester.pumpWidget(
                MaterialApp(
                  theme: NouraTheme.light,
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => Center(
                        child: ElevatedButton(
                          onPressed: () {
                            unawaited(
                              showDialog<void>(
                                context: context,
                                builder: (_) => AlertDialog(
                                  title: const Text(unrelatedDialogTitle),
                                  content: SingleChildScrollView(
                                    child: SizedBox(
                                      width: 320,
                                      child:
                                          ValueListenableBuilder<
                                            ProgressPhotoDeletionController
                                          >(
                                            valueListenable: activeController,
                                            builder: (context, current, _) =>
                                                ProgressPhotoDeletionSection(
                                                  controller: current,
                                                ),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                          child: const Text('Mở hộp thoại'),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              await tester.pump();

              // Open the unrelated host dialog containing the section.
              await tester.tap(find.text('Mở hộp thoại'));
              await tester.pumpAndSettle();
              expect(find.text(unrelatedDialogTitle), findsOneWidget);

              // Check pending locally; option is off-stage before opening popup.
              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              );
              await tester.pumpAndSettle();
              expect(find.text(uniqueOption), findsNothing);

              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
              );
              await tester.pumpAndSettle();

              // Dropdown menu overlay is open on-stage.
              expect(find.text(uniqueOption), findsOneWidget);

              // Rebind controller to a new scope -> keyed dropdown disposes only its own menu.
              final nextScope = harness.makeScope(2);
              harness.active = nextScope;
              controller.refreshBinding();
              await harness.progress.bind(nextScope);
              await tester.pumpAndSettle();

              // Obsolete popup closed while unrelated dialog stays open!
              expect(find.text(unrelatedDialogTitle), findsOneWidget);
              expect(find.text(uniqueOption), findsNothing);
              expect(
                controller.state.phase,
                ProgressPhotoDeletionPhase.needsCheck,
              );

              // Also verify controller replacement while selector stays mounted in idle state.
              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              );
              await tester.pumpAndSettle();
              await tester.tap(
                find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
              );
              await tester.pumpAndSettle();
              expect(find.text(uniqueOption), findsOneWidget);

              final replacement = harness.createController();
              await replacement.inspectPending();
              activeController.value = replacement;
              await tester.pumpAndSettle();

              expect(find.text(unrelatedDialogTitle), findsOneWidget);
              expect(find.text(uniqueOption), findsNothing);
              expect(
                find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
                findsOneWidget,
              );
            } finally {
              activeController.dispose();
            }
          } finally {
            harness.dispose();
          }
        },
      );

      testWidgets(
        'late confirm and reconcile completions never paint old success over a newer metrics form',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final controller = harness.createController();
            await tester.pumpWidget(
              _wrapSection(
                ProgressPhotoDeletionSection(controller: controller),
              ),
            );
            await tester.pump();

            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            );
            await tester.pumpAndSettle();

            await _tapSelectorAndChoose(
              tester,
              '01/12/2026 · ${photoTestId(3)}',
            );

            final confirmDone = Completer<ProgressPhotoDeleteResult>();
            final confirmStarted = Completer<void>();
            harness.port.submitWork = (s, i) {
              confirmStarted.complete();
              return confirmDone.future;
            };

            await tester.ensureVisible(
              find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            );
            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            );
            await tester.pump();
            await confirmStarted.future;

            // Newer metrics draft prepared on same session while confirm is in flight.
            expect(
              harness.progress.prepareMetric(
                date: fixtures.d('2026-12-06'),
                operation: ProgressMetricOperation.patch,
                expectedVersion: 1,
                weight: const ProgressFieldInput.set('73'),
              ),
              isTrue,
            );
            final newerDraft = harness.progress.state.preview;

            confirmDone.complete(
              harness.port.reply(
                harness.port.pending[harness.scope.ownerId]!,
                deleted: true,
              ),
            );
            await tester.pumpAndSettle();

            expect(
              identical(harness.progress.state.preview, newerDraft),
              isTrue,
            );
            expect(
              controller.state.phase,
              ProgressPhotoDeletionPhase.needsCheck,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
              findsNothing,
            );
            expect(find.textContaining('Đã xác minh'), findsNothing);

            // Now verify the same guarantee for a late reconcile completion.
            harness.port.pending[harness.scope.ownerId] = harness.intent(
              photo: 4,
            );
            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
            );
            await tester.pumpAndSettle();
            expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);

            final reconcileDone = Completer<ProgressPhotoDeleteResult>();
            final reconcileStarted = Completer<void>();
            harness.port.lookupWork = (s, i) {
              reconcileStarted.complete();
              return reconcileDone.future;
            };

            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
            );
            await tester.pump();
            await reconcileStarted.future;

            expect(
              harness.progress.prepareMetric(
                date: fixtures.d('2026-12-06'),
                operation: ProgressMetricOperation.patch,
                expectedVersion: 1,
                weight: const ProgressFieldInput.set('74'),
              ),
              isTrue,
            );
            final newestDraft = harness.progress.state.preview;

            reconcileDone.complete(
              harness.port.reply(
                harness.port.pending[harness.scope.ownerId]!,
                deleted: true,
              ),
            );
            await tester.pumpAndSettle();

            expect(
              identical(harness.progress.state.preview, newestDraft),
              isTrue,
            );
            expect(
              controller.state.phase,
              ProgressPhotoDeletionPhase.needsCheck,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
              findsNothing,
            );
            expect(find.textContaining('Đã xác minh'), findsNothing);
          } finally {
            harness.dispose();
          }
        },
      );

      testWidgets(
        'controller replacement switches cleanly and neither replacement nor unmount disposes injected services',
        (tester) async {
          final harness = await _DeletionHarness.create();
          try {
            final first = harness.createController();
            final second = harness.createController(production: true);

            await tester.pumpWidget(
              _wrapSection(ProgressPhotoDeletionSection(controller: first)),
            );
            await tester.pump();
            expect(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              findsOneWidget,
            );

            // Replace controller with closed production controller.
            await tester.pumpWidget(
              _wrapSection(ProgressPhotoDeletionSection(controller: second)),
            );
            await tester.pump();
            expect(
              find.byKey(ProgressPhotoDeletionSection.closedGateKey),
              findsOneWidget,
            );
            expect(
              find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              findsNothing,
            );

            // Unmount widget completely.
            await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
            await tester.pump();

            // Neither controller nor injected services were disposed by the widget.
            void noop() {}
            first.addListener(noop);
            first.removeListener(noop);
            second.addListener(noop);
            second.removeListener(noop);
            harness.progress.addListener(noop);
            harness.progress.removeListener(noop);
            harness.media.addListener(noop);
            harness.media.removeListener(noop);
            first.refreshBinding();
            expect(harness.progress.state.snapshot, isNotNull);
          } finally {
            harness.dispose();
          }
        },
      );
    },
  );

  group('4. Pending safety & zero HTTP on local inspect', () {
    testWidgets(
      'restored pending intent makes zero HTTP/image calls, exposes no secret/command metadata, and offers no clear/unhide/new-key/resend actions',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final pendingIntent = harness.intent(photo: 3);
          harness.port.pending[harness.scope.ownerId] = pendingIntent;
          final controller = harness.createController();

          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: controller)),
          );
          await tester.pump();

          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.pumpAndSettle();

          expect(harness.port.inspections, 1);
          expect(harness.port.submits, 0);
          expect(harness.port.lookups, 0);
          expect(harness.images.calls, 0);
          expect(
            find.byKey(ProgressPhotoDeletionSection.pendingCardKey),
            findsOneWidget,
          );
          expect(find.textContaining('xóa hoàn toàn'), findsNothing);
          expect(
            find.textContaining('giữ suất ảnh trong ngày'),
            findsOneWidget,
          );
          expect(
            find.textContaining('không tải lên ảnh mới để thay thế'),
            findsOneWidget,
          );
          expect(
            find.textContaining('bản sao lưu, dữ liệu còn ở nhà cung cấp'),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
            findsNothing,
          );

          // Never expose commandId, backend URL, or clear/unhide/new-key/resend buttons.
          expect(find.textContaining(pendingIntent.commandId), findsNothing);
          expect(find.textContaining(pendingIntent.backend), findsNothing);
          expect(find.textContaining('http://'), findsNothing);
          expect(find.textContaining('https://'), findsNothing);
          expect(find.textContaining('Gửi lại'), findsNothing);
          expect(find.textContaining('Khôi phục ảnh'), findsNothing);
          expect(find.textContaining('Hiện lại'), findsNothing);
          expect(find.textContaining('Xóa nhật ký'), findsNothing);
          expect(find.textContaining('Tạo khóa mới'), findsNothing);
          expect(find.byType(Image), findsNothing);
        } finally {
          harness.dispose();
        }
      },
    );

    testWidgets(
      'unknown confirm failure enters pending and status recovery never resubmits (submits remains 1)',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final controller = harness.createController();
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: controller)),
          );
          await tester.pump();

          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.pumpAndSettle();

          await _tapSelectorAndChoose(tester, '01/12/2026 · ${photoTestId(3)}');

          harness.port.submitWork = (s, i) async =>
              throw StateError('SYNTHETIC_UNKNOWN_NETWORK');

          await tester.ensureVisible(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
          );
          await tester.pumpAndSettle();

          expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
          expect(harness.port.submits, 1);
          expect(harness.port.lookups, 0);
          expect(
            find.byKey(ProgressPhotoDeletionSection.pendingCardKey),
            findsOneWidget,
          );
          expect(find.textContaining('xóa hoàn toàn'), findsNothing);
          expect(
            find.textContaining('giữ suất ảnh trong ngày'),
            findsOneWidget,
          );
          expect(
            find.textContaining('không tải lên ảnh mới để thay thế'),
            findsOneWidget,
          );
          expect(
            find.textContaining('bản sao lưu, dữ liệu còn ở nhà cung cấp'),
            findsOneWidget,
          );
          final unknownBanner = tester.widget<NouraInlineMessage>(
            find.byKey(ProgressPhotoDeletionSection.statusMessageKey),
          );
          expect(unknownBanner.tone, NouraMessageTone.warning);

          // Explicit reconcile recovers verified deletion without calling submit again.
          harness.port.lookupWork = (s, i) async =>
              harness.port.reply(i, deleted: true);
          await tester.ensureVisible(
            find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
          );
          await tester.pumpAndSettle();

          expect(harness.port.submits, 1);
          expect(harness.port.lookups, 1);
          expect(controller.state.phase, ProgressPhotoDeletionPhase.deleted);
        } finally {
          harness.dispose();
        }
      },
    );
  });

  group(
    '5. Responsive layout (320px/390px at 1.0x/1.8x), >=48px targets & semantics',
    () {
      for (final width in [320.0, 390.0]) {
        for (final textScale in [1.0, 1.8]) {
          testWidgets(
            'no overflow, >=48px enabled hit targets, and meaningful semantics at width=$width scale=$textScale',
            (tester) async {
              final semanticsHandle = tester.ensureSemantics();
              final harness = await _DeletionHarness.create();
              try {
                tester.view.devicePixelRatio = 1.0;
                tester.view.physicalSize = Size(width, 900);
                addTearDown(tester.view.reset);

                final controller = harness.createController();
                await tester.pumpWidget(
                  _wrapSection(
                    ProgressPhotoDeletionSection(controller: controller),
                    width: width,
                    textScale: textScale,
                  ),
                );
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);

                // needsCheck state hit target & semantics.
                final checkFinder = find.byKey(
                  ProgressPhotoDeletionSection.checkPendingButtonKey,
                );
                final checkSize = tester.getSize(checkFinder);
                expect(checkSize.width, greaterThanOrEqualTo(48));
                expect(checkSize.height, greaterThanOrEqualTo(48));
                expect(
                  tester.getSemantics(checkFinder).label,
                  contains('Kiểm tra yêu cầu xóa chờ'),
                );

                // Inspect -> select photo -> verify selector, target/date semantics, confirm & cancel targets.
                await tester.ensureVisible(checkFinder);
                await tester.tap(checkFinder);
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);

                final selectorFinder = find.byKey(
                  ProgressPhotoDeletionSection.selectorFieldKey,
                );
                final selectorSize = tester.getSize(selectorFinder);
                expect(selectorSize.width, greaterThanOrEqualTo(48));
                expect(selectorSize.height, greaterThanOrEqualTo(48));

                await _tapSelectorAndChoose(
                  tester,
                  '06/12/2026 · ${photoTestId(4)}',
                );
                expect(tester.takeException(), isNull);

                final targetSemantics = tester.getSemantics(
                  find.byKey(ProgressPhotoDeletionSection.selectedTargetKey),
                );
                expect(targetSemantics.label, contains('06/12/2026'));
                expect(targetSemantics.label, contains(photoTestId(4)));

                final confirmFinder = find.byKey(
                  ProgressPhotoDeletionSection.confirmButtonKey,
                );
                final confirmSize = tester.getSize(confirmFinder);
                expect(confirmSize.width, greaterThanOrEqualTo(48));
                expect(confirmSize.height, greaterThanOrEqualTo(48));
                expect(
                  tester.getSemantics(confirmFinder).label,
                  contains('Xác nhận xóa ảnh'),
                );

                final cancelFinder = find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                );
                final cancelSize = tester.getSize(cancelFinder);
                expect(cancelSize.width, greaterThanOrEqualTo(48));
                expect(cancelSize.height, greaterThanOrEqualTo(48));
                expect(
                  tester.getSemantics(cancelFinder).label,
                  contains('Bỏ chọn ảnh'),
                );

                // Confirm -> pending state -> verify reconcile target & semantics.
                await tester.ensureVisible(confirmFinder);
                await tester.tap(confirmFinder);
                await tester.pumpAndSettle();
                expect(tester.takeException(), isNull);

                final reconcileFinder = find.byKey(
                  ProgressPhotoDeletionSection.reconcileButtonKey,
                );
                final reconcileSize = tester.getSize(reconcileFinder);
                expect(reconcileSize.width, greaterThanOrEqualTo(48));
                expect(reconcileSize.height, greaterThanOrEqualTo(48));
                expect(
                  tester.getSemantics(reconcileFinder).label,
                  contains('Đối soát yêu cầu xóa'),
                );
              } finally {
                harness.dispose();
                semanticsHandle.dispose();
              }
            },
          );
        }
      }
    },
  );

  group('6. Stale action callback guards (DUI-F1/P2) & fresh current callbacks', () {
    testWidgets(
      'stale inspect callbacks reject unmount, controller replacement, rebind, and new metrics form while fresh inspect succeeds',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final first = harness.createController();
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: first)),
          );
          await tester.pump();

          // 1) Stale primary inspect callback after controller replacement.
          final stalePrimaryOnReplace = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              )
              .onPressed!;
          final second = harness.createController();
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: second)),
          );
          await tester.pump();

          stalePrimaryOnReplace();
          await tester.pump();
          expect(harness.port.inspections, 0);

          // 2) Stale primary inspect callback after new metrics form boundary.
          final stalePrimaryOnForm = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              )
              .onPressed!;
          expect(
            harness.progress.prepareMetric(
              date: fixtures.d('2026-12-06'),
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('75'),
            ),
            isTrue,
          );
          stalePrimaryOnForm();
          await tester.pump();
          expect(harness.port.inspections, 0);

          // Fresh primary inspect callback after rebuild succeeds.
          await tester.pump();
          final inspectGate = Completer<ProgressPhotoDeleteIntent?>();
          final inspectStarted = Completer<void>();
          harness.port.inspect = (s) {
            inspectStarted.complete();
            return inspectGate.future;
          };
          final freshPrimaryInspect = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              )
              .onPressed!;
          freshPrimaryInspect();
          await tester.pump();
          await inspectStarted.future;
          expect(harness.port.inspections, 1);
          inspectGate.complete(null);
          await tester.pumpAndSettle();
          harness.port.inspect = null;

          // 3) Stale secondary (idle) re-check callback after rebind & unmount.
          final staleSecondaryOnRebind = tester
              .widget<NouraOutlinedButton>(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              )
              .onPressed!;
          final nextScope = harness.makeScope(2);
          harness.active = nextScope;
          second.refreshBinding();
          await harness.progress.bind(nextScope);
          staleSecondaryOnRebind();
          await tester.pump();
          expect(harness.port.inspections, 1);

          // Capture fresh primary inspect on nextScope, then unmount -> rejected.
          await tester.pumpAndSettle();
          final stalePrimaryOnUnmount = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
              )
              .onPressed!;
          await tester.pumpWidget(const SizedBox.shrink());
          stalePrimaryOnUnmount();
          await tester.pump();
          expect(harness.port.inspections, 1);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
        }
      },
    );

    testWidgets(
      'stale confirm and cancel reject controller replacement, ABA selection change, new metrics form, and unmount while fresh callbacks work',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          final first = harness.createController();
          await first.inspectPending();
          expect(first.selectPhoto(photoTestId(3), 3), isTrue);

          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: first)),
          );
          await tester.pumpAndSettle();

          final oldConfirmForReplace = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              )
              .onPressed!;
          final oldCancelForReplace = tester
              .widget<NouraOutlinedButton>(
                find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                ),
              )
              .onPressed!;

          // 1) Controller replacement: old callbacks cannot mutate first or second.
          final second = harness.createController();
          await second.inspectPending();
          expect(second.selectPhoto(photoTestId(4), 3), isTrue);
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: second)),
          );
          await tester.pumpAndSettle();

          oldConfirmForReplace();
          oldCancelForReplace();
          await tester.pump();
          expect(harness.port.submits, 0);
          expect(first.state.selected?.id, photoTestId(3));
          expect(second.state.selected?.id, photoTestId(4));

          // 2) ABA selection race (4 -> 6 -> 4 without rebuild): old state rejected.
          final oldConfirmABA = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              )
              .onPressed!;
          final oldCancelABA = tester
              .widget<NouraOutlinedButton>(
                find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                ),
              )
              .onPressed!;
          expect(second.selectPhoto(photoTestId(6), 3), isTrue);
          expect(second.selectPhoto(photoTestId(4), 3), isTrue);
          oldConfirmABA();
          oldCancelABA();
          await tester.pump();
          expect(harness.port.submits, 0);
          expect(second.state.selected?.id, photoTestId(4));

          // 3) New metrics form boundary: old confirm/cancel rejected & draft survives.
          await tester.pumpAndSettle();
          final oldConfirmForForm = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              )
              .onPressed!;
          final oldCancelForForm = tester
              .widget<NouraOutlinedButton>(
                find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                ),
              )
              .onPressed!;
          expect(
            harness.progress.prepareMetric(
              date: fixtures.d('2026-12-06'),
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('76'),
            ),
            isTrue,
          );
          final activeDraft = harness.progress.state.preview;
          oldConfirmForForm();
          oldCancelForForm();
          await tester.pump();
          expect(harness.port.submits, 0);
          expect(
            identical(harness.progress.state.preview, activeDraft),
            isTrue,
          );

          // 4) Re-select photo 4, verify stale cancel after unmount does nothing.
          expect(second.selectPhoto(photoTestId(4), 3), isTrue);
          await tester.pumpAndSettle();
          final oldCancelForUnmount = tester
              .widget<NouraOutlinedButton>(
                find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                ),
              )
              .onPressed!;
          await tester.pumpWidget(const SizedBox.shrink());
          oldCancelForUnmount();
          await tester.pump();
          expect(second.state.selected?.id, photoTestId(4));

          // 5) Re-mount and verify fresh cancel and fresh confirm still work.
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: second)),
          );
          await tester.pumpAndSettle();
          final freshCancel = tester
              .widget<NouraOutlinedButton>(
                find.byKey(
                  ProgressPhotoDeletionSection.cancelSelectionButtonKey,
                ),
              )
              .onPressed!;
          freshCancel();
          await tester.pumpAndSettle();
          expect(second.state.selected, isNull);

          expect(second.selectPhoto(photoTestId(6), 3), isTrue);
          await tester.pumpAndSettle();
          final submitGate = Completer<ProgressPhotoDeleteResult>();
          final submitStarted = Completer<void>();
          harness.port.submitWork = (s, i) {
            submitStarted.complete();
            return submitGate.future;
          };
          final freshConfirm = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
              )
              .onPressed!;
          freshConfirm();
          await tester.pump();
          await submitStarted.future;
          expect(harness.port.submits, 1);
          submitGate.complete(
            harness.port.reply(
              harness.port.pending[harness.scope.ownerId]!,
              deleted: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(second.state.phase, ProgressPhotoDeletionPhase.deleted);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
        }
      },
    );

    testWidgets(
      'stale reconcile rejects unmount, controller replacement, and new metrics form while fresh reconcile works',
      (tester) async {
        final harness = await _DeletionHarness.create();
        try {
          harness.port.pending[harness.scope.ownerId] = harness.intent(
            photo: 3,
          );
          final first = harness.createController();
          await first.inspectPending();

          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: first)),
          );
          await tester.pumpAndSettle();

          // 1) Stale reconcile after controller replacement.
          final oldReconcileOnReplace = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
              )
              .onPressed!;
          final second = harness.createController();
          await second.inspectPending();
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: second)),
          );
          await tester.pumpAndSettle();

          oldReconcileOnReplace();
          await tester.pump();
          expect(harness.port.lookups, 0);
          expect(harness.port.submits, 0);

          // 2) Stale reconcile after new metrics form boundary.
          final oldReconcileOnForm = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
              )
              .onPressed!;
          expect(
            harness.progress.prepareMetric(
              date: fixtures.d('2026-12-06'),
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('77'),
            ),
            isTrue,
          );
          oldReconcileOnForm();
          await tester.pump();
          expect(harness.port.lookups, 0);

          // 3) Stale reconcile after unmount.
          await tester.pumpAndSettle();
          final oldReconcileOnUnmount = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
              )
              .onPressed!;
          await tester.pumpWidget(const SizedBox.shrink());
          oldReconcileOnUnmount();
          await tester.pump();
          expect(harness.port.lookups, 0);

          // 4) Re-mount and verify fresh reconcile dispatches cleanly.
          await tester.pumpWidget(
            _wrapSection(ProgressPhotoDeletionSection(controller: second)),
          );
          await tester.pumpAndSettle();
          final lookupGate = Completer<ProgressPhotoDeleteResult>();
          final lookupStarted = Completer<void>();
          harness.port.lookupWork = (s, i) {
            lookupStarted.complete();
            return lookupGate.future;
          };
          final freshReconcile = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
              )
              .onPressed!;
          freshReconcile();
          await tester.pump();
          await lookupStarted.future;
          expect(harness.port.lookups, 1);
          expect(harness.port.submits, 0);
          lookupGate.complete(
            harness.port.reply(
              harness.port.pending[harness.scope.ownerId]!,
              deleted: true,
            ),
          );
          await tester.pumpAndSettle();
          expect(second.state.phase, ProgressPhotoDeletionPhase.deleted);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          harness.dispose();
        }
      },
    );
  });
}
