import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_comparison_media_binding.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/application/progress_review_projection.dart';
import 'package:noura/features/progress/data/progress_private_media_runtime.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_host_binding_test.dart' show Source, signedIn;
import 'progress_private_media_runtime_test.dart' as fixture;

class Reader implements ProgressReadGateway {
  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async => ProgressReadResult(
    scope: scope,
    calendar: ProgressCalendar(
      scope: scope,
      today: ProgressDate.parse('2026-12-06'),
      timezone: 'UTC',
      preferenceVersion: 1,
      observedAtUtc: DateTime.now().toUtc(),
      expiresAtUtc: DateTime.now().toUtc().add(const Duration(minutes: 1)),
    ),
    snapshot: ProgressSnapshot(
      ownerId: scope.ownerId,
      range: range,
      revision: 'joined-saved',
      phases: [],
      metrics: [
        for (var i = 0; i < 2; i++)
          ProgressDailyMetric(
            id: fixture.id(60 + i),
            ownerId: scope.ownerId,
            date: ProgressDate.parse(i == 0 ? '2026-12-01' : '2026-12-06'),
            timezoneSnapshot: 'UTC',
            version: 1,
            weight: ProgressValue.parse(i == 0 ? '71.00' : '70.00'),
            waist: ProgressValue.parse(i == 0 ? '80.00' : '79.00'),
          ),
      ],
      photos: fixture.photos(scope.ownerId),
    ),
  );
}

void main() {
  late Source source;
  late ValueNotifier<AuthSessionState> auth;
  late ProgressController progress;
  late ProgressPrivateMediaController media;
  late ProgressPrivateMediaRuntime runtime;
  late ProgressMediaHostBinding host;
  late ProgressComparisonMediaBinding joined;
  late fixture.Wire grant, read;
  late List<String> events;
  setUp(() async {
    source = Source()
      ..value = ProgressSessionScope(
        ownerId: fixture.owner,
        isCurrent: () => true,
      );
    auth = ValueNotifier(signedIn(fixture.owner));
    events = [];
    grant = fixture.Wire(true, events);
    read = fixture.Wire(false, events);
    var nonce = 0;
    runtime = ProgressPrivateMediaRuntime.forTesting(
      config: fixture.config,
      credentials: fixture.Credentials(() => source.value),
      bearerFor: (_) => 'synthetic.jwt.signature',
      grantHttp: grant,
      readHttp: read,
      nonceFactory: () => fixture.id(200 + (nonce++)),
    );
    final registry = ProgressMediaSnapshotBindings();
    progress = ProgressController(
      gateway: registry.track(Reader()),
      initialRange: fixture.range,
      idFactory: () => fixture.id(90),
    );
    media = ProgressPrivateMediaController(gateway: runtime);
    host = ProgressMediaHostBinding(
      progress: progress,
      media: media,
      auth: auth,
      bindings: registry,
      source: source,
    );
    joined = ProgressComparisonMediaBinding(
      progress: progress,
      media: media,
      bindings: registry,
      currentScope: () => source.value,
    );
    await progress.bind(source.value);
  });
  tearDown(() {
    joined.dispose();
    host.dispose();
    media.dispose();
    runtime.dispose();
    progress.dispose();
    source.dispose();
    auth.dispose();
  });
  test(
    'successful explicit image pair aligns metrics and Review to the same two exact dates',
    () async {
      expect(events, isEmpty);
      expect(progress.state.comparison, isNull);
      expect(await media.selectPair(fixture.id(10), fixture.id(11)), isTrue);
      expect(progress.state.comparison!.weightDelta, -100);
      expect(progress.state.comparison!.waistDelta, -100);
      expect(progress.state.photoPair.map((p) => p.id), [
        fixture.id(10),
        fixture.id(11),
      ]);
      final review = ProgressReviewProjection.capture(
        controller: progress,
        currentScope: () => source.value,
      ).read();
      expect(review['has_complete_photo_pair'], isTrue);
      expect((review['comparison'] as Map)['from'], '2026-12-01');
      expect((review['comparison'] as Map)['to'], '2026-12-06');
      expect(events, ['grant', 'read', 'grant', 'read']);
    },
  );
  test(
    'changing metric endpoint revokes old images synchronously without automatic fetch',
    () async {
      await media.selectPair(fixture.id(10), fixture.id(11));
      final frame = media.state.frames.first, held = frame.imageBytes!;
      expect(
        progress.compareDates(
          ProgressDate.parse('2026-12-01'),
          ProgressDate.parse('2026-12-05'),
        ),
        isTrue,
      );
      expect(frame.imageBytes, isNull);
      expect(held.every((v) => v == 0), isTrue);
      expect(media.state.phase, ProgressPrivateMediaPhase.idle);
      expect(progress.state.photoPair, isEmpty);
      expect(progress.state.comparison!.endRecord, isNull);
      expect(events.length, 4);
    },
  );
  test(
    'same completed comparison keeps frames and does not start another grant',
    () async {
      await media.selectPair(fixture.id(10), fixture.id(11));
      final frame = media.state.frames.first;
      progress.compareDates(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-06'),
        firstPhotoId: fixture.id(10),
        secondPhotoId: fixture.id(11),
      );
      expect(identical(media.state.frames.first, frame), isTrue);
      expect(frame.imageBytes, isNotNull);
      expect(events.length, 4);
    },
  );
  for (final sameOwner in [false, true]) {
    test(
      'account/session replacement cannot align stale images sameOwner=$sameOwner',
      () async {
        final pending = Completer<void>();
        read.wait = () => pending.future;
        final old = media.selectPair(fixture.id(10), fixture.id(11));
        await read.entered.future;
        source.replace(
          ProgressSessionScope(
            ownerId: sameOwner ? fixture.owner : fixture.other,
            isCurrent: () => true,
          ),
        );
        auth.value = signedIn(source.value!.ownerId);
        await progress.bind(source.value);
        pending.complete();
        expect(await old, isFalse);
        expect(progress.state.comparison, isNull);
        expect(progress.state.photoPair, isEmpty);
        expect(media.state.frames, isEmpty);
        expect(events, ['grant', 'read']);
      },
    );
  }
  test(
    'failed image attempt does not manufacture new comparison or partial pair',
    () async {
      read.status = 503;
      expect(await media.selectPair(fixture.id(10), fixture.id(11)), isFalse);
      expect(progress.state.comparison, isNull);
      expect(progress.state.photoPair, isEmpty);
      expect(events, ['grant', 'read']);
    },
  );
  test(
    'late image request cannot overwrite a newer metric-date selection',
    () async {
      final pending = Completer<void>();
      read.wait = () => pending.future;
      final old = media.selectPair(fixture.id(10), fixture.id(11));
      await read.entered.future;
      progress.compareDates(
        ProgressDate.parse('2026-12-01'),
        ProgressDate.parse('2026-12-05'),
      );
      expect(media.state.phase, ProgressPrivateMediaPhase.idle);
      pending.complete();
      expect(await old, isFalse);
      expect(progress.state.comparison!.end.value, '2026-12-05');
      expect(progress.state.photoPair, isEmpty);
      expect(events, ['grant', 'read']);
    },
  );
  test(
    'image selection never discards an existing or newer prepared form',
    () async {
      bool draft() => progress.prepareMetric(
        date: ProgressDate.parse('2026-12-06'),
        operation: ProgressMetricOperation.patch,
        expectedVersion: 1,
        weight: const ProgressFieldInput.set('69'),
        waist: const ProgressFieldInput.unchanged(),
      );
      expect(draft(), isTrue);
      final first = progress.state.preview;
      expect(await media.selectPair(fixture.id(10), fixture.id(11)), isFalse);
      expect(identical(progress.state.preview, first), isTrue);
      expect(events, isEmpty);
      progress.cancelPreview();
      final pending = Completer<void>();
      read.wait = () => pending.future;
      final old = media.selectPair(fixture.id(10), fixture.id(11));
      await read.entered.future;
      expect(draft(), isTrue);
      final newer = progress.state.preview;
      pending.complete();
      expect(await old, isFalse);
      expect(identical(progress.state.preview, newer), isTrue);
      expect(progress.state.draftPhase, ProgressDraftPhase.preview);
      expect(events, ['grant', 'read']);
    },
  );
  test(
    'disposing only the selection binding leaves caller-owned controllers alive',
    () async {
      joined.dispose();
      joined.dispose();
      expect(await media.selectPair(fixture.id(10), fixture.id(11)), isTrue);
      expect(progress.state.comparison, isNull);
      expect(media.state.frames.length, 2);
    },
  );
}
