import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';

import '../../helpers/m6_capture.dart';

final _fixtureJson =
    jsonDecode(
          File(
            'test/fixtures/progress_private_media_ui_v01.json',
          ).readAsStringSync(),
        )
        as Map<String, Object?>;

final _fixtureImages = (_fixtureJson['images']! as List<Object?>)
    .cast<Map<String, Object?>>();

final Uint8List _startJpeg = base64Decode(
  _fixtureImages[0]['base64_jpeg']! as String,
);
final Uint8List _endJpeg = base64Decode(
  _fixtureImages[1]['base64_jpeg']! as String,
);

// Valid JPEG SOI/EOI marker framing only, intentionally undecodable by Skia/Impeller.
final Uint8List _corruptJpegMarkers = Uint8List.fromList([
  0xff,
  0xd8,
  0x01,
  0x02,
  0xff,
  0xd9,
]);

ProgressDate _d(String value) => ProgressDate.parse(value);
final _range = ProgressRange(_d('2026-12-01'), _d('2026-12-12'));

ProgressPhoto _photo(
  String id,
  String ownerId,
  String date, {
  ProgressPhotoState state = ProgressPhotoState.ready,
  int version = 1,
}) => ProgressPhoto(
  id: id,
  ownerId: ownerId,
  date: _d(date),
  version: version,
  state: state,
);

ProgressSnapshot _snapshot(
  String ownerId, {
  List<ProgressPhoto>? photos,
  List<ProgressDailyMetric> metrics = const [],
  String? revision,
}) => ProgressSnapshot(
  ownerId: ownerId,
  range: _range,
  revision: revision ?? 'rev-$ownerId',
  phases: const [],
  metrics: metrics,
  photos:
      photos ??
      [
        _photo('fixture-photo-a-start', ownerId, '2026-12-01'),
        _photo('fixture-photo-a-end', ownerId, '2026-12-06'),
      ],
);

ProgressMediaPayload _payload(
  ProgressPhoto photo, {
  Uint8List? bytes,
  Duration validFor = const Duration(seconds: 60),
}) => ProgressMediaPayload(
  ownerId: photo.ownerId,
  photoId: photo.id,
  version: photo.version,
  jpegBytes: bytes ?? (photo.date == _d('2026-12-01') ? _startJpeg : _endJpeg),
  validFor: validFor,
);

final class _FakeMediaGateway implements ProgressPrivateMediaGateway {
  _FakeMediaGateway(this.onRead);

  final Future<ProgressMediaPayload> Function(
    ProgressSessionScope,
    ProgressPhoto,
  )
  onRead;
  int calls = 0;

  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  ) {
    calls++;
    return onRead(scope, photo);
  }
}

Widget _wrapPanel(
  ProgressPrivateMediaController controller, {
  double width = 390,
  double height = 844,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: NouraTheme.light,
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, height),
        textScaler: TextScaler.linear(textScale),
      ),
      child: Scaffold(
        body: SizedBox(
          width: width,
          height: height,
          child: ProgressPrivatePhotoPanel(controller: controller),
        ),
      ),
    ),
  );
}

Future<void> _selectDropdownChoice(
  WidgetTester tester,
  Key dropdownKey,
  String photoId,
) async {
  final dropdownFinder = find.descendant(
    of: find.byKey(dropdownKey),
    matching: find.byType(DropdownButton<String>),
  );
  await tester.ensureVisible(dropdownFinder);
  await tester.pumpAndSettle();
  await tester.tap(dropdownFinder);
  await tester.pumpAndSettle();
  final optionFinder = find
      .byKey(ProgressPrivatePhotoPanel.choiceKey(photoId))
      .last;
  await tester.tap(optionFinder);
  await tester.pumpAndSettle();
}

Future<void> _tapLoadPair(
  WidgetTester tester, {
  bool singlePump = false,
}) async {
  final btn = find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey);
  await tester.ensureVisible(btn);
  await tester.pumpAndSettle();
  await tester.tap(btn);
  if (singlePump) {
    await tester.pump();
  } else {
    await tester.pumpAndSettle();
  }
}

void main() {
  late ProgressSessionScope scopeA;
  late ProgressSessionScope scopeB;

  setUp(() {
    scopeA = ProgressSessionScope(
      ownerId: 'fixture-owner-a',
      isCurrent: () => true,
    );
    scopeB = ProgressSessionScope(
      ownerId: 'fixture-owner-b',
      isCurrent: () => true,
    );
  });

  group('Non-loadable metadata and access states', () {
    testWidgets(
      'locked, unavailable, zero, one, and same-day-only metadata trigger 0 '
      'gateway reads and render no Image widgets',
      (tester) async {
        final controllers = <ProgressPrivateMediaController>[];
        try {
          final gateway = _FakeMediaGateway((s, p) async => _payload(p));
          final controller = ProgressPrivateMediaController(gateway: gateway);
          controllers.add(controller);

          // 1. Default locked — mount must NOT auto-load
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();
          expect(gateway.calls, 0);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.lockedKey),
            findsOneWidget,
          );
          expect(
            find.byKey(ProgressPrivatePhotoPanel.readOnlyNoticeKey),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey),
            findsNothing,
          );

          // 2. Unavailable (null gateway)
          final offline = ProgressPrivateMediaController(gateway: null);
          controllers.add(offline);
          offline.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(offline));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPrivatePhotoPanel.unavailableKey),
            findsOneWidget,
          );
          expect(find.text('Chưa kết nối nguồn ảnh riêng tư.'), findsOneWidget);
          expect(find.byType(Image), findsNothing);

          // 3. Zero ready photos
          controller.bind(scopeA, _snapshot(scopeA.ownerId, photos: const []));
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();
          expect(gateway.calls, 0);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.emptyKey),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);

          // 4. One ready photo
          controller.bind(
            scopeA,
            _snapshot(
              scopeA.ownerId,
              photos: [_photo('only-one', scopeA.ownerId, '2026-12-01')],
            ),
          );
          await tester.pumpAndSettle();
          expect(gateway.calls, 0);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.emptyKey),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);

          // 5. Same-day-only ready photos (+ one non-ready on another day)
          controller.bind(
            scopeA,
            _snapshot(
              scopeA.ownerId,
              photos: [
                _photo('day1-a', scopeA.ownerId, '2026-12-01'),
                _photo('day1-b', scopeA.ownerId, '2026-12-01'),
                _photo(
                  'day6-uploading',
                  scopeA.ownerId,
                  '2026-12-06',
                  state: ProgressPhotoState.uploading,
                ),
              ],
            ),
          );
          await tester.pumpAndSettle();
          expect(gateway.calls, 0);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.emptyKey),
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

  group('Explicit pair decoding, sorting, selection drift, and rejections', () {
    testWidgets(
      'valid explicit pair and reversed selection sort chronologically, decode '
      'synthetic JPEGs with dated semantics, keep contain fit, hide/evict on '
      'selection change, and show safe decode-error state',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway);
        try {
          controller.bind(
            scopeA,
            _snapshot(
              scopeA.ownerId,
              photos: [
                _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
                _photo('fixture-photo-a-mid', scopeA.ownerId, '2026-12-03'),
                _photo('fixture-photo-a-end', scopeA.ownerId, '2026-12-06'),
              ],
            ),
          );
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // No auto-load on mount/bind
          expect(gateway.calls, 0);
          expect(find.byType(Image), findsNothing);

          // Select in REVERSED order: 2026-12-06 first, 2026-12-01 second
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _tapLoadPair(tester);

          expect(gateway.calls, 2);
          expect(controller.state.phase, ProgressPrivateMediaPhase.ready);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.pairContainerKey),
            findsOneWidget,
          );

          // Chronological labels come from frame.photo (2026-12-01 then 2026-12-06)
          expect(
            tester
                .widget<Text>(
                  find.byKey(ProgressPrivatePhotoPanel.photoDateLabelKey(0)),
                )
                .data,
            'Mốc trước · 01/12/2026',
          );
          expect(
            tester
                .widget<Text>(
                  find.byKey(ProgressPrivatePhotoPanel.photoDateLabelKey(1)),
                )
                .data,
            'Mốc sau · 06/12/2026',
          );

          // Both synthetic JPEGs decoded cleanly with BoxFit.contain & gaplessPlayback=false
          final images = tester.widgetList<Image>(find.byType(Image)).toList();
          expect(images, hasLength(2));
          for (final (i, image) in images.indexed) {
            expect(image.fit, BoxFit.contain);
            expect(image.gaplessPlayback, isFalse);
            expect(
              image.key,
              ValueKey<Object>(controller.state.frames[i].cacheIdentity),
            );
          }
          expect(
            images[0].semanticLabel,
            'Ảnh tiến trình Mốc trước ngày 01/12/2026',
          );
          expect(
            images[1].semanticLabel,
            'Ảnh tiến trình Mốc sau ngày 06/12/2026',
          );
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.photoDecodeErrorKey(
                controller.state.frames[0].cacheIdentity,
              ),
            ),
            findsNothing,
          );
          // No metric or body inference text
          expect(find.textContaining('% mỡ'), findsNothing);
          expect(find.textContaining('BMI'), findsNothing);
          expect(find.textContaining('kg'), findsNothing);

          // Change local dropdown selection -> old pair hidden & evicted immediately
          final oldProvider0 = images[0].image as MemoryImage;
          final oldProvider1 = images[1].image as MemoryImage;
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-mid',
          );
          expect(find.byType(Image), findsNothing);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.selectionChangedNoticeKey),
            findsOneWidget,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(oldProvider0),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(oldProvider1),
            isFalse,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }

        // Decode error fallback (valid JPEG SOI/EOI markers that cannot decode)
        final corruptGateway = _FakeMediaGateway(
          (s, p) async => _payload(p, bytes: _corruptJpegMarkers),
        );
        final corruptCtrl = ProgressPrivateMediaController(
          gateway: corruptGateway,
        );
        try {
          corruptCtrl.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(corruptCtrl));
          await tester.pumpAndSettle();
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester);
          // Allow image decoder microtasks to deliver decode exception to errorBuilder
          await tester.pump();
          await tester.pump();

          expect(
            find.text('Không thể hiển thị ảnh cho mốc ngày 01/12/2026.'),
            findsOneWidget,
          );
          expect(find.textContaining('Exception'), findsNothing);
          expect(find.textContaining('http'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          corruptCtrl.dispose();
        }
      },
    );

    testWidgets(
      'rejects same ID, same date, unknown ID, and non-ready targets via API '
      'without nearby-photo substitution or keeping stale old pair',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway);
        try {
          controller.bind(
            scopeA,
            _snapshot(
              scopeA.ownerId,
              photos: [
                _photo('d1-a', scopeA.ownerId, '2026-12-01'),
                _photo('d1-b', scopeA.ownerId, '2026-12-01'),
                _photo('d6-ready', scopeA.ownerId, '2026-12-06'),
                _photo(
                  'd9-pending',
                  scopeA.ownerId,
                  '2026-12-09',
                  state: ProgressPhotoState.deletePending,
                ),
              ],
            ),
          );
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Load a valid pair first so we can verify stale pair is removed on failure
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'd1-a',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'd6-ready',
          );
          await _tapLoadPair(tester);
          expect(gateway.calls, 2);
          expect(find.byType(Image), findsNWidgets(2));

          // 1. Select SAME photo ID in both dropdowns -> rejected by controller, 0 new reads, no stale images
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'd1-a',
          );
          await _tapLoadPair(tester);
          expect(gateway.calls, 2);
          expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
          expect(
            find.text('Hãy chọn hai ảnh có ngày khác nhau.'),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);

          // 2. Select two DIFFERENT photo IDs on the SAME date -> rejected by controller, 0 new reads
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'd1-b',
          );
          await _tapLoadPair(tester);
          expect(gateway.calls, 2);
          expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
          expect(
            find.text('Hãy chọn hai ảnh có ngày khác nhau.'),
            findsOneWidget,
          );
          expect(find.byType(Image), findsNothing);

          // 3. Unknown ID and non-ready target rejected through API with 0 new reads
          expect(await controller.selectPair('d1-a', 'unknown-id'), isFalse);
          await tester.pumpAndSettle();
          expect(gateway.calls, 2);
          expect(find.byType(Image), findsNothing);

          expect(await controller.selectPair('d1-a', 'd9-pending'), isFalse);
          await tester.pumpAndSettle();
          expect(gateway.calls, 2);
          expect(find.byType(Image), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });

  group('Loading concurrency, session rebind, replacement, and unmount', () {
    testWidgets('loading prevents duplicate dispatch with single-frame pump', (
      tester,
    ) async {
      final gate = Completer<ProgressMediaPayload>();
      final gateway = _FakeMediaGateway((s, p) => gate.future);
      final controller = ProgressPrivateMediaController(gateway: gateway);
      try {
        controller.bind(scopeA, _snapshot(scopeA.ownerId));
        await tester.pumpWidget(_wrapPanel(controller));
        await tester.pumpAndSettle();

        await _selectDropdownChoice(
          tester,
          ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
          'fixture-photo-a-start',
        );
        await _selectDropdownChoice(
          tester,
          ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
          'fixture-photo-a-end',
        );

        final loadBtnFinder = find.descendant(
          of: find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey),
          matching: find.byType(FilledButton),
        );
        final capturedCallback = tester
            .widget<FilledButton>(loadBtnFinder)
            .onPressed!;

        // First tap enters loading synchronously (single-frame pump)
        await _tapLoadPair(tester, singlePump: true);
        expect(gateway.calls, 1);
        expect(
          find.byKey(ProgressPrivatePhotoPanel.loadingKey),
          findsOneWidget,
        );
        expect(tester.widget<FilledButton>(loadBtnFinder).onPressed, isNull);

        // Invoking captured callback while loading must NOT dispatch again
        capturedCallback();
        await tester.pump();
        expect(gateway.calls, 1);

        // Complete pending read cleanly before disposal
        gate.complete(
          _payload(
            _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
          ),
        );
        await tester.pump();
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    });

    for (final sameOwner in [false, true]) {
      testWidgets(
        'rebind (${sameOwner ? 'same-owner new binding' : 'A -> B'}) clears '
        'selection/images immediately and stale A completion cannot alter B',
        (tester) async {
          final firstA = Completer<ProgressMediaPayload>();
          final firstB = Completer<ProgressMediaPayload>();
          var calls = 0;
          final gateway = _FakeMediaGateway((s, p) {
            calls++;
            if (calls == 1) return firstA.future;
            if (calls == 2) return firstB.future;
            return Future.value(_payload(p));
          });
          final controller = ProgressPrivateMediaController(gateway: gateway);
          try {
            final snapA = _snapshot(scopeA.ownerId);
            controller.bind(scopeA, snapA);
            await tester.pumpWidget(_wrapPanel(controller));
            await tester.pumpAndSettle();

            // Select and start loading on A (stays pending)
            await _selectDropdownChoice(
              tester,
              ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
              'fixture-photo-a-start',
            );
            await _selectDropdownChoice(
              tester,
              ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
              'fixture-photo-a-end',
            );
            await _tapLoadPair(tester, singlePump: true);
            expect(calls, 1);
            expect(
              find.byKey(ProgressPrivatePhotoPanel.loadingKey),
              findsOneWidget,
            );

            // Rebind SAME controller to replacement (even identical metadata for sameOwner=true!)
            final replacement = ProgressSessionScope(
              ownerId: sameOwner ? scopeA.ownerId : scopeB.ownerId,
              isCurrent: () => true,
            );
            controller.bind(
              replacement,
              sameOwner ? snapA : _snapshot(replacement.ownerId),
            );
            await tester.pumpAndSettle();

            // Local dropdown selections cleared immediately
            final dd1 = tester.widget<DropdownButton<String>>(
              find.descendant(
                of: find.byKey(ProgressPrivatePhotoPanel.firstPhotoDropdownKey),
                matching: find.byType(DropdownButton<String>),
              ),
            );
            final dd2 = tester.widget<DropdownButton<String>>(
              find.descendant(
                of: find.byKey(
                  ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
                ),
                matching: find.byType(DropdownButton<String>),
              ),
            );
            expect(dd1.value, isNull);
            expect(dd2.value, isNull);
            expect(find.byType(Image), findsNothing);

            // Replacement selects a pair and starts its own pending load
            await _selectDropdownChoice(
              tester,
              ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
              'fixture-photo-a-start',
            );
            await _selectDropdownChoice(
              tester,
              ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
              'fixture-photo-a-end',
            );
            await _tapLoadPair(tester, singlePump: true);
            expect(calls, 2);
            expect(
              find.byKey(ProgressPrivatePhotoPanel.loadingKey),
              findsOneWidget,
            );

            // Old A completes late -> MUST NOT render A or alter B's loading/selection
            firstA.complete(
              _payload(
                _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
              ),
            );
            await tester.pump();
            expect(controller.state.phase, ProgressPrivateMediaPhase.loading);
            expect(
              find.byKey(ProgressPrivatePhotoPanel.loadingKey),
              findsOneWidget,
            );
            expect(find.byType(Image), findsNothing);
            expect(calls, 2);

            // B completes -> displays B's pair cleanly
            firstB.complete(
              _payload(
                _photo(
                  'fixture-photo-a-start',
                  replacement.ownerId,
                  '2026-12-01',
                ),
              ),
            );
            await tester.pumpAndSettle();
            expect(controller.state.phase, ProgressPrivateMediaPhase.ready);
            expect(
              controller.state.frames.first.photo.ownerId,
              replacement.ownerId,
            );
            expect(find.byType(Image), findsNWidgets(2));
          } finally {
            if (!firstA.isCompleted) {
              firstA.complete(
                _payload(
                  _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
                ),
              );
            }
            if (!firstB.isCompleted) {
              firstB.complete(
                _payload(
                  _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
                ),
              );
            }
            await tester.pump();
            await tester.pumpWidget(const SizedBox.shrink());
            controller.dispose();
          }
        },
      );
    }

    testWidgets(
      'controller instance replacement and unmount detach without disposing '
      'caller and late completion after unmount is harmless',
      (tester) async {
        final lateA = Completer<ProgressMediaPayload>();
        final ctrl1 = ProgressPrivateMediaController(
          gateway: _FakeMediaGateway((s, p) => lateA.future),
        );
        final ctrl2 = ProgressPrivateMediaController(
          gateway: _FakeMediaGateway((s, p) async => _payload(p)),
        );
        try {
          ctrl1.bind(scopeA, _snapshot(scopeA.ownerId));
          ctrl2.bind(scopeB, _snapshot(scopeB.ownerId));

          await tester.pumpWidget(_wrapPanel(ctrl1));
          await tester.pumpAndSettle();
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester, singlePump: true);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.loadingKey),
            findsOneWidget,
          );

          // Swap to ctrl2: ctrl1 is detached (NOT disposed), selection cleared
          await tester.pumpWidget(_wrapPanel(ctrl2));
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPrivatePhotoPanel.loadingKey),
            findsNothing,
          );
          expect(
            tester
                .widget<DropdownButton<String>>(
                  find.descendant(
                    of: find.byKey(
                      ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
                    ),
                    matching: find.byType(DropdownButton<String>),
                  ),
                )
                .value,
            isNull,
          );

          // Unmount while ctrl1 still has pending load -> complete late without error
          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();
          lateA.complete(
            _payload(
              _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
            ),
          );
          await tester.pump();

          // Both caller controllers remain alive (not disposed by widget)
          ctrl1.bind(null, null);
          expect(ctrl1.state.phase, ProgressPrivateMediaPhase.locked);
          expect(
            await ctrl2.selectPair(
              'fixture-photo-a-start',
              'fixture-photo-a-end',
            ),
            isTrue,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          ctrl1.dispose();
          ctrl2.dispose();
        }
      },
    );
  });

  group('Expiry, failed second read, timeout, and selective cache eviction', () {
    testWidgets(
      'expiry removes both images without auto-reload and explicit retry uses '
      'fresh frame cache identities',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway);
        try {
          controller.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester);
          expect(gateway.calls, 2);
          expect(find.byType(Image), findsNWidgets(2));

          final firstIdentity0 = controller.state.frames[0].cacheIdentity;
          final firstIdentity1 = controller.state.frames[1].cacheIdentity;

          // Advance fake clock past 60s grant budget -> expires cleanly, 0 auto-reload
          await tester.pump(const Duration(seconds: 61));
          await tester.pumpAndSettle();
          expect(controller.state.phase, ProgressPrivateMediaPhase.failed);
          expect(find.byType(Image), findsNothing);
          expect(find.text('Ảnh đã hết hạn. Hãy tải lại.'), findsOneWidget);
          expect(gateway.calls, 2);

          // Explicit retry loads fresh frame identities
          await _tapLoadPair(tester);
          expect(gateway.calls, 4);
          expect(controller.state.phase, ProgressPrivateMediaPhase.ready);
          expect(find.byType(Image), findsNWidgets(2));
          expect(
            identical(controller.state.frames[0].cacheIdentity, firstIdentity0),
            isFalse,
          );
          expect(
            identical(controller.state.frames[1].cacheIdentity, firstIdentity1),
            isFalse,
          );
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );

    testWidgets(
      'failed second read and timeout remove both images and show safe error '
      'with no automatic reload',
      (tester) async {
        // 1. Failed second read
        var calls = 0;
        final failSecondCtrl = ProgressPrivateMediaController(
          gateway: _FakeMediaGateway((s, p) async {
            if (++calls == 2) {
              throw StateError('secret-storage-url-must-not-leak');
            }
            return _payload(p);
          }),
        );
        try {
          failSecondCtrl.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(failSecondCtrl));
          await tester.pumpAndSettle();
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester);
          expect(calls, 2);
          expect(find.byType(Image), findsNothing);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.errorMessageKey),
            findsOneWidget,
          );
          expect(find.textContaining('secret-storage-url'), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          failSecondCtrl.dispose();
        }

        // 2. Timeout
        final hung = Completer<ProgressMediaPayload>();
        var timeoutCalls = 0;
        final timeoutCtrl = ProgressPrivateMediaController(
          gateway: _FakeMediaGateway((s, p) {
            timeoutCalls++;
            return hung.future;
          }),
          timeout: const Duration(seconds: 1),
        );
        try {
          timeoutCtrl.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(timeoutCtrl));
          await tester.pumpAndSettle();
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester, singlePump: true);
          await tester.pump(const Duration(seconds: 2));
          await tester.pumpAndSettle();

          expect(timeoutCalls, 1);
          expect(timeoutCtrl.state.phase, ProgressPrivateMediaPhase.failed);
          expect(find.byType(Image), findsNothing);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.errorMessageKey),
            findsOneWidget,
          );

          // Late completion after timeout is discarded
          hung.complete(
            _payload(
              _photo('fixture-photo-a-start', scopeA.ownerId, '2026-12-01'),
            ),
          );
          await tester.pump();
          expect(find.byType(Image), findsNothing);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          timeoutCtrl.dispose();
        }
      },
    );

    testWidgets(
      'evicts owned MemoryImage providers on expiry, replacement, and unmount '
      'while unrelated pre-cached app image survives',
      (tester) async {
        final unrelatedProvider = MemoryImage(Uint8List.fromList(_startJpeg));
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway);
        try {
          controller.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(controller));
          await tester.pumpAndSettle();

          // Pre-cache an unrelated app image into the shared ImageCache
          final element = tester.element(
            find.byType(ProgressPrivatePhotoPanel),
          );
          await tester.runAsync(
            () => precacheImage(unrelatedProvider, element),
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(unrelatedProvider),
            isTrue,
          );

          // 1. Load pair -> verify panel providers cached -> expire -> evicted, unrelated survives
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester);
          var images = tester.widgetList<Image>(find.byType(Image)).toList();
          final expP0 = images[0].image as MemoryImage;
          final expP1 = images[1].image as MemoryImage;
          expect(
            PaintingBinding.instance.imageCache.containsKey(expP0),
            isTrue,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(expP1),
            isTrue,
          );

          await tester.pump(const Duration(seconds: 61));
          await tester.pumpAndSettle();
          expect(
            PaintingBinding.instance.imageCache.containsKey(expP0),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(expP1),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(unrelatedProvider),
            isTrue,
          );

          // 2. Retry -> rebind to B -> owned evicted, unrelated survives
          await _tapLoadPair(tester);
          images = tester.widgetList<Image>(find.byType(Image)).toList();
          final rebindP0 = images[0].image as MemoryImage;
          final rebindP1 = images[1].image as MemoryImage;
          expect(
            PaintingBinding.instance.imageCache.containsKey(rebindP0),
            isTrue,
          );

          controller.bind(scopeB, _snapshot(scopeB.ownerId));
          await tester.pumpAndSettle();
          expect(
            PaintingBinding.instance.imageCache.containsKey(rebindP0),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(rebindP1),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(unrelatedProvider),
            isTrue,
          );

          // 3. Load on B -> unmount widget -> owned evicted, unrelated survives
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );
          await _tapLoadPair(tester);
          images = tester.widgetList<Image>(find.byType(Image)).toList();
          final unmountP0 = images[0].image as MemoryImage;
          final unmountP1 = images[1].image as MemoryImage;
          expect(
            PaintingBinding.instance.imageCache.containsKey(unmountP0),
            isTrue,
          );

          await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
          await tester.pumpAndSettle();
          expect(
            PaintingBinding.instance.imageCache.containsKey(unmountP0),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(unmountP1),
            isFalse,
          );
          expect(
            PaintingBinding.instance.imageCache.containsKey(unrelatedProvider),
            isTrue,
          );
        } finally {
          PaintingBinding.instance.imageCache.evict(unrelatedProvider);
          await tester.pumpWidget(const SizedBox.shrink());
          controller.dispose();
        }
      },
    );
  });

  group('Responsive layout, 48px touch targets, and SemanticsAction.tap', () {
    testWidgets(
      'renders side-by-side on wide width, vertical on 320/390px and 1.8x '
      'textScale with >=48px targets, zero overflow, and real SemanticsAction.tap',
      (tester) async {
        final semanticsHandle = tester.ensureSemantics();
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway);
        try {
          controller.bind(scopeA, _snapshot(scopeA.ownerId));
          await tester.pumpWidget(_wrapPanel(controller, width: 390));
          await tester.pumpAndSettle();

          // Select via dropdowns, then activate Load via real SemanticsAction.tap
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
            'fixture-photo-a-start',
          );
          await _selectDropdownChoice(
            tester,
            ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
            'fixture-photo-a-end',
          );

          final loadFilledFinder = find.descendant(
            of: find.byKey(ProgressPrivatePhotoPanel.loadPairButtonKey),
            matching: find.byType(FilledButton),
          );
          await tester.ensureVisible(loadFilledFinder);
          await tester.pumpAndSettle();
          final loadNode = tester.getSemantics(loadFilledFinder);
          expect(
            loadNode.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          loadNode.owner!.performAction(loadNode.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(find.byType(Image), findsNWidgets(2));

          // Wide layout (>= 560px @ 1.0x) renders side-by-side Row
          await tester.pumpWidget(
            _wrapPanel(controller, width: 640, height: 844, textScale: 1.0),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.sideBySideLayoutKey),
            findsOneWidget,
          );

          // Mobile pairs share a row, then stack when text is enlarged.
          for (final width in [320.0, 390.0]) {
            for (final textScale in [1.0, 1.8]) {
              await tester.pumpWidget(
                _wrapPanel(
                  controller,
                  width: width,
                  height: 740,
                  textScale: textScale,
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull);
              expect(
                find.byKey(
                  textScale == 1.0
                      ? ProgressPrivatePhotoPanel.sideBySideLayoutKey
                      : ProgressPrivatePhotoPanel.verticalLayoutKey,
                ),
                findsOneWidget,
              );

              for (final key in [
                ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
                ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
                ProgressPrivatePhotoPanel.loadPairButtonKey,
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
          semanticsHandle.dispose();
        }
      },
    );
  });

  group('Owned dropdown route retirement and preservation (F1/P2)', () {
    for (final sameOwner in [false, true]) {
      testWidgets(
        'second selector open menu retires old metadata on '
        '${sameOwner ? 'same-owner new binding' : 'A -> B rebind'} with 0 reads',
        (tester) async {
          final gateway = _FakeMediaGateway((s, p) async => _payload(p));
          final controller = ProgressPrivateMediaController(gateway: gateway);
          try {
            final snapOld = _snapshot(
              scopeA.ownerId,
              photos: [
                _photo('old-second-photo-1', scopeA.ownerId, '2026-12-01'),
                _photo('old-second-photo-2', scopeA.ownerId, '2026-12-02'),
              ],
            );
            controller.bind(scopeA, snapOld);
            await tester.pumpWidget(_wrapPanel(controller));
            await tester.pumpAndSettle();

            // Open SECOND selector popup
            final secondFinder = find.descendant(
              of: find.byKey(ProgressPrivatePhotoPanel.secondPhotoDropdownKey),
              matching: find.byType(DropdownButton<String>),
            );
            await tester.ensureVisible(secondFinder);
            await tester.pumpAndSettle();
            await tester.tap(secondFinder);
            await tester.pumpAndSettle();
            expect(
              find.byKey(
                ProgressPrivatePhotoPanel.choiceKey('old-second-photo-1'),
              ),
              findsOneWidget,
            );

            // Rebind SAME controller to replacement (B or same-owner new scope)
            final targetOwner = sameOwner ? scopeA.ownerId : scopeB.ownerId;
            final replacementScope = ProgressSessionScope(
              ownerId: targetOwner,
              isCurrent: () => true,
            );
            final snapNew = _snapshot(
              targetOwner,
              photos: [
                _photo('new-second-photo-1', targetOwner, '2026-12-07'),
                _photo('new-second-photo-2', targetOwner, '2026-12-08'),
              ],
            );
            controller.bind(replacementScope, snapNew);
            await tester.pumpAndSettle();

            expect(gateway.calls, 0);
            expect(
              find.byKey(
                ProgressPrivatePhotoPanel.choiceKey('old-second-photo-1'),
              ),
              findsNothing,
            );
            expect(
              find.byKey(
                ProgressPrivatePhotoPanel.choiceKey('old-second-photo-2'),
              ),
              findsNothing,
            );
            expect(
              tester.widget<DropdownButton<String>>(secondFinder).value,
              isNull,
            );

            // Opening replacement second selector displays replacement items
            await tester.tap(secondFinder);
            await tester.pumpAndSettle();
            expect(
              find.byKey(
                ProgressPrivatePhotoPanel.choiceKey('new-second-photo-1'),
              ),
              findsOneWidget,
            );

            // Same-owner new binding with IDENTICAL metadata also retires open menu
            if (sameOwner) {
              controller.bind(
                ProgressSessionScope(
                  ownerId: targetOwner,
                  isCurrent: () => true,
                ),
                snapNew,
              );
              await tester.pumpAndSettle();
              // Menu overlay closed (item no longer visible in popup)
              expect(
                find.byKey(
                  ProgressPrivatePhotoPanel.choiceKey('new-second-photo-1'),
                ),
                findsNothing,
              );
              expect(gateway.calls, 0);
            }
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            controller.dispose();
          }
        },
      );
    }

    testWidgets(
      'second selector open menu is removed on controller instance replacement '
      'with 0 reads and without disposing old controller',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final oldCtrl = ProgressPrivateMediaController(gateway: gateway)
          ..bind(
            scopeA,
            _snapshot(
              scopeA.ownerId,
              photos: [
                _photo('old-ctrl-photo-1', scopeA.ownerId, '2026-12-01'),
                _photo('old-ctrl-photo-2', scopeA.ownerId, '2026-12-02'),
              ],
            ),
          );
        final newCtrl = ProgressPrivateMediaController(gateway: gateway)
          ..bind(
            scopeB,
            _snapshot(
              scopeB.ownerId,
              photos: [
                _photo('new-ctrl-photo-1', scopeB.ownerId, '2026-12-09'),
                _photo('new-ctrl-photo-2', scopeB.ownerId, '2026-12-10'),
              ],
            ),
          );
        try {
          await tester.pumpWidget(_wrapPanel(oldCtrl));
          await tester.pumpAndSettle();

          final secondFinder = find.descendant(
            of: find.byKey(ProgressPrivatePhotoPanel.secondPhotoDropdownKey),
            matching: find.byType(DropdownButton<String>),
          );
          await tester.ensureVisible(secondFinder);
          await tester.pumpAndSettle();
          await tester.tap(secondFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPrivatePhotoPanel.choiceKey('old-ctrl-photo-1')),
            findsOneWidget,
          );

          // Replace controller instance
          await tester.pumpWidget(_wrapPanel(newCtrl));
          await tester.pumpAndSettle();

          expect(gateway.calls, 0);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.choiceKey('old-ctrl-photo-1')),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPrivatePhotoPanel.choiceKey('old-ctrl-photo-2')),
            findsNothing,
          );

          // Replacement second menu works normally
          await tester.tap(secondFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPrivatePhotoPanel.choiceKey('new-ctrl-photo-1')),
            findsOneWidget,
          );

          // Old controller was NOT disposed by widget
          oldCtrl.bind(null, null);
          expect(oldCtrl.state.phase, ProgressPrivateMediaPhase.locked);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          oldCtrl.dispose();
          newCtrl.dispose();
        }
      },
    );

    testWidgets(
      'ordinary parent rebuild with unchanged controller and binding preserves '
      'open menu and allows subsequent valid selection and load',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final controller = ProgressPrivateMediaController(gateway: gateway)
          ..bind(scopeA, _snapshot(scopeA.ownerId));
        final parentTick = ValueNotifier<int>(0);
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: ValueListenableBuilder<int>(
                  valueListenable: parentTick,
                  builder: (context, tick, _) => Column(
                    children: [
                      Text('parent-tick-$tick'),
                      Expanded(
                        child: ProgressPrivatePhotoPanel(
                          controller: controller,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Open first menu, trigger ordinary parent rebuild -> menu remains open & selectable
          final firstFinder = find.descendant(
            of: find.byKey(ProgressPrivatePhotoPanel.firstPhotoDropdownKey),
            matching: find.byType(DropdownButton<String>),
          );
          await tester.tap(firstFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-start'),
            ),
            findsOneWidget,
          );

          parentTick.value = 1;
          await tester.pumpAndSettle();
          expect(find.text('parent-tick-1'), findsOneWidget);
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-start'),
            ),
            findsOneWidget,
          );

          // Select first item from the preserved open menu
          await tester.tap(
            find
                .byKey(
                  ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-start'),
                )
                .last,
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<DropdownButton<String>>(firstFinder).value,
            'fixture-photo-a-start',
          );

          // Open second menu, trigger another ordinary parent rebuild -> menu remains open & selectable
          final secondFinder = find.descendant(
            of: find.byKey(ProgressPrivatePhotoPanel.secondPhotoDropdownKey),
            matching: find.byType(DropdownButton<String>),
          );
          await tester.tap(secondFinder);
          await tester.pumpAndSettle();
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-end'),
            ),
            findsOneWidget,
          );

          parentTick.value = 2;
          await tester.pumpAndSettle();
          expect(find.text('parent-tick-2'), findsOneWidget);
          expect(
            find.byKey(
              ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-end'),
            ),
            findsOneWidget,
          );

          await tester.tap(
            find
                .byKey(
                  ProgressPrivatePhotoPanel.choiceKey('fixture-photo-a-end'),
                )
                .last,
          );
          await tester.pumpAndSettle();
          expect(
            tester.widget<DropdownButton<String>>(secondFinder).value,
            'fixture-photo-a-end',
          );

          // Load the validly selected pair
          await _tapLoadPair(tester);
          expect(gateway.calls, 2);
          expect(find.byType(Image), findsNWidgets(2));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          parentTick.dispose();
          controller.dispose();
        }
      },
    );

    testWidgets(
      'controller instance replacement preserves an unrelated app dialog',
      (tester) async {
        final gateway = _FakeMediaGateway((s, p) async => _payload(p));
        final ctrlA = ProgressPrivateMediaController(gateway: gateway)
          ..bind(scopeA, _snapshot(scopeA.ownerId));
        final ctrlB = ProgressPrivateMediaController(gateway: gateway)
          ..bind(scopeB, _snapshot(scopeB.ownerId));
        final activeCtrl = ValueNotifier<ProgressPrivateMediaController>(ctrlA);
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: ValueListenableBuilder<ProgressPrivateMediaController>(
                  valueListenable: activeCtrl,
                  builder: (context, ctrl, _) =>
                      ProgressPrivatePhotoPanel(controller: ctrl),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          unawaited(
            showDialog<void>(
              context: tester.element(find.byType(ProgressPrivatePhotoPanel)),
              builder: (_) =>
                  const AlertDialog(content: Text('Unrelated dialog stays')),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('Unrelated dialog stays'), findsOneWidget);

          activeCtrl.value = ctrlB;
          await tester.pumpAndSettle();
          expect(find.text('Unrelated dialog stays'), findsOneWidget);
          expect(gateway.calls, 0);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          activeCtrl.dispose();
          ctrlA.dispose();
          ctrlB.dispose();
        }
      },
    );
  });

  testWidgets(
    'one ready photo opens full screen and is revoked on close, pause and owner change',
    (tester) async {
      final gateway = _FakeMediaGateway((s, p) async => _payload(p));
      final controller = ProgressPrivateMediaController(gateway: gateway);
      final photo = _photo('only', scopeA.ownerId, '2026-12-01');
      final single = _snapshot(scopeA.ownerId, photos: [photo]);
      final open = find.byKey(ProgressPrivatePhotoPanel.openPhotoKey(photo.id));
      final viewer = find.byKey(ProgressPrivatePhotoPanel.viewerKey);
      try {
        controller.bind(scopeA, single);
        await tester.pumpWidget(_wrapPanel(controller));
        expect(
          await controller.selectSingle(photo.id, photo.version + 1),
          isFalse,
        );
        expect(gateway.calls, 0);
        for (final action in ['close', 'pause', 'switch']) {
          await tester.tap(open);
          await tester.pumpAndSettle();
          expect(viewer, findsOneWidget);
          expect(find.byType(InteractiveViewer), findsOneWidget);
          expect(
            tester
                .widget<OverlayPortal>(
                  find
                      .ancestor(
                        of: viewer,
                        matching: find.byType(OverlayPortal),
                      )
                      .first,
                )
                .overlayLocation,
            OverlayChildLocation.rootOverlay,
          );
          final frame = controller.state.frames.single;
          expect(frame.imageBytes, isNotNull);
          if (action == 'close') {
            await tester.tap(
              find.byKey(ProgressPrivatePhotoPanel.closeViewerKey),
            );
          } else if (action == 'pause') {
            controller.setForeground(false);
            controller.setForeground(true);
          } else {
            controller.bind(scopeB, _snapshot(scopeB.ownerId));
          }
          await tester.pumpAndSettle();
          expect(viewer, findsNothing);
          expect(find.byType(Image), findsNothing);
          expect(frame.imageBytes, isNull);
          expect(controller.metricFor(frame), isNull);
        }
        expect(gateway.calls, 3);
        expect(open, findsNothing);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    },
  );

  testWidgets(
    'mobile before/after pair uses synthetic fixtures and no visible identifiers',
    (tester) async {
      await loadM6Fonts();
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final gateway = _FakeMediaGateway((s, p) async => _payload(p));
      final controller = ProgressPrivateMediaController(gateway: gateway);
      try {
        controller.bind(
          scopeA,
          _snapshot(
            scopeA.ownerId,
            metrics: [
              for (final (day, weight, waist) in [
                ('2026-12-01', '70.50', '82.15'),
                ('2026-12-05', '65.00', '75.80'),
                ('2026-12-06', '70.10', null),
              ])
                ProgressDailyMetric(
                  id: 'metric-$day',
                  ownerId: scopeA.ownerId,
                  date: _d(day),
                  version: 1,
                  timezoneSnapshot: 'Asia/Ho_Chi_Minh',
                  weight: ProgressValue.parse(weight),
                  waist: waist == null ? null : ProgressValue.parse(waist),
                ),
            ],
          ),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            debugShowCheckedModeBanner: false,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Minh họa bằng dữ liệu kiểm thử'),
                    const SizedBox(height: 12),
                    Expanded(
                      child: ProgressPrivatePhotoPanel(controller: controller),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(gateway.calls, 0);
        await _selectDropdownChoice(
          tester,
          ProgressPrivatePhotoPanel.firstPhotoDropdownKey,
          'fixture-photo-a-start',
        );
        await _selectDropdownChoice(
          tester,
          ProgressPrivatePhotoPanel.secondPhotoDropdownKey,
          'fixture-photo-a-end',
        );
        expect(gateway.calls, 0);
        await _tapLoadPair(tester);
        expect(gateway.calls, 2);
        expect(
          find.byKey(ProgressPrivatePhotoPanel.sideBySideLayoutKey),
          findsOneWidget,
        );
        expect(find.textContaining('fixture-photo'), findsNothing);
        // A mounted Image is not proof that the engine decoded both JPEGs.
        final decoded = find.byWidgetPredicate(
          (widget) => widget is RawImage && widget.image != null,
        );
        for (
          var attempt = 0;
          attempt < 40 && decoded.evaluate().length != 2;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(decoded, findsNWidgets(2));
        expect(tester.takeException(), isNull);
        final first = find.byKey(ProgressPrivatePhotoPanel.photoCardKey(0));
        final second = find.byKey(ProgressPrivatePhotoPanel.photoCardKey(1));
        expect(
          find.descendant(
            of: first,
            matching: find.text('70,50 kg · Eo 82,15 cm'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: second, matching: find.text('70,10 kg')),
          findsOneWidget,
        );
        expect(find.textContaining('75,80'), findsNothing);
        await tester.ensureVisible(second);
        await tester.pumpAndSettle();
        await captureM6(tester, 'progress-photo-pair');
        final image = find.descendant(of: first, matching: find.byType(Image));
        await tester.ensureVisible(image);
        await tester.pumpAndSettle();
        await tester.tap(image);
        await tester.pumpAndSettle();
        final viewer = find.byKey(ProgressPrivatePhotoPanel.viewerKey);
        expect(
          find.descendant(
            of: viewer,
            matching: find.text('70,50 kg · Eo 82,15 cm'),
          ),
          findsOneWidget,
        );
        expect(find.descendant(of: viewer, matching: decoded), findsOneWidget);
        expect(gateway.calls, 2);
        await captureM6(tester, 'progress-photo-fullscreen');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(viewer, findsNothing);
        expect(decoded, findsNWidgets(2));
        expect(gateway.calls, 2);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        controller.dispose();
      }
    },
  );
}
