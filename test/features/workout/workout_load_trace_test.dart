import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/data/workout_load_trace.dart';

void main() {
  test(
    'trace records only typed states and preserves results and failures',
    () async {
      final events = <(WorkoutLoadStep, WorkoutLoadOutcome, int)>[];
      final trace = WorkoutLoadTrace(
        sink: (step, outcome, ms) => events.add((step, outcome, ms)),
      );
      expect(await trace.run(WorkoutLoadStep.catalog, () async => 42), 42);
      final error = StateError('synthetic-password-token-owner-body');
      await expectLater(
        trace.run(WorkoutLoadStep.profileBefore, () async => throw error),
        throwsA(same(error)),
      );
      await expectLater(
        trace.run(
          WorkoutLoadStep.binding,
          () async => throw TimeoutException('synthetic-secret'),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(events.map((e) => e.$2), [
        WorkoutLoadOutcome.started,
        WorkoutLoadOutcome.passed,
        WorkoutLoadOutcome.started,
        WorkoutLoadOutcome.rejected,
        WorkoutLoadOutcome.started,
        WorkoutLoadOutcome.timeout,
      ]);
      expect(events.every((e) => e.$3 >= 0), isTrue);
      expect(events.toString(), isNot(contains('synthetic')));
    },
  );

  test(
    'throwing diagnostic sink cannot alter a success or swallow a failure',
    () async {
      final trace = WorkoutLoadTrace(
        sink: (_, _, _) => throw StateError('sink failed'),
      );
      expect(await trace.run(WorkoutLoadStep.catalog, () async => 7), 7);
      final failure = StateError('must propagate');
      await expectLater(
        trace.run(WorkoutLoadStep.catalog, () async => throw failure),
        throwsA(same(failure)),
      );
    },
  );
}
