import '../../progress/domain/progress.dart';
import 'progress_review_capture.dart';

/// Evidence from the validated read boundary, not a UI-ready/count shortcut.
/// Counts must be source witnesses; deriving them from list.length alone proves
/// neither completeness nor that all owner phases were included.
final class ReviewProgressReadCompleteness<Result extends Object> {
  const ReviewProgressReadCompleteness({
    required this.result,
    required this.snapshot,
    required this.allOwnerPhases,
    required this.rangeComplete,
    required this.phaseCount,
    required this.metricCount,
    required this.photoCount,
    required this.isCurrent,
  });
  final Result result;
  final ProgressSnapshot snapshot;
  final bool allOwnerPhases, rangeComplete;
  final int phaseCount, metricCount, photoCount;
  final bool Function() isCurrent;

  /// Shared structural checks. The host/source still owns completeness truth.
  void requireCompleteRead(
    Result expectedResult,
    ProgressSnapshot expectedSnapshot,
  ) {
    if (!identical(result, expectedResult) ||
        !identical(snapshot, expectedSnapshot) ||
        !allOwnerPhases ||
        !rangeComplete ||
        phaseCount < 0 ||
        metricCount < 0 ||
        photoCount < 0 ||
        phaseCount != expectedSnapshot.phases.length ||
        metricCount != expectedSnapshot.metrics.length ||
        photoCount != expectedSnapshot.photos.length) {
      throw StateError('Progress complete read evidence mismatched.');
    }
  }
}

/// One M3 host/controller's latest validated read. No SDK, route or provider.
/// Wrap the existing gateway.read and RETURN ITS EXACT RESULT to the controller.
/// A Review request does not exist yet at this seam: bind to the actual M3 SDK
/// scope/generation here; the projection consumer adds its Review parent lease.
final class ReviewProgressReceiptProducer<
  Scope extends Object,
  Result extends Object
> {
  ReviewProgressReceiptProducer({
    required this.delegateRead,
    required this.currentScope,
    required this.ownerOf,
    required this.scopeIsCurrent,
    required this.scopeOf,
    required this.snapshotOf,
    required this.completenessOf,
    DateTime Function()? observationClock,
    this.timeout = const Duration(seconds: 15),
  }) : _clock = observationClock ?? _utcNow {
    if (timeout <= Duration.zero) throw ArgumentError.value(timeout);
  }
  static DateTime _utcNow() => DateTime.now().toUtc();
  final Future<Result> Function(Scope, ProgressRange) delegateRead;
  final Scope? Function() currentScope;
  final String Function(Scope) ownerOf;
  final bool Function(Scope) scopeIsCurrent;
  final Scope Function(Result) scopeOf;
  final ProgressSnapshot Function(Result) snapshotOf;
  final ReviewProgressReadCompleteness<Result> Function(Result) completenessOf;
  final DateTime Function() _clock;
  final Duration timeout;
  Object _epoch = Object();
  bool _disposed = false;
  ReviewProgressReadReceipt<Scope>? _receipt;

  /// New reads revoke the prior receipt synchronously, before the first await.
  /// Parallel reads are latest-started-wins; old success/error cannot publish.
  Future<Result> read(Scope scope, ProgressRange range) async {
    if (_disposed) throw StateError('Progress receipt producer disposed.');
    final epoch = _epoch = Object();
    _receipt = null;
    var live = true, checking = false;
    ReviewProgressReadCompleteness<Result>? evidence;
    String? owner;
    bool bound() => !_disposed && identical(_epoch, epoch);
    bool current() {
      if (!live || !bound()) return false;
      if (checking) {
        live = false;
        return false;
      }
      checking = true;
      try {
        final proof = evidence;
        if (!identical(currentScope(), scope) ||
            !scopeIsCurrent(scope) ||
            (owner != null && ownerOf(scope) != owner) ||
            (proof != null && !proof.isCurrent()) ||
            // Scope may expire while completeness/provenance is being checked.
            // Recheck before allowing a stamp, publication or receipt lookup.
            !scopeIsCurrent(scope) ||
            !bound() ||
            !identical(currentScope(), scope)) {
          throw StateError('Progress read binding revoked.');
        }
        return live && bound();
      } catch (_) {
        live = false;
        return false;
      } finally {
        checking = false;
      }
    }

    void require() {
      if (!current()) throw StateError('Progress read binding unavailable.');
    }

    try {
      require();
      final selectedOwner = ownerOf(scope);
      progressIdentifier(selectedOwner);
      owner = selectedOwner;
      require();
      final result = await delegateRead(scope, range).timeout(timeout);
      require();
      final resultScope = scopeOf(result), snapshot = snapshotOf(result);
      if (!identical(resultScope, scope) ||
          snapshot.ownerId != owner ||
          snapshot.range.key != range.key) {
        throw StateError('Progress read result mismatched.');
      }
      final proof = completenessOf(result);
      evidence = proof;
      proof.requireCompleteRead(result, snapshot);
      require();
      // Observation of THIS validated read, never state.calendar/UI-open time.
      final observedAt = _clock();
      require();
      if (!observedAt.isUtc) {
        throw StateError('Progress observation must be UTC.');
      }
      _receipt = ReviewProgressReadReceipt(
        scope: scope,
        snapshot: snapshot,
        observedAtUtc: observedAt,
        complete: true,
        isCurrent: current,
      );
      return result;
    } catch (_) {
      live = false;
      if (bound()) _receipt = null; // Do not clear a newer read's receipt.
      rethrow;
    }
  }

  /// Lookup never reads or stamps a snapshot. A copy/untracked/foreign scope
  /// yields null; never fall back to ready UI, owner equality or a fake receipt.
  ReviewProgressReadReceipt<Scope>? receiptFor(
    ProgressSnapshot snapshot,
    Scope scope,
  ) {
    final receipt = _receipt;
    if (receipt == null ||
        !identical(receipt.snapshot, snapshot) ||
        !identical(receipt.scope, scope) ||
        !receipt.isCurrent() ||
        !identical(_receipt, receipt)) {
      return null;
    }
    return receipt;
  }

  /// Host forwards raw session/source revoke, including A→A; no UI subscription.
  void invalidate() {
    _epoch = Object();
    _receipt = null;
  }

  void dispose() {
    _disposed = true;
    invalidate();
  }
}
