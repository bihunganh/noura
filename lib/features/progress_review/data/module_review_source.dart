import 'dart:convert';
import '../domain/nutrition_adherence.dart';
import '../../nutrition_diary/data/nutrition_diary_reader.dart';
import '../../nutrition_diary/domain/nutrition_diary_read.dart';
import '../../progress/domain/progress.dart';
import '../../workout/application/workout_history_controller.dart';
import '../../workout/application/workout_session_controller.dart';
import '../../workout/domain/workout.dart';
import '../domain/progress_review.dart';

/// Host-issued request/session lease. Not authentication, and contains no token.
final class ReviewModuleLease {
  ReviewModuleLease({
    required this.request,
    required this.owner,
    required this.isCurrent,
  });
  final ReviewRequest request;
  final String owner;
  final bool Function() isCurrent;
  void requireCurrent(ReviewRequest r) {
    if (!identical(request, r) || owner != r.selection.owner || !isCurrent()) {
      throw StateError('Review module lease revoked or mismatched.');
    }
  }
}

/// One immutable, exact-count M1 day capture; create a fresh source per day/load.
/// Binds the exact parent lease and logical date, including complete-empty days.
/// The app obtains this from the exact response in captureDay.
final class ReviewNutritionDayLease {
  ReviewNutritionDayLease({
    required this.lease,
    required this.date,
    required this.source,
    required this.session,
    required this.currentSession,
    required this.revision,
    required this.loadedAt,
    required this.expectedRows,
    required this.isCurrent,
  });
  final ReviewModuleLease lease;
  final String date;
  final NutritionDiaryPageSource source;
  final NutritionDiarySession session;
  final CurrentNutritionDiarySession currentSession;
  final String revision;
  final DateTime loadedAt;
  final int expectedRows;
  final bool Function() isCurrent;
}

final class ReviewWorkoutLease {
  ReviewWorkoutLease({
    required this.lease,
    required this.expectedSnapshotId,
    required this.gateway,
    required this.identity,
    required this.loadedAt,
    required this.isCurrent,
  });
  final ReviewModuleLease lease;
  final String expectedSnapshotId;
  final WorkoutHistoryGateway gateway;
  final WorkoutIdentity identity;
  final DateTime loadedAt;
  final bool Function() isCurrent;
}

/// Capture snapshot and M3 projection from exactly the same controller state.
/// complete must originate in verified gateway evidence, not a UI assumption.
final class ReviewProgressLease {
  ReviewProgressLease({
    required this.lease,
    required this.snapshot,
    required this.readProjection,
    required this.loadedAt,
    required this.complete,
    required this.isCurrent,
  });
  final ReviewModuleLease lease;
  final ProgressSnapshot snapshot;
  final Map<String, Object?> Function() readProjection;
  final DateTime loadedAt;
  final bool complete;
  final bool Function() isCurrent;
}

/// Ports only. This file has no SDK client, route/provider or network transport.
abstract interface class ReviewModulePorts {
  ReviewModuleLease capture(ReviewRequest request);
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  );
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease);
  Future<ReviewProgressLease> progressProjection(ReviewModuleLease lease);
}

final class ModuleReviewSource implements ReviewSource {
  ModuleReviewSource({
    required this.ports,
    required this.maxNutritionDays,
    this.goalReader,
    this.nutritionDayTimeout = const Duration(seconds: 15),
    this.captureTimeout = const Duration(seconds: 15),
  }) {
    if (maxNutritionDays < 1 ||
        nutritionDayTimeout <= Duration.zero ||
        captureTimeout <= Duration.zero) {
      throw ArgumentError('Invalid Review transport budget.');
    }
  }
  final ReviewModulePorts ports;
  final Future<GoalHistory> Function(ReviewModuleLease)? goalReader;
  // Explicit transport budget supplied by host, not a business date restriction.
  final int maxNutritionDays;
  final Duration nutritionDayTimeout;
  final Duration captureTimeout;

  @override
  Future<ReviewRead<List<NutritionDiarySnapshot>>> nutrition(
    ReviewRequest r,
  ) async {
    final lease = ports.capture(r)..requireCurrent(r);
    if (r.selection.selectedDays > maxNutritionDays) {
      throw StateError('Nutrition range exceeds the configured read budget.');
    }
    final rows = <NutritionDiarySnapshot>[], ids = <String>{};
    final revisions = <String, String>{};
    final captures = <void Function()>[];
    NutritionDiarySession? generation;
    DateTime? earliest;
    var date = DateTime.parse('${r.selection.range.start}T00:00:00Z');
    for (var day = 0; day < r.selection.selectedDays; day++) {
      lease.requireCurrent(r);
      final key = date.toIso8601String().split('T').first;
      final capture = await ports
          .nutritionDay(lease, key)
          .timeout(captureTimeout);
      void require() {
        lease.requireCurrent(r);
        if (!identical(capture.lease, lease) ||
            capture.date != key ||
            !capture.isCurrent() ||
            !identical(capture.currentSession(), capture.session) ||
            capture.session.ownerId != lease.owner ||
            capture.revision.trim().isEmpty ||
            !capture.loadedAt.isUtc ||
            capture.expectedRows < 0 ||
            capture.expectedRows >
                NutritionDiaryReader.pageSize * NutritionDiaryReader.maxPages) {
          throw StateError('Nutrition day capture invalid.');
        }
      }

      require();
      if (generation != null && !identical(generation, capture.session)) {
        throw StateError('Nutrition session generation changed across days.');
      }
      generation ??= capture.session;
      captures.add(require);
      var open = true;
      void requireReader() {
        if (!open) throw StateError('Nutrition day reader closed.');
        require();
      }

      final reader = NutritionDiaryReader(
        source: _DaySource(capture.source, requireReader),
        currentSession: () {
          requireReader();
          return capture.session;
        },
      );
      final NutritionDiaryDay result;
      try {
        result = await reader
            .readDay(session: capture.session, date: key)
            .timeout(nutritionDayTimeout);
      } finally {
        open = false;
      }
      require();
      final received = result.groups.values.expand((v) => v).toList();
      if (received.length != capture.expectedRows) {
        throw StateError('Nutrition exact count mismatch.');
      }
      for (final row in received) {
        if (!ids.add(row.id)) {
          throw StateError('Duplicate nutrition ID across days.');
        }
        rows.add(row);
      }
      revisions[key] = capture.revision;
      if (earliest == null || capture.loadedAt.isBefore(earliest)) {
        earliest = capture.loadedAt;
      }
      date = date.add(const Duration(days: 1));
    }
    lease.requireCurrent(r);
    GoalHistory? goals;
    if (goalReader != null && rows.isNotEmpty) {
      try {
        goals = await goalReader!(lease).timeout(captureTimeout);
      } catch (_) {
        // Target transport failure does not invalidate complete diary facts.
        goals = null;
      }
    }
    lease.requireCurrent(r);
    for (final require in captures) {
      require();
    }
    final read = ReviewRead(
      request: r,
      value: List<NutritionDiarySnapshot>.unmodifiable(rows),
      goals: goals,
      revision:
          'm1-day-vector:${jsonEncode(revisions)}'
          '${goals == null ? "" : "|goals:${goals.revision}"}',
      loadedAt: earliest!,
      complete: true,
      rowCount: rows.length,
    );
    ReviewNutrition.calculate(r, read);
    return read;
  }

  @override
  Future<ReviewRead<List<WorkoutSession>>> workout(ReviewRequest r) async {
    final lease = ports.capture(r)..requireCurrent(r);
    final capture = await ports.workoutHistory(lease).timeout(captureTimeout);
    void require() {
      lease.requireCurrent(r);
      if (!identical(capture.lease, lease) ||
          !capture.isCurrent() ||
          capture.identity.ownerId != lease.owner ||
          capture.expectedSnapshotId.isEmpty ||
          capture.expectedSnapshotId != capture.expectedSnapshotId.trim() ||
          capture.expectedSnapshotId.length > 1024 ||
          !capture.loadedAt.isUtc) {
        throw StateError('Workout capture invalid.');
      }
    }

    require();
    final gateway = _HistorySource(
      capture.gateway,
      require,
      capture.expectedSnapshotId,
    );
    final controller = WorkoutHistoryController(gateway: gateway);
    try {
      final scope = WorkoutHistoryScope(
        from: WorkoutDate.parse(r.selection.range.start.value),
        to: WorkoutDate.parse(r.selection.range.end.value),
      );
      await controller.activate(capture.identity, scope: scope);
      require();
      final state = controller.state;
      if (state.phase != WorkoutHistoryPhase.ready ||
          gateway.snapshot == null) {
        throw StateError('Workout complete read unavailable.');
      }
      final read = ReviewRead(
        request: r,
        value: state.sessions,
        revision: gateway.snapshot!,
        loadedAt: capture.loadedAt,
        complete: true,
        rowCount: state.sessions.length,
      );
      reviewWorkout(r, read);
      return read;
    } finally {
      gateway.closed = true;
      controller.dispose();
    }
  }

  @override
  Future<ReviewRead<ProgressSnapshot>> progress(ReviewRequest r) async {
    final lease = ports.capture(r)..requireCurrent(r);
    final capture = await ports
        .progressProjection(lease)
        .timeout(captureTimeout);
    void require() {
      lease.requireCurrent(r);
      if (!identical(capture.lease, lease) ||
          !capture.isCurrent() ||
          !capture.complete ||
          !capture.loadedAt.isUtc) {
        throw StateError('Progress capture unavailable.');
      }
    }

    require();
    final s = capture.snapshot;
    final read = ReviewRead(
      request: r,
      value: s,
      revision: s.revision,
      loadedAt: capture.loadedAt,
      complete: true,
      rowCount: s.metrics.length + s.photos.length + s.phases.length,
    );
    final projected = ReviewProgress.calculate(r, read);
    final wire = capture.readProjection();
    require();
    // Compare the exact public M3 projection schema against the captured typed
    // snapshot and explicit selection. Unknown fields (including private URLs)
    // and stale endpoints/phase/metrics are rejected, never copied to Review.
    if (!_equal(wire, _expectedProjection(r, projected))) {
      throw StateError('Progress projection and snapshot differ.');
    }
    require();
    return read;
  }
}

final class _DaySource implements NutritionDiaryPageSource {
  _DaySource(this.source, this.require);
  final NutritionDiaryPageSource source;
  final void Function() require;
  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    require();
    final page = await source.readPage(
      ownerId: ownerId,
      date: date,
      offset: offset,
      limit: limit,
    );
    require();
    // Match M1's SDK source boundary: preserve original decimal tokens.
    for (final row in page.rows) {
      for (final field in const [
        'quantity_grams',
        'calories_snapshot',
        'protein_snapshot',
        'carbohydrate_snapshot',
        'fat_snapshot',
      ]) {
        if (row[field] is! String) {
          throw StateError('Nutrition saved decimal text required.');
        }
      }
    }
    return page;
  }
}

final class _HistorySource implements WorkoutHistoryGateway {
  _HistorySource(this.source, this.require, this.expectedSnapshotId);
  final WorkoutHistoryGateway source;
  final void Function() require;
  final String expectedSnapshotId;
  bool closed = false;
  String? snapshot;
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) async {
    if (closed) throw StateError('History reader closed.');
    require();
    final page = await source.readPage(
      identity: identity,
      scope: scope,
      limit: limit,
      cursor: cursor,
      snapshotId: snapshotId,
    );
    if (closed) throw StateError('History reader closed.');
    require();
    if (page.snapshotId != expectedSnapshotId) {
      throw StateError('Workout snapshot differs from captured metadata.');
    }
    snapshot ??= page.snapshotId;
    return page;
  }
}

Map<String, Object?>? _metric(ProgressDailyMetric? row) =>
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

Map<String, Object?> _expectedProjection(ReviewRequest r, ReviewProgress p) {
  final s = p.snapshot, c = p.comparison, phase = r.selection.phase;
  return {
    'contract': 'noura-m3-review-source-v1',
    'owner_id': s.ownerId,
    'revision': s.revision,
    'selection': {
      'phase_id': phase?.id,
      'phase_version': phase?.version,
      'from': s.range.start.value,
      'to': s.range.end.value,
    },
    'metrics': [
      for (final row in s.metrics)
        if (!row.deleted) _metric(row),
    ],
    'comparison': c == null
        ? null
        : {
            'from': c.start.value,
            'to': c.end.value,
            'start_record': _metric(c.startRecord),
            'end_record': _metric(c.endRecord),
            'weight_delta_hundredths_kg': c.weightDelta,
            'waist_delta_hundredths_cm': c.waistDelta,
          },
    'photo_pair': [
      for (final photo in p.photos)
        {'id': photo.id, 'date': photo.date.value, 'version': photo.version},
    ],
    'has_complete_photo_pair': p.photos.length == 2,
    'atomic_with_other_domains': false,
  };
}

bool _equal(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _equal(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_equal(a[i], b[i])) return false;
    }
    return true;
  }
  return a.runtimeType == b.runtimeType && a == b;
}
