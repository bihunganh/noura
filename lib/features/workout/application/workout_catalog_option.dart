import '../domain/workout.dart';
import 'workout_session_draft.dart';

/// Authenticated catalog read model; no entries are provisioned by this class.
final class WorkoutCatalogOption {
  WorkoutCatalogOption({
    required this.exerciseId,
    required this.displayName,
    required this.catalogVersion,
    required this.basisId,
    required this.basisLabel,
    required this.mode,
    required Set<WorkoutSide> allowedSides,
    this.retired = false,
  }) : allowedSides = Set.unmodifiable(allowedSides) {
    for (final text in [
      exerciseId,
      displayName,
      catalogVersion,
      basisId,
      basisLabel,
    ]) {
      if (text.trim().isEmpty || text != text.trim() || text.length > 160) {
        throw const FormatException('Invalid workout catalog option.');
      }
    }
    if (allowedSides.isEmpty) {
      throw const FormatException('Missing workout side options.');
    }
  }
  final String exerciseId;
  final String displayName;
  final String catalogVersion;
  final String basisId;
  final String basisLabel;
  final WorkoutLoadMode mode;
  final Set<WorkoutSide> allowedSides;
  final bool retired;

  WorkoutExerciseDraft createEntry({
    required String entryId,
    required WorkoutSide side,
  }) {
    if (retired ||
        !allowedSides.contains(side) ||
        entryId.trim().isEmpty ||
        entryId != entryId.trim() ||
        entryId.length > 160) {
      throw const FormatException(
        'Bài tập không còn khả dụng hoặc bên tập không hợp lệ.',
      );
    }
    return WorkoutExerciseDraft(
      entryId: entryId,
      exerciseId: exerciseId,
      displayName: displayName,
      basisId: basisId,
      side: side,
      mode: mode,
      catalogVersion: catalogVersion,
      sets: const [],
    );
  }
}
