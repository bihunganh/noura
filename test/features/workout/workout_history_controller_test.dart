import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';

import 'workout_domain_test.dart' as fixtures;

typedef Request = ({
  WorkoutIdentity identity,
  WorkoutHistoryScope scope,
  int limit,
  String? cursor,
  String? snapshotId,
});

final class Reader implements WorkoutHistoryGateway {
  Reader(this.respond);
  final Future<WorkoutHistoryPage> Function(Request) respond;
  final calls = <Request>[];
  @override
  Future<WorkoutHistoryPage> readPage({
    required WorkoutIdentity identity,
    required WorkoutHistoryScope scope,
    required int limit,
    required String? cursor,
    required String? snapshotId,
  }) {
    final call = (
      identity: identity,
      scope: scope,
      limit: limit,
      cursor: cursor,
      snapshotId: snapshotId,
    );
    calls.add(call);
    return respond(call);
  }
}

WorkoutHistoryPage page(
  Request r,
  List<WorkoutSession> rows, {
  int? total,
  String? next,
  String snapshot = 'snapshot',
  String? owner,
  String? key,
}) => WorkoutHistoryPage(
  ownerId: owner ?? r.identity.ownerId,
  scopeKey: key ?? r.scope.canonicalKey,
  snapshotId: snapshot,
  requestCursor: r.cursor,
  nextCursor: next,
  totalSessions: total ?? rows.length,
  sessions: rows,
);

WorkoutSession session(
  String id, {
  String owner = 'A',
  String date = '2026-12-03',
  WorkoutStatus status = WorkoutStatus.completed,
}) => fixtures.session(
  [
    fixtures.exercise('exercise', [fixtures.row('set-$id', '80', 8)]),
  ],
  id: id,
  owner: owner,
  date: date,
  status: status,
);

const a = WorkoutIdentity('A', 'session-a');
const b = WorkoutIdentity('B', 'session-b');

void main() {
  test(
    'scope is explicit, inclusive and permits retained historical reads',
    () {
      final scope = WorkoutHistoryScope(
        from: WorkoutDate.parse('2020-01-01'),
        to: WorkoutDate.parse('2020-01-02'),
        exerciseId: 'exercise',
      );
      expect(scope.contains(session('1', date: '2020-01-01')), isTrue);
      expect(scope.contains(session('2', date: '2020-01-02')), isTrue);
      expect(scope.contains(session('3', date: '2020-01-03')), isFalse);
      expect(scope.canonicalKey, contains('completed'));
      expect(
        () => WorkoutHistoryScope(from: WorkoutDate.parse('2020-01-01')),
        throwsFormatException,
      );
      expect(
        () => WorkoutHistoryScope(
          from: WorkoutDate.parse('2020-01-02'),
          to: WorkoutDate.parse('2020-01-01'),
        ),
        throwsFormatException,
      );
      for (final id in ['', ' exercise', 'exercise ', 'x' * 161]) {
        expect(
          () => WorkoutHistoryScope(exerciseId: id),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'summary filters stable exercise ID without projecting invalid completed sessions',
    () {
      final fixture = fixtures.fixture();
      final summary = WorkoutSummary.calculate(
        ownerId: 'A',
        sessions: [fixture],
        exerciseId: 'ex-a',
      );
      expect(summary.exerciseId, 'ex-a');
      expect(summary.workingSets, 3);
      expect(summary.externalVolumeDecimal, '1865.00');
      expect(summary.sessionCount, 1);
      expect(summary.exerciseCount, 1);
      expect(summary.perExercise.values.single.best.set.load!.decimal, '85.00');
      expect(
        WorkoutSummary.calculate(
          ownerId: 'A',
          sessions: [fixture],
          exerciseId: 'absent',
        ).sessionCount,
        0,
      );
      expect(
        () => WorkoutSummary.calculate(
          ownerId: 'A',
          sessions: [fixture],
          exerciseId: ' ',
        ),
        throwsFormatException,
      );
    },
  );

  test(
    'two-page fixture publishes totals only after completion and pins scope/snapshot',
    () async {
      final end = Completer<WorkoutHistoryPage>();
      final reader = Reader(
        (r) async => r.cursor == null
            ? page(r, [fixtures.fixture()], total: 2, next: 'next')
            : end.future,
      );
      final c = WorkoutHistoryController(gateway: reader, pageSize: 1);
      addTearDown(c.dispose);
      final pending = c.activate(a);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.phase, WorkoutHistoryPhase.loading);
      expect(c.state.receivedSessions, 1);
      expect(c.state.summary, isNull);
      expect(c.state.sessions, isEmpty);
      final request = reader.calls.last;
      expect(request.snapshotId, 'snapshot');
      expect(request.cursor, 'next');
      expect(identical(request.identity, a), isTrue);
      end.complete(
        page(request, [
          fixtures.session(
            [
              fixtures.exercise('body', [
                fixtures.row('body-set', null, 12),
              ], mode: WorkoutLoadMode.repsOnly),
            ],
            id: 'old',
            date: '2020-01-01',
          ),
        ], total: 2),
      );
      await pending;
      expect(c.state.phase, WorkoutHistoryPhase.ready);
      expect(c.state.summary!.workingSets, 6);
      expect(c.state.summary!.externalVolumeDecimal, '2265.00');
      expect(c.state.summary!.repsOnlyWorkingSets, 1);
      expect(() => c.state.sessions.clear(), throwsUnsupportedError);
    },
  );

  test('empty is a complete result; bodyweight volume is N/A', () async {
    final reader = Reader((r) async => page(r, []));
    final c = WorkoutHistoryController(gateway: reader);
    addTearDown(c.dispose);
    await c.activate(a);
    expect(c.state.phase, WorkoutHistoryPhase.ready);
    expect(c.state.summary!.sessionCount, 0);
    expect(c.state.summary!.externalVolumeDecimal, isNull);
  });

  final malformed = <String, WorkoutHistoryPage Function(Request)>{
    'foreign owner binding': (r) => page(r, [], owner: 'B'),
    'scope binding': (r) => page(r, [], key: 'other'),
    'empty snapshot': (r) => page(r, [], snapshot: ''),
    'negative total': (r) => page(r, [], total: -1),
    'early end': (r) => page(r, [session('one')], total: 2),
    'row above count': (r) => page(r, [session('one')], total: 0),
    'foreign owner row': (r) => page(r, [session('one', owner: 'B')]),
    'draft row': (r) => page(r, [session('one', status: WorkoutStatus.draft)]),
    'unsorted rows': (r) =>
        page(r, [session('old', date: '2020-01-01'), session('new')]),
    'duplicate row': (r) => page(r, [session('one'), session('one')]),
    'nonterminal empty': (r) => page(r, [], total: 2, next: 'next'),
    'cursor after total': (r) => page(r, [session('one')], next: 'next'),
    'invalid next cursor': (r) =>
        page(r, [session('one')], total: 2, next: ' '),
    'wrong requested cursor': (r) => WorkoutHistoryPage(
      ownerId: 'A',
      scopeKey: r.scope.canonicalKey,
      snapshotId: 'snapshot',
      requestCursor: 'wrong',
      nextCursor: null,
      totalSessions: 0,
      sessions: [],
    ),
  };
  for (final entry in malformed.entries) {
    test('rejects ${entry.key} without partial totals', () async {
      final c = WorkoutHistoryController(
        gateway: Reader((r) async => entry.value(r)),
      );
      addTearDown(c.dispose);
      await c.activate(a);
      expect(c.state.phase, WorkoutHistoryPhase.failed);
      expect(c.state.sessions, isEmpty);
      expect(c.state.summary, isNull);
    });
  }

  for (final change in [
    'snapshot',
    'count',
    'duplicate',
    'cycle',
    'oversize',
  ]) {
    test('rejects cross-page $change', () async {
      var n = 0;
      final c = WorkoutHistoryController(
        pageSize: 1,
        gateway: Reader((r) async {
          n++;
          if (n == 1) return page(r, [session('new')], total: 3, next: 'next');
          return page(
            r,
            [
              session(
                change == 'duplicate' ? 'new' : 'old',
                date: '2020-01-01',
              ),
              if (change == 'oversize') session('older', date: '2019-01-01'),
            ],
            snapshot: change == 'snapshot' ? 'changed' : 'snapshot',
            total: change == 'count' ? 2 : 3,
            next: change == 'cycle' ? 'next' : null,
          );
        }),
      );
      addTearDown(c.dispose);
      await c.activate(a);
      expect(c.state.phase, WorkoutHistoryPhase.failed);
      expect(c.state.summary, isNull);
    });
  }

  test(
    'filtered response cannot hide unrelated ID or out-of-range rows',
    () async {
      final c = WorkoutHistoryController(
        gateway: Reader((r) async => page(r, [session('one')])),
      );
      addTearDown(c.dispose);
      await c.activate(a, scope: WorkoutHistoryScope(exerciseId: 'missing'));
      expect(c.state.phase, WorkoutHistoryPhase.failed);
      await c.load(
        WorkoutHistoryScope(
          from: WorkoutDate.parse('2020-01-01'),
          to: WorkoutDate.parse('2020-01-02'),
        ),
      );
      expect(c.state.phase, WorkoutHistoryPhase.failed);
    },
  );

  test(
    'transport and page limits fail closed, never present truncated all-time PR',
    () async {
      for (final mode in ['count', 'pages']) {
        final reader = Reader(
          (r) async => page(r, [session('new')], total: 2, next: 'next'),
        );
        final c = WorkoutHistoryController(
          gateway: reader,
          maxSessions: mode == 'count' ? 1 : 3,
          maxPages: 1,
        );
        await c.activate(a);
        expect(c.state.phase, WorkoutHistoryPhase.failed);
        expect(c.state.message, contains('khoảng ngày hẹp hơn'));
        expect(c.state.summary, isNull);
        expect(reader.calls.length, 1);
        c.dispose();
      }
    },
  );

  test('A-B-A ignores old response, signout clears synchronously', () async {
    final old = Completer<WorkoutHistoryPage>();
    var n = 0;
    final reader = Reader((r) async {
      n++;
      return n == 1
          ? old.future
          : page(r, [
              session('fresh-${r.identity.ownerId}', owner: r.identity.ownerId),
            ]);
    });
    final c = WorkoutHistoryController(gateway: reader);
    addTearDown(c.dispose);
    final first = c.activate(a);
    await c.activate(b);
    expect(c.state.sessions.single.ownerId, 'B');
    await c.activate(const WorkoutIdentity('A', 'new-session-a'));
    old.complete(page(reader.calls.first, [session('obsolete')]));
    await first;
    expect(c.state.sessions.single.id, 'fresh-A');
    final logout = c.activate(null);
    expect(c.state.phase, WorkoutHistoryPhase.locked);
    expect(c.state.summary, isNull);
    await logout;
  });

  test(
    'new filter supersedes pending request and refresh recomputes edit/delete',
    () async {
      final old = Completer<WorkoutHistoryPage>();
      var n = 0;
      final reader = Reader((r) async {
        n++;
        if (n == 1) return old.future;
        if (n == 2) return page(r, [fixtures.fixture()]);
        if (n == 3) {
          return page(r, [fixtures.fixture(editId: 'a-1', editedReps: 9)]);
        }
        if (n == 4) return page(r, [fixtures.fixture(deleteId: 'a-3')]);
        return page(r, []);
      });
      final c = WorkoutHistoryController(gateway: reader);
      addTearDown(c.dispose);
      final first = c.activate(a);
      await c.load(WorkoutHistoryScope(exerciseId: 'ex-a'));
      expect(c.state.summary!.externalVolumeDecimal, '1865.00');
      await c.refresh();
      expect(c.state.summary!.externalVolumeDecimal, '1945.00');
      await c.refresh();
      expect(c.state.summary!.externalVolumeDecimal, '1440.00');
      expect(c.state.summary!.workingSets, 2);
      expect(c.state.summary!.perExercise.values.single.best.set.reps, 10);
      await c.refresh();
      expect(c.state.summary!.sessionCount, 0);
      old.complete(page(reader.calls.first, [session('obsolete')]));
      await first;
      expect(c.state.summary!.sessionCount, 0);
    },
  );

  test('timeout and dispose discard data and late results', () async {
    final late = Completer<WorkoutHistoryPage>();
    final reader = Reader((r) => late.future);
    final c = WorkoutHistoryController(
      gateway: reader,
      requestTimeout: const Duration(milliseconds: 2),
    );
    await c.activate(a);
    expect(c.state.phase, WorkoutHistoryPhase.failed);
    late.complete(page(reader.calls.single, [session('late')]));
    await Future<void>.delayed(Duration.zero);
    expect(c.state.phase, WorkoutHistoryPhase.failed);
    c.dispose();
    final pending = Completer<WorkoutHistoryPage>();
    final d = WorkoutHistoryController(gateway: Reader((r) => pending.future));
    var notifications = 0;
    d.addListener(() => notifications++);
    final loading = d.activate(a);
    d.dispose();
    pending.complete(page(reader.calls.single, []));
    await loading;
    expect(notifications, 1);
  });

  test(
    'failed refresh clears previously complete rows and summary immediately',
    () async {
      var n = 0;
      final failure = Completer<WorkoutHistoryPage>();
      final c = WorkoutHistoryController(
        gateway: Reader((r) async {
          return ++n == 1 ? page(r, [fixtures.fixture()]) : failure.future;
        }),
      );
      addTearDown(c.dispose);
      await c.activate(a);
      expect(c.state.summary!.workingSets, 5);
      final refresh = c.refresh();
      expect(c.state.summary, isNull);
      expect(c.state.sessions, isEmpty);
      failure.completeError(StateError('private server error'));
      await refresh;
      expect(c.state.phase, WorkoutHistoryPhase.failed);
      expect(c.state.summary, isNull);
      expect(c.state.message, isNot(contains('private')));
    },
  );

  test('overall deadline bounds a slower per-page timeout', () async {
    final pending = Completer<WorkoutHistoryPage>();
    final reader = Reader((r) => pending.future);
    final c = WorkoutHistoryController(
      gateway: reader,
      totalTimeout: const Duration(milliseconds: 2),
      requestTimeout: const Duration(seconds: 10),
    );
    addTearDown(c.dispose);
    await c.activate(a);
    expect(c.state.phase, WorkoutHistoryPhase.failed);
    pending.complete(page(reader.calls.single, []));
  });

  test(
    'signout during loading notification prevents even the first request',
    () async {
      final reader = Reader((r) async => page(r, []));
      final c = WorkoutHistoryController(gateway: reader);
      addTearDown(c.dispose);
      c.addListener(() {
        if (c.state.phase == WorkoutHistoryPhase.loading) c.activate(null);
      });
      await c.activate(a);
      expect(c.state.phase, WorkoutHistoryPhase.locked);
      expect(reader.calls, isEmpty);
    },
  );

  test(
    'tie order is deterministic and invalid transport/identity never calls gateway',
    () async {
      expect(compareWorkoutHistory(session('a'), session('b')), lessThan(0));
      expect(
        () => WorkoutHistoryController(gateway: null, pageSize: 0),
        throwsArgumentError,
      );
      expect(
        () => WorkoutHistoryController(gateway: null, maxSessions: 0),
        throwsArgumentError,
      );
      expect(
        () => WorkoutHistoryController(gateway: null, maxPages: 0),
        throwsArgumentError,
      );
      expect(
        () => WorkoutHistoryController(
          gateway: null,
          totalTimeout: Duration.zero,
        ),
        throwsArgumentError,
      );
      final reader = Reader((r) async => page(r, []));
      final c = WorkoutHistoryController(gateway: reader);
      addTearDown(c.dispose);
      for (final identity in [
        const WorkoutIdentity(' A', 'session'),
        const WorkoutIdentity('A', ''),
      ]) {
        await c.activate(identity);
        expect(c.state.phase, WorkoutHistoryPhase.unavailable);
      }
      expect(reader.calls, isEmpty);
    },
  );

  test(
    'missing gateway/identity is unavailable and errors do not reveal private text',
    () async {
      final c = WorkoutHistoryController(gateway: null);
      await c.activate(a);
      expect(c.state.phase, WorkoutHistoryPhase.unavailable);
      c.dispose();
      final d = WorkoutHistoryController(
        gateway: Reader((r) async => throw StateError('PRIVATE TOKEN')),
      );
      await d.activate(a);
      expect(d.state.phase, WorkoutHistoryPhase.failed);
      expect(d.state.message, isNot(contains('PRIVATE')));
      d.dispose();
    },
  );
}
