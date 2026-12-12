import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';

Uint8List entryTestJpeg() {
  final json =
      jsonDecode(
            File(
              'test/fixtures/progress_private_media_ui_v01.json',
            ).readAsStringSync(),
          )
          as Map<String, dynamic>;
  return base64Decode((json['images'] as List).first['base64_jpeg'] as String);
}

Future<ProgressPickedPhoto> entryTestSelection() =>
    ProgressPickedPhoto.decodeOwned(entryTestJpeg());

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noura.progress.photo.picker');
  final scope = ProgressSessionScope(
    ownerId: '00000000-0000-0000-0000-000000000001',
    isCurrent: () => true,
  );
  const request = '20000000-0000-0000-0000-000000000001';
  tearDown(
    () =>
        binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null),
  );
  test('production gate rejects before any channel call', () async {
    var calls = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls++;
      return null;
    });
    final picker = NativeProgressPhotoPicker();
    try {
      await expectLater(
        picker.pick(scope),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(calls, 0);
    } finally {
      picker.dispose();
    }
  });
  test(
    'native protocol returns owned decoded preview and original, no URI/filename/token',
    () async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        expect(call.method, 'pick');
        expect(call.arguments, {'request_id': request});
        return {'request_id': request, 'bytes': entryTestJpeg()};
      });
      final picker = NativeProgressPhotoPicker.forTesting(
        channel: channel,
        requestId: () => request,
      );
      try {
        final result = (await picker.pick(scope))!;
        expect(result.width * result.height, lessThanOrEqualTo(20000000));
        final clone = result.clonePreview()!;
        expect(clone.width, lessThanOrEqualTo(1024));
        final original = result.original;
        result.dispose();
        expect(original, everyElement(0));
        expect(result.clonePreview(), isNull);
        expect(clone.width, greaterThan(0));
        clone.dispose();
      } finally {
        picker.dispose();
      }
    },
  );
  test('native cancel produces no selection', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => null,
    );
    final picker = NativeProgressPhotoPicker.forTesting(
      channel: channel,
      requestId: () => request,
    );
    try {
      expect(await picker.pick(scope), isNull);
    } finally {
      picker.dispose();
    }
  });
  for (final reply in [
    {'request_id': 'wrong', 'bytes': entryTestJpeg()},
    {
      'request_id': request,
      'bytes': entryTestJpeg(),
      'uri': 'content://SYNTHETIC',
    },
    {'request_id': request, 'bytes': 'not-bytes'},
  ]) {
    test('malformed native result denies', () async {
      binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async => reply,
      );
      final picker = NativeProgressPhotoPicker.forTesting(
        channel: channel,
        requestId: () => request,
      );
      try {
        await expectLater(
          picker.pick(scope),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
      } finally {
        picker.dispose();
      }
    });
  }
  test(
    'cancel old request; late reply cannot clear or satisfy replacement pick',
    () async {
      final first = Completer<Object?>(),
          second = Completer<Object?>(),
          enteredFirst = Completer<void>(),
          enteredSecond = Completer<void>();
      final cancels = <Object?>[];
      var ids = 0;
      binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        if (call.method == 'cancel') {
          cancels.add(call.arguments);
          return null;
        }
        if ((call.arguments as Map)['request_id'] == request) {
          enteredFirst.complete();
          return first.future;
        }
        enteredSecond.complete();
        return second.future;
      });
      final picker = NativeProgressPhotoPicker.forTesting(
        channel: channel,
        requestId: () =>
            ids++ == 0 ? request : '20000000-0000-0000-0000-000000000002',
      );
      try {
        final a = picker.pick(scope);
        final check = expectLater(
          a,
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        await enteredFirst.future;
        picker.cancelPending();
        final b = picker.pick(scope);
        await enteredSecond.future;
        first.complete({'request_id': request, 'bytes': entryTestJpeg()});
        await check;
        second.complete({
          'request_id': '20000000-0000-0000-0000-000000000002',
          'bytes': entryTestJpeg(),
        });
        final selected = await b;
        expect(selected, isNotNull);
        selected!.dispose();
        expect(cancels, [
          {'request_id': request},
        ]);
      } finally {
        picker.dispose();
      }
    },
  );
  test('scope loss after native completion cannot retain preview', () async {
    var current = true;
    final pending = Completer<Object?>(), entered = Completer<void>();
    final s = ProgressSessionScope(
      ownerId: scope.ownerId,
      isCurrent: () => current,
    );
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      entered.complete();
      return pending.future;
    });
    final picker = NativeProgressPhotoPicker.forTesting(
      channel: channel,
      requestId: () => request,
    );
    try {
      final result = picker.pick(s);
      final checked = expectLater(
        result,
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await entered.future;
      current = false;
      pending.complete({'request_id': request, 'bytes': entryTestJpeg()});
      await checked;
    } finally {
      picker.dispose();
    }
  });
  test(
    'invalid/unsupported bytes reject and owned originals clear before any upload',
    () async {
      for (final bytes in [
        Uint8List.fromList([1, 2, 3, 4]),
        Uint8List(10485761),
        Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      ]) {
        await expectLater(
          ProgressPickedPhoto.decodeOwned(bytes),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(bytes, everyElement(0));
      }
    },
  );
  test(
    'local preview decodes once and bounds the longest edge to1024',
    () async {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      canvas.drawColor(const ui.Color(0xff335577), ui.BlendMode.src);
      final picture = recorder.endRecording();
      final image = await picture.toImage(3000, 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      final selected = await ProgressPickedPhoto.decodeOwned(
        png!.buffer.asUint8List(),
      );
      final clone = selected.clonePreview()!;
      try {
        expect(selected.width, 3000);
        expect(clone.width, 1024);
        expect(clone.height, 1);
      } finally {
        clone.dispose();
        selected.dispose();
      }
    },
  );
}
