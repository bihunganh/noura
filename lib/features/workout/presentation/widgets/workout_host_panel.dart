import 'package:flutter/material.dart';
import '../../planner/binding.dart';
import '../../planner/book.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/noura_buttons.dart';
import '../../../../core/widgets/noura_empty_state.dart';
import '../../application/workout_host_providers.dart';
import '../../application/workout_personal.dart';
import '../../data/supabase_workout_host_controller.dart';
import '../../data/supabase_workout_host_context_loader.dart';
import 'workout_session_editor_panel.dart';
import 'workout_workspace_view.dart';

/// Entry for a future product route; defaults remain unavailable until startup
/// supplies production workspace/context/date dependencies.
class WorkoutConnectedHostPanel extends ConsumerWidget {
  const WorkoutConnectedHostPanel({
    required this.chooseDate,
    this.openTimezone,
    this.openExercises = false,
    this.initialTab = 0,
    super.key,
  });
  final VoidCallback? openTimezone;
  final bool openExercises;
  final int initialTab;
  final WorkoutDateChooser chooseDate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(workoutHostControllerProvider);
    final gateway = ref.watch(workoutTimezoneGatewayProvider);
    final calendar = ref.watch(workoutCalendarResolverProvider);
    if (host == null) {
      return const SingleChildScrollView(
        padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
        child: NouraEmptyState(
          icon: Icons.cloud_off_outlined,
          title: 'Chưa thể mở mục Tập luyện',
          message: 'Chưa kết nối được với dữ liệu tập luyện.',
        ),
      );
    }
    final book = ref.watch(planBookProvider);
    final child = WorkoutHostPanel(
      host: host,
      openExercises: openExercises,
      initialTab: initialTab,
      saveAvailable:
          ref.watch(workoutManualWriteEnabledProvider) &&
          ref.watch(workoutWriteGatewayProvider) != null,
      chooseDate: chooseDate,
      openTimezone: openTimezone,
      creationScope: (gateway, calendar),
      creationTimezone: (lease) async {
        if (gateway == null || calendar == null) {
          throw StateError('Account timezone source unavailable.');
        }
        return calendar.accountBinding(lease, gateway);
      },
    );
    return book == null ? child : BookScope(book: book, child: child);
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
    this.openTimezone,
    this.openExercises = false,
    this.initialTab = 0,
    this.creationScope,
    this.saveAvailable = true,
    super.key,
  });
  final SupabaseWorkoutHostController host;
  final bool saveAvailable;
  final WorkoutDateChooser chooseDate;
  final WorkoutTimezoneBindingLoader? creationTimezone;
  final VoidCallback? openTimezone;
  final bool openExercises;
  final int initialTab;
  final Object? creationScope;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: host,
    builder: (context, _) {
      final loaded = host.context;
      if (host.phase == WorkoutHostPhase.ready && loaded != null) {
        return WorkoutWorkspaceView(
          controller: host.workspace,
          openExercises: openExercises,
          initialTab: initialTab,
          saveAvailable: saveAvailable,
          catalog: loaded.catalog,
          createPersonal:
              saveAvailable &&
                  WorkoutPersonalRequest.enabled &&
                  host.loader is WorkoutPersonalWriter
              ? host.createPersonal
              : null,
          checkPersonal:
              saveAvailable &&
                  WorkoutPersonalRequest.enabled &&
                  host.loader is WorkoutPersonalWriter
              ? host.checkPersonal
              : null,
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
        WorkoutHostPhase.loading => const _WorkoutHostLoadingView(),
        WorkoutHostPhase.needsTimezone => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: NouraEmptyState(
            icon: Icons.schedule_rounded,
            title: 'Chọn múi giờ để bắt đầu tập',
            message:
                'Chọn nơi bạn tập, nhấn “Lưu mặc định” rồi quay lại đây để ghi buổi tập đúng ngày.',
            action: openTimezone == null
                ? null
                : NouraPrimaryButton(
                    label: 'Chọn múi giờ tập luyện',
                    leadingIcon: Icons.schedule_rounded,
                    onPressed: openTimezone,
                  ),
          ),
        ),
        WorkoutHostPhase.unavailable => SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: NouraEmptyState(
            icon: Icons.cloud_off_outlined,
            title: 'Chưa tải được dữ liệu tập luyện',
            message: 'Kiểm tra kết nối và nhấn Thử lại.',
            action: NouraPrimaryButton(
              label: 'Thử lại',
              leadingIcon: Icons.refresh_rounded,
              onPressed: host.retry,
            ),
          ),
        ),
        _ => const SingleChildScrollView(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
          child: NouraEmptyState(
            icon: Icons.lock_outline,
            title: 'Tập luyện đang tạm khóa',
            message: 'Đăng nhập và hoàn tất hồ sơ để tiếp tục.',
          ),
        ),
      };
    },
  );
}

class _WorkoutHostLoadingView extends StatelessWidget {
  const _WorkoutHostLoadingView();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            maxWidth: AppSizes.readableContentWidth,
          ),
          child: Material(
            color: AppColors.of(context).surfacePrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(AppRadii.card),
              side: BorderSide(color: AppColors.of(context).divider),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.lg,
                vertical: AppSpacing.xl,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 36,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: AppColors.of(context).secondary,
                      semanticsLabel: 'Đang tải dữ liệu tập luyện',
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(
                    'Đang tải dữ liệu tập luyện',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: AppColors.of(context).textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Đang chuẩn bị hồ sơ, múi giờ và thư viện bài tập…',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppColors.of(context).textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
