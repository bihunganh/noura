import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../application/progress_controller.dart';
import '../application/progress_runtime_policy.dart';
import '../application/progress_photo_submission.dart';
import 'supabase_progress_gateway.dart' show newProgressUuid;

/// Owned RAM-only original plus a bounded decoded local preview. Neither is a
/// server-normalized artifact/receipt. Widget uses RawImage, not an image cache.
final class ProgressPickedPhoto {
  ProgressPickedPhoto._(this._original, this._preview, this.width, this.height);
  final Uint8List _original;
  ui.Image? _preview;
  final int width, height;
  bool get isDisposed => _preview == null;

  /// Widget owns the clone and must dispose it on selection/scope replacement.
  /// Never dispose the controller's image or put the original in ImageCache.
  ui.Image? clonePreview() => _preview?.clone();
  Uint8List get original {
    if (isDisposed) throw const ProgressPhotoSubmissionFailure();
    return _original.asUnmodifiableView();
  }

  /// Takes ownership of bytes, including on failure. Native and Dart checks
  /// precede frame decoding; full approved normalization remains SERVER-side.
  static Future<ProgressPickedPhoto> decodeOwned(Uint8List bytes) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    ui.Image? image;
    var returned = false;
    try {
      final png =
          bytes.length >= 8 &&
          listEquals(bytes.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10]);
      final jpeg =
          bytes.length >= 4 &&
          bytes[0] == 255 &&
          bytes[1] == 216 &&
          bytes[bytes.length - 2] == 255 &&
          bytes.last == 217;
      if (bytes.isEmpty || bytes.length > 10485760 || (!png && !jpeg)) {
        throw const ProgressPhotoSubmissionFailure();
      }
      buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width, h = descriptor.height;
      if (w < 1 || h < 1 || w * h > 20000000) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final scale = (w > h ? w : h) > 1024 ? 1024 / (w > h ? w : h) : 1.0;
      codec = await descriptor.instantiateCodec(
        targetWidth: (w * scale).round().clamp(1, 1024),
        targetHeight: (h * scale).round().clamp(1, 1024),
      );
      if (codec.frameCount != 1) throw const ProgressPhotoSubmissionFailure();
      image = (await codec.getNextFrame()).image;
      final selection = ProgressPickedPhoto._(bytes, image, w, h);
      returned = true;
      return selection;
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
      if (!returned) {
        image?.dispose();
        bytes.fillRange(0, bytes.length, 0);
      }
    }
  }

  void dispose() {
    _preview?.dispose();
    _preview = null;
    _original.fillRange(0, _original.length, 0);
  }

  @override
  String toString() => 'ProgressPickedPhoto(redacted)';
}

abstract interface class ProgressPhotoPicker {
  bool get isEnabled;
  Future<ProgressPickedPhoto?> pick(ProgressSessionScope scope);
  void cancelPending();
  void dispose();
}

/// Native channel carries only a request UUID and bytes; no owner/token/URI/path.
/// Production gate closes before MethodChannel. Native independently defaults
/// closed as well; no channel argument can enable it.
final class NativeProgressPhotoPicker implements ProgressPhotoPicker {
  NativeProgressPhotoPicker({
    this.policy = const ProgressRuntimePolicy.closed(),
  }) : _channel = const MethodChannel('noura.progress.photo.picker'),
       _id = newProgressUuid,
       _testOnly = false;
  factory NativeProgressPhotoPicker.forTesting({
    required MethodChannel channel,
    required String Function() requestId,
  }) => NativeProgressPhotoPicker._forTesting(channel, requestId);
  NativeProgressPhotoPicker._forTesting(this._channel, this._id)
    : policy = const ProgressRuntimePolicy.closed(),
      _testOnly = true;
  final MethodChannel _channel;
  final String Function() _id;
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  String? _active;
  int _epoch = 0;
  bool _disposed = false;
  @override
  bool get isEnabled =>
      !_disposed &&
      (policy.native || _testOnly) &&
      (_testOnly ||
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.android));
  @override
  Future<ProgressPickedPhoto?> pick(ProgressSessionScope scope) async {
    if (!isEnabled || !scope.isCurrent() || _active != null) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final id = _id(), epoch = ++_epoch;
    if (!RegExp(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$').hasMatch(id)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    _active = id;
    Uint8List? owned;
    ProgressPickedPhoto? selected;
    bool current() =>
        isEnabled && scope.isCurrent() && epoch == _epoch && _active == id;
    try {
      final reply = await _channel.invokeMethod<Object?>('pick', {
        'request_id': id,
      });
      // Platform codecs may return read-only views. Own a mutable copy so
      // disposal and stale-result cleanup can wipe the application buffer.
      if (reply is Map && reply['bytes'] is Uint8List) {
        owned = Uint8List.fromList(reply['bytes'] as Uint8List);
      }
      if (!current()) throw const ProgressPhotoSubmissionFailure();
      if (reply == null) return null;
      if (reply is! Map ||
          reply.length != 2 ||
          !reply.containsKey('bytes') ||
          reply['request_id'] != id ||
          owned == null) {
        throw const ProgressPhotoSubmissionFailure();
      }
      selected = await ProgressPickedPhoto.decodeOwned(owned);
      owned = null;
      if (!current()) throw const ProgressPhotoSubmissionFailure();
      final result = selected;
      selected = null;
      return result;
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      selected?.dispose();
      owned?.fillRange(0, owned.length, 0);
      if (_active == id && epoch == _epoch) _active = null;
    }
  }

  @override
  void cancelPending() {
    final id = _active;
    ++_epoch;
    _active = null;
    if (id != null) {
      unawaited(
        _channel
            .invokeMethod<void>('cancel', {'request_id': id})
            .catchError((_) {}),
      );
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    cancelPending();
    _disposed = true;
  }
}
