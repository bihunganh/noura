import 'workout_catalog_option.dart';
import 'workout_guide.dart';
import 'workout_guide_data.dart';

typedef WorkoutPersonalCreate =
    Future<String> Function(WorkoutPersonalRequest request);

class WorkoutPersonalRequest {
  WorkoutPersonalRequest({
    required String name,
    required this.muscle,
    required this.basis,
  }) : name = name.trim() {
    if (this.name.isEmpty ||
        this.name.length > 70 ||
        RegExp(r'[\x00-\x1f\x7f]').hasMatch(this.name) ||
        !groups.contains(muscle) ||
        !loadRules.containsKey(basis)) {
      throw const FormatException('Hãy kiểm tra lại tên và cách ghi bài.');
    }
  }

  final String name, muscle, basis;
  static const enabled = bool.fromEnvironment('NOURA_M6_PERSONAL_WORKOUT');
  static const prefix = 'noura-personal-';
  static final _id = RegExp(
    r'^noura-personal-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );
  static bool validId(String id) => _id.hasMatch(id);

  // Manufacturer-specific settings are not portable between machines.
  // Use the same nine load conventions as the visible library.
  static final loadRules = Map<String, WorkoutGuide>.unmodifiable({
    for (final guide in workoutGuides.values) guide.basis: guide,
  });
  static final groups = Set<String>.unmodifiable(
    workoutGuides.values.map((g) => g.muscle),
  );

  Map<String, String> toParams() => {
    'p_name': name,
    'p_group': muscle,
    'p_basis': basis,
  };

  static WorkoutGuide? describe(WorkoutCatalogOption option) {
    const prefix = 'noura-personal-v1.';
    if (option.retired ||
        !validId(option.exerciseId) ||
        !option.catalogVersion.startsWith(prefix)) {
      return null;
    }
    final muscle = option.catalogVersion.substring(prefix.length);
    final rule = loadRules[option.basisId];
    if (rule == null || !groups.contains(muscle)) return null;
    final guide = WorkoutGuide(
      option.exerciseId,
      option.displayName,
      option.catalogVersion,
      option.basisId,
      rule.loadLabel,
      'Bài cá nhân',
      '',
      muscle,
      rule.equipment,
      repsOnly: rule.repsOnly,
      separate: rule.separate,
    );
    return guide.describes(option) ? guide : null;
  }

  bool matches(WorkoutCatalogOption option) =>
      describe(option)?.muscle == muscle &&
      option.basisId == basis &&
      option.displayName == name;
}
