import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';

import 'progress_controller_test.dart' as fixture;

// Marker bytes exercise ownership/lifetime only; not a decoded/normalized image.
final _bytes = Uint8List.fromList([255, 216, 1, 2, 255, 217]);
ProgressPhoto photo(
  String id,
  String owner,
  String day, {
  ProgressPhotoState state = ProgressPhotoState.ready,
  int version = 1,
}) => ProgressPhoto(
  id: id,
  ownerId: owner,
  date: fixture.d(day),
  version: version,
  state: state,
);
ProgressSnapshot snapshot(String owner, {List<ProgressPhoto>? photos}) =>
    ProgressSnapshot(
      ownerId: owner,
      range: fixture.range,
      revision: 'media-$owner',
      phases: [],
      metrics: [],
      photos:
          photos ??
          [photo('p1', owner, '2026-12-01'), photo('p2', owner, '2026-12-06')],
    );
ProgressMediaPayload payload(
  ProgressPhoto p, {
  Duration ttl = const Duration(seconds: 60),
  String? owner,
  int? version,
}) => ProgressMediaPayload(
  ownerId: owner ?? p.ownerId,
  photoId: p.id,
  version: version ?? p.version,
  jpegBytes: _bytes,
  validFor: ttl,
);

class Gateway implements ProgressPrivateMediaGateway {
  Gateway(this.onRead);
  final Future<ProgressMediaPayload> Function(
    ProgressSessionScope,
    ProgressPhoto,
  )
  onRead;
  int calls = 0;
  @override
  Future<ProgressMediaPayload> read(ProgressSessionScope s, ProgressPhoto p) {
    calls++;
    return onRead(s, p);
  }
}

void main() {
  late ProgressPrivateMediaController controller;
  late Gateway gateway;
  late ProgressSessionScope a;
  setUp(() {
    a = ProgressSessionScope(ownerId: 'A', isCurrent: () => true);
    gateway = Gateway((s, p) async => payload(p));
    controller = ProgressPrivateMediaController(gateway: gateway);
  });
  tearDown(() => controller.dispose());

  test(
    'default locked and disconnected source have no image/network fallback',
    () async {
      expect(await controller.selectPair('p1', 'p2'), isFalse);
      expect(gateway.calls, 0);
      final offline = ProgressPrivateMediaController(gateway: null);
      offline.bind(a, snapshot('A'));
      expect(offline.state.phase, ProgressPrivateMediaPhase.unavailable);
      expect(await offline.selectPair('p1', 'p2'), isFalse);
      offline.dispose();
    },
  );
  test(
    'explicit ready pair sorted by date; no fake metric or nearest-photo inference',
    () async {
      controller.bind(a, snapshot('A'));
      expect(await controller.selectPair('p2', 'p1'), isTrue);
      final frames = controller.state.frames;
      expect(frames.map((f) => f.photo.id), ['p1', 'p2']);
      expect(
        frames.every((f) => f.imageBytes!.length == _bytes.length),
        isTrue,
      );
      expect(() => frames[0].imageBytes![0] = 0, throwsUnsupportedError);
      expect(
        identical(frames[0].cacheIdentity, frames[1].cacheIdentity),
        isFalse,
      );
      expect(gateway.calls, 2);
      expect(controller.toString(), isNot(contains('255')));
      expect(frames.first.toString(), 'ProgressMediaFrame(redacted)');
    },
  );
  test('same date, unknown ID and non-ready targets never dispatch', () async {
    controller.bind(
      a,
      snapshot(
        'A',
        photos: [
          photo('p1', 'A', '2026-12-01'),
          photo('p2', 'A', '2026-12-01'),
          photo(
            'deleted',
            'A',
            '2026-12-06',
            state: ProgressPhotoState.deletePending,
          ),
        ],
      ),
    );
    expect(controller.state.phase, ProgressPrivateMediaPhase.empty);
    expect(await controller.selectPair('p1', 'p2'), isFalse);
    controller.bind(a, snapshot('A'));
    expect(await controller.selectPair('p1', 'unknown'), isFalse);
    expect(await controller.selectPair('p1', 'p1'), isFalse);
    expect(gateway.calls, 0);
  });
  test(
    'mismatched owner or stale version payload cannot publish even one frame',
    () async {
      for (final wrongOwner in [true, false]) {
        controller.dispose();
        gateway = Gateway(
          (s, p) async => payload(
            p,
            owner: wrongOwner ? 'B' : null,
            version: wrongOwner ? null : 2,
          ),
        );
        controller = ProgressPrivateMediaController(gateway: gateway)
          ..bind(a, snapshot('A'));
        expect(await controller.selectPair('p1', 'p2'), isFalse);
        expect(controller.state.frames, isEmpty);
        expect(gateway.calls, 1);
      }
    },
  );
  test(
    'logout wipes owned encoded bytes and does not retain old frame access',
    () async {
      controller.bind(a, snapshot('A'));
      await controller.selectPair('p1', 'p2');
      final frame = controller.state.frames.first,
          view = controller.state.frames.first.imageBytes!;
      controller.bind(null, null);
      expect(frame.imageBytes, isNull);
      expect(view.every((b) => b == 0), isTrue);
      expect(controller.state.choices, isEmpty);
    },
  );
  test('binding reset token changes even for identical scope and metadata', () {
    final data = snapshot('A');
    controller.bind(a, data);
    final first = controller.bindingIdentity;
    controller.bind(a, data);
    expect(identical(first, controller.bindingIdentity), isFalse);
    expect(gateway.calls, 0);
  });
  test('foreign snapshot is locked without any media read', () async {
    controller.bind(a, snapshot('B'));
    expect(controller.state.phase, ProgressPrivateMediaPhase.locked);
    expect(controller.state.choices, isEmpty);
    expect(await controller.selectPair('p1', 'p2'), isFalse);
    expect(gateway.calls, 0);
  });
  test(
    'second read failure publishes no partial pair and never auto retries',
    () async {
      var calls = 0;
      gateway = Gateway((s, p) async {
        if (++calls == 2) throw StateError('private-error-must-not-surface');
        return payload(p);
      });
      controller.dispose();
      controller = ProgressPrivateMediaController(gateway: gateway)
        ..bind(a, snapshot('A'));
      expect(await controller.selectPair('p1', 'p2'), isFalse);
      expect(controller.state.frames, isEmpty);
      expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
      expect(controller.state.message, isNot(contains('private-error')));
      expect(gateway.calls, 2);
    },
  );
  for (final sameOwner in [false, true]) {
    test(
      'replace session wipes pending/ready data and old late completion cannot touch new pair, sameOwner=$sameOwner',
      () async {
        final lateReply = Completer<ProgressMediaPayload>();
        ProgressPhoto? heldPhoto;
        var request = 0;
        gateway = Gateway((s, p) {
          if (++request == 2) {
            heldPhoto = p;
            return lateReply.future;
          }
          return Future.value(payload(p));
        });
        controller.dispose();
        controller = ProgressPrivateMediaController(gateway: gateway)
          ..bind(a, snapshot('A'));
        final old = controller.selectPair('p1', 'p2');
        await Future<void>.delayed(Duration.zero);
        final next = ProgressSessionScope(
          ownerId: sameOwner ? 'A' : 'B',
          isCurrent: () => true,
        );
        controller.bind(next, snapshot(next.ownerId));
        expect(controller.state.frames, isEmpty);
        expect(await controller.selectPair('p1', 'p2'), isTrue);
        final newFrame = controller.state.frames.first,
            newBytes = newFrame.imageBytes!;
        lateReply.complete(payload(heldPhoto!));
        expect(await old, isFalse);
        expect(identical(controller.state.frames.first, newFrame), isTrue);
        expect(newBytes.first, 255);
      },
    );
  }
  test(
    'scope invalidation is sticky after observation; same object cannot regain data',
    () async {
      var active = true;
      final scope = ProgressSessionScope(ownerId: 'A', isCurrent: () => active);
      controller.bind(scope, snapshot('A'));
      await controller.selectPair('p1', 'p2');
      final bytes = controller.state.frames.first.imageBytes!;
      active = false;
      expect(controller.state.phase, ProgressPrivateMediaPhase.locked);
      expect(bytes.every((b) => b == 0), isTrue);
      active = true;
      expect(controller.state.phase, ProgressPrivateMediaPhase.locked);
    },
  );
  testWidgets(
    'expiry revokes both frames, clears bytes and permits explicit reload only',
    (tester) async {
      controller.bind(a, snapshot('A'));
      await controller.selectPair('p1', 'p2');
      final frame = controller.state.frames.first,
          bytes = controller.state.frames.first.imageBytes!;
      await tester.pump(const Duration(seconds: 61));
      expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
      expect(frame.imageBytes, isNull);
      expect(bytes.every((b) => b == 0), isTrue);
      expect(gateway.calls, 2);
    },
  );
  testWidgets(
    'timeout keeps failure and late payload is revoked without publishing',
    (tester) async {
      final pending = Completer<ProgressMediaPayload>();
      ProgressPhoto? requested;
      gateway = Gateway((s, p) {
        requested = p;
        return pending.future;
      });
      controller.dispose();
      controller = ProgressPrivateMediaController(
        gateway: gateway,
        timeout: const Duration(seconds: 1),
      )..bind(a, snapshot('A'));
      final operation = controller.selectPair('p1', 'p2');
      await tester.pump(const Duration(seconds: 2));
      expect(await operation, isFalse);
      pending.complete(payload(requested!));
      await tester.pump();
      expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
      expect(controller.state.frames, isEmpty);
      expect(gateway.calls, 1);
    },
  );
  test(
    'lifetime/size/format validation is client framing only; no normalization claim',
    () {
      for (final ttl in [Duration.zero, const Duration(seconds: 61)]) {
        expect(
          () => payload(snapshot('A').photos.first, ttl: ttl),
          throwsA(isA<ProgressMediaFailure>()),
        );
      }
      expect(
        () => ProgressMediaPayload(
          ownerId: 'A',
          photoId: 'p',
          version: 1,
          jpegBytes: Uint8List(5 * 1024 * 1024 + 1),
          validFor: const Duration(seconds: 1),
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(
        () => ProgressMediaPayload(
          ownerId: 'A',
          photoId: 'p',
          version: 1,
          jpegBytes: Uint8List.fromList([1, 2, 3, 4]),
          validFor: const Duration(seconds: 1),
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
    },
  );
}
