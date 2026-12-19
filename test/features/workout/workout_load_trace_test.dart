import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/data/workout_load_trace.dart';

void main() {
  test(
    'Debug startup trace exposes only enum names and milliseconds, even on error',
    () async {
      final lines = <String>[];
      const trace = WorkoutLoadTrace();
      await runZoned(
        () async {
          await trace.run(
            WorkoutLoadStep.timezoneRead,
            () async => 'private response',
          );
          try {
            await trace.run(
              WorkoutLoadStep.totalContext,
              () async => throw TimeoutException('private details'),
            );
          } on TimeoutException {
            /* expected */
          }
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => lines.add(line),
        ),
      );
      if (const bool.fromEnvironment('NOURA_WORKOUT_DIAGNOSTICS')) {
        expect(lines, hasLength(4));
        expect(
          lines,
          everyElement(
            matches(
              RegExp(
                r'^NOURA_WORKOUT_LOAD (timezoneRead|totalContext) (started|passed|timeout) [0-9]+$',
              ),
            ),
          ),
        );
      } else {
        expect(lines, isEmpty);
      }
    },
  );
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
