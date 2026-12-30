import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';
import 'package:noura/features/progress/data/progress_normalized_photo_picker.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart';

import 'progress_native_photo_picker_test.dart'
    show entryTestJpeg, entryTestSelection;

class RawSelection implements ProgressPhotoPicker {
  ProgressPickedPhoto? last;
  @override
  bool isEnabled = true;
  @override
  Future<ProgressPickedPhoto?> pick(ProgressSessionScope scope) async =>
      last = await entryTestSelection();
  @override
  void cancelPending() {}
  @override
  void dispose() {
    isEnabled = false;
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'native ICC and private metadata are stripped from read-only JPEG',
    () async {
      final expected = entryTestJpeg();
      final platform = Uint8List.fromList([
        ...expected.take(2),
        255,
        226,
        0,
        6,
        73,
        67,
        67,
        0,
        255,
        225,
        0,
        4,
        69,
        88,
        255,
        254,
        0,
        4,
        67,
        77,
        ...expected.skip(2),
      ]).asUnmodifiableView();
      expect(
        () => progressClientJpegDescriptor(platform),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      final jpeg = stripProgressNativeJpegMetadata(platform);
      expect(jpeg, orderedEquals(expected));
      final selection = await ProgressPickedPhoto.decodeOwned(jpeg);
      selection.dispose();
      expect(jpeg, everyElement(0));
      expect(platform[0], 255);
    },
  );

  test('truncated native metadata fails before an upload JPEG is returned', () {
    final bytes = Uint8List.fromList([255, 216, 255, 226, 255, 255, 255, 217]);
    expect(
      () => stripProgressNativeJpegMetadata(bytes.asUnmodifiableView()),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
  });

  test(
    'preview owns exact normalized JPEG; raw/copy/encoder buffers are released',
    () async {
      final raw = RawSelection(), expected = entryTestJpeg();
      Uint8List? borrowed, output;
      final picker = NormalizedProgressPhotoPicker(
        source: raw,
        normalize: (input) async {
          borrowed = input;
          output = Uint8List.fromList(expected);
          return output!;
        },
        cancelNormalize: () {},
        disposeNormalize: () {},
      );
      final scope = ProgressSessionScope(
        ownerId: '00000000-0000-0000-0000-000000000001',
        isCurrent: () => true,
      );
      final selected = await picker.pick(scope);
      try {
        expect(selected!.original, orderedEquals(expected));
        expect(selected.clonePreview()!..dispose(), isNotNull);
        expect(raw.last!.isDisposed, isTrue);
        expect(borrowed!.every((v) => v == 0), isTrue);
        expect(output!.every((v) => v == 0), isTrue);
      } finally {
        selected?.dispose();
        picker.dispose();
      }
    },
  );
  test(
    'normalizer completion after session invalidation is discarded and wiped',
    () async {
      final raw = RawSelection(),
          entered = Completer<void>(),
          done = Completer<Uint8List>();
      var current = true;
      final output = entryTestJpeg();
      final picker = NormalizedProgressPhotoPicker(
        source: raw,
        normalize: (input) {
          entered.complete();
          return done.future;
        },
        cancelNormalize: () {},
        disposeNormalize: () {},
      );
      final pending = picker.pick(
        ProgressSessionScope(
          ownerId: '00000000-0000-0000-0000-000000000001',
          isCurrent: () => current,
        ),
      );
      await entered.future;
      current = false;
      done.complete(output);
      await expectLater(
        pending,
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(raw.last!.isDisposed, isTrue);
      expect(output.every((v) => v == 0), isTrue);
      picker.dispose();
    },
  );
  test(
    'native normalizer gate closes before channel bytes or request creation',
    () async {
      const channel = MethodChannel('noura.progress.photo.jpeg');
      var calls = 0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        calls++;
        return null;
      });
      final normalizer = NativeProgressJpegNormalizer();
      try {
        await expectLater(
          normalizer.normalize(entryTestJpeg()),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(calls, 0);
      } finally {
        normalizer.dispose();
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
}
