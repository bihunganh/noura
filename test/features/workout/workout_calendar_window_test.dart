import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/calendar.dart';

import 'workout_history_controller_test.dart' as fixtures;

void main() {
  final october = DateTime.utc(2026, 10, 7);
  final oldSession = fixtures.session('stored', date: '2026-10-07');
  final recorded = find.textContaining('1 buổi đã ghi');
  Widget panel(
    PlanBook book,
    CalendarSessionLoader read, {
    ValueChanged<DateTime>? open,
    WorkoutHistoryState? snapshot,
  }) => MaterialApp(
    home: Scaffold(
      body: SingleChildScrollView(
        child: CalendarPanel(
          initialDate: october,
          history: snapshot,
          book: book,
          sessions: const [],
          onStart: (_) {},
          onHistory: open ?? (_) {},
          loadSessions: read,
        ),
      ),
    ),
  );
  PlanBook createBook() {
    final b = PlanBook('A', clock: DateTime(2026, 12, 19))..ready = true;
    addTearDown(b.dispose);
    return b;
  }

  testWidgets(
    'recorded sessions outside the opening months open from week and month',
    (t) async {
      final reads = <(DateTime, DateTime)>[];
      DateTime? day;
      await t.pumpWidget(
        panel(createBook(), (from, to) async {
          reads.add((from, to));
          return [oldSession];
        }, open: (d) => day = d),
      );
      await t.pumpAndSettle();
      expect(recorded, findsOneWidget);
      expect(reads, [(DateTime.utc(2026, 10, 5), DateTime.utc(2026, 10, 11))]);
      await t.ensureVisible(recorded);
      await t.tap(recorded);
      expect(day, october);
      await t.ensureVisible(find.text('Tháng'));
      await t.tap(find.text('Tháng'));
      await t.pumpAndSettle();
      expect(reads.last, (DateTime.utc(2026, 10), DateTime.utc(2026, 10, 31)));
      expect(recorded, findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets('old week cannot replace new week on late completion', (t) async {
    final wait = Completer<List<WorkoutSession>>();
    final loaded = fixtures.session('new', date: '2026-10-14');
    await t.pumpWidget(
      panel(createBook(), (from, to) async {
        return from.day == 5 ? wait.future : [loaded];
      }),
    );
    await t.pump();
    await t.tap(find.byKey(const Key('calendar-next')));
    await t.pumpAndSettle();
    expect(recorded, findsOneWidget);
    wait.complete([oldSession]);
    await t.pumpAndSettle();
    expect(recorded, findsOneWidget);
    expect(t.takeException(), isNull);
  });
  testWidgets('failed history offers retry without leaking another account', (
    t,
  ) async {
    int count = 0;
    await t.pumpWidget(
      panel(createBook(), (from, to) async {
        if (++count == 1) throw StateError('unavailable');
        return [
          oldSession,
          fixtures.session('other', owner: 'B', date: '2026-10-07'),
        ];
      }),
    );
    await t.pumpAndSettle();
    expect(recorded, findsNothing);
    await t.tap(find.text('Tải lại buổi đã ghi'));
    await t.pumpAndSettle();
    expect(find.textContaining('1 buổi đã ghi'), findsOneWidget);
    expect(find.textContaining('2 buổi đã ghi'), findsNothing);
    expect(count, 2);
  });

  testWidgets(
    'current viewport uses the opening snapshot without loading twice',
    (t) async {
      final book = createBook();
      final scope = WorkoutHistoryScope(
        from: WorkoutDate.parse('2026-10-01'),
        to: WorkoutDate.parse('2026-11-30'),
      );
      int reads = 0;
      Future<List<WorkoutSession>> read(DateTime from, DateTime to) async {
        reads++;
        return [];
      }

      await t.pumpWidget(
        panel(
          book,
          read,
          snapshot: WorkoutHistoryState(
            scope: scope,
            phase: WorkoutHistoryPhase.loading,
          ),
        ),
      );
      await t.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      await t.pumpWidget(
        panel(
          book,
          read,
          snapshot: WorkoutHistoryState(
            scope: scope,
            phase: WorkoutHistoryPhase.ready,
            sessions: [oldSession],
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(recorded, findsOneWidget);
      expect(reads, 0);
    },
  );
  testWidgets(
    'recent snapshot cannot hide older workouts or restart the same historical read',
    (t) async {
      final book = createBook();
      final scope = WorkoutHistoryScope(
        from: WorkoutDate.parse('2026-11-01'),
        to: WorkoutDate.parse('2026-12-31'),
      );
      int reads = 0;
      Future<List<WorkoutSession>> read(DateTime from, DateTime to) async {
        reads++;
        return [oldSession];
      }

      await t.pumpWidget(
        panel(
          book,
          read,
          snapshot: WorkoutHistoryState(
            scope: scope,
            phase: WorkoutHistoryPhase.loading,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(recorded, findsOneWidget);
      await t.pumpWidget(
        panel(
          book,
          read,
          snapshot: WorkoutHistoryState(
            scope: scope,
            phase: WorkoutHistoryPhase.ready,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(recorded, findsOneWidget);
      expect(reads, 1);
    },
  );
}
