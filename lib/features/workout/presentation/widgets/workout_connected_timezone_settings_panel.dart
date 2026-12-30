import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/noura_empty_state.dart';
import '../../application/workout_host_providers.dart';
import 'workout_timezone_settings_panel.dart';

/// Settings entry independent of a ready Workout host. Startup must supply the
/// protected gateway and caller-reviewed zone labels; no options are invented.
class WorkoutConnectedTimezoneSettingsPanel extends ConsumerWidget {
  const WorkoutConnectedTimezoneSettingsPanel({
    required this.timezoneOptions,
    super.key,
  });
  final Map<String, String> timezoneOptions;
  static const unavailableKey = Key('workout-timezone-connected-unavailable');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = ref.watch(workoutTimezoneSettingsControllerProvider);
    if (controller == null) {
      return const NouraEmptyState(
        key: unavailableKey,
        icon: Icons.cloud_off_outlined,
        title: 'Cài đặt múi giờ chưa sẵn sàng',
        message: 'Chưa có kết nối cấu hình múi giờ được thiết lập.',
      );
    }
    return WorkoutTimezoneSettingsPanel(
      controller: controller,
      timezoneOptions: timezoneOptions,
    );
  }
}
