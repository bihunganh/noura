import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import '../application/workout_personal.dart';
import '../application/workout_catalog_option.dart';
import '../application/workout_session_controller.dart';
import '../application/workout_workspace_controller.dart';
import '../domain/workout.dart';
import 'supabase_workout_session_source.dart';
import 'workout_load_trace.dart';

enum WorkoutHostPhase { locked, loading, ready, needsTimezone, unavailable }

/// Only issued for a verified response with no account preference.
final class WorkoutTimezoneRequired implements Exception {
  const WorkoutTimezoneRequired();
}

/// Result of a fresh, authenticated profile/catalog read for this exact lease.
/// The production loader must check the lease before dispatch/after response and
/// use protected reads. This envelope is not server authorization evidence.
final class WorkoutHostContext {
  WorkoutHostContext({
    required this.identity,
    required this.profileOwnerId,
    required this.profileComplete,
    required this.timezoneIana,
    required List<WorkoutCatalogOption> catalog,
    required Map<WorkoutExerciseKey, String> exerciseLabels,
  }) : catalog = List.unmodifiable(catalog),
       exerciseLabels = Map.unmodifiable(exerciseLabels);

  final WorkoutIdentity identity;
  final String profileOwnerId;
  final bool profileComplete;
  final String timezoneIana;
  final List<WorkoutCatalogOption> catalog;
  final Map<WorkoutExerciseKey, String> exerciseLabels;
}

abstract interface class WorkoutPersonalWriter {
  Future<String> createPersonal(
    WorkoutSessionLease lease,
    WorkoutPersonalRequest request,
  );
}

abstract interface class WorkoutStartupLoader
    implements WorkoutHostContextLoader {
  Future<WorkoutHostContext> loadInitial(WorkoutSessionLease lease);
}

abstract interface class WorkoutHostContextLoader {
  Future<WorkoutHostContext> load(WorkoutSessionLease lease);
}

/// Exclusively manages the supplied workspace's auth binding while attached.
/// Caller owns workspace, source and auth notifier; dispose host BEFORE those.
/// Does not sign in/out, refresh credentials, provision or apply database data.
final class SupabaseWorkoutHostController extends ChangeNotifier {
  SupabaseWorkoutHostController({
    required this.workspace,
    required this.source,
    required this.auth,
    required this.loader,
    required WorkoutDate Function(String timezoneIana) todayForTimezone,
    this.timeout = const Duration(seconds: 15),
    Duration? contextTimeout,
    Duration? restoreTimeout,
    this.trace = const WorkoutLoadTrace(),
  }) : contextTimeout = contextTimeout ?? timeout,
       restoreTimeout = restoreTimeout ?? timeout,
       _today = todayForTimezone {
    source.addListener(_reconcile);
    auth.addListener(_reconcile);
    _reconcile();
  }

  final WorkoutWorkspaceController workspace;
  final SupabaseWorkoutSessionSource source;
  final ValueListenable<AuthSessionState> auth;
  final WorkoutHostContextLoader? loader;
  final WorkoutDate Function(String) _today;
  final Duration timeout;
  final Duration contextTimeout;
  final Duration restoreTimeout;
  final WorkoutLoadTrace trace;
  static const _lockedAuth = AuthSessionState(status: AuthStatus.signedOut);
  bool _disposed = false;
  int _epoch = 0;
  WorkoutIdentity? _requestedIdentity;
  WorkoutHostPhase _phase = WorkoutHostPhase.locked;
  WorkoutHostContext? _context;
  // Session-local only. Closing the form must not unlock another create while
  // the result of the first one is unknown.
  final _pendingPersonal =
      <String, ({WorkoutPersonalRequest request, String? id})>{};
  Object? _personalOperation;
  WorkoutHostPhase get phase => _phase;
  WorkoutHostContext? get context => _context;

  WorkoutIdentity? get _eligible {
    final identity = source.identity;
    final profile = auth.value;
    return source.phase == WorkoutSdkSessionPhase.ready &&
            identity != null &&
            profile.status == AuthStatus.signedInComplete &&
            profile.userId == identity.ownerId
        ? identity
        : null;
  }

  void _publish(WorkoutHostPhase phase, [WorkoutHostContext? context]) {
    if (_disposed) return;
    if (phase != WorkoutHostPhase.ready) {
      _pendingPersonal.clear();
      _personalOperation = null;
    }
    _phase = phase;
    _context = context;
    notifyListeners();
  }

  void _reconcile() {
    if (_disposed) return;
    final identity = _eligible;
    if (identity == null) {
      _epoch++;
      _requestedIdentity = null;
      // Bind clears child data synchronously before waiting for durable I/O.
      unawaited(workspace.bindAuth(_lockedAuth, null));
      _publish(WorkoutHostPhase.locked);
      return;
    }
    if (identical(identity, _requestedIdentity)) return;
    _start(identity);
  }

  void _start(WorkoutIdentity identity) {
    final epoch = ++_epoch;
    _requestedIdentity = identity;
    final clearing = workspace.bindAuth(_lockedAuth, null);
    _publish(WorkoutHostPhase.loading);
    unawaited(_load(epoch, identity, clearing));
  }

  bool _current(int epoch, WorkoutIdentity identity) =>
      !_disposed && epoch == _epoch && identical(_eligible, identity);

  void _validate(WorkoutHostContext context, WorkoutIdentity identity) {
    if (!identical(context.identity, identity) ||
        context.profileOwnerId != identity.ownerId ||
        !context.profileComplete ||
        context.timezoneIana.trim().isEmpty ||
        context.timezoneIana != context.timezoneIana.trim() ||
        context.timezoneIana.length > 160) {
      throw const FormatException('Workout host context unavailable.');
    }
    // The injected authoritative resolver must reject unsupported IANA zones;
    // string shape alone cannot establish timezone validity or local today.
    _today(context.timezoneIana);
    final keys = <(String, String, String, WorkoutLoadMode)>{};
    for (final option in context.catalog) {
      if (!keys.add((
        option.exerciseId,
        option.basisId,
        option.catalogVersion,
        option.mode,
      ))) {
        throw const FormatException('Ambiguous workout catalog context.');
      }
    }
  }

  Future<void> _load(
    int epoch,
    WorkoutIdentity identity,
    Future<void> clearing,
  ) async {
    try {
      await clearing.timeout(timeout);
      if (!_current(epoch, identity)) return;
      final contextLoader = loader;
      if (contextLoader == null) {
        throw StateError('Workout context loader unavailable.');
      }
      final lease = source.capture(identity);
      final loaded = await trace.run(
        WorkoutLoadStep.totalContext,
        () =>
            (contextLoader is WorkoutStartupLoader
                    ? contextLoader.loadInitial(lease)
                    : contextLoader.load(lease))
                .timeout(contextTimeout),
      );
      if (!_current(epoch, identity)) return;
      if (!lease.isCurrent) throw StateError('Workout context lease expired.');
      _validate(loaded, identity);
      if (!_current(epoch, identity)) return;
      await trace.run(
        WorkoutLoadStep.workspaceRestore,
        () => workspace.bindAuth(auth.value, identity).timeout(restoreTimeout),
      );
      if (!_current(epoch, identity)) return;
      if (!lease.isCurrent) throw StateError('Workout context lease expired.');
      _publish(WorkoutHostPhase.ready, loaded);
    } catch (error) {
      if (!_current(epoch, identity)) return;
      unawaited(workspace.bindAuth(_lockedAuth, null));
      _publish(
        error is WorkoutTimezoneRequired
            ? WorkoutHostPhase.needsTimezone
            : WorkoutHostPhase.unavailable,
      );
    }
  }

  /// Only a failed/absent load can retry; never discard a ready unsaved editor.
  void retry() {
    if (_disposed ||
        (_phase != WorkoutHostPhase.unavailable &&
            _phase != WorkoutHostPhase.needsTimezone)) {
      return;
    }
    final identity = _eligible;
    if (identity != null) _start(identity);
  }

  /// Resolve each click in the current loaded profile's zone; no cached today.
  Future<({WorkoutDate date, String timezoneIana})> freshCreationDefaults(
    Future<String> Function(WorkoutSessionLease) readTimezone,
  ) async {
    final identity = _eligible, context = _context;
    final epoch = _epoch;
    bool current() =>
        identity != null &&
        _current(epoch, identity) &&
        _phase == WorkoutHostPhase.ready &&
        identical(_context, context) &&
        workspace.state.canNavigate &&
        !workspace.state.requiresDiscardConfirmation;
    if (!current()) throw StateError('Workout creation unavailable.');
    final lease = source.capture(identity!);
    final zone = await readTimezone(lease).timeout(timeout);
    if (!current() || !lease.isCurrent) {
      throw StateError('Workout context changed.');
    }
    final today = _today(zone);
    if (!current() || !lease.isCurrent) {
      throw StateError('Workout context changed.');
    }
    // No context publication or workspace reset: current drafts retain their zone.
    return (date: today, timezoneIana: zone);
  }

  /// Reads the newly approved row back under the same lease. The RPC response
  /// alone cannot make an entry selectable. Never rebind or clear an open draft.
  Future<String> createPersonal(WorkoutPersonalRequest request) =>
      _resolvePersonal(request, readOnly: false);

  Future<String> checkPersonal(WorkoutPersonalRequest request) =>
      _resolvePersonal(request, readOnly: true);

  Future<String> _resolvePersonal(
    WorkoutPersonalRequest request, {
    required bool readOnly,
  }) async {
    final previous = _context;
    final identity = _eligible;
    final epoch = _epoch;
    final currentLoader = loader;
    final draftId = workspace.state.editor.draft?.id;
    if (identity == null ||
        previous == null ||
        !identical(previous.identity, identity) ||
        currentLoader == null ||
        currentLoader is! WorkoutPersonalWriter) {
      throw StateError('Workout context unavailable.');
    }
    bool active() =>
        _current(epoch, identity) &&
        identical(_context, previous) &&
        _phase == WorkoutHostPhase.ready &&
        workspace.state.canNavigate &&
        workspace.state.tab == WorkoutWorkspaceTab.editor &&
        draftId != null &&
        workspace.state.editor.draft?.id == draftId;
    if (!active() || _personalOperation != null) {
      throw StateError('Workout session unavailable.');
    }
    final lease = source.capture(identity);
    final key = request.name.toLowerCase();
    final pending = _pendingPersonal[key];
    if (pending != null &&
        (pending.request.name != request.name ||
            pending.request.muscle != request.muscle ||
            pending.request.basis != request.basis)) {
      throw StateError('Different pending exercise.');
    }
    final operation = Object();
    _personalOperation = operation;
    bool current() =>
        active() && lease.isCurrent && identical(_personalOperation, operation);
    try {
      String? id = pending?.id;
      // The loaded catalog also covers an app restart after the original save.
      final alreadyKnown = previous.catalog.any(request.matches);
      if (!readOnly && pending == null && !alreadyKnown) {
        if (!current()) throw StateError('Workout account changed.');
        _pendingPersonal[key] = (request: request, id: null);
        try {
          id = await (currentLoader as WorkoutPersonalWriter)
              .createPersonal(lease, request)
              .timeout(timeout);
        } catch (_) {
          // An unacknowledged RPC can already be committed. Only read below.
        }
        if (!current()) throw StateError('Workout account changed.');
        _pendingPersonal[key] = (request: request, id: id);
      }
      if (!current()) throw StateError('Workout account changed.');
      final loaded = await currentLoader.load(lease).timeout(contextTimeout);
      if (!current()) throw StateError('Workout context changed.');
      _validate(loaded, identity);
      final created = loaded.catalog.singleWhere(request.matches);
      if ((id != null && created.exerciseId != id) || !current()) {
        throw StateError('Workout reference unavailable.');
      }
      _pendingPersonal.remove(key);
      _publish(WorkoutHostPhase.ready, loaded);
      if (!_current(epoch, identity) ||
          !lease.isCurrent ||
          !identical(_context, loaded)) {
        throw StateError('Workout account changed.');
      }
      return created.exerciseId;
    } finally {
      if (identical(_personalOperation, operation)) _personalOperation = null;
    }
  }

  WorkoutDate currentDate() {
    final context = _context;
    final identity = _eligible;
    if (_disposed ||
        _phase != WorkoutHostPhase.ready ||
        context == null ||
        !identical(context.identity, identity) ||
        identity == null) {
      throw StateError('Workout context unavailable.');
    }
    source.capture(
      identity,
    ); // Recheck current SDK snapshot/expiry at point of use.
    final today = _today(context.timezoneIana);
    if (_disposed ||
        !identical(_context, context) ||
        !identical(_eligible, identity)) {
      throw StateError('Workout context changed.');
    }
    return today;
  }

  @override
  void dispose() {
    _disposed = true;
    _pendingPersonal.clear();
    _personalOperation = null;
    _epoch++;
    _context = null;
    source.removeListener(_reconcile);
    auth.removeListener(_reconcile);
    unawaited(workspace.bindAuth(_lockedAuth, null));
    super.dispose();
  }
}
