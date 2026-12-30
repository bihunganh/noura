import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/presentation/review_records.dart';
import 'package:noura/features/workout/planner/book.dart';

class _Calendar extends PlanBook {
  _Calendar() : super('A') {
    ready = true;
  }
  int reads = 0;
  void Function()? onRefresh;
  @override
  Future<void> refresh() async {
    reads++;
    onRefresh?.call();
  }
}

void main() {
  test(
    'Only the requested workout is protected, including a newly synced link before confirmation',
    () async {
      final book = _Calendar();
      addTearDown(book.dispose);
      book.calendar = {
        'overrides': {
          'old@2026-12-20': null,
          'other@2026-12-20': {'sessionId': 'different'},
        },
      };
      expect(await workoutCalendarRemovalProblem(book, 'A', 'target'), isNull);
      book.onRefresh = () => book.calendar = {
        'overrides': {
          'slot@2026-12-20': {'sessionId': 'target'},
        },
      };
      expect(
        await workoutCalendarRemovalProblem(book, 'A', 'target'),
        linkedWorkoutMessage,
      );
      expect(book.reads, 2);
      book.onRefresh = () => book.calendar = {};
      expect(await workoutCalendarRemovalProblem(book, 'A', 'target'), isNull);
    },
  );

  test(
    'A missing, wrong, or not yet loaded owner cannot trigger a calendar refresh or remove a workout',
    () async {
      final book = _Calendar();
      addTearDown(book.dispose);
      expect(
        await workoutCalendarRemovalProblem(null, 'A', 'target'),
        isNotNull,
      );
      expect(
        await workoutCalendarRemovalProblem(book, 'B', 'target'),
        isNotNull,
      );
      book.ready = false;
      expect(
        await workoutCalendarRemovalProblem(book, 'A', 'target'),
        isNotNull,
      );
      expect(book.reads, 0);
    },
  );

  test(
    'Refresh failure, stale calendar or revoked session blocks confirmation',
    () async {
      final book = _Calendar();
      addTearDown(book.dispose);
      book.onRefresh = () => throw StateError('offline');
      expect(
        await workoutCalendarRemovalProblem(book, 'A', 'target'),
        isNotNull,
      );
      book.onRefresh = () => book.stale = true;
      expect(
        await workoutCalendarRemovalProblem(book, 'A', 'target'),
        isNotNull,
      );
      book.stale = false;
      book.onRefresh = book.revoke;
      expect(
        await workoutCalendarRemovalProblem(book, 'A', 'target'),
        isNotNull,
      );
    },
  );
}
