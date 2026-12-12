import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/widgets/noura_empty_state.dart';
import '../application/progress_controller.dart';
import '../application/progress_media_providers.dart';
import 'widgets/progress_private_photo_panel.dart';

class ProgressMediaSection extends ConsumerWidget {
  const ProgressMediaSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final host = ref.watch(progressMediaHostBindingProvider);
    final media = ref.watch(progressPrivateMediaControllerProvider);
    return AnimatedBuilder(
      animation: host,
      builder: (context, _) {
        if (host.phase == ProgressViewPhase.unavailable) {
          return const NouraEmptyState(
            key: ProgressPrivatePhotoPanel.unavailableKey,
            icon: Icons.link_off_rounded,
            title: 'Nguồn ảnh riêng tư chưa sẵn sàng',
            message: 'Chưa kết nối nguồn tiến trình và ảnh riêng tư.',
          );
        }
        if (host.phase == ProgressViewPhase.loading ||
            host.phase == ProgressViewPhase.failed) {
          return NouraEmptyState(
            icon: Icons.photo_library_outlined,
            isLoading: host.phase == ProgressViewPhase.loading,
            title: 'Ảnh theo khoảng ngày đang xem',
            message: 'Cần tải được tiến trình trước khi chọn ảnh riêng tư.',
          );
        }
        return ProgressPrivatePhotoPanel(controller: media);
      },
    );
  }
}
