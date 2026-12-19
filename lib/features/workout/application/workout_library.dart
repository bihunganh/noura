import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../domain/workout.dart';
import 'workout_catalog_option.dart';
import 'workout_history_controller.dart';
import 'workout_personal.dart';
import 'workout_guide.dart';
import 'workout_guide_data.dart';

/// Presentation-only library. Neither a search term nor a past exercise can
/// supply a new catalog entry or substitute for a current load convention.
class WorkoutLibrary {
  WorkoutLibrary(WorkoutHistoryState history)
    : available = history.phase == WorkoutHistoryPhase.ready {
    if (!available) return;
    for (final session in history.sessions) {
      if (!history.scope.contains(session)) continue;
      for (final entry in session.exercises) {
        if (entry.sets.any((set) => set.performed)) {
          final previous = _dates[entry.key];
          if (previous == null || previous.compareTo(session.date) < 0) {
            _dates[entry.key] = session.date;
          }
        }
      }
    }
  }

  final bool available;
  final _dates = <WorkoutExerciseKey, WorkoutDate>{};

  /// The history projection only has ID, basis, side and mode. Only use the
  /// matching date for display. Never restore the old load, name or reps.
  WorkoutDate? lastSeen(WorkoutCatalogOption option) {
    if (option.retired) return null;
    WorkoutDate? result;
    for (final side in option.allowedSides) {
      final date =
          _dates[(
            exerciseId: option.exerciseId,
            basisId: option.basisId,
            side: side,
            mode: option.mode,
          )];
      if (date != null && (result == null || date.compareTo(result) > 0)) {
        result = date;
      }
    }
    return result;
  }

  static String _words(String text) =>
      foldVietnamese(text).replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  /// Rank within the already filtered results. Preserve existing order for
  /// ties, including recently used, pinned, English and alias matches.
  static void prioritizeNames<T>(
    List<T> results,
    String query,
    String Function(T) displayName,
  ) {
    if (results.length < 2 || query.trim().isEmpty) return;
    final needle = _words(query);
    if (needle.isEmpty) return;
    final exact = <T>[], prefixes = <T>[], others = <T>[];
    for (final result in results) {
      final name = _words(displayName(result));
      if (name == needle) {
        exact.add(result);
      } else if (name.startsWith(needle)) {
        prefixes.add(result);
      } else {
        others.add(result);
      }
    }
    results.setAll(0, exact.followedBy(prefixes).followedBy(others));
  }

  static WorkoutGuide? describe(WorkoutCatalogOption option) {
    final metadata = workoutGuides[option.exerciseId];
    return metadata != null && metadata.describes(option)
        ? metadata
        : WorkoutPersonalRequest.describe(option);
  }

  static bool guideMatches(WorkoutGuide info, String query) {
    if (query.trim().isEmpty) return true;
    return _matchesWords(
      query,
      [
        info.name,
        info.english,
        info.aliases,
        info.muscle,
        info.equipment,
      ].join(' '),
    );
  }

  static bool _matchesWords(String query, String text) {
    final needle = _words(query);
    if (needle.isEmpty) return false;
    final tokens = _words(text).split(' ');
    return needle
        .split(' ')
        .every((term) => tokens.any((word) => word.startsWith(term)));
  }

  static bool matches(WorkoutCatalogOption option, String query) {
    if (option.retired) return false;
    if (query.trim().isEmpty) return true;
    final guide = describe(option);
    if (guide != null && guideMatches(guide, query)) return true;
    final name = _words(option.displayName);
    final equipment = _words(option.basisLabel);
    final alias = switch (name) {
      'chong day' || 'hit dat' || 'push up' || 'pushup'
          when option.mode == WorkoutLoadMode.repsOnly =>
        'hit dat chong day push up pushup tu trong',
      'squat voi thanh don' ||
      'squat thanh don' ||
      'ganh ta thanh don' => 'ganh ta squat barbell',
      'day nguc voi thanh don' ||
      'day nguc thanh don' ||
      'bench press' => 'day nguc bench press barbell',
      'keo ta don mot ben' ||
      'keo ta don 1 ben' => 'keo ta don 1 tay mot tay dumbbell row',
      _ => '',
    };
    return _matchesWords(query, '$name $equipment $alias');
  }
}
