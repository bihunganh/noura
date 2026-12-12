import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_review_projection.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_controller_test.dart' as fixture;

void main() {
  late ProgressController controller;
  late ProgressSessionScope scope;
  var current = true, empty = false, fail = false, pendingPhoto = false;
  ProgressReviewProjection capture() => ProgressReviewProjection.capture(
    controller: controller,
    currentScope: () => scope,
  );
  setUp(() async {
    current = true;
    empty = false;
    fail = false;
    pendingPhoto = false;
    scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => current);
    final gateway = fixture.Gateway((s, r) async {
      if (fail) throw StateError('synthetic unavailable');
      final base = fixture.result(s, r, empty: empty);
      return ProgressReadResult(
        scope: s,
        calendar: base.calendar,
        snapshot: ProgressSnapshot(
          ownerId: s.ownerId,
          range: r,
          revision: base.snapshot.revision,
          phases: base.snapshot.phases,
          metrics: base.snapshot.metrics,
          photos: empty
              ? []
              : [
                  ProgressPhoto(
                    id: 'photo-start',
                    ownerId: s.ownerId,
                    date: fixture.d('2026-12-01'),
                    version: 1,
                    state: ProgressPhotoState.ready,
                  ),
                  ProgressPhoto(
                    id: 'photo-end',
                    ownerId: s.ownerId,
                    date: fixture.d('2026-12-06'),
                    version: 2,
                    state: pendingPhoto
                        ? ProgressPhotoState.deletePending
                        : ProgressPhotoState.ready,
                  ),
                ].where((p) => r.contains(p.date)).toList(),
        ),
      );
    });
    controller = ProgressController(
      gateway: gateway,
      initialRange: fixture.range,
      idFactory: () => 'new-row',
      clock: () => fixture.now,
    );
    await controller.bind(scope);
  });
  tearDown(() => controller.dispose());

  test(
    'selected phase, exact endpoints and explicit ready photo IDs feed Review',
    () async {
      expect(await controller.selectPhase('phase', 1), isTrue);
      expect(
        controller.compareDates(
          fixture.d('2026-12-01'),
          fixture.d('2026-12-06'),
          firstPhotoId: 'photo-start',
          secondPhotoId: 'photo-end',
        ),
        isTrue,
      );
      final result = capture().read();
      final selection = result['selection'] as Map;
      final comparison = result['comparison'] as Map;
      expect(selection, {
        'phase_id': 'phase',
        'phase_version': 1,
        'from': '2026-12-01',
        'to': '2026-12-12',
      });
      expect(comparison['weight_delta_hundredths_kg'], 100);
      expect(comparison['waist_delta_hundredths_cm'], -100);
      expect(result['has_complete_photo_pair'], isTrue);
      expect((result['photo_pair'] as List).length, 2);
      expect(result['atomic_with_other_domains'], isFalse);
    },
  );
  test(
    'missing exact endpoint stays null and never chooses nearest saved metric',
    () {
      controller.compareDates(fixture.d('2026-12-03'), fixture.d('2026-12-06'));
      final c = capture().read()['comparison'] as Map;
      expect(c['start_record'], isNull);
      expect(c['end_record'], isNotNull);
      expect(c['weight_delta_hundredths_kg'], isNull);
      expect(c['waist_delta_hundredths_cm'], isNull);
    },
  );
  test('photos are not auto-selected and do not provide missing metrics', () {
    controller.compareDates(fixture.d('2026-12-01'), fixture.d('2026-12-06'));
    final result = capture().read();
    expect(result['has_complete_photo_pair'], isFalse);
    expect(result['photo_pair'], isEmpty);
  });
  test('delete-pending photo cannot enter Review comparison', () async {
    pendingPhoto = true;
    await controller.reload();
    controller.compareDates(
      fixture.d('2026-12-01'),
      fixture.d('2026-12-06'),
      firstPhotoId: 'photo-start',
      secondPhotoId: 'photo-end',
    );
    expect(capture().read()['photo_pair'], isEmpty);
  });
  test('uncommitted form data never replaces saved snapshot in Review', () {
    expect(
      controller.prepareMetric(
        date: fixture.d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('99'),
      ),
      isTrue,
    );
    final records = capture().read()['metrics'] as List;
    expect((records.last as Map)['weight_hundredths_kg'], 7100);
    expect((records.last as Map)['timezone_snapshot'], 'UTC');
  });
  test(
    'owner/session/selection changes invalidate retained Review leases',
    () async {
      final first = capture();
      controller.compareDates(fixture.d('2026-12-01'), fixture.d('2026-12-06'));
      expect(first.isCurrent, isFalse);
      expect(first.read, throwsStateError);
      final second = capture();
      current = false;
      scope = ProgressSessionScope(ownerId: 'B', isCurrent: () => true);
      await controller.bind(scope);
      expect(second.isCurrent, isFalse);
      expect(second.read, throwsStateError);
      expect(capture().read()['owner_id'], 'B');
      final third = capture();
      scope = ProgressSessionScope(ownerId: 'B', isCurrent: () => true);
      await controller.bind(scope);
      expect(third.isCurrent, isFalse);
    },
  );
  test(
    'empty, unavailable and disposed are distinct; no fabricated empty on failure',
    () async {
      empty = true;
      await controller.reload();
      expect(capture().read()['metrics'], isEmpty);
      final previous = capture();
      fail = true;
      await controller.reload();
      expect(previous.isCurrent, isFalse);
      expect(capture, throwsStateError);
    },
  );
  test('output is immutable and excludes private image transport material', () {
    final lease = capture(), result = capture().read();
    expect(() => result['owner_id'] = 'B', throwsUnsupportedError);
    expect(() => (result['metrics'] as List).clear(), throwsUnsupportedError);
    expect(
      () => (result['selection'] as Map)['from'] = 'invalid',
      throwsUnsupportedError,
    );
    expect(lease.toString(), 'ProgressReviewProjection(redacted)');
    for (final key in [
      'url',
      'token',
      'grant',
      'object_key',
      'bytes',
      'secret',
    ]) {
      expect(result.containsKey(key), isFalse);
    }
  });
}
