import 'dart:async';

import 'package:flutter/foundation.dart';

enum WorkoutLoadStep {
  totalContext,
  binding,
  timezoneRead,
  calendarRead,
  calendarWitness,
  profileBefore,
  catalog,
  profileAfter,
  workspaceRestore,
}

enum WorkoutLoadOutcome {
  started,
  passed,
  timeout,
  rejected,
  clockMismatch,
  retrying,
}

typedef WorkoutLoadTraceSink =
    void Function(
      WorkoutLoadStep step,
      WorkoutLoadOutcome outcome,
      int elapsedMs,
    );

/// Opt-in debug diagnostics. Only closed enums and elapsed time can reach the
/// sink; no exception, lease, identifier, payload or credential is accepted.
final class WorkoutLoadTrace {
  const WorkoutLoadTrace({this.sink});
  final WorkoutLoadTraceSink? sink;
  static const _enabled =
      kDebugMode && bool.fromEnvironment('NOURA_WORKOUT_DIAGNOSTICS');

  void emit(
    WorkoutLoadStep step,
    WorkoutLoadOutcome outcome, [
    int elapsedMs = 0,
  ]) {
    try {
      if (sink != null) {
        sink!(step, outcome, elapsedMs);
      } else if (_enabled) {
        debugPrintSynchronously(
          'NOURA_WORKOUT_LOAD ${step.name} ${outcome.name} $elapsedMs',
        );
      }
    } catch (_) {
      // Diagnostics must never change authorization or operation results.
    }
  }

  Future<T> run<T>(WorkoutLoadStep step, Future<T> Function() action) async {
    final watch = Stopwatch()..start();
    emit(step, WorkoutLoadOutcome.started);
    try {
      final result = await action();
      emit(step, WorkoutLoadOutcome.passed, watch.elapsedMilliseconds);
      return result;
    } on TimeoutException {
      emit(step, WorkoutLoadOutcome.timeout, watch.elapsedMilliseconds);
      rethrow;
    } catch (_) {
      emit(step, WorkoutLoadOutcome.rejected, watch.elapsedMilliseconds);
      rethrow;
    }
  }
}
