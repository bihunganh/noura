import '../../progress/domain/progress.dart';
import 'progress_review_completeness_adapter.dart';
import 'progress_review_receipt_producer.dart';

/// Capture at the VERIFIED full-read v1 RPC/decode boundary, not from UI state.
/// The existing SDK must already validate transport, response size and its read
/// lease. Successful full-read v1 covers all owner phases + the entire range;
/// its source contract fails on overflow rather than returning partial pages.
/// This rechecks binding, but cannot authenticate arbitrary caller-supplied JSON
/// or establish which contract is deployed. No SDK/read/clock is created here.
ReviewProgressWitnessCapture<Scope, Result>
captureReviewProgressReadBoundary<Scope extends Object, Result extends Object>({
  required Object? verifiedResponse,
  required String requestNonce,
  required Scope scope,
  required ProgressRange range,
  required Scope? Function() currentScope,
  required String Function(Scope) ownerOf,
  required bool Function(Scope) scopeIsCurrent,
  required bool Function() readLeaseIsCurrent,
  required ProgressSnapshot Function(Object?, String, ProgressRange)
  decodeSnapshot,
  required Scope Function(Result) scopeOf,
  required ProgressSnapshot Function(Result) snapshotOf,
}) {
  var live = true, checking = false;
  final owner = ownerOf(scope);
  bool current() {
    if (!live) return false;
    if (checking) {
      live = false;
      return false;
    }
    checking = true;
    try {
      if (!identical(currentScope(), scope) ||
          ownerOf(scope) != owner ||
          !scopeIsCurrent(scope) ||
          !readLeaseIsCurrent() ||
          !scopeIsCurrent(scope) ||
          !identical(currentScope(), scope)) {
        throw StateError('Progress read-boundary lease revoked.');
      }
      return live;
    } catch (_) {
      live = false;
      return false;
    } finally {
      checking = false;
    }
  }

  void require() {
    if (!current()) throw StateError('Progress read boundary unavailable.');
  }

  require();
  progressIdentifier(requestNonce);
  final envelope = _map(verifiedResponse);
  _keys(envelope, const [
    'protocol',
    'action',
    'owner_id',
    'request_nonce',
    'body',
  ]);
  if (envelope['protocol'] != 'noura-progress-api-v1' ||
      envelope['action'] != 'read' ||
      envelope['owner_id'] != owner ||
      envelope['request_nonce'] != requestNonce) {
    throw StateError('Progress full-read envelope mismatched.');
  }
  final body = _map(envelope['body']);
  _keys(body, const ['snapshot', 'context']);
  // Freeze only snapshot data; do not retain raw response/context/credentials.
  // Keep the frozen outer map too: _map would copy it back to a mutable map.
  final wire = _freeze(_map(body['snapshot'])) as Map<String, Object?>;
  _keys(wire, const ['from', 'to', 'revision', 'phases', 'metrics', 'photos']);
  if (wire['from'] != range.start.value || wire['to'] != range.end.value) {
    throw StateError('Progress full-read range mismatched.');
  }
  final phaseCount = _rows(wire['phases']),
      metricCount = _rows(wire['metrics']),
      photoCount = _rows(wire['photos']);
  require();
  // Inject the EXISTING M3 decoder; reuse its row/owner/order/size validation.
  // The returned object is the one the SDK must put into ProgressReadResult.
  final snapshot = decodeSnapshot(wire, owner, range);
  require();
  if (snapshot.ownerId != owner ||
      snapshot.range.key != range.key ||
      snapshot.revision != wire['revision']) {
    throw StateError('Progress decoded snapshot mismatched.');
  }
  // The decode result is the snapshot; bind the final SDK Result only below.
  ReviewProgressReadCompleteness<ProgressSnapshot>(
    result: snapshot,
    snapshot: snapshot,
    allOwnerPhases: true,
    rangeComplete: true,
    phaseCount: phaseCount,
    metricCount: metricCount,
    photoCount: photoCount,
    isCurrent: current,
  ).requireCompleteRead(snapshot, snapshot);
  return ReviewProgressWitnessCapture._(
    current,
    () => live = false,
    snapshot: snapshot,
    scope: scope,
    phaseCount: phaseCount,
    metricCount: metricCount,
    photoCount: photoCount,
    currentScope: currentScope,
    ownerOf: ownerOf,
    scopeIsCurrent: scopeIsCurrent,
    scopeOf: scopeOf,
    snapshotOf: snapshotOf,
  );
}

/// One decode/read frame. Bind once, AFTER the SDK validates context and cleanup.
/// No witness is published until the final result contains this exact snapshot.
final class ReviewProgressWitnessCapture<
  Scope extends Object,
  Result extends Object
> {
  ReviewProgressWitnessCapture._(
    this._current,
    this._revoke, {
    required this.snapshot,
    required this.scope,
    required this.phaseCount,
    required this.metricCount,
    required this.photoCount,
    required this.currentScope,
    required this.ownerOf,
    required this.scopeIsCurrent,
    required this.scopeOf,
    required this.snapshotOf,
  });
  final ProgressSnapshot snapshot;
  final Scope scope;
  final int phaseCount, metricCount, photoCount;
  final bool Function() _current;
  final void Function() _revoke;
  final Scope? Function() currentScope;
  final String Function(Scope) ownerOf;
  final bool Function(Scope) scopeIsCurrent;
  final Scope Function(Result) scopeOf;
  final ProgressSnapshot Function(Result) snapshotOf;
  bool _bound = false;
  bool get isCurrent => _current();

  ReviewProgressCompletenessWitness<Scope, Result> bindResult(Result result) {
    if (_bound) throw StateError('Progress read frame already bound.');
    _bound = true;
    try {
      if (!isCurrent ||
          !identical(scopeOf(result), scope) ||
          !identical(snapshotOf(result), snapshot)) {
        throw StateError('Progress read result differs from decoded frame.');
      }
      final witness = ReviewProgressCompletenessWitness(
        result: result,
        snapshot: snapshot,
        scope: scope,
        ownerId: snapshot.ownerId,
        range: snapshot.range,
        revision: snapshot.revision,
        // From verified SUCCESSFUL full-read v1, never inferred from UI/counts.
        allOwnerPhases: true,
        rangeComplete: true,
        phaseCount: phaseCount,
        metricCount: metricCount,
        photoCount: photoCount,
        isCurrent: _current,
      );
      // Reuse the adapter + shared per-list validation; no new count formula.
      adaptReviewProgressCompleteness<Scope, Result>(
        result: result,
        witness: witness,
        currentScope: currentScope,
        scopeOf: scopeOf,
        snapshotOf: snapshotOf,
        ownerOf: ownerOf,
        scopeIsCurrent: scopeIsCurrent,
      );
      if (!isCurrent) throw StateError('Progress read frame revoked.');
      return witness;
    } catch (_) {
      _revoke();
      rethrow;
    }
  }

  /// SDK/context/read cleanup failure or host invalidation, including after bind.
  void abort() => _revoke();

  @override
  String toString() => 'ReviewProgressWitnessCapture(redacted)';
}

Map<String, Object?> _map(Object? value) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw StateError('Progress read object required.');
  }
  return Map<String, Object?>.from(value);
}

void _keys(Map<String, Object?> map, List<String> keys) {
  if (map.length != keys.length || keys.any((key) => !map.containsKey(key))) {
    throw StateError('Progress full-read schema differs.');
  }
}

int _rows(Object? value) {
  if (value is! List) throw StateError('Progress source array required.');
  return value.length;
}

Object? _freeze(Object? value) {
  if (value is Map) {
    return Map<String, Object?>.unmodifiable({
      for (final entry in _map(value).entries) entry.key: _freeze(entry.value),
    });
  }
  if (value is List) return List<Object?>.unmodifiable(value.map(_freeze));
  if (value is num && !value.isFinite) {
    throw StateError('Progress JSON number must be finite.');
  }
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  throw StateError('Progress JSON value required.');
}
