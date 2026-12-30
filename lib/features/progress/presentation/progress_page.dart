import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_routes.dart';

import '../../../core/widgets/noura_page.dart';
import '../application/progress_comparison_media_binding.dart';
import '../application/progress_host_providers.dart';
import '../application/progress_photo_entry_providers.dart';
import '../application/progress_photo_deletion_controller.dart';
import '../application/progress_photo_deletion_providers.dart';
import '../application/progress_submission_providers.dart';
import 'progress_media_section.dart';
import 'widgets/progress_initial_timezone.dart';
import 'widgets/progress_local_panel.dart';
import 'widgets/progress_milestone_comparison.dart';
import '../application/progress_media_providers.dart';
import 'widgets/progress_overview.dart';
import 'widgets/progress_photo_entry_section.dart';
import 'widgets/progress_confirmation_section.dart';
import 'widgets/progress_pending_recovery_section.dart';
import 'widgets/progress_photo_deletion_section.dart';

class ProgressPage extends ConsumerStatefulWidget {
  const ProgressPage({
    super.key,
    this.showReview = false,
    this.openPhotos = false,
    this.sectionName,
    this.request,
  });
  final bool openPhotos;
  final String? sectionName;
  final Object? request;
  ProgressSection get initialSection => openPhotos
      ? ProgressSection.photos
      : ProgressSection.values
                .where((s) => s.name == sectionName)
                .firstOrNull ??
            ProgressSection.daily;
  final bool showReview;

  @override
  ConsumerState<ProgressPage> createState() => _ProgressPageState();
}

class _ProgressPageState extends ConsumerState<ProgressPage> {
  final _confirmation = GlobalKey<ProgressConfirmationSectionState>();
  bool _recovery = false;
  late ProgressSection _section = widget.initialSection;
  @override
  void didUpdateWidget(ProgressPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((widget.openPhotos && !oldWidget.openPhotos) ||
        (widget.sectionName != null &&
            (widget.sectionName != oldWidget.sectionName ||
                widget.request != oldWidget.request))) {
      _section = widget.initialSection;
    }
  }

  void _select(ProgressSection section) {
    FocusScope.of(context).unfocus();
    setState(() => _section = section);
  }

  void _showConfirmation() {
    final destination = _confirmation.currentContext;
    if (destination != null) Scrollable.ensureVisible(destination);
  }

  @override
  Widget build(BuildContext context) {
    // Bind/clear synchronously before descendants subscribe to the controller.
    ref.watch(progressHostBindingProvider);
    ref.watch(progressComparisonMediaBindingProvider);
    final controller = ref.watch(progressControllerProvider);
    final photoEntry = ref.watch(progressPhotoEntryControllerProvider);
    final photoDeletion = ref.watch(progressPhotoDeletionControllerProvider);
    final submission = ref.watch(progressDraftSubmissionProvider);
    final pending = submission.isEnabled
        ? submission
        : ref.watch(assistantWeightSubmissionProvider);
    return NouraPage(
      title: 'Tiến trình',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => ProgressOverview(
              state: controller.state,
              section: _section,
              onSelect: _select,
              onReview: widget.showReview
                  ? () => context.pushNamed(
                      AppRoutes.reviewName,
                      extra: 'selected-progress-phase',
                    )
                  : null,
            ),
          ),
          ProgressLocalPanel(
            section: _section,
            controller: controller,
            serverConfirmationAvailable: submission.isEnabled,
            timezoneSetup: submission.isEnabled
                ? () => submission.canSetupTimezone
                      ? ProgressInitialTimezone(
                          key: ValueKey((submission, controller.state)),
                          submission: submission,
                        )
                      : null
                : null,
            onShowConfirmation: _showConfirmation,
            onSaveManual: submission.isEnabled
                ? (draft) =>
                      _confirmation.currentState?.saveManual(draft) ??
                      Future<void>.value()
                : null,
            onSelectSection: _select,
            onReview: widget.showReview
                ? () => context.pushNamed(
                    AppRoutes.reviewName,
                    extra: 'selected-progress-phase',
                  )
                : null,
            onDeletePhase: (phase) =>
                _confirmation.currentState?.deletePhase(phase),
            onDeleteMeasurement: (row) =>
                _confirmation.currentState?.deleteMeasurement(row),
          ),
          if (_section == ProgressSection.comparison)
            ProgressMilestoneComparison(
              deletion: photoDeletion,
              controller: controller,
              media: ref.watch(progressPrivateMediaControllerProvider),
            ),
          Visibility(
            visible: _section == ProgressSection.photos,
            maintainState: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 16),
                ProgressPhotoEntrySection(
                  controller: photoEntry,
                  onCompareMetrics: () => _select(ProgressSection.comparison),
                ),
                const SizedBox(height: 12),
                ListenableBuilder(
                  listenable: photoDeletion,
                  builder: (_, child) {
                    if (photoDeletion.policy.privatePhotosOnly &&
                        (photoDeletion.state.phase ==
                                ProgressPhotoDeletionPhase.needsCheck ||
                            photoDeletion.state.phase ==
                                ProgressPhotoDeletionPhase.failed)) {
                      return const SizedBox.shrink();
                    }
                    return child!;
                  },
                  child: _section == ProgressSection.photos
                      ? ProgressMediaSection(
                          onCompare: () => _select(ProgressSection.comparison),
                        )
                      : const SizedBox.shrink(),
                ),
                const SizedBox(height: 12),
                ProgressPhotoDeletionSection(controller: photoDeletion),
              ],
            ),
          ),
          if (pending.isEnabled)
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                if (!controller.state.canPrepare ||
                    controller.state.preview != null) {
                  return const SizedBox.shrink();
                }
                return ListTile(
                  key: const Key('progress-recovery-menu'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16),
                  leading: const Icon(Icons.cloud_sync_outlined),
                  title: const Text('Lần trước đã lưu chưa?'),
                  trailing: Icon(
                    _recovery
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                  ),
                  onTap: () => setState(() => _recovery = !_recovery),
                );
              },
            ),
          ProgressConfirmationSection(
            compact: true,
            showRecovery: _recovery,
            key: _confirmation,
            controller: controller,
            submission: submission,
          ),
          ProgressPendingRecoverySection(
            compact: true,
            showRecovery: _recovery,
            controller: controller,
            // The shared journal may contain a phase or waist-only command.
            // A weight-only assistant cannot look it up or renew its preview.
            submission: pending,
          ),
        ],
      ),
    );
  }
}
