import 'dart:async';
import 'dart:convert';
import '../../../core/config/progress_candidate_qa_targets.dart';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../core/config/progress_dev_origin.dart';

const progressQaRetainedPhotoId = '9da4e77a-1835-4447-87a5-349de7b9de23';
const progressCandidateQaLauncherEnabled = bool.fromEnvironment(
  'NOURA_PROGRESS_CANDIDATE_QA_LAUNCHER',
  defaultValue: false,
);

enum ProgressQaFault {
  none,
  offlineReads,
  uploadAck,
  removeAck,
  finalizeAck,
  readAckHold,
  uploadBodyHold,
}

/// Candidate-only HTTP fault boundary. Never returns a fabricated response.
/// Actual SDK journals, IDs and reconciliation remain owned by the app.
final class ProgressCandidateFaults extends ChangeNotifier {
  ProgressCandidateFaults._(
    this.origin,
    this.owner,
    this.retainedPhoto, {
    this.extended = false,
    this.live = false,
  });

  factory ProgressCandidateFaults.forCandidate() {
    const owner = String.fromEnvironment('NOURA_PROGRESS_CANDIDATE_OWNER_A');
    if (!kDebugMode ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android ||
        !progressCandidateQaLauncherEnabled ||
        !const bool.fromEnvironment('NOURA_PROGRESS_CANDIDATE_START_AUTH') ||
        !const bool.fromEnvironment('NOURA_PROGRESS_CANDIDATE_QA_PROBES') ||
        !_uuid.hasMatch(owner)) {
      throw StateError('Candidate faults closed.');
    }
    return ProgressCandidateFaults._(
      progressMediaOrigin,
      owner,
      progressQaRetainedPhotoId,
      extended: progressCandidateExtendedQaEnabled,
      live: true,
    );
  }

  @visibleForTesting
  factory ProgressCandidateFaults.forSyntheticTests({
    required String origin,
    required String owner,
    required String retainedPhoto,
    bool extended = false,
  }) {
    final u = Uri.parse(origin);
    if (u.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(u.host) ||
        u.path.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty ||
        !_uuid.hasMatch(owner) ||
        !_uuid.hasMatch(retainedPhoto)) {
      throw StateError('Synthetic faults require loopback and UUIDs.');
    }
    return ProgressCandidateFaults._(
      origin,
      owner,
      retainedPhoto,
      extended: extended,
    );
  }

  static final _uuid = RegExp(r'^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$');
  final String origin, owner, retainedPhoto;
  final bool extended, live;
  ProgressQaFault _mode = ProgressQaFault.none;
  ProgressQaFault get mode => _mode;
  bool Function()? _current;
  String? _inspectPhoto;
  bool _ackInFlight = false;
  String? _targetPhoto;
  Completer<void>? _release, _held;
  bool _abortHold = false;
  bool _disposed = false;
  String? get holding =>
      _release != null && _held?.isCompleted == true ? _holding : null;
  String? _holding;
  Future<void> waitForHold() =>
      (_held ?? (throw StateError('No armed hold'))).future;
  void releaseHold() {
    if (_disposed || holding == null || _release!.isCompleted) {
      throw StateError('No held request');
    }
    _record('release_requested:$_holding');
    _release!.complete();
  }

  int _generation = 0;
  final List<String> _events = [];
  List<String> get events => List.unmodifiable(_events);
  bool get waitingToBlockInspect => _inspectPhoto != null;
  bool get ackInFlight => _ackInFlight;

  /// Caller supplies the exact captured A scope. Other actors cannot arm it.
  void arm(
    ProgressQaFault mode, {
    required String actor,
    required bool Function() isCurrent,
    String? targetPhoto,
  }) {
    final extra = {
      ProgressQaFault.finalizeAck,
      ProgressQaFault.readAckHold,
      ProgressQaFault.uploadBodyHold,
    }.contains(mode);
    if (_disposed ||
        mode == ProgressQaFault.none ||
        actor != owner ||
        !isCurrent() ||
        _mode != ProgressQaFault.none ||
        _inspectPhoto != null ||
        _ackInFlight ||
        (extra &&
            (!extended ||
                targetPhoto == null ||
                !_uuid.hasMatch(targetPhoto) ||
                targetPhoto == retainedPhoto ||
                (live &&
                    targetPhoto !=
                        (mode == ProgressQaFault.uploadBodyHold
                            ? progressQaRacePhoto
                            : progressQaNegativePhoto))))) {
      throw StateError('Fault binding unavailable.');
    }
    _current = isCurrent;
    _targetPhoto = extra ? targetPhoto : null;
    _abortHold = false;
    if (mode == ProgressQaFault.readAckHold ||
        mode == ProgressQaFault.uploadBodyHold) {
      _release = Completer<void>();
      _held = Completer<void>();
      _holding = mode.name;
    }
    _generation++;
    _mode = mode;
    _record('armed:${mode.name}');
  }

  void disarm() {
    if (_disposed) return;
    _abortHold = true;
    if (_release?.isCompleted == false) _release!.complete();
    _generation++;
    _mode = ProgressQaFault.none;
    _inspectPhoto = null;
    _current = null;
    _targetPhoto = null;
    _record('disarmed');
  }

  void _record(String event) {
    if (_disposed) return;
    _events.add(event);
    if (_events.length > 12) _events.removeAt(0);
    notifyListeners();
  }

  http.Client wrap(http.Client inner) => _FaultHttp(this, inner);

  String? _object(http.BaseRequest r) {
    if (r.method == 'POST' &&
        r.url.path == '/functions/v1/noura-progress-photo-read' &&
        r is http.Request) {
      try {
        final j = jsonDecode(r.body);
        return j is Map &&
                j['owner_id'] == owner &&
                j['photo_id'] is String &&
                _uuid.hasMatch(j['photo_id'])
            ? j['photo_id'] as String
            : null;
      } catch (_) {
        return null;
      }
    }
    final parts = r.url.path.split('/');
    if (!r.url.path.startsWith('/storage/v1/object/')) return null;
    final tail = parts.length >= 2
        ? parts.sublist(parts.length - 2)
        : <String>[];
    if (tail.length != 2 ||
        tail.first != owner ||
        !tail.last.endsWith('.jpg')) {
      return null;
    }
    final id = tail.last.substring(0, tail.last.length - 4);
    return _uuid.hasMatch(id) ? id : null;
  }

  String? _remove(http.BaseRequest r) {
    if (r.method != 'DELETE' ||
        r.url.path != '/storage/v1/object/progress-private' ||
        r is! http.Request) {
      return null;
    }
    try {
      final j = jsonDecode(r.body);
      if (j is! Map ||
          j['prefixes'] is! List ||
          (j['prefixes'] as List).length != 1) {
        return null;
      }
      final p = (j['prefixes'] as List).single;
      if (p is! String || !p.startsWith('$owner/') || !p.endsWith('.jpg')) {
        return null;
      }
      final id = p.substring(owner.length + 1, p.length - 4);
      return _uuid.hasMatch(id) ? id : null;
    } catch (_) {
      return null;
    }
  }

  Future<http.StreamedResponse> _send(
    http.BaseRequest r,
    http.Client inner,
  ) async {
    if (_disposed) throw http.ClientException('QA faults disposed');
    if (r.url.origin != origin ||
        r.url.query.isNotEmpty ||
        r.url.hasFragment ||
        r.url.userInfo.isNotEmpty) {
      return inner.send(r);
    }
    if (_mode == ProgressQaFault.none && _inspectPhoto == null) {
      return inner.send(r);
    }
    if (!r.url.path.startsWith('/storage/v1/object/') &&
        r.url.path != '/functions/v1/noura-progress-photo-read' &&
        r.url.path != '/rest/v1/rpc/sdk_photo_inspect') {
      return inner.send(r);
    }
    if (_current?.call() != true) {
      disarm();
      throw http.ClientException('QA scope changed before dispatch');
    }
    if (_inspectPhoto != null &&
        r.method == 'POST' &&
        r.url.path == '/rest/v1/rpc/sdk_photo_inspect' &&
        r is http.Request) {
      try {
        final j = jsonDecode(r.body);
        if (j is Map && j['p_photo'] == _inspectPhoto) {
          final id = _inspectPhoto!;
          _inspectPhoto = null;
          _current = null;
          _record('inspect_blocked_before_send:$id');
          throw http.ClientException('QA inspect blocked before dispatch');
        }
      } on FormatException {
        /* Not the bound request. */
      }
    }
    final id = _object(r);
    final reading =
        r.method == 'GET' ||
        (r.method == 'POST' &&
            r.url.path == '/functions/v1/noura-progress-photo-read');
    final heldRead =
        _mode == ProgressQaFault.readAckHold && reading && id == _targetPhoto;
    final heldUpload =
        _mode == ProgressQaFault.uploadBodyHold &&
        r.method == 'POST' &&
        id == _targetPhoto &&
        r.headers['x-upsert'] == 'false';
    if (heldRead || heldUpload) {
      final generation = _generation;
      _mode = ProgressQaFault.none;
      _ackInFlight = true;
      try {
        if (heldUpload) return await _uploadHeld(r, inner, generation);
        final response = await inner.send(r);
        if (response.statusCode < 200 ||
            response.statusCode >= 300 ||
            response.isRedirect ||
            response.headers.containsKey('location')) {
          return response;
        }
        var bytes = 0;
        await for (final part in response.stream) {
          bytes += part.length;
          if (bytes > 5242880) throw http.ClientException('QA read limit');
        }
        _record('read_actual_2xx_drained_and_held:$id');
        _held!.complete();
        await _release!.future.timeout(const Duration(seconds: 90));
        _record(
          'read_completion_released:scopeCurrent=${_current?.call() == true}',
        );
        throw http.ClientException('QA real read ACK discarded after hold');
      } finally {
        _release = null;
        _held = null;
        _holding = null;
        _targetPhoto = null;
        _ackInFlight = false;
        _current = null;
        if (!_disposed) notifyListeners();
      }
    }
    String? finalized;
    if (_mode == ProgressQaFault.finalizeAck &&
        r.method == 'POST' &&
        r.url.path == '/rest/v1/rpc/sdk_photo_inspect' &&
        r is http.Request) {
      try {
        final body = jsonDecode(r.body);
        if (body is Map && body['p_photo'] == _targetPhoto) {
          finalized = _targetPhoto;
        }
      } catch (_) {
        /* Not this fixed operation. */
      }
    }
    if (_mode == ProgressQaFault.offlineReads && reading && id != null) {
      _record('read_blocked_before_send:$id');
      throw http.ClientException('QA simulated offline read');
    }
    final upload =
        _mode == ProgressQaFault.uploadAck &&
        r.method == 'POST' &&
        id != null &&
        r.headers['x-upsert'] == 'false';
    final removed = _mode == ProgressQaFault.removeAck ? _remove(r) : null;
    if (!upload && removed == null && finalized == null) return inner.send(r);
    final target = finalized ?? (upload ? id : removed);
    if (target == retainedPhoto) {
      throw http.ClientException('QA retained fixture protected');
    }
    // Consume before await. A concurrent second request cannot drop another ACK.
    final action = finalized != null
        ? 'finalize'
        : upload
        ? 'upload'
        : 'remove';
    final generation = _generation;
    _mode = ProgressQaFault.none;
    _ackInFlight = true;
    _record('${action}_attempt:$target');
    try {
      final response = await inner.send(r);
      if (response.statusCode < 200 ||
          response.statusCode >= 300 ||
          response.isRedirect ||
          response.headers.containsKey('location')) {
        return response;
      }
      // Drain the real bounded SDK ACK without parsing, retaining or logging it.
      var bytes = 0;
      final finalizedBody = <int>[];
      await for (final chunk in response.stream) {
        bytes += chunk.length;
        if (bytes > 65536) {
          inner.close();
          throw http.ClientException('QA ACK limit');
        }
        if (finalized != null) finalizedBody.addAll(chunk);
      }
      if (finalized != null) {
        var ready = false;
        try {
          final row = jsonDecode(utf8.decode(finalizedBody));
          ready =
              row is Map &&
              row['photo_id'] == target &&
              row['owner_id'] == owner &&
              row['state'] == 'ready' &&
              row['version'] == 3;
          if (!ready) {
            // Preflight null/uploading is the real response, not the finalize
            // ACK. Forward those exact metadata bytes and keep this fault armed.
            final originalBody = Uint8List.fromList(finalizedBody);
            if (generation == _generation && _current?.call() == true) {
              _mode = ProgressQaFault.finalizeAck;
            }
            return http.StreamedResponse(
              Stream.value(originalBody),
              response.statusCode,
              headers: response.headers,
              contentLength: originalBody.length,
              request: response.request,
              reasonPhrase: response.reasonPhrase,
              isRedirect: response.isRedirect,
              persistentConnection: response.persistentConnection,
            );
          }
        } finally {
          finalizedBody.fillRange(0, finalizedBody.length, 0);
        }
      }
      if (generation != _generation || _current?.call() != true) {
        throw http.ClientException('QA scope changed after ACK');
      }
      _inspectPhoto = target;
      _record('${action}_ack_dropped:$target');
      throw http.ClientException('QA actual ACK discarded');
    } finally {
      _ackInFlight = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<http.StreamedResponse> _uploadHeld(
    http.BaseRequest original,
    http.Client inner,
    int generation,
  ) async {
    final input = original.finalize();
    Stream<List<int>> body() async* {
      var prefix = false;
      await for (final chunk in input) {
        if (!prefix && chunk.isNotEmpty) {
          prefix = true;
          final count = chunk.length < 128 ? chunk.length : 128;
          final release = _release!;
          _record('upload_prefix_queued:$_targetPhoto');
          _held!.complete();
          yield chunk.sublist(0, count);
          await release.future.timeout(const Duration(seconds: 12));
          if (_abortHold ||
              generation != _generation ||
              _current?.call() != true) {
            throw http.ClientException('QA held writer cancelled');
          }
          yield chunk.sublist(count);
        } else {
          yield chunk;
        }
      }
    }

    final outbound = _HeldBodyRequest(original.method, original.url, body())
      ..headers.addAll(original.headers)
      ..contentLength = original.contentLength
      ..followRedirects = false
      ..maxRedirects = 0;
    try {
      _record('upload_send_entered:$_targetPhoto');
      final response = await inner.send(outbound);
      _record('held_upload_actual_http:${response.statusCode}');
      return response;
    } finally {
      _abortHold = true;
      if (_release?.isCompleted == false) _release!.complete();
    }
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    _abortHold = true;
    _mode = ProgressQaFault.none;
    if (_release?.isCompleted == false) _release!.complete();
    super.dispose();
  }
}

final class _HeldBodyRequest extends http.BaseRequest {
  _HeldBodyRequest(super.method, super.url, this.body);
  final Stream<List<int>> body;
  @override
  http.ByteStream finalize() {
    super.finalize();
    return http.ByteStream(body);
  }
}

final class _FaultHttp extends http.BaseClient {
  _FaultHttp(this.faults, this.inner);
  final ProgressCandidateFaults faults;
  final http.Client inner;
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      faults._send(request, inner);
  @override
  void close() => inner.close();
}
