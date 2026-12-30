import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../workout/application/workout_host_providers.dart';
import '../../workout/data/workout_calendar_resolver.dart';
import '../application/review_workout_week.dart';

/// Read-only candidate. Dedicated resolver avoids invalidating the editor's
/// calendar witness when asking a question in Review.
final assistantWorkoutTodayProvider = Provider.autoDispose<WorkoutToday?>((
  ref,
) {
  if (!const bool.fromEnvironment('NOURA_M5_REVIEW_CALENDAR')) return null;
  final preferences = ref.watch(workoutTimezoneGatewayProvider);
  final gateway = ref.watch(workoutCalendarGatewayProvider);
  if (preferences == null || gateway == null) return null;
  final source = ref.watch(workoutSdkSessionSourceProvider);
  return (scope) async {
    scope.requireCurrent();
    if (!ref.mounted) throw StateError('Calendar unavailable');
    final identity = source.identity;
    if (identity == null || identity.ownerId != scope.selection.owner) {
      throw StateError('Calendar unavailable');
    }
    final lease = source.capture(identity);
    final calendar = WorkoutCalendarResolver(source: source, gateway: gateway);
    try {
      final binding = await preferences.readBinding(lease);
      scope.requireCurrent();
      if (!ref.mounted ||
          !lease.isCurrent ||
          !identical(binding.identity, identity)) {
        throw StateError('Calendar changed');
      }
      final date = await calendar.refresh(lease, binding.timezoneIana);
      scope.requireCurrent();
      if (!ref.mounted || !lease.isCurrent) {
        throw StateError('Calendar changed');
      }
      return date;
    } finally {
      calendar.dispose();
    }
  };
});
