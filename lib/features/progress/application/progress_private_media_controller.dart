import 'dart:async';

import 'package:flutter/foundation.dart';

import '../domain/progress.dart';
import 'progress_controller.dart';

/// Read-only boundary for the approved authenticated media-gateway design.
/// Each request must check real session/profile/owner/ready/version server-side.
/// No direct Storage URL, bearer capability or persistent image cache is exposed.
/// No production transport is installed by this interface or controller.
abstract interface class ProgressPrivateMediaGateway {
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  );
}

final class ProgressMediaFailure implements Exception {
  const ProgressMediaFailure();
  @override
  String toString() => 'Không thể tải ảnh riêng tư. Hãy chọn lại hoặc tải lại.';
}

/// Gateway transfers ownership of this buffer to the controller. [validFor] is
/// the remaining server grant budget at REQUEST START, not response arrival;
/// transport must subtract any earlier grant age. The controller also subtracts
/// the entire read duration using a monotonic clock. Server TTL remains authority.
final class ProgressMediaPayload {
  ProgressMediaPayload({
    required this.ownerId,
    required this.photoId,
    required this.version,
    required Uint8List jpegBytes,
    required this.validFor,
  }) {
    if (jpegBytes.length < 4 ||
        jpegBytes.length > 5 * 1024 * 1024 ||
        jpegBytes[0] != 0xff ||
        jpegBytes[1] != 0xd8 ||
        jpegBytes[jpegBytes.length - 2] != 0xff ||
        jpegBytes.last != 0xd9 ||
        validFor <= Duration.zero ||
        validFor > const Duration(seconds: 60) ||
        version < 1) {
      throw const ProgressMediaFailure();
    }
    _bytes = Uint8List.fromList(jpegBytes);
    _view = _bytes.asUnmodifiableView();
  }
  final String ownerId, photoId;
  final int version;
  final Duration validFor;
  late final Uint8List _bytes, _view;
  bool _revoked = false;
  void dispose() {
    if (_revoked) return;
    _revoked = true;
    _bytes.fillRange(0, _bytes.length, 0);
  }

  @override
  String toString() => 'ProgressMediaPayload(redacted)';
}

/// The UI must evict ITS OWN decoded ImageProvider on replacement/disposal/
/// expiry. Zeroing the owned encoded buffer does not erase decoded images,
/// screenshots, downloads or all VM copies. No secure RAM-erasure claim.
final class ProgressMediaFrame {
  ProgressMediaFrame._(this.photo, this._payload, this._age, this._current);
  final ProgressPhoto photo;
  final ProgressMediaPayload _payload;
  final Stopwatch _age;
  final bool Function() _current;
  final Object cacheIdentity = Object();
  Uint8List? get imageBytes {
    if (_payload._revoked || !_current() || _age.elapsed >= _payload.validFor) {
      _payload.dispose();
      return null;
    }
    return _payload._view;
  }

  Duration get _remaining => _payload.validFor - _age.elapsed;
  void _revoke() {
    _age.stop();
    _payload.dispose();
  }

  @override
  String toString() => 'ProgressMediaFrame(redacted)';
}

enum ProgressPrivateMediaPhase {
  locked,
  unavailable,
  empty,
  idle,
  loading,
  ready,
  failed,
}

final class ProgressPrivateMediaState {
  ProgressPrivateMediaState({
    required this.phase,
    List<ProgressPhoto> choices = const [],
    List<ProgressMediaFrame> frames = const [],
    this.message,
    this.single = false,
  }) : choices = List.unmodifiable(choices),
       frames = List.unmodifiable(frames);
  final ProgressPrivateMediaPhase phase;
  final List<ProgressPhoto> choices;
  final List<ProgressMediaFrame> frames;
  final String? message;
  final bool single;
  bool get hasPair =>
      choices.length >= 2 && choices.first.date != choices.last.date;
  bool get canViewSingle =>
      choices.isNotEmpty &&
      !{
        ProgressPrivateMediaPhase.locked,
        ProgressPrivateMediaPhase.unavailable,
        ProgressPrivateMediaPhase.loading,
      }.contains(phase);
  bool get canLoad =>
      hasPair &&
      !{
        ProgressPrivateMediaPhase.locked,
        ProgressPrivateMediaPhase.unavailable,
        ProgressPrivateMediaPhase.empty,
        ProgressPrivateMediaPhase.loading,
      }.contains(phase);
}

/// Caller owns this controller, its SDK scope, validated snapshot and gateway.
/// Read-only; contains no upload/save/delete/Auth/Storage/file-system operation.
/// Always rebind on every snapshot or session replacement, even same owner.
final class ProgressPrivateMediaController extends ChangeNotifier {
  ProgressPrivateMediaController({
    required this.gateway,
    this.timeout = const Duration(seconds: 15),
  });
  final ProgressPrivateMediaGateway? gateway;
  final Duration timeout;
  ProgressSessionScope? _scope;
  ProgressSnapshot? _snapshot;
  final _held = <ProgressMediaFrame>{};
  Timer? _expiry;
  int _epoch = 0;
  bool _disposed = false;
  bool _foreground = true;
  Object _bindingIdentity = Object();

  /// Opaque UI reset token; changes on every bind, even identical owner/metadata.
  Object get bindingIdentity => _bindingIdentity;
  var _state = ProgressPrivateMediaState(
    phase: ProgressPrivateMediaPhase.locked,
  );

  bool get _eligible {
    try {
      return !_disposed &&
          _scope != null &&
          _scope!.isCurrent() &&
          _snapshot?.ownerId == _scope!.ownerId;
    } catch (_) {
      return false;
    }
  }

  bool _current(int epoch) => _foreground && _eligible && epoch == _epoch;

  /// OS lifecycle is not an Auth transition. Revoke only viewer buffers and
  /// in-flight image epochs, retaining the validated owner/snapshot binding.
  /// Resume requires a new explicit selection/load and never dispatches a read.
  void setForeground(bool foreground) {
    if (_disposed || _foreground == foreground) return;
    _foreground = foreground;
    bind(_scope, _snapshot);
  }

  ProgressPrivateMediaState get state {
    if (!_eligible) {
      _clearBuffers();
      if (_scope != null || _snapshot != null) {
        _epoch++;
        _bindingIdentity = Object();
      }
      _scope = null;
      _snapshot = null;
      _state = ProgressPrivateMediaState(
        phase: ProgressPrivateMediaPhase.locked,
      );
      return _state;
    }
    if (_state.phase == ProgressPrivateMediaPhase.ready &&
        _state.frames.any((f) => f.imageBytes == null)) {
      _epoch++;
      _clearBuffers();
      _state = ProgressPrivateMediaState(
        phase: ProgressPrivateMediaPhase.failed,
        choices: _state.choices,
        message: 'Ảnh đã hết hạn. Hãy tải lại.',
        single: _state.single,
      );
    }
    return _state;
  }

  void _clearBuffers() {
    _expiry?.cancel();
    _expiry = null;
    for (final frame in _held) {
      frame._revoke();
    }
    _held.clear();
  }

  void _emit(ProgressPrivateMediaState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  void bind(ProgressSessionScope? scope, ProgressSnapshot? snapshot) {
    if (_disposed) return;
    _bindingIdentity = Object();
    _epoch++;
    _clearBuffers();
    _scope = scope;
    _snapshot = snapshot;
    if (!_eligible) {
      _scope = null;
      _snapshot = null;
      _emit(ProgressPrivateMediaState(phase: ProgressPrivateMediaPhase.locked));
      return;
    }
    final choices =
        snapshot!.photos
            .where((p) => p.state == ProgressPhotoState.ready)
            .toList()
          ..sort((a, b) {
            final date = a.date.compareTo(b.date);
            return date != 0 ? date : a.id.compareTo(b.id);
          });
    final hasPair = choices.map((p) => p.date.toString()).toSet().length >= 2;
    _emit(
      ProgressPrivateMediaState(
        phase: gateway == null
            ? ProgressPrivateMediaPhase.unavailable
            : (hasPair
                  ? ProgressPrivateMediaPhase.idle
                  : ProgressPrivateMediaPhase.empty),
        choices: choices,
        message: gateway == null
            ? 'Chưa kết nối nguồn ảnh riêng tư.'
            : (hasPair ? null : 'Chưa đủ hai mốc ảnh khác ngày để so sánh.'),
      ),
    );
  }

  /// Only return exact readings from the very snapshot supplying this frame.
  ProgressDailyMetric? metricFor(ProgressMediaFrame frame) {
    final current = state;
    if (!_foreground ||
        !_eligible ||
        current.phase != ProgressPrivateMediaPhase.ready ||
        !current.frames.contains(frame) ||
        frame.imageBytes == null) {
      return null;
    }
    final row = _snapshot?.metricOn(frame.photo.date);
    if (row == null || row.deleted || row.ownerId != frame.photo.ownerId) {
      return null;
    }
    return row;
  }

  // Two serial lanes bound thumbnail network and decode work. Skip queued
  // tiles that have left the viewport. This never alters the active viewer.
  final _lanes = [Future<void>.value(), Future<void>.value()];
  int _nextLane = 0;
  bool mayShowThumbnail(Object binding, ProgressPhoto photo) =>
      identical(binding, _bindingIdentity) &&
      _foreground &&
      _eligible &&
      gateway != null &&
      photo.ownerId == _scope!.ownerId &&
      _state.choices.contains(photo);

  /// The caller owns only a downsampled image until the returned deadline.
  /// Drop encoded bytes immediately after decode, including a late response.
  Future<Duration?> decodeThumbnail({
    required Object binding,
    required ProgressPhoto photo,
    required bool Function() visible,
    required Future<void> Function(Uint8List) decode,
  }) {
    final lane = _nextLane++ % _lanes.length;
    final result = Completer<Duration?>();
    _lanes[lane] = _lanes[lane].then((_) async {
      bool valid() => visible() && mayShowThumbnail(binding, photo);
      ProgressMediaPayload? data;
      Duration? remaining;
      bool timedOut = false;
      try {
        if (!valid()) return;
        final age = Stopwatch()..start();
        data = await gateway!
            .read(_scope!, photo)
            .then((value) {
              if (timedOut) value.dispose();
              return value;
            })
            .timeout(
              timeout,
              onTimeout: () {
                timedOut = true;
                throw const ProgressMediaFailure();
              },
            );
        if (!valid() ||
            data.ownerId != photo.ownerId ||
            data.photoId != photo.id ||
            data.version != photo.version ||
            age.elapsed >= data.validFor) {
          return;
        }
        await decode(data._view);
        if (valid() && age.elapsed < data.validFor) {
          remaining = data.validFor - age.elapsed;
        }
      } catch (_) {
        // A failed tile has its own fallback and never retries in a loop.
      } finally {
        data?.dispose();
        result.complete(remaining);
      }
    });
    return result.future;
  }

  /// Explicitly view one listed photo, even when there is only one day.
  /// Uses the same gateway, revocation and short RAM lifetime as a pair.
  Future<bool> selectSingle(String id, int version) async {
    if (!_foreground || !state.canViewSingle || !_eligible || gateway == null) {
      return false;
    }
    final found = _state.choices
        .where(
          (p) =>
              p.id == id &&
              p.version == version &&
              p.state == ProgressPhotoState.ready &&
              p.ownerId == _scope!.ownerId,
        )
        .toList();
    if (found.length != 1) return false;
    final epoch = ++_epoch;
    _clearBuffers();
    return _load(found, _state.choices, epoch);
  }

  void dismissSingle(Object identity) {
    final current = state;
    if (!current.single ||
        current.frames.length != 1 ||
        !identical(current.frames.single.cacheIdentity, identity)) {
      return;
    }
    _epoch++;
    _clearBuffers();
    _emit(
      ProgressPrivateMediaState(
        phase: current.hasPair
            ? ProgressPrivateMediaPhase.idle
            : ProgressPrivateMediaPhase.empty,
        choices: current.choices,
      ),
    );
  }

  /// Invalidate a stale pair on selection, without issuing an image read.
  void rejectSameDay(String? first, String? second) {
    if (!_foreground ||
        !state.canLoad ||
        !_eligible ||
        first == null ||
        second == null) {
      return;
    }
    final choices = _state.choices;
    final a = choices.where((p) => p.id == first).firstOrNull;
    final b = choices.where((p) => p.id == second).firstOrNull;
    if (a == null || b == null || a.date != b.date) return;
    ++_epoch;
    _clearBuffers();
    _emit(
      ProgressPrivateMediaState(
        phase: ProgressPrivateMediaPhase.failed,
        choices: choices,
        message: 'Hãy chọn hai ảnh có ngày khác nhau.',
      ),
    );
  }

  Future<bool> selectPair(String firstId, String secondId) async {
    if (!_foreground || !state.canLoad || !_eligible || gateway == null) {
      return false;
    }
    final choices = _state.choices;
    final found = choices
        .where((p) => p.id == firstId || p.id == secondId)
        .toList();
    final epoch = ++_epoch;
    _clearBuffers();
    final pair = found.length == 2
        ? progressPhotoPair(
            snapshot: _snapshot!,
            firstDate: found[0].date,
            secondDate: found[1].date,
            firstId: found[0].id,
            secondId: found[1].id,
          )
        : const <ProgressPhoto>[];
    if (firstId == secondId || pair.length != 2) {
      _emit(
        ProgressPrivateMediaState(
          phase: ProgressPrivateMediaPhase.failed,
          choices: choices,
          message: 'Hãy chọn hai ảnh có ngày khác nhau.',
        ),
      );
      return false;
    }
    return _load(pair, choices, epoch);
  }

  Future<bool> _load(
    List<ProgressPhoto> requested,
    List<ProgressPhoto> choices,
    int epoch,
  ) async {
    final single = requested.length == 1;
    _emit(
      ProgressPrivateMediaState(
        phase: ProgressPrivateMediaPhase.loading,
        single: single,
        choices: choices,
      ),
    );
    final frames = <ProgressMediaFrame>[];
    try {
      for (final photo in requested) {
        if (!_current(epoch)) throw const ProgressMediaFailure();
        final age = Stopwatch()..start();
        final payload = await gateway!
            .read(_scope!, photo)
            .then((reply) {
              if (!_current(epoch)) {
                reply.dispose();
                throw const ProgressMediaFailure();
              }
              return reply;
            })
            .timeout(timeout);
        if (!_current(epoch) ||
            payload.ownerId != photo.ownerId ||
            payload.photoId != photo.id ||
            payload.version != photo.version ||
            age.elapsed >= payload.validFor) {
          payload.dispose();
          throw const ProgressMediaFailure();
        }
        final frame = ProgressMediaFrame._(
          photo,
          payload,
          age,
          () => _current(epoch),
        );
        frames.add(frame);
        _held.add(frame);
      }
      if (!_current(epoch) || frames.any((f) => f.imageBytes == null)) {
        throw const ProgressMediaFailure();
      }
      final remaining = frames
          .map((f) => f._remaining)
          .reduce((a, b) => a < b ? a : b);
      if (remaining <= Duration.zero) throw const ProgressMediaFailure();
      _expiry = Timer(remaining, () {
        if (!_current(epoch)) {
          for (final frame in frames) {
            frame._revoke();
            _held.remove(frame);
          }
          return;
        }
        _epoch++;
        _clearBuffers();
        _emit(
          ProgressPrivateMediaState(
            phase: ProgressPrivateMediaPhase.failed,
            choices: choices,
            message: 'Ảnh đã hết hạn. Hãy tải lại.',
            single: single,
          ),
        );
      });
      _emit(
        ProgressPrivateMediaState(
          phase: ProgressPrivateMediaPhase.ready,
          choices: choices,
          frames: frames,
          single: single,
        ),
      );
      return _current(epoch);
    } catch (_) {
      if (_current(epoch)) {
        _epoch++;
        _clearBuffers();
        _emit(
          ProgressPrivateMediaState(
            phase: ProgressPrivateMediaPhase.failed,
            choices: choices,
            message: const ProgressMediaFailure().toString(),
            single: single,
          ),
        );
      }
      return false;
    } finally {
      if (!_current(epoch)) {
        for (final frame in frames) {
          frame._revoke();
          _held.remove(frame);
        }
      }
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _bindingIdentity = Object();
    _epoch++;
    _clearBuffers();
    _scope = null;
    _snapshot = null;
    _state = ProgressPrivateMediaState(phase: ProgressPrivateMediaPhase.locked);
    super.dispose();
  }
}
