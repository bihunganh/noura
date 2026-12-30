import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../assistant/domain/assistant_scope.dart';
import '../../assistant/data/review_workout_calendar.dart';
import '../../assistant/data/assistant_suggestion.dart';
import '../../assistant/presentation/review_assistant_panel.dart';
import '../../assistant/presentation/food_action_panel.dart';
import '../../assistant/presentation/module_action_route.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_host_providers.dart';
import '../../progress/domain/progress.dart';
import '../application/review_app_host.dart';
import '../application/review_providers.dart';
import '../domain/progress_review.dart';
import 'progress_review_page.dart';
import 'review_export.dart';
import 'review_records.dart';
import 'review_display.dart';
import 'review_pages.dart';
import '../../progress/application/progress_submission_providers.dart';
import '../../workout/application/workout_host_providers.dart';

class ReviewRoute extends ConsumerStatefulWidget {
  const ReviewRoute({super.key, this.useSelectedPhase = false});
  final bool useSelectedPhase;

  @override
  ConsumerState<ReviewRoute> createState() => _ReviewRouteState();
}

class _ReviewRouteState extends ConsumerState<ReviewRoute> {
  String? _interruptedOwner;

  @override
  void initState() {
    super.initState();
    if (!widget.useSelectedPhase) return;
    final progress = ref.read(progressControllerProvider);
    final initial = progress.state;
    final phase = initial.snapshot?.phases
        .where(
          (p) =>
              !p.deleted &&
              p.id == initial.selectedPhaseId &&
              p.version == initial.selectedPhaseVersion &&
              p.range.key == initial.range.key,
        )
        .firstOrNull;
    if (phase == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(progress, ref.read(progressControllerProvider)) ||
          !identical(initial.snapshot, progress.state.snapshot) ||
          progress.state.selectedPhaseId != phase.id ||
          progress.state.selectedPhaseVersion != phase.version) {
        return;
      }
      final host = ref.read(reviewAppHostProvider);
      if (host == null ||
          !host.current ||
          host.gateway == null ||
          phase.ownerId != host.session.ownerId) {
        return;
      }
      // Reuse the same selection and server validation as tapping a phase
      // in Review. No owner, dates, photos or identifiers in the URL.
      host.select(_phaseSelection(host, progress.state, phase));
    });
  }

  @override
  Widget build(BuildContext context) {
    final host = ref.watch(reviewAppHostProvider);
    if (host == null) return _locked();
    ref.watch(progressHostBindingProvider);
    final progress = ref.watch(progressControllerProvider);
    return ListenableBuilder(
      listenable: Listenable.merge([host, progress]),
      builder: (context, _) {
        if (!host.current) return _locked();
        return ProgressReviewPage.connected(
          key: ObjectKey(host),
          controller: host.controller,
          onSelect: host.select,
          controls: _Filters(
            host: host,
            state: progress.state,
            interrupted: _interruptedOwner == host.session.ownerId,
            onInterrupted: () {
              if (mounted) {
                setState(() => _interruptedOwner = host.session.ownerId);
              }
            },
            dismiss: () => setState(() => _interruptedOwner = null),
          ),
        );
      },
    );
  }

  Widget _locked() => Scaffold(
    appBar: AppBar(title: const Text('Tổng kết giai đoạn')),
    body: const Center(child: Text('Đang kiểm tra tài khoản…')),
  );
}

ReviewSelection _phaseSelection(
  ReviewAppHost host,
  ProgressViewState state,
  ProgressGoalPhase p,
) {
  final active =
      state.selectedPhaseId == p.id &&
      state.selectedPhaseVersion == p.version &&
      state.range.key == p.range.key;
  final pair = active && state.photoPair.length == 2 ? state.photoPair : null;
  return ReviewSelection(
    owner: host.session.ownerId,
    phase: p,
    expectedPhaseVersion: p.version,
    range: p.range,
    firstDate: active ? state.comparison?.start : null,
    secondDate: active ? state.comparison?.end : null,
    firstPhotoId: pair?.first.id,
    secondPhotoId: pair?.last.id,
  );
}

class _Filters extends StatelessWidget {
  const _Filters({
    required this.host,
    required this.state,
    required this.interrupted,
    required this.onInterrupted,
    required this.dismiss,
  });
  final bool interrupted;
  final VoidCallback onInterrupted, dismiss;
  final ReviewAppHost host;
  final ProgressViewState state;

  Future<void> _recent(int days) async {
    if (!host.current) return;
    final local = DateTime.now();
    ProgressDate date(int back) => ProgressDate.parse(
      DateTime.utc(
        local.year,
        local.month,
        local.day - back,
      ).toIso8601String().split('T').first,
    );
    await host.select(
      ReviewSelection(
        owner: host.session.ownerId,
        range: ProgressRange(date(days - 1), date(0)),
      ),
    );
  }

  Widget _assistant(ReviewRequest request) {
    try {
      final scope = AssistantScope(host.controller, host.capture(request));
      return Consumer(
        builder: (context, ref, child) => ReviewAssistantPanel(
          key: ObjectKey(request),
          scope: scope,
          suggestWeight:
              const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
              ref.watch(assistantWeightOwnerProvider) ==
                  scope.selection.owner &&
              ref.watch(assistantWeightSubmissionProvider).isEnabled,
          suggestWorkout:
              const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
              ref.watch(workoutWriteEnabledProvider) &&
              ref.watch(workoutWriteGatewayProvider) != null,
          foodTextPilot: ref.watch(foodProofFactoryProvider) != null,
          suggestions: ref.watch(assistantSuggestionProvider),
          workoutToday: ref.watch(assistantWorkoutTodayProvider),
          openModule:
              const bool.fromEnvironment('NOURA_M5_MODULE_TEXT') &&
                  (ref.watch(assistantWeightOwnerProvider) ==
                          scope.selection.owner ||
                      ref.watch(workoutWriteEnabledProvider))
              ? (request) async {
                  final applied = await openModuleAction(context, request);
                  if (applied &&
                      request.scope.current &&
                      host.current &&
                      identical(request.scope.controller, host.controller)) {
                    try {
                      await host.select(request.scope.selection);
                    } catch (_) {
                      /* Receipt remains definitive. */
                    }
                  }
                  return applied;
                }
              : null,
        ),
      );
    } catch (_) {
      // A revoked lease must not interrupt the underlying review screen.
      return const SizedBox.shrink();
    }
  }

  Future<void> _custom(BuildContext context) async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100, 12, 31),
      helpText: 'Chọn ngày bắt đầu và kết thúc',
      saveText: 'Xem tổng kết',
      confirmText: 'Xem tổng kết',
      cancelText: 'Hủy',
      fieldStartLabelText: 'Từ ngày',
      fieldEndLabelText: 'Đến ngày',
    );
    if (!context.mounted || picked == null || !host.current) return;
    ProgressDate logical(DateTime d) =>
        ProgressDate.parse(d.toIso8601String().split('T').first);
    await host.select(
      ReviewSelection(
        owner: host.session.ownerId,
        range: ProgressRange(logical(picked.start), logical(picked.end)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: host.controller,
    builder: (context, _) {
      final selected = host.controller.selection;
      final owner = host.session.ownerId;
      final snapshot = state.snapshot;
      final phases = [
        if (host.gateway != null && snapshot?.ownerId == owner)
          for (final p in snapshot!.phases)
            if (!p.deleted && p.ownerId == owner) p,
      ];
      final choices = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (phases.isEmpty && state.phase != ProgressViewPhase.loading)
            Text(
              snapshot == null
                  ? 'Chưa tải được giai đoạn. Bạn vẫn có thể chọn ngày.'
                  : 'Bạn chưa tạo giai đoạn.',
            ),
          if (phases.isNotEmpty) ...[
            Text(
              'Giai đoạn của bạn',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            ReviewPages(
              key: ObjectKey(snapshot),
              items: phases,
              pageSize: 4,
              buildPage: (rows) => Column(
                children: [
                  for (final p in rows)
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        selected: selected?.phase?.id == p.id,
                        title: Text(p.name),
                        subtitle: Text(
                          reviewPeriod(p.range.start.value, p.range.end.value),
                        ),
                        selectedTileColor: Theme.of(
                          context,
                        ).colorScheme.secondaryContainer,
                        trailing: Icon(
                          selected?.phase?.id == p.id
                              ? Icons.check_circle
                              : Icons.chevron_right,
                        ),
                        onTap: host.loadingPhase
                            ? null
                            : () {
                                if (!host.loadingPhase) {
                                  host.select(_phaseSelection(host, state, p));
                                }
                              },
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => _custom(context),
            icon: const Icon(Icons.date_range_rounded),
            label: const Text('Chọn khoảng ngày'),
          ),
          if (const bool.fromEnvironment('NOURA_M5_MODULE_TEXT'))
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  onPressed: () => _recent(1),
                  label: const Text('Hôm nay'),
                ),
                ActionChip(
                  onPressed: () => _recent(7),
                  label: const Text('7 ngày gần nhất'),
                ),
              ],
            ),
        ],
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (interrupted)
            Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Chưa lưu được báo cáo vì dữ liệu đã thay đổi. Máy có thể đã tạo tệp trống. Hãy chọn lại kỳ và lưu lại.',
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng thông báo',
                    onPressed: dismiss,
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          if (selected == null) ...[
            Container(
              padding: const EdgeInsets.all(20),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: AppColors.of(context).hero,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.insights_rounded,
                    color: AppColors.of(context).lime,
                    size: 30,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Nhìn lại hành trình',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      color: AppColors.of(context).onHero,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Chọn khoảng thời gian để xem bữa ăn, buổi tập, số đo và hỏi Trợ lý.',
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: AppColors.of(context).onHero,
                    ),
                  ),
                ],
              ),
            ),
          ] else if (host.controller.currentRequest case final request?) ...[
            _assistant(request),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 6),
          if (state.phase == ProgressViewPhase.loading)
            const LinearProgressIndicator(),
          if (selected == null)
            choices
          else
            ExpansionTile(
              key: ObjectKey(selected),
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.date_range_rounded),
              title: const Text('Đổi thời gian'),
              children: [choices],
            ),
          if (host.loadingPhase) const LinearProgressIndicator(),
          if (host.message case final message?)
            Semantics(liveRegion: true, child: Text(message)),
          if (selected != null) ...[
            if (host.controller.currentRequest case final req?)
              ReviewExport(
                key: ObjectKey(req),
                host: host,
                request: req,
                onInterrupted: onInterrupted,
              ),
            if (const bool.fromEnvironment('NOURA_M5_RECORDS'))
              if (host.controller.currentRequest case final req?)
                ReviewRecords(key: ValueKey(req), host: host, request: req),
            if (selected.selectedDays > host.maxDays)
              Text('Để xem dinh dưỡng, hãy chọn tối đa ${host.maxDays} ngày.'),
          ],
        ],
      );
    },
  );
}
