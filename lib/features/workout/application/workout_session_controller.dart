import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../domain/workout.dart';
import 'workout_session_draft.dart';
import 'workout_set_input.dart';
import 'workout_server_preview.dart';

/// Host must supply an authenticated session binding, never a UI-selected owner.
/// The real gateway must pin that session for the entire request (including retry).
final class WorkoutIdentity {
  const WorkoutIdentity(this.ownerId, this.sessionKey);
  final String ownerId;
  final String sessionKey;
}

enum WorkoutSessionPhase {
  locked,
  unavailable,
  restoring,
  ready,
  loading,
  preview,
  reviewing,
  legacyPending,
  invalid,
  saving,
  queueFailed,
  ambiguous,
  cleanupFailed,
  failed,
  conflict,
  saved,
}

final class WorkoutSavedSession {
  const WorkoutSavedSession({
    required this.ownerId,
    required this.draft,
    required this.version,
    required this.status,
  });
  final String ownerId;
  final WorkoutSessionDraft draft;
  final int version;
  final WorkoutStatus status;
}

/// Immutable command excludes owner/audit. Same command survives ambiguous retries.
final class WorkoutSaveCommand {
  WorkoutSaveCommand._({
    required this.key,
    required this.draft,
    required this.expectedVersion,
    required this.status,
    required this.contractVersion,
  }) : payloadJson = jsonEncode(draft.toJson());

  /// Used by a future durable adapter after decoding its own versioned schema.
  /// Replay retains the original date/payload; never moves a historical command.
  factory WorkoutSaveCommand.restore({
    required String key,
    required WorkoutSessionDraft draft,
    required int expectedVersion,
    required WorkoutStatus status,
    required String contractVersion,
  }) {
    if (key.isEmpty ||
        key != key.trim() ||
        key.length > 160 ||
        expectedVersion < 0 ||
        !{
          workoutContractVersion,
          workoutServerContractVersion,
        }.contains(contractVersion) ||
        (contractVersion == workoutContractVersion &&
            draft.exercises.any((e) => e.catalogVersion != null)) ||
        (contractVersion == workoutServerContractVersion &&
            draft.exercises.any((e) => e.catalogVersion == null)) ||
        draft
            .validate(
              completing: status == WorkoutStatus.completed,
              today: draft.date,
              retainedDate: draft.date,
              ownerId: 'restore-validation',
            )
            .errors
            .isNotEmpty) {
      throw const FormatException('Invalid pending workout command');
    }
    return WorkoutSaveCommand._(
      key: key,
      draft: draft,
      expectedVersion: expectedVersion,
      status: status,
      contractVersion: contractVersion,
    );
  }
  final String key;
  final WorkoutSessionDraft draft;
  final int expectedVersion;
  final WorkoutStatus status;
  final String payloadJson;
  final String contractVersion;

  /// Complete idempotency comparison; draft JSON alone omits target/version.
  String get canonicalJson => jsonEncode({
    'contract_version': contractVersion,
    'expected_version': expectedVersion,
    'target_status': status.name,
    'draft': jsonDecode(payloadJson),
  });
}

final class WorkoutPendingCommand {
  const WorkoutPendingCommand(this.ownerId, this.command, {this.confirmation});
  final String ownerId;
  final WorkoutSaveCommand command;
  final WorkoutServerConfirmation? confirmation;
}

final class WorkoutSaveResult {
  const WorkoutSaveResult({
    required this.commandKey,
    required this.saved,
    required this.replayed,
  });
  final String commandKey;
  final WorkoutSavedSession saved;
  final bool replayed;
}

/// Only an explicitly known rejection is safe to treat as not applied.
/// Network errors, malformed receipts and timeouts remain ambiguous.
final class WorkoutSaveRejected implements Exception {
  const WorkoutSaveRejected({this.stale = false});
  final bool stale;
}

abstract interface class WorkoutSessionGateway {
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String sessionId);
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  );
}

/// Production capability. Legacy save() must reject if called by real adapters.
/// Preview itself must not mutate workout/session/set data.
abstract interface class WorkoutConfirmedSessionGateway
    implements WorkoutSessionGateway {
  Future<WorkoutRemotePreview> preview(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  );
  Future<WorkoutSaveResult> saveConfirmed(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
    WorkoutServerConfirmation confirmation,
  );
}

/// Read-only reconciliation capability. Null never permits resend or deletion.
abstract interface class WorkoutReceiptGateway {
  Future<WorkoutSaveResult?> lookupAppliedReceipt(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  );
}

abstract interface class WorkoutCommandStore {
  bool get isDurable;
  Future<WorkoutPendingCommand?> load(String ownerId);

  /// Atomic: same owner/key/payload is idempotent; a different existing pending
  /// command must reject, never overwrite. Coordinate across controller instances.
  Future<void> save(WorkoutPendingCommand pending);

  /// Compare and clear only this owner/key. Already absent is successful.
  Future<void> clear(String ownerId, String commandKey);
}

/// Opaque local capability. Only the controller that issued it can submit it.
/// This is not a server signature or authorization token.
final class WorkoutSessionPreview {
  WorkoutSessionPreview._(
    this.command,
    this.validation, {
    this.confirmation,
    List<WorkoutIssue> serverWarnings = const [],
  }) : serverWarnings = List.unmodifiable(serverWarnings);
  final WorkoutSaveCommand command;
  final WorkoutDraftValidation validation;
  final WorkoutServerConfirmation? confirmation;
  final List<WorkoutIssue> serverWarnings;
  List<WorkoutIssue> get warnings =>
      confirmation == null ? validation.warnings : serverWarnings;
}

final class WorkoutSessionState {
  const WorkoutSessionState({
    required this.phase,
    this.draft,
    this.persisted,
    this.preview,
    this.validation,
    this.pending,
    this.result,
    this.message,
  });
  final WorkoutSessionPhase phase;
  final WorkoutSessionDraft? draft;
  final WorkoutSavedSession? persisted;
  final WorkoutSessionPreview? preview;
  final WorkoutDraftValidation? validation;
  final WorkoutPendingCommand? pending;
  final WorkoutSaveResult? result;
  final String? message;
  bool get hasUnsavedChanges =>
      draft != null &&
      (persisted == null ||
          draft!.editFingerprint != persisted!.draft.editFingerprint);
}

/// Standalone application controller. Not wired to auth, routes, a real store or
/// Supabase yet. Missing gateway/durable store fails closed, never simulates save.
final class WorkoutSessionController extends ChangeNotifier {
  WorkoutSessionController({
    required this.gateway,
    required this.store,
    required this.newId,
    required this.todayForTimezone,
    this.requestTimeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : clock = clock ?? _utcNow,
       _localOnlyForTests = false;

  @visibleForTesting
  WorkoutSessionController.forTesting({
    required this.gateway,
    required this.store,
    required this.newId,
    required this.todayForTimezone,
    this.requestTimeout = const Duration(seconds: 15),
    DateTime Function()? clock,
  }) : clock = clock ?? _utcNow,
       _localOnlyForTests = true;

  static DateTime _utcNow() => DateTime.now().toUtc();
  final DateTime Function() clock;
  final bool _localOnlyForTests;

  /// Composition hosts must never accept the legacy local-only testing path.
  bool get requiresServerConfirmation => !_localOnlyForTests;

  final WorkoutSessionGateway? gateway;
  final WorkoutCommandStore? store;
  final String Function() newId;
  final WorkoutDate Function(String timezoneIana) todayForTimezone;
  final Duration requestTimeout;
  WorkoutIdentity? _identity;
  int _generation = 0;
  bool _disposed = false;
  Object? _legacyLookupToken;
  Future<void> _storeTail = Future.value();
  WorkoutSessionState _state = const WorkoutSessionState(
    phase: WorkoutSessionPhase.locked,
  );
  WorkoutSessionState get state => _state;

  void _emit(WorkoutSessionState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  bool _current(int generation, WorkoutIdentity identity) =>
      !_disposed && generation == _generation && identical(identity, _identity);

  // Preserve order when A -> B -> A occurs while a store write is in flight.
  Future<T> _serialStore<T>(Future<T> Function() action) {
    final result = _storeTail.then((_) => action());
    _storeTail = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  bool get _editable =>
      !_disposed &&
      _identity != null &&
      const {
        WorkoutSessionPhase.ready,
        WorkoutSessionPhase.preview,
        WorkoutSessionPhase.reviewing,
        WorkoutSessionPhase.invalid,
        WorkoutSessionPhase.failed,
        WorkoutSessionPhase.saved,
      }.contains(state.phase);

  Future<void> activate(WorkoutIdentity? identity) async {
    _legacyLookupToken = null;
    if (_disposed) return;
    final generation = ++_generation;
    _identity = identity;
    if (identity == null ||
        identity.ownerId.trim().isEmpty ||
        identity.sessionKey.isEmpty) {
      _identity = null;
      _emit(const WorkoutSessionState(phase: WorkoutSessionPhase.locked));
      return;
    }
    if (gateway == null ||
        store == null ||
        !store!.isDurable ||
        (!_localOnlyForTests && gateway is! WorkoutConfirmedSessionGateway)) {
      _emit(const WorkoutSessionState(phase: WorkoutSessionPhase.unavailable));
      return;
    }
    _emit(const WorkoutSessionState(phase: WorkoutSessionPhase.restoring));
    try {
      final pending = await _serialStore(() => store!.load(identity.ownerId));
      if (!_current(generation, identity)) return;
      if (pending != null && pending.ownerId != identity.ownerId) {
        throw const FormatException('Pending owner mismatch');
      }
      _emit(
        WorkoutSessionState(
          phase: pending == null
              ? WorkoutSessionPhase.ready
              : (!_localOnlyForTests && pending.confirmation == null)
              ? WorkoutSessionPhase.legacyPending
              : WorkoutSessionPhase.ambiguous,
          pending: pending,
          draft: pending?.command.draft,
          message:
              !_localOnlyForTests &&
                  pending != null &&
                  pending.confirmation == null
              ? 'Cần kiểm tra lần lưu cũ trước khi ghi thêm. Ứng dụng sẽ không tự gửi lại.'
              : null,
        ),
      );
    } catch (_) {
      if (_current(generation, identity)) {
        _emit(
          const WorkoutSessionState(
            phase: WorkoutSessionPhase.unavailable,
            message: 'Không đọc được yêu cầu đang chờ. Chưa thể ghi buổi tập.',
          ),
        );
      }
    }
  }

  bool edit(WorkoutSessionDraft draft) {
    if (!_editable) return false;
    if (state.draft != null && draft.id != state.draft!.id) return false;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.ready,
        draft: draft,
        persisted: state.persisted,
      ),
    );
    return true;
  }

  bool replaceSet(String entryId, WorkoutSetInput replacement) {
    final draft = state.draft;
    if (!_editable || draft == null) return false;
    var found = false;
    final entries = [
      for (final e in draft.exercises)
        if (e.entryId != entryId)
          e
        else
          e.withSets([
            for (final s in e.sets)
              if (s.id != replacement.id)
                s
              else
                (() {
                  found = true;
                  return replacement;
                })(),
          ]),
    ];
    return found && edit(draft.withExercises(entries));
  }

  bool duplicateSet(String entryId, String setId) {
    final draft = state.draft;
    if (!_editable || draft == null) return false;
    var found = false;
    final entries = [
      for (final e in draft.exercises)
        if (e.entryId != entryId)
          e
        else
          e.withSets([
            for (final s in e.sets) ...[
              s,
              if (s.id == setId)
                (() {
                  found = true;
                  return WorkoutSetInput(
                    id: newId(),
                    mode: s.mode,
                    kind: s.kind,
                    performed: s.performed,
                    loadText: s.loadText,
                    repsText: s.repsText,
                  );
                })(),
            ],
          ]),
    ];
    return found && edit(draft.withExercises(entries));
  }

  /// Caller must explicitly confirm discarding unsaved edits before replacing
  /// the buffer. No pending command may be discarded by navigation.
  Future<bool> open(String sessionId, {bool discardUnsaved = false}) async {
    if ((!_editable && state.phase != WorkoutSessionPhase.conflict) ||
        (state.hasUnsavedChanges && !discardUnsaved)) {
      return false;
    }
    final identity = _identity!;
    final generation = ++_generation;
    final previous = state;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.loading,
        draft: previous.draft,
        persisted: previous.persisted,
      ),
    );
    try {
      final saved = await gateway!
          .load(identity, sessionId)
          .timeout(requestTimeout);
      if (!_current(generation, identity)) return false;
      if (saved.ownerId != identity.ownerId ||
          saved.draft.id != sessionId ||
          saved.version < 1) {
        throw const FormatException('Invalid session response');
      }
      if (saved.draft
          .validate(
            completing: saved.status == WorkoutStatus.completed,
            today: saved.draft.date,
            retainedDate: saved.draft.date,
            ownerId: identity.ownerId,
          )
          .errors
          .isNotEmpty) {
        throw const FormatException('Invalid stored session');
      }
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.ready,
          draft: saved.draft,
          persisted: saved,
        ),
      );
      return true;
    } catch (_) {
      if (_current(generation, identity)) {
        _emit(
          WorkoutSessionState(
            phase: previous.phase == WorkoutSessionPhase.conflict
                ? WorkoutSessionPhase.conflict
                : WorkoutSessionPhase.failed,
            draft: previous.draft,
            persisted: previous.persisted,
            message: 'Không tải được buổi tập. Hãy thử lại.',
          ),
        );
      }
      return false;
    }
  }

  bool discardChanges() {
    if (!_editable) return false;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.ready,
        draft: state.persisted?.draft,
        persisted: state.persisted,
      ),
    );
    return true;
  }

  WorkoutSessionPreview? preview({
    required WorkoutStatus target,
    bool confirmDemotion = false,
  }) {
    if (!_editable || state.draft == null) return null;
    final draft = state.draft!;
    final persisted = state.persisted;
    final identity = _identity!, generation = _generation;
    bool current() =>
        _current(generation, identity) &&
        _editable &&
        identical(state.draft, draft) &&
        identical(state.persisted, persisted);
    if (!_localOnlyForTests &&
        draft.exercises.any((e) => e.catalogVersion == null)) {
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.invalid,
          draft: draft,
          persisted: persisted,
          message: 'Cần tải lại phiên bản danh mục bài tập trước khi lưu.',
        ),
      );
      return null;
    }
    if (target == WorkoutStatus.draft &&
        persisted?.status == WorkoutStatus.completed &&
        !confirmDemotion) {
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.invalid,
          draft: draft,
          persisted: persisted,
          message: 'Cần xác nhận chuyển buổi hoàn thành về bản nháp.',
        ),
      );
      return null;
    }
    WorkoutDraftValidation validation;
    try {
      validation = draft.validate(
        completing: target == WorkoutStatus.completed,
        today: todayForTimezone(draft.timezoneIana),
        retainedDate: persisted?.draft.date,
        ownerId: identity.ownerId,
      );
      if (!current()) return null;
    } catch (_) {
      if (!current()) return null;
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.invalid,
          draft: draft,
          persisted: persisted,
          message: 'Chưa xác thực được ngày hoặc múi giờ buổi tập.',
        ),
      );
      return null;
    }
    if (validation.errors.isNotEmpty) {
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.invalid,
          draft: draft,
          persisted: persisted,
          validation: validation,
        ),
      );
      return null;
    }
    final command = WorkoutSaveCommand.restore(
      key: newId(),
      draft: draft,
      expectedVersion: persisted?.version ?? 0,
      status: target,
      contractVersion: _localOnlyForTests
          ? workoutContractVersion
          : workoutServerContractVersion,
    );
    if (!current()) return null;
    final preview = WorkoutSessionPreview._(command, validation);
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.preview,
        draft: draft,
        persisted: persisted,
        preview: preview,
        validation: validation,
      ),
    );
    return preview;
  }

  /// Read/validate on the server first. Returned warnings must be displayed for
  /// a NEW explicit confirmation; a local preview is never submitted directly.
  Future<WorkoutSessionPreview?> requestServerPreview(
    WorkoutSessionPreview local,
  ) async {
    if (state.phase != WorkoutSessionPhase.preview ||
        !identical(state.preview, local) ||
        _identity == null ||
        gateway is! WorkoutConfirmedSessionGateway ||
        local.command.contractVersion != workoutServerContractVersion) {
      return null;
    }
    final identity = _identity!;
    final generation = _generation;
    final previous = state;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.reviewing,
        draft: previous.draft,
        persisted: previous.persisted,
        preview: local,
        validation: local.validation,
      ),
    );
    try {
      final remote = await (gateway as WorkoutConfirmedSessionGateway)
          .preview(identity, local.command)
          .timeout(requestTimeout);
      if (!_current(generation, identity) ||
          !identical(state.preview, local) ||
          state.phase != WorkoutSessionPhase.reviewing) {
        return null;
      }
      final signature = workoutWarningSignature(local.validation.warnings);
      if (workoutWarningSignature(remote.warnings) != signature ||
          remote.warnings.any(
            (w) => w.message.trim().isEmpty || w.message.length > 500,
          ) ||
          !remote.confirmation.isBound(
            owner: identity.ownerId,
            key: local.command.key,
            envelope: local.command.canonicalJson,
            warnings: signature,
          ) ||
          !remote.confirmation.isFresh(clock())) {
        throw const FormatException('Server preview binding mismatch');
      }
      final next = WorkoutSessionPreview._(
        local.command,
        local.validation,
        confirmation: remote.confirmation,
        serverWarnings: remote.warnings,
      );
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.preview,
          draft: previous.draft,
          persisted: previous.persisted,
          preview: next,
          validation: local.validation,
        ),
      );
      return next;
    } catch (_) {
      if (_current(generation, identity) && identical(state.preview, local)) {
        _emit(
          WorkoutSessionState(
            phase: WorkoutSessionPhase.failed,
            draft: previous.draft,
            persisted: previous.persisted,
            message: 'Chưa kiểm tra được bản xem trước. Hãy thử lại.',
          ),
        );
      }
      return null;
    }
  }

  bool cancelPreview() {
    if (state.phase != WorkoutSessionPhase.preview &&
        state.phase != WorkoutSessionPhase.reviewing) {
      return false;
    }
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.ready,
        draft: state.draft,
        persisted: state.persisted,
      ),
    );
    return true;
  }

  /// Invoke only from explicit user confirmation of the displayed preview.
  Future<bool> confirm(WorkoutSessionPreview preview) async {
    if (state.phase != WorkoutSessionPhase.preview ||
        !identical(state.preview, preview) ||
        _identity == null) {
      return false;
    }
    if (!_localOnlyForTests &&
        (preview.confirmation == null ||
            !preview.confirmation!.isFresh(clock()) ||
            !preview.confirmation!.isBound(
              owner: _identity!.ownerId,
              key: preview.command.key,
              envelope: preview.command.canonicalJson,
              warnings: workoutWarningSignature(preview.validation.warnings),
            ))) {
      return false;
    }
    return _send(
      WorkoutPendingCommand(
        _identity!.ownerId,
        preview.command,
        confirmation: preview.confirmation,
      ),
    );
  }

  Future<bool> retryPending() async {
    if (const {
          WorkoutSessionPhase.ambiguous,
          WorkoutSessionPhase.queueFailed,
        }.contains(state.phase) &&
        state.pending != null) {
      return _send(state.pending!);
    }
    if (state.phase == WorkoutSessionPhase.cleanupFailed &&
        state.pending != null &&
        state.result != null) {
      return _finish(state.pending!, state.result!, _generation, _identity!);
    }
    return false;
  }

  /// Explicit read-only lookup; never sends, previews or clears an absent key.
  Future<bool> reconcileLegacyPending() async {
    final identity = _identity, pending = state.pending, reader = gateway;
    if (_disposed ||
        identity == null ||
        pending == null ||
        state.phase != WorkoutSessionPhase.legacyPending ||
        reader is! WorkoutReceiptGateway ||
        _legacyLookupToken != null) {
      return false;
    }
    final token = Object(), generation = _generation;
    _legacyLookupToken = token;
    bool current() =>
        _current(generation, identity) &&
        identical(_legacyLookupToken, token) &&
        identical(state.pending, pending);
    try {
      final result = await (reader as WorkoutReceiptGateway)
          .lookupAppliedReceipt(identity, pending.command)
          .timeout(requestTimeout);
      if (!current()) return false;
      if (result == null) {
        _emit(
          WorkoutSessionState(
            phase: WorkoutSessionPhase.legacyPending,
            pending: pending,
            draft: pending.command.draft,
            message:
                'Chưa tìm thấy biên nhận. Yêu cầu gốc vẫn được giữ; không gửi lại.',
          ),
        );
        return false;
      }
      if (result.commandKey != pending.command.key ||
          result.saved.ownerId != identity.ownerId ||
          result.saved.version != pending.command.expectedVersion + 1 ||
          result.saved.status != pending.command.status ||
          jsonEncode(result.saved.draft.toJson()) !=
              pending.command.payloadJson) {
        throw const FormatException('Receipt mismatch');
      }
      return await _finish(pending, result, generation, identity);
    } catch (_) {
      if (current()) {
        _emit(
          WorkoutSessionState(
            phase: WorkoutSessionPhase.legacyPending,
            pending: pending,
            draft: pending.command.draft,
            message: 'Chưa đối chiếu được biên nhận. Giữ nguyên yêu cầu cũ.',
          ),
        );
      }
      return false;
    } finally {
      if (identical(_legacyLookupToken, token)) _legacyLookupToken = null;
    }
  }

  Future<bool> _send(WorkoutPendingCommand pending) async {
    final identity = _identity!;
    if (identity.ownerId != pending.ownerId) return false;
    if (!_localOnlyForTests &&
        (pending.confirmation == null ||
            pending.command.contractVersion != workoutServerContractVersion ||
            gateway is! WorkoutConfirmedSessionGateway ||
            !pending.confirmation!.isBound(
              owner: identity.ownerId,
              key: pending.command.key,
              envelope: pending.command.canonicalJson,
              warnings: workoutWarningSignature(
                pending.command.draft
                    .validate(
                      completing:
                          pending.command.status == WorkoutStatus.completed,
                      today: pending.command.draft.date,
                      retainedDate: pending.command.draft.date,
                      ownerId: identity.ownerId,
                    )
                    .warnings,
              ),
            ))) {
      return false;
    }
    final generation = _generation;
    final persisted = state.persisted;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.saving,
        pending: pending,
        draft: pending.command.draft,
        persisted: persisted,
      ),
    );
    final clock = Stopwatch()..start();
    try {
      await _serialStore(() => store!.save(pending));
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV')) {
        debugPrintSynchronously(
          'NOURA86 stage=queue us=${clock.elapsedMicroseconds} result=ok',
        );
      }
      clock.reset();
    } catch (_) {
      if (_current(generation, identity)) {
        _emit(
          WorkoutSessionState(
            phase: WorkoutSessionPhase.queueFailed,
            pending: pending,
            draft: pending.command.draft,
            persisted: persisted,
            message: 'Chưa lưu được trên máy nên buổi tập chưa được gửi đi.',
          ),
        );
      }
      return false;
    }
    if (!_current(generation, identity)) return false;
    try {
      // Expired confirmation on an explicit ambiguous retry is sent unchanged:
      // server must resolve an existing receipt before testing preview expiry.
      final result =
          await (_localOnlyForTests
                  ? gateway!.save(identity, pending.command)
                  : (gateway as WorkoutConfirmedSessionGateway).saveConfirmed(
                      identity,
                      pending.command,
                      pending.confirmation!,
                    ))
              .timeout(requestTimeout);
      if (!_current(generation, identity)) return false;
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV')) {
        debugPrintSynchronously(
          'NOURA86 stage=gateway us=${clock.elapsedMicroseconds} result=returned',
        );
      }
      final saved = result.saved;
      if (result.commandKey != pending.command.key ||
          saved.ownerId != identity.ownerId ||
          saved.status != pending.command.status ||
          saved.version != pending.command.expectedVersion + 1 ||
          jsonEncode(saved.draft.toJson()) != pending.command.payloadJson) {
        throw const FormatException('Invalid save receipt');
      }
      return _finish(pending, result, generation, identity);
    } on WorkoutSaveRejected catch (e) {
      if (!_current(generation, identity)) return false;
      try {
        await _serialStore(
          () => store!.clear(identity.ownerId, pending.command.key),
        );
        if (_current(generation, identity)) {
          _emit(
            WorkoutSessionState(
              phase: e.stale
                  ? WorkoutSessionPhase.conflict
                  : WorkoutSessionPhase.failed,
              draft: pending.command.draft,
              persisted: persisted,
              message: e.stale
                  ? 'Buổi tập đã thay đổi. Cần tải lại trước khi lưu.'
                  : 'Máy chủ từ chối yêu cầu. Kiểm tra dữ liệu hoặc tải lại.',
            ),
          );
        }
      } catch (_) {
        _unknown(pending, persisted, generation, identity);
      }
      return false;
    } catch (_) {
      _unknown(pending, persisted, generation, identity);
      return false;
    }
  }

  void _unknown(
    WorkoutPendingCommand pending,
    WorkoutSavedSession? persisted,
    int generation,
    WorkoutIdentity identity,
  ) {
    if (_current(generation, identity)) {
      _emit(
        WorkoutSessionState(
          phase: WorkoutSessionPhase.ambiguous,
          pending: pending,
          draft: pending.command.draft,
          persisted: persisted,
          message:
              'Chưa rõ buổi tập đã lưu chưa. Hãy gửi lại cùng nội dung để tránh ghi trùng.',
        ),
      );
    }
  }

  Future<bool> _finish(
    WorkoutPendingCommand pending,
    WorkoutSaveResult result,
    int generation,
    WorkoutIdentity identity,
  ) async {
    // Lock cleanup as well: two taps must not launch concurrent clear operations.
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.saving,
        pending: pending,
        result: result,
        draft: pending.command.draft,
        persisted: state.persisted,
      ),
    );
    final clearing = Stopwatch()..start();
    try {
      await _serialStore(
        () => store!.clear(identity.ownerId, pending.command.key),
      );
      if (const bool.fromEnvironment('NOURA_M6_PROFILE_DEV')) {
        debugPrintSynchronously(
          'NOURA86 stage=clear us=${clearing.elapsedMicroseconds} result=ok',
        );
      }
    } catch (_) {
      if (_current(generation, identity)) {
        _emit(
          WorkoutSessionState(
            phase: WorkoutSessionPhase.cleanupFailed,
            pending: pending,
            result: result,
            draft: pending.command.draft,
            persisted: state.persisted,
            message:
                'Buổi tập đã lưu. Hãy hoàn tất trên máy này. Thao tác này không gửi lại buổi tập.',
          ),
        );
      }
      return false;
    }
    if (!_current(generation, identity)) return false;
    _emit(
      WorkoutSessionState(
        phase: WorkoutSessionPhase.saved,
        result: result,
        draft: result.saved.draft,
        persisted: result.saved,
      ),
    );
    return true;
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _identity = null;
    super.dispose();
  }
}
