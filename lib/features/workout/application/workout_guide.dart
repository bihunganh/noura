import '../domain/workout.dart';
import 'workout_catalog_option.dart';

/// Offline discovery metadata only. An active, matching server row is always
/// required for adding an exercise to a workout.
class WorkoutGuide {
  const WorkoutGuide(
    this.id,
    this.name,
    this.version,
    this.basis,
    this.loadLabel,
    this.english,
    this.aliases,
    this.muscle,
    this.equipment, {
    required this.repsOnly,
    required this.separate,
  });
  final String id, name, version, basis, loadLabel;
  final String english, aliases, muscle, equipment;
  final bool repsOnly, separate;

  String get countLabel => separate
      ? 'Ghi số lần từng bên riêng.'
      : 'Một động tác hoàn chỉnh tính một lần.';
  String get hint => repsOnly
      ? 'Chỉ ghi số lần. $countLabel'
      : '$loadLabel mỗi lần. $countLabel';

  bool describes(WorkoutCatalogOption option) =>
      !option.retired &&
      option.exerciseId == id &&
      option.displayName == name &&
      option.catalogVersion == version &&
      option.basisId == basis &&
      option.basisLabel == loadLabel &&
      option.mode ==
          (repsOnly
              ? WorkoutLoadMode.repsOnly
              : WorkoutLoadMode.externalTotal) &&
      (separate
          ? option.allowedSides.length == 2 &&
                option.allowedSides.contains(WorkoutSide.left) &&
                option.allowedSides.contains(WorkoutSide.right)
          : option.allowedSides.length == 1 &&
                option.allowedSides.contains(WorkoutSide.bilateral));
}
