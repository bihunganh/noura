import 'package:flutter/material.dart';
import '../../application/workout_guide_data.dart';

/// Decoration only. Never replace a user's exercise or relabel a renamed record.
String? workoutEnglishName(String exerciseId, String displayName) {
  final guide = workoutGuides[exerciseId];
  if (guide == null ||
      guide.name != displayName ||
      guide.english.trim().isEmpty ||
      guide.english == displayName) {
    return null;
  }
  return guide.english;
}

class WorkoutExerciseTitle extends StatelessWidget {
  const WorkoutExerciseTitle(
    this.exerciseId,
    this.displayName, {
    this.style,
    super.key,
  });
  final String exerciseId;
  final String displayName;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final english = workoutEnglishName(exerciseId, displayName);
    if (english == null) return Text(displayName, style: style);
    final theme = Theme.of(context).textTheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(english, style: style ?? theme.titleMedium),
        Text(
          displayName,
          style: theme.bodySmall?.copyWith(color: style?.color),
        ),
      ],
    );
  }
}
