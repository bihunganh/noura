import 'progress_controller.dart';
import 'progress_protocol.dart';

abstract interface class ProgressMutationGateway {
  String get backend;
  Future<ProgressReply> preview(
    ProgressSessionScope scope,
    ProgressCommand command,
  );

  /// Synchronous scope/proof/expiry/gate check BEFORE occupying durable slot.
  void validatePreview(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  );
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  );
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope scope,
    ProgressCommand command,
  );
}

/// App-private personal data; NOT encrypted by this codec. Never contains JWT,
/// password, refresh token, SDK session or preview confirmation secret.
final class ProgressPendingCommand {
  ProgressPendingCommand({
    required this.backend,
    required this.ownerId,
    required this.command,
    required Map<String, dynamic> expectedTarget,
  }) : expectedTarget = decodeProgressTarget(expectedTarget, ownerId, command) {
    final u = Uri.tryParse(backend);
    if (u == null ||
        u.host.isEmpty ||
        u.userInfo.isNotEmpty ||
        u.hasQuery ||
        u.hasFragment ||
        u.path.isNotEmpty ||
        !(u.scheme == 'https' ||
            (u.scheme == 'http' && {'127.0.0.1', '::1'}.contains(u.host)))) {
      progressWireInvalid();
    }
    progressWireUuid(ownerId);
  }
  final String backend, ownerId;
  final ProgressCommand command;
  final Map<String, dynamic> expectedTarget;
  @override
  String toString() => 'ProgressPendingCommand(redacted)';
}

abstract interface class ProgressPendingStore {
  bool get isDurable;
  Future<ProgressPendingCommand?> load(String backend, String ownerId);
  Future<void> stage(
    ProgressPendingCommand pending, {
    required bool Function() isCurrent,
  });
  Future<void> retireApplied(
    ProgressPendingCommand pending,
    Map<String, dynamic> saved, {
    required bool Function() isCurrent,
  });
}

final class ProgressPendingFailure implements Exception {
  const ProgressPendingFailure();
  @override
  String toString() =>
      'Giữ nguyên yêu cầu tiến trình để đối chiếu; chưa thể hoàn tất.';
}

/// Opaque renewed confirmation of an original durable command, never a new key.
final class ProgressPendingRenewal {
  ProgressPendingRenewal._(
    this._issuer,
    this._scope,
    this._pending,
    this._preview,
  ) : _target = progressCanonicalJson(_pending.expectedTarget);
  final ProgressPendingCoordinator _issuer;
  final ProgressSessionScope _scope;
  final ProgressPendingCommand _pending;
  final ProgressServerPreview _preview;
  final String _target;
  bool _used = false;
  String get operation => _pending.command.operation;
  Map<String, dynamic> get target => Map.unmodifiable(_pending.expectedTarget);
  List<String> get warnings => _preview.warnings;
  @override
  String toString() => 'ProgressPendingRenewal(redacted)';
}

final class ProgressPendingRenewalCheck {
  ProgressPendingRenewalCheck._(this.hasPending, this.result, this.renewal);
  final bool hasPending;
  final ProgressMutationResult? result;
  final ProgressPendingRenewal? renewal;
}

/// Explicit confirm -> durable stage -> one dispatch. Reconcile stays read-only.
/// A separate user-triggered renewal requires fresh lookup/preview and a second
/// explicit confirmation. There is no automatic resend or unknown-row purge.
final class ProgressPendingCoordinator {
  ProgressPendingCoordinator({required this.gateway, required this.store});
  final ProgressMutationGateway gateway;
  final ProgressPendingStore store;
  final _busy = <String>{};
  void _check(ProgressSessionScope s) {
    if (!s.isCurrent() || !store.isDurable) {
      throw const ProgressPendingFailure();
    }
  }

  Future<ProgressMutationResult?> reconcile(ProgressSessionScope scope) async {
    final busy = '${gateway.backend}/${scope.ownerId}';
    if (!_busy.add(busy)) throw const ProgressPendingFailure();
    try {
      _check(scope);
      final pending = await store.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (pending == null) return null;
      final result = await gateway.lookup(scope, pending.command);
      _check(scope);
      await _finish(scope, pending, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPendingFailure();
    } finally {
      _busy.remove(busy);
    }
  }

  bool _same(ProgressPendingCommand a, ProgressPendingCommand b) =>
      a.backend == b.backend &&
      a.ownerId == b.ownerId &&
      a.command.key == b.command.key &&
      a.command.canonicalEnvelope == b.command.canonicalEnvelope &&
      progressCanonicalJson(a.expectedTarget) ==
          progressCanonicalJson(b.expectedTarget);

  /// User-triggered read/preview only. notFound does NOT prove no earlier write;
  /// idempotency key, CAS and the original target remain mandatory at confirm.
  Future<ProgressPendingRenewalCheck> prepareRenewal(
    ProgressSessionScope scope,
  ) async {
    final busy = '${gateway.backend}/${scope.ownerId}';
    if (!_busy.add(busy)) throw const ProgressPendingFailure();
    try {
      _check(scope);
      final row = await store.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (row == null) return ProgressPendingRenewalCheck._(false, null, null);
      if (row.backend != gateway.backend || row.ownerId != scope.ownerId) {
        throw const ProgressPendingFailure();
      }
      final result = await gateway.lookup(scope, row.command);
      _check(scope);
      if (result.outcome != ProgressOutcome.notFound) {
        await _finish(scope, row, result);
        _check(scope);
        return ProgressPendingRenewalCheck._(true, result, null);
      }
      final reply = await gateway.preview(scope, row.command);
      _check(scope);
      if (reply is ProgressMutationResult) {
        await _finish(scope, row, reply);
        _check(scope);
        return ProgressPendingRenewalCheck._(true, reply, null);
      }
      final preview = reply as ProgressServerPreview;
      final stillPending = await store.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (stillPending == null ||
          !_same(row, stillPending) ||
          preview.ownerId != scope.ownerId ||
          preview.command.key != row.command.key ||
          preview.command.canonicalEnvelope != row.command.canonicalEnvelope ||
          progressCanonicalJson(preview.target) !=
              progressCanonicalJson(row.expectedTarget)) {
        throw const ProgressPendingFailure();
      }
      gateway.validatePreview(scope, row.command, preview);
      return ProgressPendingRenewalCheck._(
        true,
        null,
        ProgressPendingRenewal._(this, scope, row, preview),
      );
    } catch (_) {
      throw const ProgressPendingFailure();
    } finally {
      _busy.remove(busy);
    }
  }

  /// Exactly one dispatch per new explicit confirmation. The original row must
  /// still be durable; do not stage, replace, rekey or retire on a non-applied ACK.
  Future<ProgressMutationResult> confirmRenewal(
    ProgressSessionScope scope,
    ProgressPendingRenewal renewal, {
    required bool userConfirmed,
    required List<String> acknowledgedWarnings,
  }) async {
    final busy = '${gateway.backend}/${scope.ownerId}';
    if (!_busy.add(busy)) throw const ProgressPendingFailure();
    try {
      _check(scope);
      if (!identical(renewal._issuer, this) ||
          !identical(renewal._scope, scope) ||
          renewal._used) {
        throw const ProgressPendingFailure();
      }
      renewal._used = true;
      if (!userConfirmed ||
          progressCanonicalJson(acknowledgedWarnings) !=
              progressCanonicalJson(renewal.warnings)) {
        throw const ProgressPendingFailure();
      }
      final row = await store.load(gateway.backend, scope.ownerId);
      _check(scope);
      if (row == null ||
          !_same(row, renewal._pending) ||
          progressCanonicalJson(row.expectedTarget) != renewal._target) {
        throw const ProgressPendingFailure();
      }
      gateway.validatePreview(scope, row.command, renewal._preview);
      final result = await gateway.execute(
        scope,
        row.command,
        renewal._preview,
      );
      _check(scope);
      await _finish(scope, row, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPendingFailure();
    } finally {
      _busy.remove(busy);
    }
  }

  Future<ProgressMutationResult> submitConfirmed(
    ProgressSessionScope scope,
    ProgressServerPreview preview, {
    required bool userConfirmed,
    required List<String> acknowledgedWarnings,
  }) async {
    final busy = '${gateway.backend}/${scope.ownerId}';
    if (!_busy.add(busy)) throw const ProgressPendingFailure();
    try {
      _check(scope);
      if (!userConfirmed ||
          preview.ownerId != scope.ownerId ||
          progressCanonicalJson(acknowledgedWarnings) !=
              progressCanonicalJson(preview.warnings)) {
        throw const ProgressPendingFailure();
      }
      final pending = ProgressPendingCommand(
        // Validation below is repeated by execute after the durable stage.
        backend: gateway.backend,
        ownerId: scope.ownerId,
        command: preview.command,
        expectedTarget: preview.target,
      );
      gateway.validatePreview(scope, preview.command, preview);
      await store.stage(pending, isCurrent: scope.isCurrent);
      _check(scope);
      final result = await gateway.execute(scope, preview.command, preview);
      _check(scope);
      await _finish(scope, pending, result);
      _check(scope);
      return result;
    } catch (_) {
      throw const ProgressPendingFailure();
    } finally {
      _busy.remove(busy);
    }
  }

  Future<void> _finish(
    ProgressSessionScope scope,
    ProgressPendingCommand pending,
    ProgressMutationResult result,
  ) async {
    if (result.outcome != ProgressOutcome.applied) return;
    final saved = decodeProgressTarget(
      result.saved,
      scope.ownerId,
      pending.command,
    );
    if (progressCanonicalJson(saved) !=
        progressCanonicalJson(pending.expectedTarget)) {
      throw const ProgressPendingFailure();
    }
    _check(scope);
    await store.retireApplied(pending, saved, isCurrent: scope.isCurrent);
  }
}
