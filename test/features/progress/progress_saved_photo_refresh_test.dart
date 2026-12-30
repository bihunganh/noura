import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_review_projection.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'progress_controller_test.dart' as f;

void main() {
  late ProgressController controller;
  late ProgressSessionScope scope;
  late f.Gateway gateway;
  Completer<void>? hold;
  var photosReady = false, current = true, fail = false;
  setUp(() async {
    hold = null;
    photosReady = false;
    current = true;
    fail = false;
    scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => current);
    gateway = f.Gateway((s, range) async {
      final waiting = hold;
      if (waiting != null) await waiting.future;
      if (fail) throw StateError('private transport error');
      final base = f.result(s, range);
      return ProgressReadResult(
        scope: s,
        calendar: base.calendar,
        snapshot: ProgressSnapshot(
          ownerId: s.ownerId,
          range: range,
          revision: photosReady ? 'after-photo' : 'before-photo',
          phases: base.snapshot.phases,
          metrics: base.snapshot.metrics,
          photos: photosReady
              ? [
                  ProgressPhoto(
                    id: 'new-photo',
                    ownerId: s.ownerId,
                    date: f.d('2026-12-06'),
                    version: 3,
                    state: ProgressPhotoState.ready,
                  ),
                ]
              : [],
        ),
      );
    });
    controller = ProgressController(
      gateway: gateway,
      initialRange: f.range,
      idFactory: () => 'new-metric',
      clock: () => f.now,
    );
    await controller.bind(scope);
  });
  tearDown(() => controller.dispose());
  test(
    'saved photo becomes selectable and Review lease invalidates while phase/deltas remain',
    () async {
      await controller.selectPhase('phase', 1);
      controller.compareDates(f.d('2026-12-01'), f.d('2026-12-06'));
      final old = ProgressReviewProjection.capture(
        controller: controller,
        currentScope: () => scope,
      );
      photosReady = true;
      expect(await controller.refreshSavedPhotos(), isTrue);
      expect(controller.state.snapshot!.photos.single.id, 'new-photo');
      expect(controller.state.selectedPhaseId, 'phase');
      expect(controller.state.selectedPhaseVersion, 1);
      expect(controller.state.comparison!.weightDelta, 100);
      expect(old.isCurrent, isFalse);
    },
  );
  test(
    'local metric draft prevents background refresh and preserves exact preview',
    () async {
      controller.prepareMetric(
        date: f.d('2026-12-05'),
        operation: ProgressMetricOperation.create,
        expectedVersion: 0,
        weight: const ProgressFieldInput.set('72'),
        waist: const ProgressFieldInput.unchanged(),
      );
      final before = controller.state, reads = gateway.calls;
      expect(await controller.refreshSavedPhotos(), isFalse);
      expect(identical(controller.state, before), isTrue);
      expect(gateway.calls, reads);
    },
  );
  test(
    'new draft while read is in flight owns the form; late snapshot cannot clear it',
    () async {
      hold = Completer<void>();
      photosReady = true;
      final task = controller.refreshSavedPhotos();
      controller.prepareMetric(
        date: f.d('2026-12-05'),
        operation: ProgressMetricOperation.create,
        expectedVersion: 0,
        weight: const ProgressFieldInput.set('72'),
        waist: const ProgressFieldInput.unchanged(),
      );
      final before = controller.state;
      hold!.complete();
      expect(await task, isFalse);
      expect(identical(controller.state, before), isTrue);
      expect(controller.state.snapshot!.photos, isEmpty);
    },
  );
  test(
    'failed refresh retains saved snapshot rather than fabricating empty data',
    () async {
      final before = controller.state;
      fail = true;
      expect(await controller.refreshSavedPhotos(), isFalse);
      expect(identical(controller.state, before), isTrue);
    },
  );
  test(
    'revoked session during refresh never publishes late photo metadata',
    () async {
      hold = Completer<void>();
      photosReady = true;
      final task = controller.refreshSavedPhotos();
      current = false;
      hold!.complete();
      expect(await task, isFalse);
      expect(controller.state.phase, ProgressViewPhase.locked);
    },
  );
}
