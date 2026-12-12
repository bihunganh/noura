import '../../progress/domain/progress.dart';
import 'progress_review_receipt_producer.dart';

/// M4 boundary record of independently verified source coverage/counts.
/// NOT a new M3 RPC schema and NOT evidence inferred from UI/typed list lengths.
/// The host must capture this at the actual validated read/SDK-lease boundary.
final class ReviewProgressCompletenessWitness<
  Scope extends Object,
  Result extends Object
> {
  const ReviewProgressCompletenessWitness({
    required this.result,
    required this.snapshot,
    required this.scope,
    required this.ownerId,
    required this.range,
    required this.revision,
    required this.allOwnerPhases,
    required this.rangeComplete,
    required this.phaseCount,
    required this.metricCount,
    required this.photoCount,
    required this.isCurrent,
  });
  final Result result;
  final ProgressSnapshot snapshot;
  final Scope scope;
  final String ownerId, revision;
  final ProgressRange range;
  final bool allOwnerPhases, rangeComplete;
  final int phaseCount, metricCount, photoCount;
  final bool Function() isCurrent;
}

/// Adapt source evidence only: no reads, timestamps, UI state or SDK clients.
/// Generic types map to actual M3 scope/result types when the host integrates.
/// This checks provenance bindings; it cannot authenticate caller-supplied data.
ReviewProgressReadCompleteness<Result>
adaptReviewProgressCompleteness<Scope extends Object, Result extends Object>({
  required Result result,
  required ReviewProgressCompletenessWitness<Scope, Result> witness,
  required Scope? Function() currentScope,
  required Scope Function(Result) scopeOf,
  required ProgressSnapshot Function(Result) snapshotOf,
  required String Function(Scope) ownerOf,
  required bool Function(Scope) scopeIsCurrent,
}) {
  final scope = scopeOf(result), snapshot = snapshotOf(result);
  if (!identical(witness.result, result) ||
      !identical(witness.snapshot, snapshot) ||
      !identical(witness.scope, scope) ||
      witness.ownerId != snapshot.ownerId ||
      witness.range.key != snapshot.range.key ||
      witness.revision != snapshot.revision) {
    throw StateError('Progress source witness binding mismatched.');
  }
  var live = true, checking = false;
  bool bound() =>
      identical(currentScope(), scope) &&
      identical(scopeOf(result), scope) &&
      identical(snapshotOf(result), snapshot);
  bool current() {
    if (!live) return false;
    if (checking) {
      live = false;
      return false;
    }
    checking = true;
    try {
      if (!bound() ||
          ownerOf(scope) != witness.ownerId ||
          !scopeIsCurrent(scope) ||
          !witness.isCurrent() ||
          !scopeIsCurrent(scope) ||
          !bound()) {
        throw StateError('Progress source witness revoked.');
      }
      return live;
    } catch (_) {
      live = false;
      return false;
    } finally {
      checking = false;
    }
  }

  final evidence = ReviewProgressReadCompleteness(
    result: result,
    snapshot: snapshot,
    allOwnerPhases: witness.allOwnerPhases,
    rangeComplete: witness.rangeComplete,
    phaseCount: witness.phaseCount,
    metricCount: witness.metricCount,
    photoCount: witness.photoCount,
    isCurrent: current,
  );
  evidence.requireCompleteRead(result, snapshot);
  if (!current()) throw StateError('Progress source evidence unavailable.');
  return evidence;
}
