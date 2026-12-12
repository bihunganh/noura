import '../domain/progress.dart';
import 'progress_controller.dart';

/// M3-only read contract for Review. No Nutrition/Workout aggregation or writes.
/// Consumers must discard prior values when this lease becomes non-current.
final class ProgressReviewProjection {
  ProgressReviewProjection._(
    this._controller,
    this._scopeNow,
    this._scope,
    this._state,
  );
  final ProgressController _controller;
  final ProgressSessionScope? Function() _scopeNow;
  final ProgressSessionScope _scope;
  final ProgressViewState _state;

  static ProgressReviewProjection capture({
    required ProgressController controller,
    required ProgressSessionScope? Function() currentScope,
  }) {
    final scope = currentScope(), state = controller.state;
    if (scope == null ||
        !scope.isCurrent() ||
        !{
          ProgressViewPhase.ready,
          ProgressViewPhase.empty,
        }.contains(state.phase) ||
        state.snapshot == null ||
        state.snapshot!.ownerId != scope.ownerId ||
        state.range.key != state.snapshot!.range.key) {
      throw StateError('Progress Review source unavailable.');
    }
    final result = ProgressReviewProjection._(
      controller,
      currentScope,
      scope,
      state,
    );
    if (!result.isCurrent) {
      throw StateError('Progress Review source unavailable.');
    }
    return result;
  }

  bool get isCurrent =>
      _scope.isCurrent() &&
      identical(_scopeNow(), _scope) &&
      identical(_controller.state, _state);

  Map<String, Object?> read() {
    if (!isCurrent) throw StateError('Progress Review selection changed.');
    final snapshot = _state.snapshot!;
    ProgressGoalPhase? phase;
    if (_state.selectedPhaseId != null) {
      for (final row in snapshot.phases) {
        if (row.id == _state.selectedPhaseId &&
            row.version == _state.selectedPhaseVersion &&
            !row.deleted &&
            row.range.key == _state.range.key) {
          phase = row;
        }
      }
      if (phase == null) throw StateError('Progress Review phase changed.');
    } else if (_state.selectedPhaseVersion != null) {
      throw StateError('Progress Review phase changed.');
    }
    final chosen = _state.comparison;
    final comparison = chosen == null
        ? null
        : ProgressComparison.fromSnapshot(snapshot, chosen.start, chosen.end);
    final photos = comparison == null || _state.photoPair.length != 2
        ? <ProgressPhoto>[]
        : progressPhotoPair(
            snapshot: snapshot,
            firstDate: comparison.start,
            secondDate: comparison.end,
            firstId: _state.photoPair.first.id,
            secondId: _state.photoPair.last.id,
          );
    Map<String, Object?>? metric(ProgressDailyMetric? row) =>
        row == null || row.deleted
        ? null
        : {
            'id': row.id,
            'date': row.date.value,
            'version': row.version,
            'timezone_snapshot': row.timezoneSnapshot,
            'weight_hundredths_kg': row.weight?.hundredths,
            'waist_hundredths_cm': row.waist?.hundredths,
          };
    final result = <String, Object?>{
      'contract': 'noura-m3-review-source-v1',
      'owner_id': snapshot.ownerId,
      'revision': snapshot.revision,
      'selection': {
        'phase_id': phase?.id,
        'phase_version': phase?.version,
        'from': snapshot.range.start.value,
        'to': snapshot.range.end.value,
      },
      'metrics': [
        for (final row in snapshot.metrics)
          if (!row.deleted) metric(row),
      ],
      'comparison': comparison == null
          ? null
          : {
              'from': comparison.start.value,
              'to': comparison.end.value,
              'start_record': metric(comparison.startRecord),
              'end_record': metric(comparison.endRecord),
              'weight_delta_hundredths_kg': comparison.weightDelta,
              'waist_delta_hundredths_cm': comparison.waistDelta,
            },
      'photo_pair': [
        for (final row in photos)
          {'id': row.id, 'date': row.date.value, 'version': row.version},
      ],
      'has_complete_photo_pair': photos.length == 2,
      'atomic_with_other_domains': false,
    };
    if (!isCurrent) throw StateError('Progress Review selection changed.');
    return _freeze(result) as Map<String, Object?>;
  }

  @override
  String toString() => 'ProgressReviewProjection(redacted)';
}

Object? _freeze(Object? value) {
  if (value is Map<String, Object?>) {
    return Map<String, Object?>.unmodifiable({
      for (final entry in value.entries) entry.key: _freeze(entry.value),
    });
  }
  if (value is List) return List<Object?>.unmodifiable(value.map(_freeze));
  return value;
}
