import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../domain/workout.dart';
import '../domain/workout_summary.dart';
import 'workout_session_controller.dart';

/// Completed history only. Read dates are not restricted by the write window.
final class WorkoutHistoryScope {
  WorkoutHistoryScope({this.from, this.to, this.exerciseId}) {
    if ((from == null) != (to == null) ||
        (from != null && from!.compareTo(to!) > 0) ||
        (exerciseId != null &&
            (exerciseId!.trim().isEmpty ||
                exerciseId != exerciseId!.trim() ||
                exerciseId!.length > 160))) {
      throw const FormatException('Khoảng ngày hoặc ID bài tập không hợp lệ.');
    }
  }

  final WorkoutDate? from;
  final WorkoutDate? to;
  final String? exerciseId;
  String get canonicalKey => jsonEncode({
    'status': 'completed',
    'from': from?.value,
    'to': to?.value,
    'exercise_id': exerciseId,
  });

  bool contains(WorkoutSession session) =>
      session.status == WorkoutStatus.completed &&
      (from == null || session.date.compareTo(from!) >= 0) &&
      (to == null || session.date.compareTo(to!) <= 0) &&
      (exerciseId == null ||
          session.exercises.any((e) => e.exerciseId == exerciseId));
}

/// Proposed gateway contract. A real backend must provide one consistent
/// snapshot/count across pages, bind the authenticated session and validate each
/// complete nested session. Echoed metadata alone does not prove completeness.
abstract interface class WorkoutHistoryGateway {
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  });
}

final class WorkoutHistoryPage {
  WorkoutHistoryPage({
    required this.ownerId,
    required this.scopeKey,
    required this.snapshotId,
    required this.requestCursor,
    required this.nextCursor,
    required this.totalSessions,
    required List<WorkoutSession> sessions,
  }) : sessions = List.unmodifiable(sessions);

  final String ownerId;
  final String scopeKey;
  final String snapshotId;
  final String? requestCursor;
  final String? nextCursor;
  final int totalSessions;
  final List<WorkoutSession> sessions;
}

/// Date descending, audit time descending, stable session ID ascending.
int compareWorkoutHistory(WorkoutSession a, WorkoutSession b) {
  var result = b.date.compareTo(a.date);
  if (result == 0) result = b.createdAt.compareTo(a.createdAt);
  if (result == 0) result = a.id.compareTo(b.id);
  return result;
}

enum WorkoutHistoryPhase { locked, unavailable, loading, ready, failed }

final class WorkoutHistoryState {
  WorkoutHistoryState({
    required this.phase,
    required this.scope,
    List<WorkoutSession> sessions = const [],
    this.summary,
    this.receivedSessions = 0,
    this.message,
  }) : sessions = List.unmodifiable(sessions);

  final WorkoutHistoryPhase phase;
  final WorkoutHistoryScope scope;
  final List<WorkoutSession> sessions;
  final WorkoutSummary? summary;
  final int receivedSessions;
  final String? message;
}

/// Publishes rows/totals atomically only after complete validated pagination.
/// Fake gateway implementations belong in tests, never a production fallback.
final class WorkoutHistoryController extends ChangeNotifier {
  WorkoutHistoryController({
    required this.gateway,
    this.pageSize = 50,
    this.maxPages = 100,
    this.maxSessions = 1000,
    this.requestTimeout = const Duration(seconds: 15),
    this.totalTimeout = const Duration(minutes: 1),
  }) {
    if (pageSize < 1 ||
        pageSize > 100 ||
        maxPages < 1 ||
        maxSessions < 1 ||
        requestTimeout <= Duration.zero ||
        totalTimeout <= Duration.zero) {
      throw ArgumentError('Invalid workout history transport limits.');
    }
  }

  final WorkoutHistoryGateway? gateway;
  final int pageSize;
  final int maxPages;
  final int maxSessions;
  final Duration requestTimeout;
  final Duration totalTimeout;
  WorkoutIdentity? _identity;
  int _generation = 0;
  bool _disposed = false;
  WorkoutHistoryState _state = WorkoutHistoryState(
    phase: WorkoutHistoryPhase.locked,
    scope: WorkoutHistoryScope(),
  );
  WorkoutHistoryState get state => _state;

  void _emit(WorkoutHistoryState next) {
    if (_disposed) return;
    _state = next;
    notifyListeners();
  }

  bool _current(int generation, WorkoutIdentity identity) =>
      !_disposed && generation == _generation && identical(_identity, identity);

  Future<void> activate(
    WorkoutIdentity? identity, {
    WorkoutHistoryScope? scope,
  }) {
    if (_disposed) return Future.value();
    _identity = identity;
    return load(scope ?? state.scope);
  }

  Future<void> refresh() => load(state.scope);

  Future<void> load(WorkoutHistoryScope scope) async {
    if (_disposed) return;
    final generation = ++_generation;
    final identity = _identity;
    if (identity == null) {
      _emit(
        WorkoutHistoryState(phase: WorkoutHistoryPhase.locked, scope: scope),
      );
      return;
    }
    final reader = gateway;
    if (reader == null ||
        identity.ownerId.trim().isEmpty ||
        identity.ownerId != identity.ownerId.trim() ||
        identity.sessionKey.trim().isEmpty ||
        identity.sessionKey != identity.sessionKey.trim()) {
      _emit(
        WorkoutHistoryState(
          phase: WorkoutHistoryPhase.unavailable,
          scope: scope,
          message: 'Chưa kết nối nguồn lịch sử tập luyện.',
        ),
      );
      return;
    }
    _emit(
      WorkoutHistoryState(phase: WorkoutHistoryPhase.loading, scope: scope),
    );
    final clock = Stopwatch()..start();
    final rows = <WorkoutSession>[];
    final ids = <String>{};
    final cursors = <String>{};
    String? cursor;
    String? snapshot;
    int? total;
    bool validToken(String value) =>
        value.trim().isNotEmpty &&
        value == value.trim() &&
        value.length <= 1024;
    try {
      for (var pageNumber = 0; ; pageNumber++) {
        if (!_current(generation, identity)) return;
        if (pageNumber >= maxPages) throw const _HistoryLimit();
        final remaining = totalTimeout - clock.elapsed;
        if (remaining <= Duration.zero) {
          throw TimeoutException('History timeout');
        }
        final page = await reader
            .readPage(
              identity: identity,
              scope: scope,
              limit: pageSize,
              cursor: cursor,
              snapshotId: snapshot,
            )
            .timeout(remaining < requestTimeout ? remaining : requestTimeout);
        if (!_current(generation, identity)) return;
        if (page.ownerId != identity.ownerId ||
            page.scopeKey != scope.canonicalKey ||
            page.requestCursor != cursor ||
            !validToken(page.snapshotId) ||
            (snapshot != null && snapshot != page.snapshotId) ||
            page.totalSessions < 0 ||
            (total != null && total != page.totalSessions) ||
            page.sessions.length > pageSize) {
          throw const FormatException('Invalid history page binding');
        }
        if (page.totalSessions > maxSessions) throw const _HistoryLimit();
        snapshot = page.snapshotId;
        total = page.totalSessions;
        for (final session in page.sessions) {
          if (session.ownerId != identity.ownerId ||
              !scope.contains(session) ||
              !ids.add(session.id) ||
              (rows.isNotEmpty &&
                  compareWorkoutHistory(rows.last, session) >= 0)) {
            throw const FormatException('Invalid history row');
          }
          rows.add(session);
        }
        if (rows.length > total || rows.length > maxSessions) {
          throw const FormatException('Invalid history count');
        }
        final next = page.nextCursor;
        if (next == null) {
          if (rows.length != total) {
            throw const FormatException('Incomplete history');
          }
          final summary = WorkoutSummary.calculate(
            ownerId: identity.ownerId,
            sessions: rows,
            from: scope.from,
            to: scope.to,
            exerciseId: scope.exerciseId,
          );
          _emit(
            WorkoutHistoryState(
              phase: WorkoutHistoryPhase.ready,
              scope: scope,
              sessions: rows,
              summary: summary,
              receivedSessions: rows.length,
            ),
          );
          return;
        }
        if (!validToken(next) ||
            !cursors.add(next) ||
            page.sessions.isEmpty ||
            rows.length >= total) {
          throw const FormatException('Invalid history cursor');
        }
        cursor = next;
        _emit(
          WorkoutHistoryState(
            phase: WorkoutHistoryPhase.loading,
            scope: scope,
            receivedSessions: rows.length,
          ),
        );
      }
    } catch (error) {
      if (!_current(generation, identity)) return;
      _emit(
        WorkoutHistoryState(
          phase: WorkoutHistoryPhase.failed,
          scope: scope,
          message: error is _HistoryLimit
              ? 'Lịch sử vượt giới hạn tải an toàn. Hãy chọn khoảng ngày hẹp hơn.'
              : 'Chưa tải được lịch sử đầy đủ. Hãy thử tải lại.',
        ),
      );
    } finally {
      clock.stop();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _identity = null;
    super.dispose();
  }
}

final class _HistoryLimit implements Exception {
  const _HistoryLimit();
}
