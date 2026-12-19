import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/noura_empty_state.dart';
import '../application/progress_controller.dart';
import '../application/progress_host_providers.dart';
import '../application/progress_photo_deletion_providers.dart';
import 'widgets/progress_milestone_comparison.dart';
import '../application/progress_media_providers.dart';
import 'widgets/progress_private_photo_panel.dart';

class ProgressMediaSection extends ConsumerWidget {
  const ProgressMediaSection({this.onCompare, super.key});
  final VoidCallback? onCompare;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(progressMediaHostBindingProvider);
    final media = ref.watch(progressPrivateMediaControllerProvider);
    final progress = ref.watch(progressControllerProvider);
    final deletion = ref.watch(progressPhotoDeletionControllerProvider);
    return AnimatedBuilder(
      animation: Listenable.merge([host, deletion]),
      builder: (context, _) {
        if (host.phase == ProgressViewPhase.unavailable) {
          return const NouraEmptyState(
            key: ProgressPrivatePhotoPanel.unavailableKey,
            icon: Icons.link_off_rounded,
            title: 'Ảnh chưa kết nối',
            message: 'Hãy thử tải lại sau.',
          );
        }
        if (host.phase == ProgressViewPhase.loading ||
            host.phase == ProgressViewPhase.failed) {
          return NouraEmptyState(
            icon: Icons.photo_library_outlined,
            isLoading: host.phase == ProgressViewPhase.loading,
            title: 'Đang chờ dữ liệu tiến trình',
            message: 'Tải lại Tiến trình để mở ảnh riêng tư.',
          );
        }
        final binding = deletion.bindingIdentity;
        return ProgressPrivatePhotoPanel(
          controller: media,
          onCompare: onCompare == null
              ? null
              : (photo) {
                  selectGalleryMilestones(progress, media, photo);
                  onCompare!();
                },
          onDelete: !deletion.canSelect
              ? null
              : (photo) {
                  if (!identical(binding, deletion.bindingIdentity) ||
                      !media.state.choices.contains(photo) ||
                      !deletion.selectPhoto(photo.id, photo.version) ||
                      !deletion.canConfirm) {
                    return;
                  }
                  deletion.confirm(userConfirmed: true);
                },
        );
      },
    );
  }
}
