import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/domain/workout.dart';

WorkoutSetInput input({
  String kg = '',
  String reps = '',
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
}) => WorkoutSetInput(
  id: 'set',
  mode: mode,
  kind: WorkoutSetKind.working,
  performed: true,
  loadText: kg,
  repsText: reps,
);

void main() {
  test('incomplete draft preserves raw text and is not a completed set', () {
    final draft = input(reps: '');
    final result = draft.validate(requireComplete: false);
    expect(result.hasBlockingErrors, isFalse);
    expect(result.normalizedSet, isNull);
    expect(draft.loadText, '');
    expect(draft.validate().fieldErrors.keys, containsAll(['load', 'reps']));
  });
  test('present malformed values rejected even when saving draft', () {
    final result = input(
      kg: '12.345',
      reps: '8.5',
    ).validate(requireComplete: false);
    expect(result.fieldErrors.keys, containsAll(['load', 'reps']));
    expect(result.normalizedSet, isNull);
  });
  test('normalize comma without changing text buffer', () {
    final draft = input(kg: '12,35', reps: '3');
    expect(draft.validate().normalizedSet!.load!.decimal, '12.35');
    expect(draft.loadText, '12,35');
  });
  test('bodyweight explicit null load; stale hidden load must be cleared', () {
    expect(
      input(
        mode: WorkoutLoadMode.repsOnly,
        reps: '12',
      ).validate().normalizedSet!.load,
      isNull,
    );
    expect(
      input(
        mode: WorkoutLoadMode.repsOnly,
        reps: '12',
        kg: '0',
      ).validate().hasBlockingErrors,
      isTrue,
    );
  });
  test(
    'warning is not a confirmation capability or bypass for hard errors',
    () {
      final result = input(kg: '300.01', reps: '31').validate();
      expect(
        result.warnings.map((w) => w.code),
        containsAll(['load_high', 'reps_high']),
      );
      expect(result.hasBlockingErrors, isFalse);
      expect(input(kg: '1000.01', reps: '31').validate().normalizedSet, isNull);
    },
  );
}
