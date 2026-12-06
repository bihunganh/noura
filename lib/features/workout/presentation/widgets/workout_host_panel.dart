import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../application/workout_host_providers.dart';
import '../../data/supabase_workout_host_controller.dart';
import '../../data/supabase_workout_host_context_loader.dart';
import 'workout_session_editor_panel.dart';
import 'workout_workspace_view.dart';

/// Entry for a future product route; defaults remain unavailable until startup
/// supplies production workspace/context/date dependencies.
class WorkoutConnectedHostPanel extends ConsumerWidget {
  const WorkoutConnectedHostPanel({required this.chooseDate, super.key});
  final WorkoutDateChooser chooseDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(workoutHostControllerProvider);
    final gateway = ref.watch(workoutTimezoneGatewayProvider);
    final calendar = ref.watch(workoutCalendarResolverProvider);
    if (host == null) {
      return const NouraEmptyState(
        icon: Icons.cloud_off_outlined,
        title: 'Workout chưa sẵn sàng',
        message: 'Chưa có kết nối lưu trữ tập luyện được cấu hình.',
      );
    }
    return WorkoutHostPanel(
      host: host,
      saveAvailable:
          ref.watch(workoutWriteEnabledProvider) &&
          ref.watch(workoutWriteGatewayProvider) != null,
      chooseDate: chooseDate,
      creationScope: (gateway, calendar),
      creationTimezone: (lease) async {
        if (gateway == null || calendar == null) {
          throw StateError('Account timezone source unavailable.');
        }
        return calendar.accountBinding(lease, gateway);
      },
    );
  }
}

/// Caller owns host and must dispose it before its workspace/SDK source.
/// Product callers must supply creationTimezone for fresh account defaults.
/// Omitting it is supported for standalone/legacy component harnesses only; the
/// connected product entry always supplies a reader and fails closed if absent.
class WorkoutHostPanel extends StatelessWidget {
  const WorkoutHostPanel({
    required this.host,
    required this.chooseDate,
    this.creationTimezone,
    this.creationScope,
    this.saveAvailable = true,
    super.key,
  });
  final SupabaseWorkoutHostController host;
  final bool saveAvailable;
  final WorkoutDateChooser chooseDate;
  final WorkoutTimezoneBindingLoader? creationTimezone;
  final Object? creationScope;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: host,
    builder: (context, _) {
      final loaded = host.context;
      if (host.phase == WorkoutHostPhase.ready && loaded != null) {
        return WorkoutWorkspaceView(
          controller: host.workspace,
          saveAvailable: saveAvailable,
          catalog: loaded.catalog,
          exerciseLabels: loaded.exerciseLabels,
          newSessionDefaults: () => WorkoutNewSessionDefaults(
            date: host.currentDate(),
            timezoneIana: host.context!.timezoneIana,
          ),
          chooseDate: chooseDate,
          creationScope: creationScope,
          resolveNewSessionDefaults: creationTimezone == null
              ? null
              : () async {
                  final defaults = await host.freshCreationDefaults((
                    lease,
                  ) async {
                    final binding = await creationTimezone!(lease);
                    if (!identical(binding.identity, lease.identity)) {
                      throw StateError('Timezone scope changed.');
                    }
                    return binding.timezoneIana;
                  });
                  return WorkoutNewSessionDefaults(
                    date: defaults.date,
                    timezoneIana: defaults.timezoneIana,
                  );
                },
        );
      }
      return switch (host.phase) {
        WorkoutHostPhase.loading => const Center(
          child: CircularProgressIndicator(),
        ),
        WorkoutHostPhase.unavailable => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const NouraEmptyState(
              icon: Icons.cloud_off_outlined,
              title: 'Chưa tải được ngữ cảnh tập luyện',
              message:
                  'Cần hồ sơ, múi giờ và danh mục hợp lệ trước khi mở Workout.',
            ),
            NouraOutlinedButton(label: 'Thử lại', onPressed: host.retry),
          ],
        ),
        _ => const NouraEmptyState(
          icon: Icons.lock_outline,
          title: 'Workout đang tạm khóa',
          message: 'Đăng nhập và hoàn tất hồ sơ để tiếp tục.',
        ),
      };
    },
  );
}
