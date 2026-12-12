import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/application/progress_review_projection.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'progress_controller_test.dart' as fixtures;
import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;

class DeletionPort implements ProgressPhotoDeletionPort {
  @override
  String get backend => photoTestBackend;
  @override
  bool isEnabled = true;
  int inspections = 0, submits = 0, lookups = 0;
  final pending = <String, ProgressPhotoDeleteIntent>{};
  Future<ProgressPhotoDeleteIntent?> Function(ProgressSessionScope)? inspect;
  Future<ProgressPhotoDeleteResult> Function(
    ProgressSessionScope,
    ProgressPhotoDeleteIntent,
  )? submitWork,
      lookupWork;
  @override
  Future<ProgressPhotoDeleteIntent?> pendingIntent(
    ProgressSessionScope s,
  ) async {
    inspections++;
    return inspect == null ? pending[s.ownerId] : await inspect!(s);
  }

  ProgressPhotoDeleteResult reply(
    ProgressPhotoDeleteIntent i, {
    bool deleted = false,
  }) => ProgressPhotoDeleteResult(
    intent: i,
    outcome: deleted
        ? ProgressPhotoDeleteOutcome.deleted
        : ProgressPhotoDeleteOutcome.pending,
    absenceVerified: deleted,
    version: i.expectedVersion + (deleted ? 2 : 1),
  );
  @override
  Future<ProgressPhotoDeleteResult> submit(
    ProgressSessionScope s,
    ProgressPhoto p,
  ) async {
    submits++;
    final i = ProgressPhotoDeleteIntent(
      backend: backend,
      ownerId: s.ownerId,
      photoId: p.id,
      expectedVersion: p.version,
      commandId: photoTestId(100 + submits),
    );
    pending[s.ownerId] = i;
    return submitWork == null ? reply(i) : await submitWork!(s, i);
  }

  @override
  Future<ProgressPhotoDeleteResult?> reconcile(ProgressSessionScope s) async {
    lookups++;
    final i = pending[s.ownerId];
    if (i == null) return null;
    return lookupWork == null ? reply(i) : await lookupWork!(s, i);
  }
}

class DeletionMedia implements ProgressPrivateMediaGateway {
  int calls = 0;
  Future<ProgressMediaPayload> Function(ProgressSessionScope, ProgressPhoto)?
  work;
  ProgressMediaPayload payload(ProgressSessionScope s, ProgressPhoto p) =>
      ProgressMediaPayload(
        ownerId: s.ownerId,
        photoId: p.id,
        version: p.version,
        jpegBytes: Uint8List.fromList([255, 216, 255, 217]),
        validFor: const Duration(seconds: 60),
      );
  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope s,
    ProgressPhoto p,
  ) async {
    calls++;
    return work == null ? payload(s, p) : await work!(s, p);
  }
}

void main() {
  late ProgressController progress;
  late ProgressPrivateMediaController media;
  late ProgressMediaSnapshotBindings bindings;
  late ProgressPhotoDeletionController controller;
  late DeletionPort port;
  late DeletionMedia images;
  late fixtures.Gateway reader;
  ProgressSessionScope? active;
  late ProgressSessionScope scope;
  ProgressSessionScope make(int owner) {
    late ProgressSessionScope s;
    s = ProgressSessionScope(
      ownerId: photoTestId(owner),
      isCurrent: () => identical(active, s),
    );
    return s;
  }

  ProgressPhotoDeleteIntent intent({int owner = 1, int photo = 3}) =>
      ProgressPhotoDeleteIntent(
        backend: photoTestBackend,
        ownerId: photoTestId(owner),
        photoId: photoTestId(photo),
        expectedVersion: 3,
        commandId: photoTestId(101),
      );
  ProgressPhotoDeletionController create({bool production = false}) =>
      production
      ? ProgressPhotoDeletionController(
          progress: progress,
          media: media,
          bindings: bindings,
          port: port,
          currentScope: () => active,
        )
      : ProgressPhotoDeletionController.forTesting(
          progress: progress,
          media: media,
          bindings: bindings,
          port: port,
          currentScope: () => active,
        );
  setUp(() async {
    port = DeletionPort();
    images = DeletionMedia();
    bindings = ProgressMediaSnapshotBindings();
    scope = make(1);
    active = scope;
    reader = fixtures.Gateway((s, r) async {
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
            for (final pair in [
              (3, '2026-12-01'),
              (4, '2026-12-06'),
              (5, '2026-12-07'),
            ])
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
    progress = ProgressController(
      gateway: bindings.track(reader),
      initialRange: fixtures.range,
      idFactory: () => photoTestId(90),
      clock: () => fixtures.now,
    );
    await progress.bind(scope);
    media = ProgressPrivateMediaController(gateway: images);
    media.bind(scope, progress.state.snapshot);
    controller = create();
  });
  tearDown(() {
    controller.dispose();
    media.dispose();
    progress.dispose();
  });

  test(
    'closed production controller never inspects/dispatches or changes read-only images',
    () async {
      controller.dispose();
      media.bind(scope, progress.state.snapshot);
      controller = create(production: true);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.locked);
      await controller.inspectPending();
      await controller.confirm(userConfirmed: true);
      await controller.reconcile(userConfirmed: true);
      expect(port.inspections + port.submits + port.lookups, 0);
      expect(media.state.choices.length, 3);
      expect(progressWritesEnabled, isFalse);
    },
  );
  test(
    'mount/rebind never performs IO; enabled media waits for explicit local pending inspection',
    () async {
      expect(port.inspections, 0);
      expect(media.state.phase, ProgressPrivateMediaPhase.locked);
      expect(controller.canSelect, isFalse);
      await controller.inspectPending();
      expect(port.inspections, 1);
      expect(port.submits + port.lookups, 0);
      expect(controller.canSelect, isTrue);
      expect(media.state.choices.length, 3);
    },
  );
  test(
    'restored pending photo hidden before any media re-selection, no lookup or resend',
    () async {
      port.pending[scope.ownerId] = intent();
      await controller.inspectPending();
      expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
      expect(controller.state.pending!.commandId, photoTestId(101));
      expect(
        media.state.choices.map((p) => p.id),
        isNot(contains(photoTestId(3))),
      );
      expect(await media.selectPair(photoTestId(3), photoTestId(4)), isFalse);
      expect(images.calls, 0);
      expect(port.submits + port.lookups, 0);
    },
  );
  test(
    'only verified tracked scope/snapshot can select; same-owner untracked snapshot cannot authorize',
    () async {
      await controller.inspectPending();
      final replacement = make(1);
      active = replacement;
      controller.refreshBinding();
      expect(controller.canCheck, isFalse);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.locked);
      expect(media.state.phase, ProgressPrivateMediaPhase.locked);
      await progress.bind(replacement);
      await controller.inspectPending();
      expect(controller.canSelect, isTrue);
      expect(controller.selectPhoto(photoTestId(3), 2), isFalse);
      expect(controller.selectPhoto('foreign', 3), isFalse);
      expect(controller.selectPhoto(photoTestId(3), 3), isTrue);
    },
  );
  test(
    'selection/cancel and false confirmation do not persist or revoke images',
    () async {
      await controller.inspectPending();
      expect(controller.selectPhoto(photoTestId(3), 3), isTrue);
      await controller.confirm(userConfirmed: false);
      expect(port.submits, 0);
      expect(media.state.choices.length, 3);
      controller.cancelSelection();
      expect(controller.state.selected, isNull);
      expect(controller.canConfirm, isFalse);
    },
  );
  test(
    'confirmed request revokes held frames and photo IDs, preserves metrics draft and comparison',
    () async {
      await controller.inspectPending();
      expect(await media.selectPair(photoTestId(3), photoTestId(4)), isTrue);
      final frame = media.state.frames.first;
      final bytes = frame.imageBytes!;
      expect(
        progress.compareDates(
          fixtures.d('2026-12-01'),
          fixtures.d('2026-12-06'),
          firstPhotoId: photoTestId(3),
          secondPhotoId: photoTestId(4),
        ),
        isTrue,
      );
      expect(
        progress.prepareMetric(
          date: fixtures.d('2026-12-06'),
          operation: ProgressMetricOperation.patch,
          expectedVersion: 1,
          weight: const ProgressFieldInput.set('72'),
        ),
        isTrue,
      );
      final draft = progress.state.preview,
          comparison = progress.state.comparison;
      final review = ProgressReviewProjection.capture(
        controller: progress,
        currentScope: () => active,
      );
      final gate = Completer<ProgressPhotoDeleteResult>(),
          started = Completer<void>();
      port.submitWork = (s, i) {
        started.complete();
        return gate.future;
      };
      controller.selectPhoto(photoTestId(3), 3);
      final work = controller.confirm(userConfirmed: true);
      await started.future;
      expect(frame.imageBytes, isNull);
      expect(bytes.every((b) => b == 0), isTrue);
      expect(media.state.frames, isEmpty);
      expect(progress.state.photoPair, isEmpty);
      expect(identical(progress.state.preview, draft), isTrue);
      expect(identical(progress.state.comparison, comparison), isTrue);
      expect(progress.state.draftPhase, ProgressDraftPhase.preview);
      expect(review.isCurrent, isFalse);
      gate.complete(port.reply(port.pending[scope.ownerId]!));
      await work;
      expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
      expect(controller.state.message, contains('chưa xác nhận'));
      expect(port.submits, 1);
    },
  );
  test(
    'in-flight read completion cannot restore quarantined image payload',
    () async {
      await controller.inspectPending();
      final pending = Completer<ProgressMediaPayload>(),
          started = Completer<void>();
      ProgressPhoto? requested;
      images.work = (s, p) {
        requested = p;
        started.complete();
        return pending.future;
      };
      final load = media.selectPair(photoTestId(3), photoTestId(4));
      await started.future;
      controller.selectPhoto(photoTestId(3), 3);
      await controller.confirm(userConfirmed: true);
      final payload = images.payload(scope, requested!);
      pending.complete(payload);
      expect(await load, isFalse);
      expect(media.state.frames, isEmpty);
      expect(
        media.state.choices.map((p) => p.id),
        isNot(contains(photoTestId(3))),
      );
    },
  );
  test(
    'stale host rebind/reload cannot restore hidden ready metadata or Review photo pair',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      await controller.confirm(userConfirmed: true);
      await progress.reload();
      media.bind(scope, progress.state.snapshot);
      expect(
        media.state.choices.map((p) => p.id),
        isNot(contains(photoTestId(3))),
      );
      progress.compareDates(
        fixtures.d('2026-12-01'),
        fixtures.d('2026-12-06'),
        firstPhotoId: photoTestId(3),
        secondPhotoId: photoTestId(4),
      );
      expect(progress.state.photoPair, isEmpty);
      expect(port.submits, 1);
    },
  );
  test(
    'inspect failure keeps all images locked until explicit successful retry',
    () async {
      port.inspect = (s) async => throw StateError('SYNTHETIC_DB');
      await controller.inspectPending();
      expect(controller.state.phase, ProgressPhotoDeletionPhase.failed);
      expect(media.state.phase, ProgressPrivateMediaPhase.locked);
      expect(controller.canSelect, isFalse);
      port.inspect = null;
      await controller.inspectPending();
      expect(controller.canSelect, isTrue);
    },
  );
  test(
    'unknown request/null status never announces deletion, retries or unhides target',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      port.submitWork = (s, i) async => throw StateError('SYNTHETIC_UNKNOWN');
      await controller.confirm(userConfirmed: true);
      expect(controller.canReconcile, isTrue);
      port.pending.clear();
      await controller.reconcile(userConfirmed: true);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
      expect(controller.state.message, contains('Chưa'));
      expect(controller.state.hiddenPhotoIds, contains(photoTestId(3)));
      expect(port.submits, 1);
      expect(port.lookups, 1);
    },
  );
  test(
    'verified deleted stays hidden while another photo can be selected; no auto reload',
    () async {
      await controller.inspectPending();
      final reads = reader.calls;
      controller.selectPhoto(photoTestId(3), 3);
      port.submitWork = (s, i) async => port.reply(i, deleted: true);
      await controller.confirm(userConfirmed: true);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.deleted);
      expect(controller.state.message, startsWith('Đã xác minh'));
      expect(reader.calls, reads);
      media.bind(scope, progress.state.snapshot);
      expect(
        controller.state.choices.map((p) => p.id),
        isNot(contains(photoTestId(3))),
      );
      expect(controller.selectPhoto(photoTestId(4), 3), isTrue);
      expect(controller.state.message, isNull);
    },
  );
  for (final sameOwner in [false, true]) {
    test(
      'old completion cannot paint success or unlock new scope operation sameOwner=$sameOwner',
      () async {
        await controller.inspectPending();
        controller.selectPhoto(photoTestId(3), 3);
        final old = Completer<ProgressPhotoDeleteResult>(),
            started = Completer<void>();
        port.submitWork = (s, i) {
          started.complete();
          return old.future;
        };
        final oldWork = controller.confirm(userConfirmed: true);
        await started.future;
        final oldIntent = port.pending[scope.ownerId]!;
        final next = make(sameOwner ? 1 : 2);
        active = next;
        controller.refreshBinding();
        await progress.bind(next);
        final replacement = Completer<ProgressPhotoDeleteIntent?>(),
            ready = Completer<void>();
        port.inspect = (s) {
          ready.complete();
          return replacement.future;
        };
        final checking = controller.inspectPending();
        await ready.future;
        expect(controller.state.isBusy, isTrue);
        old.complete(port.reply(oldIntent, deleted: true));
        await oldWork;
        expect(controller.state.isBusy, isTrue);
        expect(controller.state.message, isNull);
        replacement.complete(sameOwner ? oldIntent : null);
        await checking;
        expect(
          controller.state.phase,
          sameOwner
              ? ProgressPhotoDeletionPhase.pending
              : ProgressPhotoDeletionPhase.idle,
        );
        expect(port.submits, 1);
        expect(
          controller.state.message?.contains('Đã xác minh') ?? false,
          isFalse,
        );
      },
    );
  }
  test(
    'new metric draft during own request survives and suppresses old success',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      final done = Completer<ProgressPhotoDeleteResult>(),
          started = Completer<void>();
      port.submitWork = (s, i) {
        started.complete();
        return done.future;
      };
      final work = controller.confirm(userConfirmed: true);
      await started.future;
      progress.prepareMetric(
        date: fixtures.d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('73'),
      );
      final draft = progress.state.preview;
      expect(controller.state.isBusy, isTrue);
      expect(controller.canSelect, isFalse);
      done.complete(port.reply(port.pending[scope.ownerId]!, deleted: true));
      await work;
      expect(identical(progress.state.preview, draft), isTrue);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.needsCheck);
      expect(controller.state.message, isNull);
      expect(port.lookups, 0);
    },
  );
  test(
    'wrong command status and duplicate taps remain pending, never clear quarantine',
    () async {
      port.pending[scope.ownerId] = intent();
      await controller.inspectPending();
      port.lookupWork = (s, i) async => port.reply(
        ProgressPhotoDeleteIntent(
          backend: i.backend,
          ownerId: i.ownerId,
          photoId: i.photoId,
          expectedVersion: i.expectedVersion,
          commandId: photoTestId(999),
        ),
        deleted: true,
      );
      await controller.reconcile(userConfirmed: true);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
      expect(controller.state.hiddenPhotoIds, contains(photoTestId(3)));
      expect(port.submits, 0);
    },
  );
  test(
    'duplicate confirm/reconcile taps dispatch once and newer draft suppresses recovered success',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      final done = Completer<ProgressPhotoDeleteResult>(),
          started = Completer<void>();
      port.submitWork = (s, i) {
        started.complete();
        return done.future;
      };
      final saving = controller.confirm(userConfirmed: true);
      await started.future;
      await controller.confirm(userConfirmed: true);
      expect(port.submits, 1);
      done.complete(port.reply(port.pending[scope.ownerId]!));
      await saving;
      final looked = Completer<ProgressPhotoDeleteResult>(),
          lookupStarted = Completer<void>();
      port.lookupWork = (s, i) {
        lookupStarted.complete();
        return looked.future;
      };
      final recovery = controller.reconcile(userConfirmed: true);
      await lookupStarted.future;
      await controller.reconcile(userConfirmed: true);
      expect(port.lookups, 1);
      progress.prepareMetric(
        date: fixtures.d('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('74'),
      );
      final draft = progress.state.preview;
      looked.complete(port.reply(port.pending[scope.ownerId]!, deleted: true));
      await recovery;
      expect(identical(progress.state.preview, draft), isTrue);
      expect(controller.state.phase, ProgressPhotoDeletionPhase.needsCheck);
      expect(controller.state.message, isNull);
      expect(controller.state.hiddenPhotoIds, contains(photoTestId(3)));
    },
  );
  test(
    'runtime disabled after pending cannot resurrect quarantined ready metadata',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      await controller.confirm(userConfirmed: true);
      port.isEnabled = false;
      media.bind(scope, progress.state.snapshot);
      expect(
        media.state.choices.map((p) => p.id),
        isNot(contains(photoTestId(3))),
      );
      controller.refreshBinding();
      expect(controller.state.phase, ProgressPhotoDeletionPhase.locked);
      expect(controller.canCheck, isFalse);
    },
  );
  test(
    'dispose owns no injected service and late result does not mutate media/current draft',
    () async {
      await controller.inspectPending();
      controller.selectPhoto(photoTestId(3), 3);
      final done = Completer<ProgressPhotoDeleteResult>(),
          started = Completer<void>();
      port.submitWork = (s, i) {
        started.complete();
        return done.future;
      };
      final work = controller.confirm(userConfirmed: true);
      await started.future;
      controller.dispose();
      done.complete(port.reply(port.pending[scope.ownerId]!, deleted: true));
      await work;
      expect(port.isEnabled, isTrue);
      expect(progress.state.snapshot, isNotNull);
      expect(media.state.frames, isEmpty);
    },
  );
}
