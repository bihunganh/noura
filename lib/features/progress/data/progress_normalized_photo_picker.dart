import 'dart:async';
import 'package:flutter/services.dart';

import '../application/progress_controller.dart';
import '../application/progress_runtime_policy.dart';
import '../application/progress_photo_submission.dart';
import 'progress_direct_photo_gateway.dart';
import 'progress_native_photo_picker.dart';
import 'supabase_progress_gateway.dart' show newProgressUuid;

/// Android's JPEG encoder can add an ICC APP2 segment after repainting pixels.
/// Strip encoder metadata before applying the strict upload descriptor.
/// The platform buffer is borrowed and may be read-only.
Uint8List stripProgressNativeJpegMetadata(Uint8List bytes) {
  void need(bool value) {
    if (!value) throw const ProgressPhotoSubmissionFailure();
  }

  need(bytes.length >= 4 && bytes.length <= 5242880);
  need(bytes[0] == 255 && bytes[1] == 216);
  need(bytes[bytes.length - 2] == 255 && bytes.last == 217);
  final output = Uint8List(bytes.length);
  var at = 2, written = 2;
  output.setRange(0, 2, bytes);
  try {
    while (at < bytes.length - 2) {
      final start = at;
      need(bytes[at++] == 255);
      while (at < bytes.length && bytes[at] == 255) {
        at++;
      }
      need(at < bytes.length);
      final marker = bytes[at++];
      need(at + 2 <= bytes.length);
      final length = (bytes[at] << 8) | bytes[at + 1];
      need(length >= 2 && at + length <= bytes.length);
      if (marker == 218) {
        output.setRange(written, written + bytes.length - start, bytes, start);
        written += bytes.length - start;
        final jpeg = Uint8List.fromList(
          Uint8List.sublistView(output, 0, written),
        );
        try {
          progressClientJpegDescriptor(jpeg);
          return jpeg;
        } catch (_) {
          jpeg.fillRange(0, jpeg.length, 0);
          rethrow;
        }
      }
      final end = at + length;
      if (marker != 254 && !(marker >= 225 && marker <= 239)) {
        output.setRange(written, written + end - start, bytes, start);
        written += end - start;
      }
      at = end;
    }
    throw const ProgressPhotoSubmissionFailure();
  } finally {
    output.fillRange(0, output.length, 0);
  }
}

final class NativeProgressJpegNormalizer {
  NativeProgressJpegNormalizer({
    this.policy = const ProgressRuntimePolicy.closed(),
  });
  final ProgressRuntimePolicy policy;
  final _channel = const MethodChannel('noura.progress.photo.jpeg');
  String? _pending;
  bool _disposed = false;
  Future<Uint8List> normalize(Uint8List input) async {
    if (_disposed || !policy.native || _pending != null) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final id = newProgressUuid();
    _pending = id;
    Uint8List? owned;
    var returned = false;
    try {
      final reply = await _channel
          .invokeMapMethod<String, dynamic>('normalize', {
            'request_id': id,
            'bytes': input,
          })
          .timeout(
            const Duration(seconds: 15),
            onTimeout: () {
              cancel();
              throw const ProgressPhotoSubmissionFailure();
            },
          );
      final bytes = reply?['bytes'];
      if (_disposed ||
          _pending != id ||
          reply?['request_id'] != id ||
          bytes is! Uint8List) {
        throw const ProgressPhotoSubmissionFailure();
      }
      owned = stripProgressNativeJpegMetadata(bytes);
      returned = true;
      return owned;
    } finally {
      if (!returned) owned?.fillRange(0, owned.length, 0);
      if (_pending == id) _pending = null;
    }
  }

  void cancel() {
    final id = _pending;
    if (id != null) {
      _pending = null;
      unawaited(
        _channel
            .invokeMethod<void>('cancel', {'request_id': id})
            .catchError((_) {}),
      );
    }
  }

  void dispose() {
    _disposed = true;
    cancel();
  }
}

/// Converts once BEFORE server calendar preview/confirmation. The existing UI
/// decodes and previews the very same JPEG buffer subsequently sent by SDK.
/// Original bytes never reach upload; no raw/file/URI/token persistence.
final class NormalizedProgressPhotoPicker implements ProgressPhotoPicker {
  NormalizedProgressPhotoPicker({
    required this.source,
    required this.normalize,
    required this.cancelNormalize,
    required this.disposeNormalize,
  });
  final ProgressPhotoPicker source;
  final Future<Uint8List> Function(Uint8List) normalize;
  final void Function() cancelNormalize, disposeNormalize;
  bool _disposed = false;
  int _epoch = 0;
  @override
  bool get isEnabled => !_disposed && source.isEnabled;
  @override
  Future<ProgressPickedPhoto?> pick(ProgressSessionScope scope) async {
    final epoch = ++_epoch;
    void check() {
      if (!isEnabled || !scope.isCurrent() || _epoch != epoch) {
        throw const ProgressPhotoSubmissionFailure();
      }
    }

    ProgressPickedPhoto? raw, selected;
    Uint8List? copy, jpeg;
    try {
      check();
      raw = await source.pick(scope);
      check();
      if (raw == null) return null;
      copy = Uint8List.fromList(raw.original);
      final encoded = await normalize(copy);
      jpeg = Uint8List.fromList(encoded);
      encoded.fillRange(0, encoded.length, 0);
      check();
      progressClientJpegDescriptor(jpeg);
      selected = await ProgressPickedPhoto.decodeOwned(jpeg);
      jpeg = null;
      check();
      return selected;
    } catch (_) {
      selected?.dispose();
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      raw?.dispose();
      copy?.fillRange(0, copy.length, 0);
      jpeg?.fillRange(0, jpeg.length, 0);
    }
  }

  @override
  void cancelPending() {
    _epoch++;
    source.cancelPending();
    cancelNormalize();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    cancelPending();
    source.dispose();
    disposeNormalize();
  }
}
