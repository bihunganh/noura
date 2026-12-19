import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';

import 'progress_private_media_controller_test.dart' as media;

void main() {
  for (final state in AppLifecycleState.values.where(
    (s) => s != AppLifecycleState.resumed,
  )) {
    testWidgets('OS $state revokes viewer; resume never reads', (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final gateway = media.Gateway((s, p) async => media.payload(p));
      final container = ProviderContainer(
        overrides: [
          progressPrivateMediaGatewayProvider.overrideWithValue(gateway),
        ],
      );
      final lease = container.listen(
        progressPrivateMediaControllerProvider,
        (_, _) {},
      );
      final controller = lease.read();
      final scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => true);
      try {
        controller.bind(scope, media.snapshot('A'));
        expect(await controller.selectPair('p1', 'p2'), isTrue);
        final frames = controller.state.frames;
        final views = frames.map((f) => f.imageBytes!).toList();
        final binding = controller.bindingIdentity;
        tester.binding.handleAppLifecycleStateChanged(state);
        expect(controller.state.frames, isEmpty);
        expect(frames.every((f) => f.imageBytes == null), isTrue);
        expect(views.every((v) => v.every((b) => b == 0)), isTrue);
        expect(identical(binding, controller.bindingIdentity), isFalse);
        expect(await controller.selectPair('p1', 'p2'), isFalse);
        expect(gateway.calls, 2);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        expect(controller.state.frames, isEmpty);
        expect(gateway.calls, 2);
        expect(await controller.selectPair('p1', 'p2'), isTrue);
        expect(gateway.calls, 4);
        expect(frames.every((f) => f.imageBytes == null), isTrue);
      } finally {
        lease.close();
        container.dispose();
        // Disposed observers must not call a disposed controller.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.inactive,
        );
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('provider mounted in background cannot start a read', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    final gateway = media.Gateway((s, p) async => media.payload(p));
    final container = ProviderContainer(
      overrides: [
        progressPrivateMediaGatewayProvider.overrideWithValue(gateway),
      ],
    );
    final lease = container.listen(
      progressPrivateMediaControllerProvider,
      (_, _) {},
    );
    try {
      final controller = lease.read();
      controller.bind(
        ProgressSessionScope(ownerId: 'A', isCurrent: () => true),
        media.snapshot('A'),
      );
      expect(await controller.selectPair('p1', 'p2'), isFalse);
      expect(gateway.calls, 0);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(gateway.calls, 0);
      expect(await controller.selectPair('p1', 'p2'), isTrue);
    } finally {
      lease.close();
      container.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
  });

  for (final replaceOwner in [false, true]) {
    testWidgets(
      'late pre-background reply cannot paint after resume; replaceOwner=$replaceOwner',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final pending = Completer<ProgressMediaPayload>();
        late ProgressMediaPayload oldReply;
        var calls = 0;
        final gateway = media.Gateway((s, p) {
          if (++calls == 2) {
            oldReply = media.payload(p);
            return pending.future;
          }
          return Future.value(media.payload(p));
        });
        final container = ProviderContainer(
          overrides: [
            progressPrivateMediaGatewayProvider.overrideWithValue(gateway),
          ],
        );
        final lease = container.listen(
          progressPrivateMediaControllerProvider,
          (_, _) {},
        );
        final controller = lease.read();
        try {
          controller.bind(
            ProgressSessionScope(ownerId: 'A', isCurrent: () => true),
            media.snapshot('A'),
          );
          final original = controller.selectPair('p1', 'p2');
          await tester.pump();
          expect(calls, 2);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.inactive,
          );
          final owner = replaceOwner ? 'B' : 'A';
          controller.bind(
            ProgressSessionScope(ownerId: owner, isCurrent: () => true),
            media.snapshot(owner),
          );
          expect(await controller.selectPair('p1', 'p2'), isFalse);
          tester.binding.handleAppLifecycleStateChanged(
            AppLifecycleState.resumed,
          );
          expect(await controller.selectPair('p1', 'p2'), isTrue);
          final newFrames = controller.state.frames;
          pending.complete(oldReply);
          await tester.pump();
          expect(await original, isFalse);
          expect(controller.state.phase, ProgressPrivateMediaPhase.ready);
          expect(identical(controller.state.frames, newFrames), isTrue);
          expect(
            newFrames.every(
              (f) => f.photo.ownerId == owner && f.imageBytes != null,
            ),
            isTrue,
          );
          expect(gateway.calls, 4);
        } finally {
          if (!pending.isCompleted) pending.complete(oldReply);
          lease.close();
          container.dispose();
        }
      },
    );
  }

  testWidgets('real lifecycle evicts only viewer-owned decoded providers', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final fixture =
        jsonDecode(
              File(
                'test/fixtures/progress_private_media_ui_v01.json',
              ).readAsStringSync(),
            )
            as Map<String, dynamic>;
    final jpeg = base64Decode(
      (fixture['images'] as List).first['base64_jpeg'] as String,
    );
    final gateway = media.Gateway(
      (s, p) async => ProgressMediaPayload(
        ownerId: p.ownerId,
        photoId: p.id,
        version: p.version,
        jpegBytes: Uint8List.fromList(jpeg),
        validFor: const Duration(seconds: 60),
      ),
    );
    final container = ProviderContainer(
      overrides: [
        progressPrivateMediaGatewayProvider.overrideWithValue(gateway),
      ],
    );
    final lease = container.listen(
      progressPrivateMediaControllerProvider,
      (_, _) {},
    );
    final controller = lease.read();
    final unrelated = MemoryImage(Uint8List.fromList(jpeg));
    try {
      controller.bind(
        ProgressSessionScope(ownerId: 'A', isCurrent: () => true),
        media.snapshot('A'),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ProgressPrivatePhotoPanel(controller: controller),
            ),
          ),
        ),
      );
      for (final (key, date) in [
        (ProgressPrivatePhotoPanel.firstPhotoDropdownKey, '01/12/2026'),
        (ProgressPrivatePhotoPanel.secondPhotoDropdownKey, '06/12/2026'),
      ]) {
        final dropdown = find.descendant(
          of: find.byKey(key),
          matching: find.byType(DropdownButton<String>),
        );
        await tester.ensureVisible(dropdown);
        await tester.tap(dropdown);
        await tester.pumpAndSettle();
        await tester.tap(find.text(date).last);
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(
        find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey),
      );
      await tester.tap(find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey));
      await tester.pumpAndSettle();
      expect(
        find.byKey(ProgressPrivatePhotoPanel.pairContainerKey),
        findsOneWidget,
      );
      final owned = tester
          .widgetList<Image>(find.byType(Image))
          .map((i) => i.image)
          .whereType<MemoryImage>()
          .toList();
      expect(owned, hasLength(2));
      final context = tester.element(find.byType(ProgressPrivatePhotoPanel));
      await tester.runAsync(() => precacheImage(unrelated, context));
      await tester.pump();
      final cache = PaintingBinding.instance.imageCache;
      final unrelatedKey = await unrelated.obtainKey(
        const ImageConfiguration(),
      );
      expect(cache.containsKey(unrelatedKey), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(
        find.byKey(ProgressPrivatePhotoPanel.pairContainerKey),
        findsNothing,
      );
      for (final provider in owned) {
        expect(
          cache.containsKey(
            await provider.obtainKey(const ImageConfiguration()),
          ),
          isFalse,
        );
      }
      expect(cache.containsKey(unrelatedKey), isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(
        find.byKey(ProgressPrivatePhotoPanel.pairContainerKey),
        findsNothing,
      );
      expect(gateway.calls, 2);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await unrelated.evict();
      lease.close();
      container.dispose();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }
  });
}
