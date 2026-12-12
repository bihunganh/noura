import '../../workout/application/workout_history_controller.dart';
import '../../workout/application/workout_session_controller.dart';
import '../../workout/domain/workout.dart';
import 'module_review_source.dart';

/// Capture an existing M2 gateway snapshot for ModuleReviewSource.
/// No SDK/client/provider is created here. The host supplies a verified identity
/// and a current SDK/session lease. Tests pass a fixture gateway only.
/// The returned current hint combines parent request + SDK/session validity;
/// a revoked parent or throwing/disposed source fails closed.
/// loadedAt is the UTC observation AFTER the first page arrives, not a server
/// timestamp, last-modified date or proof that the DB has not changed since.
Future<ReviewWorkoutLease> captureReviewWorkoutHistory({
  required ReviewModuleLease lease,
  required WorkoutHistoryGateway gateway,
  required WorkoutIdentity identity,
  required bool Function() isCurrent,
  DateTime Function()? observationClock,
  Duration timeout = const Duration(seconds: 15),
}) async {
  if (timeout <= Duration.zero) throw ArgumentError.value(timeout);
  bool current() {
    try {
      lease.requireCurrent(lease.request);
      return identity.ownerId == lease.owner &&
          identity.sessionKey.trim().isNotEmpty &&
          identity.sessionKey == identity.sessionKey.trim() &&
          isCurrent();
    } catch (_) {
      // A disposed source or revoked parent must not look current to the host.
      return false;
    }
  }

  void require() {
    if (!current()) throw StateError('Workout source session unavailable.');
  }

  require();
  final scope = WorkoutHistoryScope(
    from: WorkoutDate.parse(lease.request.selection.range.start.value),
    to: WorkoutDate.parse(lease.request.selection.range.end.value),
  );
  // Matches the existing WorkoutHistoryController's default request size.
  const firstLimit = 50;
  final first = await gateway
      .readPage(
        identity: identity,
        scope: scope,
        limit: firstLimit,
        cursor: null,
        snapshotId: null,
      )
      .timeout(timeout);
  require();
  if (first.ownerId != lease.owner ||
      first.scopeKey != scope.canonicalKey ||
      first.requestCursor != null ||
      first.snapshotId.isEmpty ||
      first.snapshotId != first.snapshotId.trim() ||
      first.snapshotId.length > 1024 ||
      first.totalSessions < 0 ||
      first.sessions.length > firstLimit ||
      first.sessions.length > first.totalSessions) {
    throw StateError('Workout first page has invalid snapshot binding.');
  }
  final observedAt = observationClock?.call() ?? DateTime.now().toUtc();
  require();
  if (!observedAt.isUtc) throw StateError('Workout observation must be UTC.');
  return ReviewWorkoutLease(
    lease: lease,
    identity: identity,
    expectedSnapshotId: first.snapshotId,
    loadedAt: observedAt,
    isCurrent: current,
    gateway: _CapturedHistoryGateway(
      gateway,
      first,
      identity,
      scope,
      firstLimit,
      require,
    ),
  );
}

/// Replays the captured page once, so the existing reader does NOT trigger
/// another initial RPC/snapshot. Subsequent cursors use that exact snapshot.
/// Full count/order/dedup/completion remains with WorkoutHistoryController.
final class _CapturedHistoryGateway implements WorkoutHistoryGateway {
  _CapturedHistoryGateway(
    this.source,
    this.first,
    this.identity,
    this.scope,
    this.firstLimit,
    this.require,
  );
  final WorkoutHistoryGateway source;
  final WorkoutHistoryPage first;
  final WorkoutIdentity identity;
  final WorkoutHistoryScope scope;
  final int firstLimit;
  final void Function() require;
  bool used = false;
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) async {
    require();
    if (!identical(this.identity, identity) ||
        this.scope.canonicalKey != scope.canonicalKey) {
      throw StateError('Captured Workout request changed.');
    }
    if (!used) {
      if (cursor != null || snapshotId != null || limit != firstLimit) {
        throw StateError('Captured Workout first page request differs.');
      }
      used = true;
      require();
      return first;
    }
    if (cursor == null || snapshotId != first.snapshotId) {
      throw StateError('Captured Workout snapshot cannot restart or switch.');
    }
    final page = await source.readPage(
      identity: identity,
      scope: scope,
      limit: limit,
      cursor: cursor,
      snapshotId: snapshotId,
    );
    require();
    if (page.snapshotId != first.snapshotId) {
      throw StateError('Workout snapshot changed across pages.');
    }
    return page;
  }
}
