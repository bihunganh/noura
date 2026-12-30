import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_deletion_section.dart';
import 'progress_controller_test.dart' as fixtures;
import 'progress_photo_deletion_controller_test.dart'
    show DeletionPort, DeletionMedia;
import 'progress_photo_journal_test.dart' show photoTestBackend, photoTestId;

class _ReviewBinding {
  final port = DeletionPort();
  final images = DeletionMedia();
  final bindings = ProgressMediaSnapshotBindings();
  late final ProgressController progress;
  late final ProgressPrivateMediaController media;
  late final ProgressPhotoDeletionController controller;
  ProgressSessionScope? active;

  Future<void> initialize() async {
    final reader = fixtures.Gateway((scope, range) async {
      final base = fixtures.result(scope, range);
      return ProgressReadResult(
        scope: scope,
        calendar: base.calendar,
        snapshot: ProgressSnapshot(
          ownerId: scope.ownerId,
          range: range,
          revision: base.snapshot.revision,
          phases: base.snapshot.phases,
          metrics: base.snapshot.metrics,
          photos: [
            for (final id in [3, 4])
              ProgressPhoto(
                id: photoTestId(id),
                ownerId: scope.ownerId,
                date: ProgressDate.parse('2026-12-06'),
                version: 3,
                state: ProgressPhotoState.ready,
              ),
          ],
        ),
      );
    });
    progress = ProgressController(
      gateway: bindings.track(reader),
      initialRange: fixtures.range,
      idFactory: () => photoTestId(90),
      clock: () => fixtures.now,
    );
    media = ProgressPrivateMediaController(gateway: images);
    await bind(1);
    controller = ProgressPhotoDeletionController.forTesting(
      progress: progress,
      media: media,
      bindings: bindings,
      port: port,
      currentScope: () => active,
    );
  }

  Future<void> bind(int owner) async {
    late ProgressSessionScope scope;
    scope = ProgressSessionScope(
      ownerId: photoTestId(owner),
      isCurrent: () => identical(active, scope),
    );
    active = scope;
    await progress.bind(scope);
    media.bind(scope, progress.state.snapshot);
  }

  void pending(int owner) {
    port.pending[photoTestId(owner)] = ProgressPhotoDeleteIntent(
      backend: photoTestBackend,
      ownerId: photoTestId(owner),
      photoId: photoTestId(3),
      expectedVersion: 3,
      commandId: photoTestId(100 + owner),
    );
  }

  void dispose() {
    controller.dispose();
    media.dispose();
    progress.dispose();
  }
}

Widget _host(ProgressPhotoDeletionController c) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: ProgressPhotoDeletionSection(controller: c),
    ),
  ),
);

Future<void> _selected(WidgetTester tester, _ReviewBinding f) async {
  await f.controller.inspectPending();
  f.controller.selectPhoto(photoTestId(3), 3);
  await tester.pumpWidget(_host(f.controller));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'review DUI-F1: rendered confirmation for photo A cannot submit newer photo B before rebuild',
    (tester) async {
      final f = _ReviewBinding();
      await f.initialize();
      try {
        await _selected(tester, f);
        final oldConfirm = tester
            .widget<NouraPrimaryButton>(
              find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            )
            .onPressed!;
        f.controller.selectPhoto(photoTestId(4), 3);
        // No rebuild: the visible confirmation still names photo A.
        oldConfirm();
        await tester.pump();
        expect(
          f.port.submits,
          0,
          reason: 'Consent names A, not newly selected B',
        );
        expect(f.controller.state.selected?.id, photoTestId(4));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        f.dispose();
      }
    },
  );
  testWidgets(
    'review DUI-F1: rendered cancel for photo A cannot clear newer selection B',
    (tester) async {
      final f = _ReviewBinding();
      await f.initialize();
      try {
        await _selected(tester, f);
        final oldCancel = tester
            .widget<NouraOutlinedButton>(
              find.byKey(ProgressPhotoDeletionSection.cancelSelectionButtonKey),
            )
            .onPressed!;
        f.controller.selectPhoto(photoTestId(4), 3);
        oldCancel();
        await tester.pump();
        expect(f.controller.state.selected?.id, photoTestId(4));
        expect(f.port.submits + f.port.lookups, 0);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        f.dispose();
      }
    },
  );
  testWidgets(
    'review DUI-F1: confirmation callback cannot dispatch after section unmount',
    (tester) async {
      final f = _ReviewBinding();
      await f.initialize();
      try {
        await _selected(tester, f);
        final oldConfirm = tester
            .widget<NouraPrimaryButton>(
              find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
            )
            .onPressed!;
        await tester.pumpWidget(const SizedBox.shrink());
        oldConfirm();
        await tester.pump();
        expect(f.port.submits, 0);
        expect(f.controller.state.selected?.id, photoTestId(3));
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        f.dispose();
      }
    },
  );
  for (final owner in [1, 2]) {
    testWidgets(
      'review DUI-F1: old reconcile callback cannot act in replacement session owner=$owner',
      (tester) async {
        final f = _ReviewBinding();
        await f.initialize();
        try {
          f.pending(1);
          await f.controller.inspectPending();
          await tester.pumpWidget(_host(f.controller));
          await tester.pumpAndSettle();
          final oldReconcile = tester
              .widget<NouraPrimaryButton>(
                find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
              )
              .onPressed!;
          await f.bind(owner);
          f.pending(owner);
          await f.controller.inspectPending();
          await tester.pumpAndSettle();
          oldReconcile();
          await tester.pump();
          expect(
            f.port.lookups,
            0,
            reason: 'New session needs a new explicit action',
          );
          expect(f.port.submits, 0);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          f.dispose();
        }
      },
    );
  }
}
