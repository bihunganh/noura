import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_routes.dart';

import '../../../core/widgets/noura_page.dart';
import '../application/progress_comparison_media_binding.dart';
import '../application/progress_host_providers.dart';
import '../application/progress_photo_entry_providers.dart';
import '../application/progress_photo_deletion_providers.dart';
import '../application/progress_submission_providers.dart';
import 'progress_media_section.dart';
import 'widgets/progress_local_panel.dart';
import 'widgets/progress_photo_entry_section.dart';
import 'widgets/progress_confirmation_section.dart';
import 'widgets/progress_pending_recovery_section.dart';
import 'widgets/progress_photo_deletion_section.dart';

class ProgressPage extends ConsumerWidget {
  const ProgressPage({super.key, this.showReview = false});
  final bool showReview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Bind/clear synchronously before descendants subscribe to the controller.
    ref.watch(progressHostBindingProvider);
    ref.watch(progressComparisonMediaBindingProvider);
    final controller = ref.watch(progressControllerProvider);
    final photoEntry = ref.watch(progressPhotoEntryControllerProvider);
    final photoDeletion = ref.watch(progressPhotoDeletionControllerProvider);
    final submission = ref.watch(progressDraftSubmissionProvider);
    return NouraPage(
      title: 'Tiến trình',
      scrollable: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showReview) ...[
            FilledButton.icon(
              onPressed: () => context.pushNamed(AppRoutes.reviewName),
              icon: const Icon(Icons.insights_rounded),
              label: const Text('Xem tổng kết giai đoạn'),
            ),
            const SizedBox(height: 16),
          ],
          ProgressLocalPanel(
            controller: controller,
            serverConfirmationAvailable: submission.isEnabled,
          ),
          ProgressConfirmationSection(
            controller: controller,
            submission: submission,
          ),
          ProgressPendingRecoverySection(
            controller: controller,
            submission: submission,
          ),
          ProgressPhotoEntrySection(controller: photoEntry),
          const ProgressMediaSection(),
          ProgressPhotoDeletionSection(controller: photoDeletion),
        ],
      ),
    );
  }
}
