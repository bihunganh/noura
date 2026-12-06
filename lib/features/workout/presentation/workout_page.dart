import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/widgets/noura_page.dart';
import '../application/workout_host_providers.dart';
import '../domain/workout.dart';
import 'widgets/workout_connected_timezone_settings_panel.dart';
import 'widgets/workout_host_panel.dart';

class WorkoutPage extends ConsumerWidget {
  const WorkoutPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Host construction clears/rebinds the workspace synchronously. Complete
    // that initialization before a descendant subscribes to its notifications.
    ref.watch(workoutHostControllerProvider);
    final workspace = ref.watch(workoutWorkspaceProvider);
    final writeEnabled = ref.watch(workoutWriteEnabledProvider);
    return ListenableBuilder(
      listenable: workspace ?? const _NoChanges(),
      builder: (context, _) {
        final state = workspace?.state;
        final blocked =
            state != null &&
            (state.requiresDiscardConfirmation || state.editor.pending != null);
        return PopScope(
          canPop: !blocked,
          child: NouraPage(
            title: 'Tập luyện',
            showBackButton: true,
            actions: [
              IconButton(
                tooltip: 'Múi giờ tài khoản',
                onPressed: () =>
                    context.pushNamed(AppRoutes.workoutSettingsName),
                icon: const Icon(Icons.settings_outlined),
              ),
            ],
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  writeEnabled
                      ? 'Môi trường kiểm thử DEV: lưu buổi tập đã được bật cho tài khoản kiểm thử.'
                      : 'Đang tích hợp M2: chưa bật lưu buổi tập lên máy chủ.',
                ),
                if (blocked)
                  const Text(
                    'Hãy lưu hoặc bỏ thay đổi trong trình ghi trước khi rời màn hình. Lệnh đang chờ phải được xử lý trước.',
                  ),
                Expanded(
                  child: WorkoutConnectedHostPanel(
                    chooseDate: (current) async {
                      final observed = ref.read(workoutWorkspaceProvider);
                      final draft = observed?.state.editor.draft;
                      final source = ref.read(workoutSdkSessionSourceProvider),
                          identity = ref
                              .read(workoutSdkSessionSourceProvider)
                              .identity;
                      final calendar = ref.read(
                        workoutCalendarResolverProvider,
                      );
                      if (observed == null ||
                          draft == null ||
                          calendar == null ||
                          identity == null ||
                          draft.date.value != current.value) {
                        return null;
                      }
                      final today = await calendar.refresh(
                        source.capture(identity),
                        draft.timezoneIana,
                      );
                      if (!context.mounted ||
                          !identical(
                            ref.read(workoutWorkspaceProvider),
                            observed,
                          ) ||
                          !identical(observed.state.editor.draft, draft) ||
                          !identical(source.identity, identity) ||
                          !observed.state.canNavigate) {
                        return null;
                      }
                      final first = today.calendar.subtract(
                        const Duration(days: 365),
                      );
                      final retained =
                          observed.state.editor.persisted?.draft.date;
                      if (!current.allowsWrite(
                        today: today,
                        retainedDate: retained,
                      )) {
                        return null;
                      }
                      final earliest =
                          retained != null && retained.calendar.isBefore(first)
                          ? retained.calendar
                          : first;
                      final latest =
                          retained != null &&
                              retained.calendar.isAfter(today.calendar)
                          ? retained.calendar
                          : today.calendar;
                      final selected = await showDatePicker(
                        context: context,
                        initialDate: current.calendar,
                        firstDate: earliest,
                        lastDate: latest,
                        selectableDayPredicate: (d) {
                          final day = WorkoutDate.parse(
                            '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
                          );
                          return day.allowsWrite(
                            today: today,
                            retainedDate: retained,
                          );
                        },
                      );
                      if (selected == null ||
                          !context.mounted ||
                          !identical(source.identity, identity) ||
                          !identical(observed.state.editor.draft, draft) ||
                          !observed.state.canNavigate) {
                        return null;
                      }
                      // Read the lease again after a long-lived picker; expiry/midnight
                      // must fail closed. Preserve the selected civil fields verbatim.
                      final fresh = await calendar.refresh(
                        source.capture(identity),
                        draft.timezoneIana,
                      );
                      final day = WorkoutDate.parse(
                        '${selected.year.toString().padLeft(4, '0')}-${selected.month.toString().padLeft(2, '0')}-${selected.day.toString().padLeft(2, '0')}',
                      );
                      return day.allowsWrite(
                            today: fresh,
                            retainedDate: retained,
                          )
                          ? day
                          : null;
                    },
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class WorkoutSettingsPage extends ConsumerWidget {
  const WorkoutSettingsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(workoutTimezoneOptionsProvider);
    return NouraPage(
      title: 'Múi giờ tập luyện',
      showBackButton: true,
      scrollable: true,
      child: options.when(
        data: (zones) =>
            WorkoutConnectedTimezoneSettingsPanel(timezoneOptions: zones),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Column(
          children: [
            const Text('Chưa tải được danh sách múi giờ từ máy chủ.'),
            TextButton(
              onPressed: () => ref.invalidate(workoutTimezoneOptionsProvider),
              child: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
  }
}

// Stable inert listenable for the unconfigured route; owns no external state.
class _NoChanges implements Listenable {
  const _NoChanges();
  @override
  void addListener(VoidCallback listener) {}
  @override
  void removeListener(VoidCallback listener) {}
}
