import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_protocol.dart';
import 'progress_runtime_policy.dart';

const progressPhotoDeleteProtocol = 'noura-progress-photo-delete-v1';

final class ProgressPhotoDeleteFailure implements Exception {
  const ProgressPhotoDeleteFailure();
  @override
  String toString() => 'Giữ yêu cầu xóa ảnh để đối soát; chưa xác nhận đã xóa.';
}

void progressPhotoDeleteOrigin(String backend, {bool loopbackOnly = false}) {
  final uri = Uri.tryParse(backend);
  if (uri == null ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.path.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      (loopbackOnly
          ? uri.scheme != 'http' || !{'127.0.0.1', '::1'}.contains(uri.host)
          : uri.scheme != 'https' &&
                !(uri.scheme == 'http' &&
                    {'127.0.0.1', '::1'}.contains(uri.host)))) {
    throw const ProgressPhotoDeleteFailure();
  }
}

/// Durable metadata only. No bytes, URL, object path, capability or session.
final class ProgressPhotoDeleteIntent {
  ProgressPhotoDeleteIntent({
    required this.backend,
    required this.ownerId,
    required this.photoId,
    required this.expectedVersion,
    required this.commandId,
  }) {
    progressPhotoDeleteOrigin(backend);
    progressWireUuid(ownerId);
    progressWireUuid(photoId);
    progressWireUuid(commandId);
    progressWireVersion(expectedVersion);
    if (expectedVersion > 2147483645) throw const ProgressPhotoDeleteFailure();
  }
  final String backend, ownerId, photoId, commandId;
  final int expectedVersion;
  bool sameAs(ProgressPhotoDeleteIntent o) =>
      backend == o.backend &&
      ownerId == o.ownerId &&
      photoId == o.photoId &&
      expectedVersion == o.expectedVersion &&
      commandId == o.commandId;
  @override
  String toString() => 'ProgressPhotoDeleteIntent(redacted)';
}

enum ProgressPhotoDeleteOutcome { unresolved, pending, deleted }

final class ProgressPhotoDeleteResult {
  ProgressPhotoDeleteResult({
    required this.intent,
    required this.outcome,
    required this.absenceVerified,
    this.version,
  }) {
    if (outcome == ProgressPhotoDeleteOutcome.deleted
        ? !absenceVerified || version != intent.expectedVersion + 2
        : absenceVerified ||
              (outcome == ProgressPhotoDeleteOutcome.pending
                  ? version != intent.expectedVersion + 1
                  : version != null)) {
      throw const ProgressPhotoDeleteFailure();
    }
  }
  final ProgressPhotoDeleteIntent intent;
  final ProgressPhotoDeleteOutcome outcome;
  final bool absenceVerified;
  final int? version;
  bool completes(ProgressPhotoDeleteIntent target) =>
      intent.sameAs(target) &&
      outcome == ProgressPhotoDeleteOutcome.deleted &&
      absenceVerified &&
      version == target.expectedVersion + 2;
  @override
  String toString() => 'ProgressPhotoDeleteResult(redacted)';
}

abstract interface class ProgressPhotoDeleteJournal {
  bool get isDurable;
  Future<ProgressPhotoDeleteIntent?> load(String backend, String ownerId);
  Future<void> stageOnce(
    ProgressPhotoDeleteIntent intent, {
    required bool Function() isCurrent,
  });
  Future<void> retireVerified(
    ProgressPhotoDeleteIntent intent,
    ProgressPhotoDeleteResult result, {
    required bool Function() isCurrent,
  });
}

abstract interface class ProgressPhotoDeleteGateway {
  String get backend;
  bool get isEnabled;
  Future<ProgressPhotoDeleteResult> request(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
  );

  /// Read/status only: never recreates a missing request or dispatches Storage.
  Future<ProgressPhotoDeleteResult> lookup(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
  );
}

/// Stage BEFORE one dispatch. Any unknown/pending outcome survives restart.
/// Closed gate precedes journal, ID generation, credentials and transport.
final class ProgressPhotoDeletion {
  ProgressPhotoDeletion({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.gateway,
    required this.journal,
    required this.currentScope,
    required this.newCommandId,
  }) : _testOnly = false;
  ProgressPhotoDeletion.forTesting({
    required this.gateway,
    required this.journal,
    required this.currentScope,
    required this.newCommandId,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _testOnly = true {
    progressPhotoDeleteOrigin(gateway.backend, loopbackOnly: true);
  }
  final ProgressPhotoDeleteGateway gateway;
  final ProgressPhotoDeleteJournal journal;
  final ProgressSessionScope? Function() currentScope;
  final String Function() newCommandId;
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  final _busy = <String, ProgressSessionScope>{};
  bool _disposed = false;
  bool get isEnabled =>
      !_disposed &&
      (policy.allowsWritesTo(gateway.backend) || _testOnly) &&
      gateway.isEnabled;
  void _check(ProgressSessionScope scope) {
    if (!isEnabled ||
        !scope.isCurrent() ||
        !identical(scope, currentScope()) ||
        !journal.isDurable) {
      throw const ProgressPhotoDeleteFailure();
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

  void _enter(String key, ProgressSessionScope scope) {
    final old = _busy[key];
    if (old != null && _current(old)) throw const ProgressPhotoDeleteFailure();
    _busy[key] = scope;
  }

  /// Explicit local metadata inspection before exposing images/actions after
  /// mount/rebind. No HTTP, new key, claim, retry or pending retirement.
  Future<ProgressPhotoDeleteIntent?> pendingIntent(
    ProgressSessionScope scope,
  ) async {
    try {
      _check(scope);
      final intent = await journal.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (intent != null &&
          (intent.backend != gateway.backend ||
              intent.ownerId != scope.ownerId)) {
        throw const ProgressPhotoDeleteFailure();
      }
      return intent;
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    }
  }

  Future<ProgressPhotoDeleteResult> submitConfirmed(
    ProgressSessionScope scope, {
    required bool userConfirmed,
    required ProgressPhoto photo,
  }) async {
    final key = '${gateway.backend}/${scope.ownerId}';
    var entered = false;
    try {
      _check(scope);
      if (!userConfirmed ||
          photo.ownerId != scope.ownerId ||
          {
            ProgressPhotoState.deletePending,
            ProgressPhotoState.deleted,
          }.contains(photo.state)) {
        throw const ProgressPhotoDeleteFailure();
      }
      progressWireUuid(photo.id);
      progressWireVersion(photo.version);
      if (photo.version > 2147483645) throw const ProgressPhotoDeleteFailure();
      _enter(key, scope);
      entered = true;
      final old = await journal.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (old != null) throw const ProgressPhotoDeleteFailure();
      final intent = ProgressPhotoDeleteIntent(
        backend: gateway.backend,
        ownerId: scope.ownerId,
        photoId: photo.id,
        expectedVersion: photo.version,
        commandId: newCommandId(),
      );
      await journal.stageOnce(intent, isCurrent: () => _current(scope));
      _check(scope);
      final result = await gateway.request(scope, intent);
      _check(scope);
      await _finish(scope, intent, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    } finally {
      if (entered && identical(_busy[key], scope)) _busy.remove(key);
    }
  }

  Future<ProgressPhotoDeleteResult?> reconcile(
    ProgressSessionScope scope, {
    required bool userConfirmed,
  }) async {
    final key = '${gateway.backend}/${scope.ownerId}';
    var entered = false;
    try {
      _check(scope);
      if (!userConfirmed) throw const ProgressPhotoDeleteFailure();
      _enter(key, scope);
      entered = true;
      final intent = await journal.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (intent == null) return null;
      if (intent.backend != gateway.backend ||
          intent.ownerId != scope.ownerId) {
        throw const ProgressPhotoDeleteFailure();
      }
      final result = await gateway.lookup(scope, intent);
      _check(scope);
      await _finish(scope, intent, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPhotoDeleteFailure();
    } finally {
      if (entered && identical(_busy[key], scope)) _busy.remove(key);
    }
  }

  Future<void> _finish(
    ProgressSessionScope scope,
    ProgressPhotoDeleteIntent intent,
    ProgressPhotoDeleteResult result,
  ) async {
    if (!result.intent.sameAs(intent)) throw const ProgressPhotoDeleteFailure();
    if (!result.completes(intent)) return;
    _check(scope);
    await journal.retireVerified(
      intent,
      result,
      isCurrent: () => _current(scope),
    );
  }

  void dispose() => _disposed = true;
}
