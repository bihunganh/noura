import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';

import 'progress_controller_test.dart' as fixture;
import 'progress_host_binding_test.dart' show Source, signedIn, scope;
import 'progress_host_providers_test.dart' show AppAuth;
import 'progress_private_media_controller_test.dart' as media;

void main() {
  for (final sameOwner in [false, true]) {
    test(
      'snapshot provenance rejects old same-controller scope; sameOwner=$sameOwner',
      () async {
        final source = Source()..value = scope('A');
        final auth = ValueNotifier(signedIn('A'));
        final bindings = ProgressMediaSnapshotBindings();
        final reader = fixture.Gateway(
          (s, r) async =>
              ProgressReadResult(scope: s, snapshot: media.snapshot(s.ownerId)),
        );
        final progress = ProgressController(
          gateway: bindings.track(reader),
          initialRange: fixture.range,
          idFactory: () => 'id',
        );
        final images = ProgressPrivateMediaController(
          gateway: media.Gateway((s, p) async => media.payload(p)),
        );
        final host = ProgressMediaHostBinding(
          progress: progress,
          media: images,
          auth: auth,
          bindings: bindings,
          source: source,
        );
        try {
          await progress.bind(source.value);
          expect(images.state.phase, ProgressPrivateMediaPhase.idle);
          final before = images.bindingIdentity;
          progress.compareDates(
            fixture.d('2026-12-01'),
            fixture.d('2026-12-06'),
          );
          expect(identical(images.bindingIdentity, before), isTrue);
          expect(await images.selectPair('p1', 'p2'), isTrue);
          final frame = images.state.frames.first;
          // Source notifies BEFORE progress is rebound. Equal owner must not pair
          // the old snapshot with a new SDK scope, even for one frame.
          source.replace(scope(sameOwner ? 'A' : 'B'));
          expect(images.state.phase, ProgressPrivateMediaPhase.locked);
          expect(frame.imageBytes, isNull);
          if (!sameOwner) auth.value = signedIn('B');
          await progress.bind(source.value);
          expect(images.state.phase, ProgressPrivateMediaPhase.idle);
          expect(images.state.choices.first.ownerId, sameOwner ? 'A' : 'B');
        } finally {
          host.dispose();
          images.dispose();
          progress.dispose();
          source.dispose();
          auth.dispose();
        }
      },
    );
  }

  test(
    'untracked snapshot never binds; completed profile alone grants nothing',
    () async {
      final source = Source()..value = scope('A');
      final auth = ValueNotifier(signedIn('A'));
      final reader = fixture.Gateway(
        (s, r) async =>
            ProgressReadResult(scope: s, snapshot: media.snapshot(s.ownerId)),
      );
      final progress = ProgressController(
        gateway: reader,
        initialRange: fixture.range,
        idFactory: () => 'id',
      );
      final images = ProgressPrivateMediaController(
        gateway: media.Gateway((s, p) async => media.payload(p)),
      );
      final host = ProgressMediaHostBinding(
        progress: progress,
        media: images,
        auth: auth,
        bindings: ProgressMediaSnapshotBindings(),
        source: source,
      );
      try {
        await progress.bind(source.value);
        expect(progress.state.phase, ProgressViewPhase.ready);
        expect(images.state.phase, ProgressPrivateMediaPhase.locked);
      } finally {
        host.dispose();
        images.dispose();
        progress.dispose();
        auth.dispose();
        source.dispose();
      }
    },
  );

  test(
    'reload clears held bytes immediately; failure, signout and disposal keep locked',
    () async {
      final source = Source()..value = scope('A');
      final auth = ValueNotifier(signedIn('A'));
      final bindings = ProgressMediaSnapshotBindings();
      final pending = Completer<ProgressReadResult>();
      var calls = 0;
      final reader = fixture.Gateway(
        (s, r) => ++calls == 1
            ? Future.value(
                ProgressReadResult(
                  scope: s,
                  snapshot: media.snapshot(s.ownerId),
                ),
              )
            : pending.future,
      );
      final progress = ProgressController(
        gateway: bindings.track(reader),
        initialRange: fixture.range,
        idFactory: () => 'id',
      );
      final images = ProgressPrivateMediaController(
        gateway: media.Gateway((s, p) async => media.payload(p)),
      );
      final host = ProgressMediaHostBinding(
        progress: progress,
        media: images,
        auth: auth,
        bindings: bindings,
        source: source,
      );
      try {
        await progress.bind(source.value);
        await images.selectPair('p1', 'p2');
        final frame = images.state.frames.first;
        final loading = progress.reload();
        expect(frame.imageBytes, isNull);
        expect(images.state.phase, ProgressPrivateMediaPhase.locked);
        pending.completeError(StateError('synthetic failure'));
        await loading;
        expect(images.state.phase, ProgressPrivateMediaPhase.locked);
        auth.value = const AuthSessionState(status: AuthStatus.signedOut);
        expect(images.state.phase, ProgressPrivateMediaPhase.locked);
      } finally {
        host.dispose();
        images.dispose();
        progress.dispose();
        source.dispose();
        auth.dispose();
      }
    },
  );

  testWidgets(
    'app composition displays photo panel after tracked read; default remains disconnected',
    (tester) async {
      final auth = AppAuth();
      final source = Source()..value = scope('A');
      var reads = 0;
      final gateway = media.Gateway((s, p) async => media.payload(p));
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => auth),
          supabaseClientProvider.overrideWith(
            (ref) => throw StateError('No SDK/Auth'),
          ),
          progressHostSessionSourceProvider.overrideWithValue(source),
          progressReadGatewayProvider.overrideWith(
            (ref) => ref
                .watch(progressMediaSnapshotBindingsProvider)
                .track(
                  fixture.Gateway((s, r) async {
                    reads++;
                    return ProgressReadResult(
                      scope: s,
                      snapshot: ProgressSnapshot(
                        ownerId: s.ownerId,
                        range: r,
                        revision: 'app-read',
                        phases: [],
                        metrics: [],
                        photos: media.snapshot(s.ownerId).photos,
                      ),
                    );
                  }),
                ),
          ),
          progressPrivateMediaGatewayProvider.overrideWithValue(gateway),
        ],
      );
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ProgressPage()),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('progress-tab-photos')));
        await tester.pumpAndSettle();
        expect(reads, 1);
        expect(gateway.calls, 0);
        await tester.ensureVisible(
          find.byKey(ProgressPrivatePhotoPanel.albumKey),
        );
        expect(find.byKey(ProgressPrivatePhotoPanel.albumKey), findsOneWidget);
        expect(
          container.read(progressPrivateMediaControllerProvider).state.phase,
          ProgressPrivateMediaPhase.idle,
        );
        auth.session(const AuthSessionState(status: AuthStatus.signedOut));
        expect(
          container.read(progressPrivateMediaControllerProvider).state.phase,
          ProgressPrivateMediaPhase.locked,
        );
        await tester.pumpAndSettle();
        expect(gateway.calls, 0);
        expect(progressWritesEnabled, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        source.dispose();
      }
    },
  );
}
