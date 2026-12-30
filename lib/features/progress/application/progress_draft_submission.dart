import '../domain/progress.dart';
import 'progress_controller.dart';
import 'progress_pending.dart';
import 'progress_protocol.dart';
import 'progress_runtime_policy.dart';

/// Opaque in-memory confirmation. No proof is exposed to widgets or persistence.
final class PreparedProgressSubmission {
  PreparedProgressSubmission._(
    this._issuer,
    this._scope,
    this._snapshot,
    this._draft,
    this._calendar,
    this._preview,
  );
  final ProgressDraftSubmission _issuer;
  final ProgressSessionScope _scope;
  final ProgressSnapshot _snapshot;
  final ProgressLocalPreview _draft;
  final ProgressCalendar _calendar;
  final ProgressServerPreview _preview;
  bool _used = false;
  String get title => _draft.title;
  String get summary => _draft.summary;
  List<String> get warningCodes => _preview.warnings;
  @override
  String toString() => 'PreparedProgressSubmission(redacted)';
}

/// One-use proof for first-time setup only. The UI never sees the proof.
final class PreparedProgressTimezone {
  PreparedProgressTimezone._(
    this._issuer,
    this._scope,
    this._state,
    this._preview,
  );
  final ProgressDraftSubmission _issuer;
  final ProgressSessionScope _scope;
  final ProgressViewState _state;
  final ProgressServerPreview _preview;
  bool _used = false;
  String get timezone => _preview.target['timezone'] as String;
}

final class ProgressSetupPending implements Exception {
  const ProgressSetupPending();
}

/// Original durable command + fresh server proof. Widgets receive display data
/// only; creating/closing this ticket neither executes nor clears the row.
final class PreparedProgressRecovery {
  PreparedProgressRecovery._(
    this._issuer,
    this._scope,
    this._state,
    this._check,
  );
  final ProgressDraftSubmission _issuer;
  final ProgressSessionScope _scope;
  final ProgressViewState _state;
  final ProgressPendingRenewalCheck _check;
  bool _used = false;
  bool get hasPending => _check.hasPending;
  bool get canConfirm => _check.renewal != null;
  bool get alreadyApplied => _check.result?.outcome == ProgressOutcome.applied;
  List<String> get warningCodes => _check.renewal?.warnings ?? const [];
  String get title {
    final op = _check.renewal?.operation;
    return switch (op) {
      'preference_set' => 'Thiết lập múi giờ',
      'metric_delete' => 'Xóa chỉ số ngày',
      'metric_create' ||
      'metric_patch' ||
      'metric_restore' => 'Lưu chỉ số ngày',
      'phase_delete' => 'Xóa giai đoạn',
      'phase_create' || 'phase_patch' => 'Lưu giai đoạn',
      _ => 'Thao tác tiến trình đang chờ',
    };
  }

  String get summary {
    final t = _check.renewal?.target;
    if (t == null) return '';
    if (t.containsKey('date')) {
      return '${t['date']} · '
          '${t['weight_kg'] == null ? 'Không ghi cân nặng' : '${t['weight_kg']} kg'} · '
          '${t['waist_cm'] == null ? 'Không ghi vòng eo' : '${t['waist_cm']} cm'}';
    }
    if (t.containsKey('start_date')) {
      return '${t['name']} · ${t['start_date']} – ${t['end_date']}';
    }
    return 'Múi giờ: ${t['timezone']}';
  }

  @override
  String toString() => 'PreparedProgressRecovery(redacted)';
}

/// Product glue: local form -> server preview -> existing durable coordinator.
/// Owns no SDK/store lifecycle. Ordinary prepare creates no replacement for an
/// unresolved command; a separate explicit recovery reuses that original row.
final class ProgressDraftSubmission {
  ProgressDraftSubmission({
    this.policy = const ProgressRuntimePolicy.closed(),
    required this.controller,
    required this.gateway,
    required this.pending,
    required this.currentScope,
    required this.calendarFor,
    required this.commandKey,
    DateTime Function()? clock,
  }) : _clock = clock ?? _utcNow,
       _testOnly = false;

  ProgressDraftSubmission.forTesting({
    required this.controller,
    required ProgressMutationGateway this.gateway,
    required ProgressPendingCoordinator this.pending,
    required this.currentScope,
    required this.calendarFor,
    required this.commandKey,
    DateTime Function()? clock,
  }) : policy = const ProgressRuntimePolicy.closed(),
       _clock = clock ?? _utcNow,
       _testOnly = true {
    final origin = Uri.parse(gateway!.backend);
    if (origin.scheme != 'http' ||
        !{'127.0.0.1', '::1'}.contains(origin.host) ||
        origin.userInfo.isNotEmpty ||
        origin.path.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment) {
      throw const ProgressPendingFailure();
    }
  }

  final ProgressController controller;
  final ProgressMutationGateway? gateway;
  final ProgressPendingCoordinator? pending;
  final ProgressSessionScope? Function() currentScope;
  final Future<ProgressCalendar?> Function(ProgressSessionScope) calendarFor;
  final String Function() commandKey;
  final DateTime Function() _clock;
  final ProgressRuntimePolicy policy;
  final bool _testOnly;
  bool _disposed = false;
  static DateTime _utcNow() => DateTime.now().toUtc();
  void dispose() => _disposed = true;

  bool get isEnabled =>
      !_disposed &&
      (policy.allowsWritesTo(gateway?.backend ?? '') || _testOnly) &&
      gateway != null &&
      pending != null &&
      identical(pending!.gateway, gateway) &&
      pending!.store.isDurable;

  bool _sameSession(ProgressSessionScope scope) {
    final state = controller.state;
    return !_disposed &&
        identical(currentScope(), scope) &&
        scope.isCurrent() &&
        state.snapshot?.ownerId == scope.ownerId &&
        identical(controller.state, state);
  }

  void _gate() {
    if (_disposed ||
        (!policy.allowsWritesTo(gateway?.backend ?? '') && !_testOnly) ||
        gateway == null ||
        pending == null ||
        !identical(pending!.gateway, gateway) ||
        !pending!.store.isDurable) {
      throw const ProgressPendingFailure();
    }
  }

  bool _current(PreparedProgressSubmission ticket) {
    final state = controller.state, now = _clock();
    return !_disposed &&
        identical(ticket._issuer, this) &&
        identical(currentScope(), ticket._scope) &&
        ticket._scope.isCurrent() &&
        identical(state.snapshot, ticket._snapshot) &&
        identical(state.preview, ticket._draft) &&
        state.draftPhase == ProgressDraftPhase.preview &&
        state.canPrepare &&
        state.range.key == ticket._snapshot.range.key &&
        now.isUtc &&
        !now.isBefore(ticket._calendar.observedAtUtc) &&
        now.isBefore(ticket._calendar.expiresAtUtc) &&
        identical(controller.state, state);
  }

  bool _fresh(ProgressCalendar calendar) {
    final now = _clock();
    return now.isUtc &&
        !now.isBefore(calendar.observedAtUtc) &&
        now.isBefore(calendar.expiresAtUtc);
  }

  bool get canSetupTimezone {
    if (!isEnabled ||
        (!_testOnly &&
            (!const bool.fromEnvironment('NOURA_M6_MANUAL_LOG') ||
                !policy.allowsCommand('preference_set', const {})))) {
      return false;
    }
    final scope = currentScope();
    return scope != null &&
        (_testOnly || policy.allowsMutationOwner(scope.ownerId)) &&
        controller.needsInitialTimezone(scope);
  }

  bool _setupCurrent(ProgressSessionScope scope, ProgressViewState state) =>
      canSetupTimezone &&
      identical(currentScope(), scope) &&
      identical(controller.state, state);

  Future<PreparedProgressTimezone> prepareTimezone(String timezone) async {
    _gate();
    final scope = currentScope(), state = controller.state;
    if (scope == null || !_setupCurrent(scope, state)) {
      throw const ProgressPendingFailure();
    }
    progressTimezoneShape(timezone);
    final row = await pending!.store.load(gateway!.backend, scope.ownerId);
    if (!_setupCurrent(scope, state)) throw const ProgressPendingFailure();
    if (row != null) throw const ProgressSetupPending();
    // Context returns null only for a validated null/0 server preference.
    // Never change an existing timezone, including concurrent first setup.
    final calendar = await calendarFor(scope);
    if (calendar != null || !_setupCurrent(scope, state)) {
      throw const ProgressPendingFailure();
    }
    final command = ProgressCommand(
      key: commandKey(),
      operation: 'preference_set',
      expectedVersion: 0,
      timezone: null,
      preferenceVersion: 0,
      data: {'timezone': timezone},
    );
    if (!_setupCurrent(scope, state)) throw const ProgressPendingFailure();
    final reply = await gateway!.preview(scope, command);
    if (!_setupCurrent(scope, state) ||
        reply is! ProgressServerPreview ||
        reply.ownerId != scope.ownerId ||
        reply.command.key != command.key ||
        reply.command.canonicalEnvelope != command.canonicalEnvelope ||
        reply.target['timezone'] != timezone ||
        reply.target['version'] != 1 ||
        reply.warnings.isNotEmpty) {
      throw const ProgressPendingFailure();
    }
    gateway!.validatePreview(scope, command, reply);
    return PreparedProgressTimezone._(this, scope, state, reply);
  }

  Future<ProgressOutcome> confirmTimezone(
    PreparedProgressTimezone ticket, {
    required bool userConfirmed,
  }) async {
    _gate();
    if (!identical(ticket._issuer, this) ||
        ticket._used ||
        !_setupCurrent(ticket._scope, ticket._state)) {
      throw const ProgressPendingFailure();
    }
    ticket._used = true;
    if (!userConfirmed) throw const ProgressPendingFailure();
    final result = await pending!.submitConfirmed(
      ticket._scope,
      ticket._preview,
      userConfirmed: true,
      acknowledgedWarnings: const [],
    );
    if (!_setupCurrent(ticket._scope, ticket._state)) {
      throw const ProgressPendingFailure();
    }
    if (result.outcome == ProgressOutcome.applied) await controller.reload();
    return result.outcome;
  }

  Future<PreparedProgressSubmission> prepare() async {
    _gate(); // Closed gate must precede context/key generation/store/RPC.
    final scope = currentScope(), state = controller.state;
    final draft = state.preview, snapshot = state.snapshot;
    if (scope == null ||
        !scope.isCurrent() ||
        draft == null ||
        snapshot == null ||
        snapshot.ownerId != scope.ownerId ||
        draft.snapshotRevision != snapshot.revision ||
        state.draftPhase != ProgressDraftPhase.preview ||
        !state.canPrepare) {
      throw const ProgressPendingFailure();
    }
    // ID factory/context/store waits can synchronously replace a session/form.
    bool stillCurrent() =>
        !_disposed &&
        scope.isCurrent() &&
        identical(currentScope(), scope) &&
        identical(controller.state.preview, draft) &&
        identical(controller.state.snapshot, snapshot) &&
        controller.state.canPrepare;
    final unresolved = await pending!.store.load(
      gateway!.backend,
      scope.ownerId,
    );
    if (unresolved != null || !stillCurrent()) {
      throw const ProgressPendingFailure();
    }
    final calendar = await calendarFor(scope);
    if (calendar == null ||
        !identical(calendar.scope, scope) ||
        !_fresh(calendar) ||
        !stillCurrent()) {
      throw const ProgressPendingFailure();
    }
    final command = _command(draft, scope, calendar, commandKey());
    if (!stillCurrent()) throw const ProgressPendingFailure();
    final reply = await gateway!.preview(scope, command);
    if (!stillCurrent() || reply is! ProgressServerPreview) {
      throw const ProgressPendingFailure();
    }
    final ticket = PreparedProgressSubmission._(
      this,
      scope,
      snapshot,
      draft,
      calendar,
      reply,
    );
    if (!_current(ticket) ||
        reply.command.key != command.key ||
        reply.command.canonicalEnvelope != command.canonicalEnvelope ||
        progressCanonicalJson(reply.target) !=
            progressCanonicalJson(_target(draft))) {
      throw const ProgressPendingFailure();
    }
    gateway!.validatePreview(scope, command, reply);
    return ticket;
  }

  Future<ProgressMutationResult?> confirm(
    PreparedProgressSubmission ticket, {
    required bool userConfirmed,
    required List<String> acknowledgedWarnings,
    bool focusSavedPhase = false,
  }) async {
    _gate();
    if (ticket._used || !_current(ticket)) {
      throw const ProgressPendingFailure();
    }
    ticket._used = true; // Double tap/cancel cannot reuse this confirmation.
    if (!userConfirmed) return null;
    final result = await pending!.submitConfirmed(
      ticket._scope,
      ticket._preview,
      userConfirmed: true,
      acknowledgedWarnings: acknowledgedWarnings,
    );
    // Never clear a replacement form or publish an old-owner completion.
    if (!_current(ticket)) return null;
    if (result.outcome == ProgressOutcome.applied) {
      if (focusSavedPhase) {
        await controller.refreshApplied(ticket._draft);
      } else {
        await controller.reload();
      }
    }
    if (!_sameSession(ticket._scope)) return null;
    return result;
  }

  Future<ProgressMutationResult?> reconcile() async {
    _gate();
    final scope = currentScope();
    if (scope == null || !scope.isCurrent()) {
      throw const ProgressPendingFailure();
    }
    final result = await pending!.reconcile(
      scope,
    ); // Lookup only; never execute.
    if (!_sameSession(scope)) {
      return null;
    }
    if (result?.outcome == ProgressOutcome.applied) await controller.reload();
    if (!_sameSession(scope)) {
      return null;
    }
    return result;
  }

  bool recoverySessionIsCurrent(PreparedProgressRecovery ticket) =>
      !_disposed &&
      identical(ticket._issuer, this) &&
      identical(currentScope(), ticket._scope) &&
      ticket._scope.isCurrent() &&
      controller.state.snapshot?.ownerId == ticket._scope.ownerId;

  bool recoveryIsCurrent(PreparedProgressRecovery ticket) =>
      recoverySessionIsCurrent(ticket) &&
      identical(controller.state, ticket._state) &&
      controller.state.canPrepare;

  Future<PreparedProgressRecovery> prepareRecovery() async {
    _gate();
    final scope = currentScope(), state = controller.state;
    if (scope == null || !_sameSession(scope) || !state.canPrepare) {
      throw const ProgressPendingFailure();
    }
    final check = await pending!.prepareRenewal(scope);
    if (!_sameSession(scope) || !identical(controller.state, state)) {
      throw const ProgressPendingFailure();
    }
    if (check.result?.outcome == ProgressOutcome.applied) {
      await controller.reload();
      if (!_sameSession(scope)) throw const ProgressPendingFailure();
    }
    return PreparedProgressRecovery._(this, scope, controller.state, check);
  }

  Future<ProgressMutationResult> confirmRecovery(
    PreparedProgressRecovery ticket, {
    required bool userConfirmed,
    required List<String> acknowledgedWarnings,
  }) async {
    _gate();
    if (!recoveryIsCurrent(ticket) ||
        ticket._used ||
        ticket._check.renewal == null) {
      throw const ProgressPendingFailure();
    }
    ticket._used = true;
    final result = await pending!.confirmRenewal(
      ticket._scope,
      ticket._check.renewal!,
      userConfirmed: userConfirmed,
      acknowledgedWarnings: acknowledgedWarnings,
    );
    // Old callbacks cannot clear a replacement form or update another session.
    if (!recoveryIsCurrent(ticket)) throw const ProgressPendingFailure();
    if (result.outcome == ProgressOutcome.applied) await controller.reload();
    if (!_sameSession(ticket._scope)) throw const ProgressPendingFailure();
    return result;
  }
}

Map<String, dynamic> _target(ProgressLocalPreview draft) {
  final m = draft.metric, p = draft.goalPhase;
  if (m != null) {
    return {
      'id': m.id,
      'owner_id': m.ownerId,
      'date': m.date.value,
      'timezone_snapshot': m.timezoneSnapshot,
      'version': m.version,
      'deleted': m.deleted,
      'weight_kg': m.weight?.decimal,
      'waist_cm': m.waist?.decimal,
    };
  }
  if (p == null) throw const ProgressPendingFailure();
  return {
    'id': p.id,
    'owner_id': p.ownerId,
    'start_date': p.range.start.value,
    'end_date': p.range.end.value,
    'name': p.name,
    'objective': p.objective,
    'note': p.note,
    'version': p.version,
    'deleted': p.deleted,
  };
}

ProgressCommand _command(
  ProgressLocalPreview draft,
  ProgressSessionScope scope,
  ProgressCalendar calendar,
  String key,
) {
  final target = _target(draft);
  if (target['owner_id'] != scope.ownerId) throw const ProgressPendingFailure();
  final op = switch (draft.operation) {
    ProgressLocalOperation.phaseCreate => 'phase_create',
    ProgressLocalOperation.phaseEdit => 'phase_patch',
    ProgressLocalOperation.phaseDelete => 'phase_delete',
    ProgressLocalOperation.metricCreate => 'metric_create',
    ProgressLocalOperation.metricPatch => 'metric_patch',
    ProgressLocalOperation.metricDelete => 'metric_delete',
    ProgressLocalOperation.metricRestore => 'metric_restore',
  };
  final metric = draft.metric;
  if (metric != null &&
      !metric.deleted &&
      metric.date.compareTo(calendar.today) > 0) {
    throw const ProgressPendingFailure();
  }
  final data = <String, dynamic>{
    'id': target['id'],
    if (metric != null) 'date': target['date'],
    if (!op.endsWith('_delete'))
      for (final field
          in metric != null
              ? ['weight_kg', 'waist_cm']
              : ['start_date', 'end_date', 'name', 'objective', 'note'])
        field: target[field],
  };
  final command = ProgressCommand(
    key: key,
    operation: op,
    expectedVersion: draft.expectedVersion,
    timezone: calendar.timezone,
    preferenceVersion: calendar.preferenceVersion,
    data: data,
  );
  decodeProgressTarget(target, scope.ownerId, command);
  return command;
}
