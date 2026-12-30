import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/planner/calendar_engine.dart';
import 'package:noura/features/workout/planner/reminder_policy.dart';

CalendarSlot slot(int minutes, {int? lead = 30, bool done = false}) =>
    CalendarSlot('r@2026-12-17', {
      'title': 'A',
      'group': 'g',
      'templateId': '',
      'minute': minutes,
      'reminder': lead,
      'done': done,
    });

void main() {
  final now = DateTime(2026, 12, 17, 21, 25);
  test('Same-day past, pending, disabled and silent slots', () {
    expect(reminderProblem(slot(1080), {}, now), contains('Đã qua'));
    expect(reminderProblem(slot(1285), {}, now), contains('Đã qua'));
    expect(reminderProblem(slot(1286), {}, now), isNull);
    expect(
      reminderProblem(slot(1286), {'onTime': false}, now),
      contains('Đã qua'),
    );
    expect(
      reminderProblem(slot(1286), {'enabled': false}, now),
      contains('đang tắt'),
    );
    expect(reminderProblem(slot(1380), {}, now), contains('yên lặng'));
    expect(reminderProblem(slot(1320), {}, now), isNull);
    expect(reminderProblem(slot(1320, lead: 0), {}, now), contains('yên lặng'));
    expect(reminderProblem(slot(1080, lead: null), {}, now), isNull);
    expect(reminderProblem(slot(1080, done: true), {}, now), isNull);
  });
  test('Quiet start inclusive, end exclusive, equal hours disabled', () {
    bool quiet(int h, [Map<String, dynamic> settings = const {}]) =>
        trainingQuiet(DateTime(2026, 12, 18, h), settings);
    expect(quiet(22), isTrue);
    expect(quiet(6), isTrue);
    expect(quiet(7), isFalse);
    expect(quiet(17, {'quietStart': 17, 'quietEnd': 19}), isTrue);
    expect(quiet(17, {'quietStart': 17, 'quietEnd': 17}), isFalse);
  });
  test('Reminder offsets and explicit zero survive global onTime off', () {
    expect(trainingTimes(slot(1285), {'after': true}).toList(), [
      (now.subtract(const Duration(minutes: 30)), 'before'),
      (now, 'start'),
      (now.add(const Duration(hours: 2)), 'after'),
    ]);
    expect(trainingTimes(slot(1285, lead: 0), {'onTime': false}).single, (
      now,
      'start',
    ));
    expect(trainingTimes(slot(1285), {'enabled': false}), isEmpty);
    expect(trainingTimes(slot(1285, done: true), {}), isEmpty);
  });
}
