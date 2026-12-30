import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/data/module_review_source.dart';
import 'package:noura/features/progress_review/data/workout_review_capture.dart';
import 'package:noura/features/progress_review/domain/progress_review.dart';
import 'package:noura/features/progress_review/presentation/progress_review_page.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'module_adapter_fixtures.dart';
import 'review_test_support.dart';

class RecordingHistory extends FixtureHistoryGateway {
  RecordingHistory(super.rows);
  final requests = <({String? cursor, String? snapshot, int limit})>[];
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) {
    requests.add((cursor: cursor, snapshot: snapshotId, limit: limit));
    return super.readPage(
      identity: identity,
      scope: scope,
      limit: limit,
      cursor: cursor,
      snapshotId: snapshotId,
    );
  }
}

/// Test uses the existing module fixture transport, but the actual M4 capture
/// bridge obtains its metadata and buffered first page from that gateway.
class WorkoutBridgePorts extends FixtureModulePorts {
  WorkoutBridgePorts(super.index);
  @override
  Future<ReviewWorkoutLease> workoutHistory(ReviewModuleLease lease) async {
    final rows = (await mock(index).workout(lease.request)).value.toList()
      ..sort(compareWorkoutHistory);
    return captureReviewWorkoutHistory(
      lease: lease,
      gateway: history ??= RecordingHistory(rows),
      identity: WorkoutIdentity(i['owner'] as String, 'synthetic-session'),
      isCurrent: () => workoutCurrent,
      observationClock: () => now,
    );
  }
}

void main() {
  ModuleReviewSource source(WorkoutBridgePorts p) =>
      ModuleReviewSource(ports: p, maxNutritionDays: 31);
  WorkoutHistoryScope scope(ReviewRequest r) => WorkoutHistoryScope(
    from: WorkoutDate.parse(r.selection.range.start.value),
    to: WorkoutDate.parse(r.selection.range.end.value),
  );
  final identity = WorkoutIdentity('A', 'synthetic-session');

  for (var i = 0; i < 6; i++) {
    test(
      'R0${i + 1}: M2 gateway capture feeds the existing Review reader',
      () async {
        final p = WorkoutBridgePorts(i);
        final c = ReviewController(source(p));
        addTearDown(c.dispose);
        await c.select(mock(i).selection);
        final w = c.workout.value!, e = fixtures()[p.index]['expected'] as Map;
        expect(w.sessionCount, e['workout_sessions']);
        expect(w.workingSets, e['working_sets']);
        expect(w.externalVolumeHundredths, e['external_volume_hundredths']);
        expect(
          w.perExercise.isEmpty
              ? null
              : {
                  'load_hundredths':
                      w.perExercise.values.single.best.set.load?.hundredths,
                  'reps': w.perExercise.values.single.best.set.reps,
                },
          e['range_PR'],
        );
        expect(
          c.workout.status,
          i == 2 || i == 5 ? ReviewStatus.empty : ReviewStatus.ready,
        );
        expect(c.workout.revision, 'fixture-workout-snapshot');
        expect(p.history!.calls, 1);
      },
    );
  }

  test(
    'first page is replayed once; later pages keep exactly the source snapshot',
    () async {
      final r = ReviewRequest(mock(0).selection);
      final original = (await mock(0).workout(r)).value.single;
      final history = RecordingHistory([
        WorkoutSession(
          id: 'later',
          ownerId: 'A',
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: original.timezoneIana,
          createdAt: original.createdAt,
          status: original.status,
          exercises: original.exercises,
        ),
        original,
      ]);
      final p = WorkoutBridgePorts(0)..history = history;
      final read = await source(p).workout(r);
      expect(history.requests, [
        (cursor: null, snapshot: null, limit: 50),
        (cursor: '1', snapshot: 'fixture-workout-snapshot', limit: 50),
      ]);
      expect(history.calls, 2); // No second initial read opens a new snapshot.
      expect(read.loadedAt, p.now);
      expect(read.rowCount, 2);
      expect(reviewWorkout(r, read).externalVolumeHundredths, 20000);
    },
  );

  test(
    'observation stamp is taken only after a page arrives, never before',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final history = RecordingHistory((await mock(0).workout(r)).value);
      final gate = Completer<void>();
      history.beforePage = () => gate.future;
      var clocks = 0;
      final pending = captureReviewWorkoutHistory(
        lease: p.capture(r),
        gateway: history,
        identity: identity,
        isCurrent: () => true,
        observationClock: () {
          clocks++;
          return p.now;
        },
      );
      await Future<void>.delayed(Duration.zero);
      expect(clocks, 0);
      gate.complete();
      final captured = await pending;
      expect(clocks, 1);
      expect(captured.loadedAt, p.now);
      expect(captured.expectedSnapshotId, 'fixture-workout-snapshot');
    },
  );

  for (final fault in [
    'owner',
    'scope',
    'cursor',
    'snapshot',
    'count',
    'clock',
  ]) {
    test('capture rejects invalid first-page binding: $fault', () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final history = RecordingHistory((await mock(0).workout(r)).value);
      history.alter = (v) => WorkoutHistoryPage(
        ownerId: fault == 'owner' ? 'B' : v.ownerId,
        scopeKey: fault == 'scope' ? 'wrong' : v.scopeKey,
        requestCursor: fault == 'cursor' ? 'wrong' : v.requestCursor,
        snapshotId: fault == 'snapshot' ? ' ' : v.snapshotId,
        totalSessions: fault == 'count' ? 0 : v.totalSessions,
        nextCursor: v.nextCursor,
        sessions: v.sessions,
      );
      await expectLater(
        captureReviewWorkoutHistory(
          lease: p.capture(r),
          gateway: history,
          identity: identity,
          isCurrent: () => true,
          observationClock: () =>
              fault == 'clock' ? DateTime(2026, 12, 11) : p.now,
        ),
        throwsStateError,
      );
    });
  }

  test(
    'capturing the first page does not certify a short/incomplete history',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      p.history = RecordingHistory((await mock(0).workout(r)).value)
        ..alter = (v) => changeHistory(v, count: 2);
      await expectLater(source(p).workout(r), throwsStateError);
      expect(p.history!.calls, 1);
    },
  );

  test(
    'captured gateway refuses identity/range changes and a second initial read',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value);
      final c = await captureReviewWorkoutHistory(
        lease: p.capture(r),
        gateway: h,
        identity: identity,
        isCurrent: () => true,
        observationClock: () => p.now,
      );
      Future<WorkoutHistoryPage> initial(
        WorkoutIdentity id,
        WorkoutHistoryScope s,
      ) => c.gateway.readPage(
        identity: id,
        scope: s,
        limit: 50,
        cursor: null,
        snapshotId: null,
      );
      await expectLater(
        initial(WorkoutIdentity('A', identity.sessionKey), scope(r)),
        throwsStateError,
      );
      await expectLater(
        initial(identity, WorkoutHistoryScope()),
        throwsStateError,
      );
      await initial(identity, scope(r));
      await expectLater(initial(identity, scope(r)), throwsStateError);
      expect(h.calls, 1);
    },
  );

  test(
    'session revocation during capture prevents both stamp and publication',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value),
          gate = Completer<void>();
      h.beforePage = () => gate.future;
      var clocks = 0;
      final pending = captureReviewWorkoutHistory(
        lease: p.capture(r),
        gateway: h,
        identity: identity,
        isCurrent: () => true,
        observationClock: () {
          clocks++;
          return p.now;
        },
      );
      final checked = expectLater(pending, throwsStateError);
      await Future<void>.delayed(Duration.zero);
      p.epoch = Object();
      gate.complete();
      await checked;
      expect(clocks, 0);
    },
  );

  test(
    'timeout discards late first page; no observation or subsequent read',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value),
          gate = Completer<void>();
      h.beforePage = () => gate.future;
      var clocks = 0;
      await expectLater(
        captureReviewWorkoutHistory(
          lease: p.capture(r),
          gateway: h,
          identity: identity,
          isCurrent: () => true,
          timeout: const Duration(milliseconds: 20),
          observationClock: () {
            clocks++;
            return p.now;
          },
        ),
        throwsA(isA<TimeoutException>()),
      );
      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(clocks, 0);
      expect(h.calls, 1);
    },
  );

  test(
    'capture current predicate becomes false when its parent request is revoked',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value);
      final c = await captureReviewWorkoutHistory(
        lease: p.capture(r),
        gateway: h,
        identity: identity,
        isCurrent: () => true,
        observationClock: () => p.now,
      );
      expect(c.isCurrent(), isTrue);
      p.epoch = Object();
      expect(c.isCurrent(), isFalse);
      await expectLater(
        c.gateway.readPage(
          identity: identity,
          scope: scope(r),
          limit: 50,
          cursor: null,
          snapshotId: null,
        ),
        throwsStateError,
      );
      expect(h.calls, 1);
    },
  );

  for (final when in ['before', 'after']) {
    test(
      'SDK session revoked $when capture cannot release the buffered page',
      () async {
        final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
        final h = RecordingHistory((await mock(0).workout(r)).value);
        var sdkCurrent = when != 'before';
        final pending = captureReviewWorkoutHistory(
          lease: p.capture(r),
          gateway: h,
          identity: identity,
          isCurrent: () => sdkCurrent,
          observationClock: () => p.now,
        );
        if (when == 'before') {
          await expectLater(pending, throwsStateError);
          expect(h.calls, 0);
        } else {
          final c = await pending;
          sdkCurrent = false;
          expect(c.isCurrent(), isFalse);
          await expectLater(
            c.gateway.readPage(
              identity: identity,
              scope: scope(r),
              limit: 50,
              cursor: null,
              snapshotId: null,
            ),
            throwsStateError,
          );
          expect(h.calls, 1);
        }
      },
    );
  }

  test(
    'disposed source predicate fails closed without throwing from current hint',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value);
      var disposed = false;
      final c = await captureReviewWorkoutHistory(
        lease: p.capture(r),
        gateway: h,
        identity: identity,
        observationClock: () => p.now,
        isCurrent: () {
          if (disposed) {
            throw StateError('synthetic disposed source');
          }
          return true;
        },
      );
      disposed = true;
      expect(c.isCurrent(), isFalse);
      await expectLater(
        c.gateway.readPage(
          identity: identity,
          scope: scope(r),
          limit: 50,
          cursor: null,
          snapshotId: null,
        ),
        throwsStateError,
      );
      expect(h.calls, 1);
    },
  );

  test(
    'revocation in the observation callback prevents capture publication',
    () async {
      final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
      final h = RecordingHistory((await mock(0).workout(r)).value);
      await expectLater(
        captureReviewWorkoutHistory(
          lease: p.capture(r),
          gateway: h,
          identity: identity,
          isCurrent: () => true,
          observationClock: () {
            p.epoch = Object();
            return p.now;
          },
        ),
        throwsStateError,
      );
      expect(h.calls, 1);
    },
  );

  Future<RecordingHistory> twoRows(ReviewRequest r) async {
    final row = (await mock(0).workout(r)).value.single;
    return RecordingHistory([
      WorkoutSession(
        id: 'later-review',
        ownerId: 'A',
        date: WorkoutDate.parse('2026-12-03'),
        timezoneIana: row.timezoneIana,
        createdAt: row.createdAt,
        status: row.status,
        exercises: row.exercises,
      ),
      row,
    ]);
  }

  for (final fault in ['count', 'revision', 'session', 'expired']) {
    test(
      'second page $fault change rejects the entire captured history',
      () async {
        final p = WorkoutBridgePorts(0), r = ReviewRequest(mock(0).selection);
        final h = await twoRows(r);
        p.history = h;
        h.alter = (page) {
          if (page.requestCursor == null) return page;
          if (fault == 'expired') {
            throw StateError('synthetic source snapshot expired');
          }
          if (fault == 'session') {
            p.workoutCurrent = false;
            return page;
          }
          return changeHistory(
            page,
            count: fault == 'count' ? 3 : null,
            revision: fault == 'revision' ? 'changed-source-snapshot' : null,
          );
        };
        await expectLater(source(p).workout(r), throwsStateError);
        expect(h.calls, 2);
      },
    );
  }

  testWidgets(
    'Review shows gateway-backed Workout even when Nutrition metadata is unavailable',
    (tester) async {
      final p = WorkoutBridgePorts(0)
        ..dayCapture = (_, d) => changeDay(d, count: 999);
      final c = ReviewController(source(p));
      addTearDown(c.dispose);
      await c.select(mock(0).selection);
      tester.view.physicalSize = const Size(1100, 2600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          home: ProgressReviewPage(controller: c, choices: const {}),
        ),
      );
      expect(
        find.text('Không tải được dữ liệu đầy đủ; thử lại lựa chọn'),
        findsOneWidget,
      );
      expect(find.text('Buổi đã ghi hoàn tất: 1'), findsOneWidget);
      expect(find.text('Volume tải ngoài: 100.00 kg·rep'), findsOneWidget);
      expect(find.textContaining('10.00 kg × 10 reps'), findsOneWidget);
      expect(p.history!.calls, 1);
    },
  );
}
