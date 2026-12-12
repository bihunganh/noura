import '../../progress/domain/progress.dart';
import 'module_review_source.dart';

/// Host/gateway read evidence, NOT inferred from a ready UI or projection JSON.
/// Exact scope and snapshot identities must survive into the selected M3 state.
/// This type neither authenticates the witness nor performs any transport.
final class ReviewProgressReadReceipt<Scope extends Object> {
  const ReviewProgressReadReceipt({
    required this.scope,
    required this.snapshot,
    required this.observedAtUtc,
    required this.complete,
    required this.isCurrent,
  });
  final Scope scope;
  final ProgressSnapshot snapshot;
  final DateTime observedAtUtc;
  final bool complete;
  final bool Function() isCurrent;
}

/// Wrap the EXISTING M3 projection's read/isCurrent, tagged with the exact
/// controller state and SDK scope observed during its synchronous capture.
final class ReviewProgressProjectionBinding<
  State extends Object,
  Scope extends Object
> {
  const ReviewProgressProjectionBinding({
    required this.state,
    required this.scope,
    required this.read,
    required this.isCurrent,
  });
  final State state;
  final Scope scope;
  final Map<String, Object?> Function() read;
  final bool Function() isCurrent;
}

/// M4-only seam; no M3 controller copy, provider, SDK, reload or new calculation.
/// State/Scope are the real M3 types at integration; tests supply local doubles.
/// Capture AFTER phase/comparison preparation, preserving the read receipt.
ReviewProgressLease
captureReviewProgressProjection<State extends Object, Scope extends Object>({
  required ReviewModuleLease lease,
  required State Function() currentState,
  required Scope? Function() currentScope,
  required ProgressSnapshot? Function(State) snapshotOf,
  required bool Function(State) isReadableState,
  required String Function(Scope) ownerOf,
  required bool Function(Scope) scopeIsCurrent,
  required ReviewProgressReadReceipt<Scope> receipt,
  required ReviewProgressProjectionBinding<State, Scope> Function(State, Scope)
  captureProjection,
}) {
  final request = lease.request;
  lease.requireCurrent(request);
  final scope = currentScope(), state = currentState();
  final snapshot = snapshotOf(state);
  if (scope == null || snapshot == null) {
    throw StateError('Progress source state/scope unavailable.');
  }
  var live = true;
  var checking = false;
  var reading = false;
  ReviewProgressProjectionBinding<State, Scope>? projection;
  void bound() {
    if (!identical(currentScope(), scope) ||
        !identical(currentState(), state) ||
        !identical(snapshotOf(state), snapshot)) {
      throw StateError('Progress state/scope/snapshot changed.');
    }
  }

  bool current() {
    if (!live) return false;
    // A source callback/observer may reenter validation. Never recurse or let
    // an outer successful check override revocation detected by the inner one.
    if (checking) {
      live = false;
      return false;
    }
    checking = true;
    try {
      lease.requireCurrent(request);
      bound();
      if (ownerOf(scope) != lease.owner ||
          !scopeIsCurrent(scope) ||
          !isReadableState(state) ||
          snapshot.ownerId != lease.owner ||
          snapshot.range.key != request.selection.range.key ||
          !identical(receipt.scope, scope) ||
          !identical(receipt.snapshot, snapshot) ||
          !receipt.complete ||
          !receipt.observedAtUtc.isUtc ||
          !receipt.isCurrent()) {
        throw StateError('Progress complete read evidence unavailable.');
      }
      final p = projection;
      if (p != null &&
          (!identical(p.state, state) ||
              !identical(p.scope, scope) ||
              !p.isCurrent())) {
        throw StateError('Progress projection binding unavailable.');
      }
      lease.requireCurrent(request);
      bound();
      return live;
    } catch (_) {
      live = false; // A failed old binding cannot revive on state/scope A→B→A.
      return false;
    } finally {
      checking = false;
    }
  }

  void require() {
    if (!current()) throw StateError('Progress capture revoked or mismatched.');
  }

  require();
  projection = captureProjection(state, scope);
  require();
  return ReviewProgressLease(
    lease: lease,
    snapshot: snapshot,
    loadedAt: receipt.observedAtUtc,
    complete: receipt.complete,
    isCurrent: current,
    readProjection: () {
      if (reading) {
        live = false;
        throw StateError('Progress projection read reentered.');
      }
      reading = true;
      try {
        require();
        final wire = projection!.read();
        require();
        // ModuleReviewSource compares the strict public schema against this
        // exact snapshot + selection. Do not reconstruct a snapshot from JSON.
        return wire;
      } catch (_) {
        live = false;
        rethrow;
      } finally {
        reading = false;
      }
    },
  );
}
