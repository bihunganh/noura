import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_guide_data.dart';
import 'package:noura/features/workout/presentation/widgets/workout_exercise_title.dart';
import 'workout_library_8007_test.dart' show catalogFixture;

void main() {
  testWidgets(
    '70 English titles lead Vietnamese captions at 320 px with large type',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 640));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final exercises = catalogFixture();
      expect(exercises, hasLength(70));
      for (final option in exercises) {
        final guide = workoutGuides[option.exerciseId]!;
        expect(
          workoutEnglishName(option.exerciseId, option.displayName),
          guide.english,
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
                child: WorkoutExerciseTitle(
                  option.exerciseId,
                  option.displayName,
                ),
              ),
            ),
          ),
        );
        final first = find.text(guide.english);
        final second = find.text(option.displayName);
        expect(
          tester.getTopLeft(first).dy,
          lessThan(tester.getTopLeft(second).dy),
        );
        expect(
          tester.widget<Text>(first).style!.fontSize,
          greaterThan(tester.widget<Text>(second).style!.fontSize!),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
  test('Unrecognized IDs and historical labels remain verbatim', () {
    final guide = workoutGuides.values.first;
    expect(workoutEnglishName('private', guide.name), isNull);
    expect(workoutEnglishName(guide.id, 'Keo cap M6A'), isNull);
  });
}
