import 'dart:typed_data';

import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_protocol.dart';
import 'progress_runtime_policy.dart';

const progressPhotoUploadProtocol = 'noura-progress-photo-upload-v1';

final class ProgressPhotoSubmissionFailure implements Exception {
  const ProgressPhotoSubmissionFailure();
  @override
  String toString() => 'Giữ yêu cầu ảnh để đối soát; chưa thể xác nhận đã lưu.';
}

/// Minimal app-private journal metadata. No original/normalized bytes, filename,
/// path, image hash, bearer, session, capability or server key is persisted.
final class ProgressPhotoIntent {
  ProgressPhotoIntent({
    required this.backend,
    required this.ownerId,
    required this.photoId,
    required this.date,
    required this.timezone,
    required this.preferenceVersion,
  }) {
    final uri = Uri.tryParse(backend);
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path.isNotEmpty ||
        !(uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                {'127.0.0.1', '::1'}.contains(uri.host)))) {
      throw const ProgressPhotoSubmissionFailure();
    }
    progressWireUuid(ownerId);
    progressWireUuid(photoId);
    progressTimezoneShape(timezone);
    if (timezone.length > 128) throw const ProgressPhotoSubmissionFailure();
    progressWireVersion(preferenceVersion);
  }
  final String backend, ownerId, photoId, timezone;
  final ProgressDate date;
  final int preferenceVersion;
  bool sameAs(ProgressPhotoIntent other) =>
      backend == other.backend &&
      ownerId == other.ownerId &&
      photoId == other.photoId &&
      date == other.date &&
      timezone == other.timezone &&
      preferenceVersion == other.preferenceVersion;
  @override
  String toString() => 'ProgressPhotoIntent(redacted)';
}

enum ProgressPhotoUploadOutcome { applied, unresolved, rejected }

final class ProgressPhotoUploadResult {
  ProgressPhotoUploadResult({
    required this.backend,
    required this.ownerId,
    required this.photoId,
    required this.outcome,
    this.version,
    this.cancelledByVerifiedDeletion = false,
  }) {
    progressWireUuid(ownerId);
    progressWireUuid(photoId);
    // Fresh photo: reserved v1 -> processing v2 -> ready v3. This SDK never
    // overwrites/reuses a photo or accepts a later tombstone as save success.
    if (cancelledByVerifiedDeletion
        ? outcome != ProgressPhotoUploadOutcome.rejected ||
              version == null ||
              version! < 3 ||
              version! > 5
        : (outcome == ProgressPhotoUploadOutcome.applied
              ? version != 3
              : version != null)) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }
  final String backend, ownerId, photoId;
  final ProgressPhotoUploadOutcome outcome;
  final int? version;
  final bool cancelledByVerifiedDeletion;
  bool appliesTo(ProgressPhotoIntent intent) =>
      outcome == ProgressPhotoUploadOutcome.applied &&
      version == 3 &&
      backend == intent.backend &&
      ownerId == intent.ownerId &&
      photoId == intent.photoId;
  bool retires(ProgressPhotoIntent intent) =>
      appliesTo(intent) ||
      (outcome == ProgressPhotoUploadOutcome.rejected &&
          cancelledByVerifiedDeletion &&
          backend == intent.backend &&
          ownerId == intent.ownerId &&
          photoId == intent.photoId);
  @override
  String toString() => 'ProgressPhotoUploadResult(redacted)';
}

abstract interface class ProgressPhotoJournal {
  bool get isDurable;
  Future<ProgressPhotoIntent?> load(String backend, String ownerId);

  /// Atomic, exclusive NEW admission. Even identical existing rows never
  /// re-grant dispatch. A crash after commit but before HTTP remains pending.
  Future<void> stageOnce(
    ProgressPhotoIntent intent, {
    required bool Function() isCurrent,
  });
  Future<void> retireApplied(
    ProgressPhotoIntent intent,
    ProgressPhotoUploadResult result, {
    required bool Function() isCurrent,
  });
}

abstract interface class ProgressPhotoUploadGateway {
  String get backend;
  bool get isEnabled;
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    Uint8List original,
  );
  Future<ProgressPhotoUploadResult> reconcile(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
  );
}

/// Not mounted in app providers. Both the existing write gate AND gateway gate
/// close before journal, ID generation, credential capture, or HTTP.
final class ProgressPhotoSubmission {
  ProgressPhotoSubmission({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.gateway,
    required this.journal,
    required this.currentScope,
    required this.newPhotoId,
  }) : _loopbackOnly = false;

  ProgressPhotoSubmission.forTesting({
    required this.gateway,
    required this.journal,
    required this.currentScope,
    required this.newPhotoId,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _loopbackOnly = true {
    final uri = Uri.tryParse(gateway.backend);
    if (uri?.scheme != 'http' || !{'127.0.0.1', '::1'}.contains(uri?.host)) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }
  final ProgressPhotoUploadGateway gateway;
  final ProgressPhotoJournal journal;
  final ProgressSessionScope? Function() currentScope;
  final String Function() newPhotoId;
  final ProgressRuntimePolicy policy;
  final bool _loopbackOnly;
  final _busy = <String, ProgressSessionScope>{};
  bool _disposed = false;
  bool get isEnabled =>
      !_disposed &&
      (policy.allowsWritesTo(gateway.backend) || _loopbackOnly) &&
      gateway.isEnabled;
  void _check(ProgressSessionScope scope) {
    if (!isEnabled ||
        !scope.isCurrent() ||
        !identical(scope, currentScope()) ||
        !journal.isDurable) {
      throw const ProgressPhotoSubmissionFailure();
    }
  }

  void _enter(String key, ProgressSessionScope scope) {
    final active = _busy[key];
    if (active != null && _current(active)) {
      throw const ProgressPhotoSubmissionFailure();
    }
    _busy[key] = scope;
  }

  Future<ProgressPhotoUploadResult> submitConfirmed(
    ProgressSessionScope scope, {
    required bool userConfirmed,
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) async {
    final key = '${gateway.backend}/${scope.ownerId}';
    Uint8List? owned;
    var entered = false;
    try {
      _check(scope);
      if (!userConfirmed || original.isEmpty || original.length > 10485760) {
        throw const ProgressPhotoSubmissionFailure();
      }
      _enter(key, scope);
      entered = true;
      owned = Uint8List.fromList(original);
      final previous = await journal.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (previous != null) throw const ProgressPhotoSubmissionFailure();
      final intent = ProgressPhotoIntent(
        backend: gateway.backend,
        ownerId: scope.ownerId,
        photoId: newPhotoId(),
        date: date,
        timezone: timezone,
        preferenceVersion: preferenceVersion,
      );
      await journal.stageOnce(intent, isCurrent: () => _current(scope));
      _check(scope);
      final result = await gateway.submit(scope, intent, owned);
      _check(scope);
      await _finish(scope, intent, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      owned?.fillRange(0, owned.length, 0);
      if (entered && identical(_busy[key], scope)) _busy.remove(key);
    }
  }

  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope, {
    required bool userConfirmed,
  }) async {
    final key = '${gateway.backend}/${scope.ownerId}';
    var entered = false;
    try {
      _check(scope);
      if (!userConfirmed) {
        throw const ProgressPhotoSubmissionFailure();
      }
      _enter(key, scope);
      entered = true;
      final intent = await journal.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (intent == null) return null;
      if (intent.backend != gateway.backend ||
          intent.ownerId != scope.ownerId) {
        throw const ProgressPhotoSubmissionFailure();
      }
      final result = await gateway.reconcile(scope, intent);
      _check(scope);
      await _finish(scope, intent, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPhotoSubmissionFailure();
    } finally {
      if (entered && identical(_busy[key], scope)) _busy.remove(key);
    }
  }

  bool _current(ProgressSessionScope scope) {
    try {
      _check(scope);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _finish(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    ProgressPhotoUploadResult result,
  ) async {
    if (result.backend != intent.backend ||
        result.ownerId != intent.ownerId ||
        result.photoId != intent.photoId) {
      throw const ProgressPhotoSubmissionFailure();
    }
    if (!result.retires(intent)) return;
    _check(scope);
    await journal.retireApplied(
      intent,
      result,
      isCurrent: () => _current(scope),
    );
  }

  /// Does not close caller-owned gateway/journal or delete an unresolved intent.
  void dispose() => _disposed = true;
}
