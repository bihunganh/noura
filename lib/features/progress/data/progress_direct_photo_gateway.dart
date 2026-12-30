import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../application/progress_controller.dart';
import '../application/progress_photo_submission.dart';
import '../application/progress_photo_deletion.dart';
import '../application/progress_private_media_controller.dart';
import '../domain/progress.dart';
import '../application/progress_runtime_policy.dart';

/// User-session operations only. Implementations must freeze the session for
/// each request, reject redirects, bound bytes, and never retry uploads.
abstract interface class ProgressDirectPhotoIo {
  Future<Map<String, dynamic>?> rpc(
    ProgressSessionScope scope,
    String name,
    Map<String, dynamic> fields,
  );
  Future<void> upload(ProgressSessionScope scope, String path, Uint8List jpeg);
  Future<void> remove(ProgressSessionScope scope, String path);
  Future<Uint8List> download(ProgressSessionScope scope, String path);
  void dispose();
}

/// Metadata is client-attested, not proof that Storage decoded/re-encoded it.
/// Full decode and exact-JPEG preview happen in the Android picker boundary.
Map<String, dynamic> progressClientJpegDescriptor(Uint8List bytes) {
  void need(bool value) {
    if (!value) throw const ProgressPhotoSubmissionFailure();
  }

  need(bytes.length >= 4 && bytes.length <= 5242880);
  need(
    bytes[0] == 255 &&
        bytes[1] == 216 &&
        bytes[bytes.length - 2] == 255 &&
        bytes.last == 217,
  );
  var at = 2;
  int? width, height;
  while (at < bytes.length - 2) {
    need(bytes[at++] == 255);
    while (at < bytes.length && bytes[at] == 255) {
      at++;
    }
    need(at < bytes.length);
    final marker = bytes[at++];
    if (marker == 218) break;
    need(at + 2 <= bytes.length);
    final length = (bytes[at] << 8) | bytes[at + 1];
    need(length >= 2 && at + length <= bytes.length);
    // New native encoder strips EXIF/GPS/XMP/ICC/comments. No user MIME trust.
    need(marker != 254 && !(marker >= 225 && marker <= 239));
    if (marker == 192 || marker == 194) {
      need(width == null && length >= 8);
      height = (bytes[at + 3] << 8) | bytes[at + 4];
      width = (bytes[at + 5] << 8) | bytes[at + 6];
    }
    at += length;
  }
  need(
    width != null &&
        height != null &&
        width > 0 &&
        height > 0 &&
        width <= 2048 &&
        height <= 2048,
  );
  return {
    'p_bytes': bytes.length,
    'p_width': width,
    'p_height': height,
    'p_sha256': sha256.convert(bytes).toString(),
  };
}

/// Reuses existing durable upload/delete journals through their gateway ports.
/// No grants/signed URLs, host, worker, raw-image persistence, or auto retries.
final class ProgressDirectPhotoGateway
    implements
        ProgressPhotoUploadGateway,
        ProgressFirstUploadGateway,
        ProgressPhotoDeleteGateway,
        ProgressPrivateMediaGateway {
  ProgressDirectPhotoGateway({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.backend,
    required this.io,
    required this.currentScope,
  }) : _testOnly = false;
  ProgressDirectPhotoGateway.forTesting({
    required this.backend,
    required this.io,
    required this.currentScope,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _testOnly = true {
    final u = Uri.parse(backend);
    if (u.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(u.host) ||
        u.path.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        u.userInfo.isNotEmpty) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }
  @override
  final String backend;
  final ProgressDirectPhotoIo io;
  final ProgressSessionScope? Function() currentScope;
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  bool _disposed = false;
  @override
  bool get isEnabled =>
      !_disposed && (policy.allowsWritesTo(backend) || _testOnly);
  void _check(ProgressSessionScope s) {
    if (!isEnabled || !s.isCurrent() || !identical(s, currentScope())) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  void _intent(ProgressSessionScope s, ProgressPhotoIntent i) {
    _check(s);
    if (i.ownerId != s.ownerId || i.backend != backend) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  Future<Map<String, dynamic>?> _rpc(
    ProgressSessionScope s,
    String name,
    Map<String, dynamic> fields,
  ) async {
    _check(s);
    final value = await io.rpc(s, name, fields);
    _check(s);
    return value;
  }

  Map<String, dynamic>? _verified(
    Map<String, dynamic>? row,
    ProgressSessionScope s,
    String id,
  ) {
    if (row == null) return null;
    if (row['photo_id'] != id ||
        row['owner_id'] != s.ownerId ||
        row['proof_scope'] !=
            'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE') {
      throw const ProgressPhotoSubmissionFailure();
    }
    return row;
  }

  ProgressPhotoReservation? _reservation(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    Map<String, dynamic>? row,
  ) {
    if (!(policy.privatePhotosOnly || _testOnly) ||
        row == null ||
        row['state'] != 'reserved' ||
        row['version'] is! int ||
        row['version'] != 1 ||
        row['date'] != intent.date.value ||
        row['dispatched'] != false ||
        row['writer_settled'] != false ||
        row['object_present'] != false ||
        row['object_verified'] != false ||
        row['absence_verified'] != false ||
        !row.containsKey('delete_command') ||
        row['delete_command'] != null ||
        !row.containsKey('delete_base') ||
        row['delete_base'] != null) {
      return null;
    }
    final digest = row['content_sha256'], size = row['stored_bytes'];
    if (digest is! String ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(digest) ||
        size is! int ||
        size < 4 ||
        size > 5242880) {
      return null;
    }
    return ProgressPhotoReservation(scope, intent, digest, size);
  }

  @override
  Future<ProgressPhotoUploadResult> beginReserved(
    ProgressPhotoReservation reservation,
    Uint8List jpeg, {
    required Future<void> Function() verifyLocal,
    required bool Function() isCurrent,
  }) async {
    final s = reservation.scope, i = reservation.intent;
    _intent(s, i);
    if (!(policy.privatePhotosOnly || _testOnly) ||
        !isCurrent() ||
        !reservation.matches(jpeg)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    progressClientJpegDescriptor(jpeg);
    final row = _verified(
      await _rpc(s, 'sdk_photo_inspect', {'p_photo': i.photoId}),
      s,
      i.photoId,
    );
    final fresh = _reservation(s, i, row);
    if (!isCurrent() || fresh == null || !fresh.matches(jpeg)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    await verifyLocal();
    if (!isCurrent() || !fresh.matches(jpeg)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    // The database changes reserved/v1 to uploading/v2 exactly once. A lost
    // begin acknowledgement must never be interpreted as permission to send.
    final begin = await _rpc(s, 'sdk_photo_begin', {'p_photo': i.photoId});
    if (begin?['photo_id'] != i.photoId ||
        begin?['dispatch_allowed'] != true ||
        !isCurrent()) {
      throw const ProgressPhotoSubmissionFailure();
    }
    return _uploadAndInspect(s, i, jpeg);
  }

  ProgressPhotoUploadResult _uploadResult(
    ProgressSessionScope s,
    ProgressPhotoIntent i,
    Map<String, dynamic>? row,
  ) {
    row = _verified(row, s, i.photoId);
    if (row != null && row['date'] != i.date.value) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final base = row?['delete_base'];
    if (row?['state'] == 'deleted' &&
        row?['absence_verified'] == true &&
        row?['object_present'] == false &&
        (row?['dispatched'] == false || row?['writer_settled'] == true) &&
        base is int &&
        base >= 1 &&
        base <= 3 &&
        row?['version'] == base + 2) {
      return ProgressPhotoUploadResult(
        backend: backend,
        ownerId: s.ownerId,
        photoId: i.photoId,
        outcome: ProgressPhotoUploadOutcome.rejected,
        version: base + 2,
        cancelledByVerifiedDeletion: true,
      );
    }
    return ProgressPhotoUploadResult(
      backend: backend,
      ownerId: s.ownerId,
      photoId: i.photoId,
      reservation: _reservation(s, i, row),
      outcome:
          row?['state'] == 'ready' &&
              row?['version'] == 3 &&
              row?['object_verified'] == true
          ? ProgressPhotoUploadOutcome.applied
          : ProgressPhotoUploadOutcome.unresolved,
      version:
          row?['state'] == 'ready' &&
              row?['version'] == 3 &&
              row?['object_verified'] == true
          ? 3
          : null,
    );
  }

  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope s,
    ProgressPhotoIntent i,
    Uint8List jpeg,
  ) async {
    _intent(s, i);
    final descriptor = progressClientJpegDescriptor(jpeg);
    final reserved = await _rpc(s, 'sdk_photo_reserve', {
      'p_photo': i.photoId,
      'p_day': i.date.value,
      'p_timezone': i.timezone,
      'p_preference': i.preferenceVersion,
      'p_confirmed': true,
      ...descriptor,
    });
    if (reserved?['photo_id'] != i.photoId ||
        reserved?['owner_id'] != s.ownerId) {
      throw const ProgressPhotoSubmissionFailure();
    }
    final begin = await _rpc(s, 'sdk_photo_begin', {'p_photo': i.photoId});
    if (begin?['photo_id'] != i.photoId || begin?['dispatch_allowed'] != true) {
      return reconcile(s, i);
    }
    return _uploadAndInspect(s, i, jpeg);
  }

  Future<ProgressPhotoUploadResult> _uploadAndInspect(
    ProgressSessionScope s,
    ProgressPhotoIntent i,
    Uint8List jpeg,
  ) async {
    // Caller has already durably staged the stable ID before this first IO.
    // Unknown upload response is resolved from exact privileged catalog lookup.
    try {
      _check(s);
      await io.upload(s, '${s.ownerId}/${i.photoId}.jpg', jpeg);
      _check(s);
    } catch (_) {
      _check(s);
    }
    return reconcile(s, i);
  }

  @override
  Future<ProgressPhotoUploadResult> reconcile(
    ProgressSessionScope s,
    ProgressPhotoIntent i,
  ) async {
    _intent(s, i);
    final row = _verified(
      await _rpc(s, 'sdk_photo_inspect', {'p_photo': i.photoId}),
      s,
      i.photoId,
    );
    final result = _uploadResult(s, i, row);
    if (result.outcome == ProgressPhotoUploadOutcome.applied) {
      Uint8List? bytes;
      try {
        bytes = await io.download(s, '${s.ownerId}/${i.photoId}.jpg');
        _check(s);
        _checkBytes(bytes, row!);
      } finally {
        bytes?.fillRange(0, bytes.length, 0);
      }
    }
    return result;
  }

  void _checkBytes(Uint8List bytes, Map<String, dynamic> meta) {
    final descriptor = progressClientJpegDescriptor(bytes);
    if (descriptor['p_sha256'] != meta['content_sha256'] ||
        bytes.length != meta['stored_bytes']) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  void _deleteIntent(ProgressSessionScope s, ProgressPhotoDeleteIntent i) {
    _check(s);
    if (i.ownerId != s.ownerId || i.backend != backend) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  ProgressPhotoDeleteResult _deleteResult(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
    Map<String, dynamic>? row,
  ) {
    row = _verified(row, s, i.photoId);
    if (row == null) {
      return ProgressPhotoDeleteResult(
        intent: i,
        outcome: ProgressPhotoDeleteOutcome.unresolved,
        absenceVerified: false,
      );
    }
    if (row['delete_command'] != i.commandId ||
        row['delete_base'] != i.expectedVersion) {
      throw const ProgressPhotoDeleteFailure();
    }
    final deleted =
        row['state'] == 'deleted' &&
        row['absence_verified'] == true &&
        row['object_present'] == false &&
        (row['dispatched'] == false || row['writer_settled'] == true);
    if (!deleted &&
        (row['state'] != 'delete_pending' ||
            row['absence_verified'] != false)) {
      throw const ProgressPhotoDeleteFailure();
    }
    return ProgressPhotoDeleteResult(
      intent: i,
      outcome: deleted
          ? ProgressPhotoDeleteOutcome.deleted
          : ProgressPhotoDeleteOutcome.pending,
      absenceVerified: deleted,
      version: row['version'] as int,
    );
  }

  Future<ProgressPhotoDeleteResult> _removeKnown(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
    Map<String, dynamic>? row,
  ) async {
    final checked = _deleteResult(s, i, row);
    if (checked.outcome == ProgressPhotoDeleteOutcome.pending &&
        row?['object_present'] == true &&
        row?['writer_settled'] == true) {
      // Explicit confirmed recovery may remove again ONLY after positive exact
      // catalog evidence; never infer success from empty SDK remove/HTTP404.
      try {
        _check(s);
        await io.remove(s, '${s.ownerId}/${i.photoId}.jpg');
        _check(s);
      } catch (_) {
        _check(s);
      }
      return _deleteResult(
        s,
        i,
        await _rpc(s, 'sdk_photo_inspect', {'p_photo': i.photoId}),
      );
    }
    return checked;
  }

  @override
  Future<ProgressPhotoDeleteResult> request(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
  ) async {
    _deleteIntent(s, i);
    return _removeKnown(
      s,
      i,
      await _rpc(s, 'sdk_photo_delete', {
        'p_photo': i.photoId,
        'p_expected': i.expectedVersion,
        'p_command': i.commandId,
        'p_confirmed': true,
      }),
    );
  }

  @override
  Future<ProgressPhotoDeleteResult> lookup(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
  ) async {
    _deleteIntent(s, i);
    return _removeKnown(
      s,
      i,
      await _rpc(s, 'sdk_photo_inspect', {'p_photo': i.photoId}),
    );
  }

  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope s,
    ProgressPhoto photo,
  ) async {
    _check(s);
    if (photo.ownerId != s.ownerId || photo.state != ProgressPhotoState.ready) {
      throw const ProgressMediaFailure();
    }
    Uint8List? bytes;
    try {
      final meta = _verified(
        await _rpc(s, 'sdk_photo_inspect', {'p_photo': photo.id}),
        s,
        photo.id,
      );
      if (meta?['state'] != 'ready' ||
          meta?['version'] != photo.version ||
          meta?['object_verified'] != true) {
        throw const ProgressMediaFailure();
      }
      bytes = await io.download(s, '${s.ownerId}/${photo.id}.jpg');
      _check(s);
      _checkBytes(bytes, meta!);
      // Local RAM display window ONLY; not a signed URL or server grant TTL.
      return ProgressMediaPayload(
        ownerId: s.ownerId,
        photoId: photo.id,
        version: photo.version,
        jpegBytes: bytes,
        validFor: const Duration(seconds: 60),
      );
    } finally {
      bytes?.fillRange(0, bytes.length, 0);
    }
  }

  void dispose() {
    _disposed = true;
    io.dispose();
  }
}
