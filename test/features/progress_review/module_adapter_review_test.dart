import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

class ReplayPorts extends FixtureModulePorts {
  ReplayPorts() : super(0);
  ReviewNutritionDayLease? oldDay;
  ReviewWorkoutLease? oldWorkout;
  ReviewProgressLease? oldProgress;
  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) => oldDay != null && date == '2026-12-01'
      ? Future.value(oldDay)
      : super.nutritionDay(lease, date);
  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) =>
      oldWorkout == null
      ? super.workoutHistory(lease)
      : Future.value(oldWorkout);
  @override
  Future<ReviewProgressLease> progressProjection(ReviewModuleLease lease) =>
      oldProgress == null
      ? super.progressProjection(lease)
      : Future.value(oldProgress);
}

class WrongEmptyDayPorts extends FixtureModulePorts {
  WrongEmptyDayPorts() : super(5);
  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) => super.nutritionDay(lease, '2026-12-02');
}

class DifferentDaySessionsPorts extends FixtureModulePorts {
  DifferentDaySessionsPorts() : super(0);
  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) async {
    final d = await super.nutritionDay(lease, date);
    final generation = NutritionDiarySession('A');
    return ReviewNutritionDayLease(
      lease: d.lease,
      date: d.date,
      source: d.source,
      session: generation,
      currentSession: () => generation,
      revision: d.revision,
      loadedAt: d.loadedAt,
      expectedRows: d.expectedRows,
      isCurrent: () => true,
    );
  }
}

class WaitingCapturePorts extends FixtureModulePorts {
  WaitingCapturePorts(this.domain) : super(0);
  final String domain;
  final gate = Completer<void>();
  int projectionReads = 0;
  @override
  Future<ReviewNutritionDayLease> nutritionDay(
    ReviewModuleLease lease,
    String date,
  ) async {
    if (domain == 'M1') {
      await gate.future;
    }
    return super.nutritionDay(lease, date);
  }

  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) async {
    if (domain == 'M2') {
      await gate.future;
    }
    return super.workoutHistory(lease);
  }

  @override
  Future<ReviewProgressLease> progressProjection(
    ReviewModuleLease lease,
  ) async {
    if (domain == 'M3') {
      await gate.future;
    }
    final c = await super.progressProjection(lease);
    return ReviewProgressLease(
      lease: c.lease,
      snapshot: c.snapshot,
      loadedAt: c.loadedAt,
      complete: c.complete,
      isCurrent: c.isCurrent,
      readProjection: () {
        projectionReads++;
        return c.readProjection();
      },
    );
  }
}

class WrongSnapshotStampPorts extends FixtureModulePorts {
  WrongSnapshotStampPorts() : super(0);
  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) async {
    final c = await super.workoutHistory(lease);
    return ReviewWorkoutLease(
      lease: c.lease,
      gateway: c.gateway,
      identity: c.identity,
      loadedAt: c.loadedAt,
      isCurrent: c.isCurrent,
      expectedSnapshotId: 'metadata-from-other-snapshot',
    );
  }
}

void main() {
  ModuleReviewSource source(ReviewModulePorts p) =>
      ModuleReviewSource(ports: p, maxNutritionDays: 31);
  final rejected = throwsA(
    anyOf(isA<StateError>(), isA<NutritionDiaryReadFailure>()),
  );

  test(
    'M2 rejects revision not matching captured metadata before further pages',
    () async {
      final p = WrongSnapshotStampPorts();
      await expectLater(
        source(p).workout(ReviewRequest(mock(0).selection)),
        rejected,
      );
      expect(p.history!.calls, 1);
    },
  );

  for (final domain in ['M1', 'M2', 'M3']) {
    test(
      '$domain times out pending capture and does not consume late result',
      () async {
        final p = WaitingCapturePorts(domain);
        final s = ModuleReviewSource(
          ports: p,
          maxNutritionDays: 31,
          captureTimeout: const Duration(milliseconds: 20),
        );
        final r = ReviewRequest(mock(0).selection);
        final result = switch (domain) {
          'M1' => s.nutrition(r),
          'M2' => s.workout(r),
          _ => s.progress(r),
        };
        await expectLater(result, throwsA(isA<TimeoutException>()));
        p.gate.complete();
        await Future<void>.delayed(Duration.zero);
        expect(p.days.values.map((v) => v.calls), everyElement(0));
        expect(p.history?.calls ?? 0, 0);
        expect(p.projectionReads, 0);
      },
    );
  }

  for (final fault in ['requestCursor', 'count', 'emptyNext', 'outOfRange']) {
    test('M2 delegates strict page checks: $fault', () async {
      final p = FixtureModulePorts(0);
      final rows = (await mock(
        0,
      ).workout(ReviewRequest(mock(0).selection))).value;
      p.history = FixtureHistoryGateway(rows.toList())
        ..alter = (page) => WorkoutHistoryPage(
          ownerId: page.ownerId,
          scopeKey: page.scopeKey,
          snapshotId: page.snapshotId,
          requestCursor: fault == 'requestCursor'
              ? 'foreign-cursor'
              : page.requestCursor,
          nextCursor: fault == 'emptyNext' ? 'next' : page.nextCursor,
          totalSessions: fault == 'count' ? 2 : page.totalSessions,
          sessions: fault == 'emptyNext' ? [] : page.sessions,
        );
      final selection = mock(0).selection;
      final custom = fault == 'outOfRange'
          ? ReviewSelection(
              owner: 'A',
              range: ProgressRange(selection.range.end, selection.range.end),
            )
          : selection;
      await expectLater(source(p).workout(ReviewRequest(custom)), rejected);
    });
  }

  for (final domain in ['M1', 'M2', 'M3']) {
    test(
      '$domain rejects cached capture from an old request with identical selection',
      () async {
        final p = ReplayPorts(), oldRequest = ReviewRequest(mock(0).selection);
        final oldLease = p.capture(oldRequest);
        if (domain == 'M1') {
          p.oldDay = await p.nutritionDay(oldLease, '2026-12-01');
        }
        if (domain == 'M2') {
          p.oldWorkout = await p.workoutHistory(oldLease);
        }
        if (domain == 'M3') {
          p.oldProgress = await p.progressProjection(oldLease);
        }
        final next = ReviewRequest(oldRequest.selection), s = source(p);
        final result = switch (domain) {
          'M1' => s.nutrition(next),
          'M2' => s.workout(next),
          _ => s.progress(next),
        };
        await expectLater(result, rejected);
      },
    );
  }

  test(
    'M1 rejects empty capture whose declared day differs from requested day',
    () async {
      await expectLater(
        source(
          WrongEmptyDayPorts(),
        ).nutrition(ReviewRequest(mock(5).selection)),
        rejected,
      );
    },
  );

  test(
    'M1 rejects different same-owner session generations across days',
    () async {
      await expectLater(
        source(
          DifferentDaySessionsPorts(),
        ).nutrition(ReviewRequest(mock(0).selection)),
        rejected,
      );
    },
  );
}
