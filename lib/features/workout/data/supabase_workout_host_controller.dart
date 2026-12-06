import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../auth/domain/auth_models.dart';
import '../application/workout_catalog_option.dart';
import '../application/workout_session_controller.dart';
import '../application/workout_workspace_controller.dart';
import '../domain/workout.dart';
import 'supabase_workout_session_source.dart';
import 'workout_load_trace.dart';

enum WorkoutHostPhase { locked, loading, ready, unavailable }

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
  }) : _today = todayForTimezone {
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
  static const _lockedAuth = AuthSessionState(status: AuthStatus.signedOut);
  bool _disposed = false;
  int _epoch = 0;
  WorkoutIdentity? _requestedIdentity;
  WorkoutHostPhase _phase = WorkoutHostPhase.locked;
  WorkoutHostContext? _context;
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
      final loaded = await contextLoader.load(lease).timeout(timeout);
      if (!_current(epoch, identity)) return;
      if (!lease.isCurrent) throw StateError('Workout context lease expired.');
      _validate(loaded, identity);
      if (!_current(epoch, identity)) return;
      await const WorkoutLoadTrace().run(
        WorkoutLoadStep.workspaceRestore,
        () => workspace.bindAuth(auth.value, identity).timeout(timeout),
      );
      if (!_current(epoch, identity)) return;
      if (!lease.isCurrent) throw StateError('Workout context lease expired.');
      _publish(WorkoutHostPhase.ready, loaded);
    } catch (_) {
      if (!_current(epoch, identity)) return;
      unawaited(workspace.bindAuth(_lockedAuth, null));
      _publish(WorkoutHostPhase.unavailable);
    }
  }

  /// Only a failed/absent load can retry; never discard a ready unsaved editor.
  void retry() {
    if (_disposed || _phase != WorkoutHostPhase.unavailable) return;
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
    _epoch++;
    _context = null;
    source.removeListener(_reconcile);
    auth.removeListener(_reconcile);
    unawaited(workspace.bindAuth(_lockedAuth, null));
    super.dispose();
  }
}
