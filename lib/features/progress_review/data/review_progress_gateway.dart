import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_protocol.dart';
import '../../progress/data/supabase_progress_gateway.dart';
import '../../progress/domain/progress.dart';
import 'progress_review_completeness_adapter.dart';
import 'progress_review_receipt_producer.dart';
import 'progress_review_witness_capture.dart';

typedef ReviewVerifiedRead =
    Future<ProgressReadResult> Function(
      ProgressSessionScope,
      ProgressRange,
      ProgressReadDecoder,
    );

/// Dedicated Review reader. The Progress tab retains its own controller, drafts,
/// media tracking and pending commands. No private bytes flow through this port.
final class ReviewProgressGateway implements ProgressReadGateway {
  ReviewProgressGateway(this.readVerified, this.currentScope);
  final ReviewVerifiedRead readVerified;
  final ProgressSessionScope? Function() currentScope;
  final _proofs =
      Expando<
        ReviewProgressCompletenessWitness<
          ProgressSessionScope,
          ProgressReadResult
        >
      >();
  Object _generation = Object();
  bool _disposed = false;

  late final producer =
      ReviewProgressReceiptProducer<ProgressSessionScope, ProgressReadResult>(
        delegateRead: _read,
        currentScope: currentScope,
        ownerOf: (s) => s.ownerId,
        scopeIsCurrent: (s) => s.isCurrent(),
        scopeOf: (r) => r.scope,
        snapshotOf: (r) => r.snapshot,
        completenessOf: (r) => adaptReviewProgressCompleteness(
          result: r,
          witness: _proofs[r]!,
          currentScope: currentScope,
          scopeOf: (r) => r.scope,
          snapshotOf: (r) => r.snapshot,
          ownerOf: (s) => s.ownerId,
          scopeIsCurrent: (s) => s.isCurrent(),
        ),
      );

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) {
    invalidate();
    return producer.read(scope, range);
  }

  Future<ProgressReadResult> _read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async {
    final generation = _generation;
    ReviewProgressWitnessCapture<ProgressSessionScope, ProgressReadResult>?
    frame;
    try {
      final result = await readVerified(scope, range, (
        response,
        nonce,
        current,
      ) {
        if (frame != null) throw StateError('Duplicate read decoder.');
        final capture =
            captureReviewProgressReadBoundary<
              ProgressSessionScope,
              ProgressReadResult
            >(
              verifiedResponse: response,
              requestNonce: nonce,
              scope: scope,
              range: range,
              currentScope: currentScope,
              ownerOf: (s) => s.ownerId,
              scopeIsCurrent: (s) => s.isCurrent(),
              readLeaseIsCurrent: () =>
                  !_disposed && identical(generation, _generation) && current(),
              decodeSnapshot: decodeProgressSnapshot,
              scopeOf: (r) => r.scope,
              snapshotOf: (r) => r.snapshot,
            );
        frame = capture;
        return capture.snapshot;
      });
      // Only after the SDK has accepted context, cleanup and the final lease.
      _proofs[result] = frame!.bindResult(result);
      return result;
    } catch (_) {
      frame?.abort();
      rethrow;
    }
  }

  void invalidate() {
    _generation = Object();
    producer.invalidate();
  }

  void dispose() {
    _disposed = true;
    invalidate();
    producer.dispose();
  }
}
