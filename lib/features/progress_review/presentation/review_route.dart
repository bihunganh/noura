import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../progress/application/progress_controller.dart';
import '../../progress/application/progress_host_providers.dart';
import '../../progress/domain/progress.dart';
import '../application/review_app_host.dart';
import '../application/review_providers.dart';
import '../domain/progress_review.dart';
import 'progress_review_page.dart';

class ReviewRoute extends ConsumerWidget {
  const ReviewRoute({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
          controls: _Filters(host: host, state: progress.state),
        );
      },
    );
  }

  Widget _locked() => Scaffold(
    appBar: AppBar(title: const Text('Tổng kết giai đoạn')),
    body: const Center(child: Text('Đang xác nhận phiên đăng nhập…')),
  );
}

class _Filters extends StatelessWidget {
  const _Filters({required this.host, required this.state});
  final ReviewAppHost host;
  final ProgressViewState state;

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

  ReviewSelection _phase(ProgressGoalPhase p) {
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Chọn giai đoạn',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 6),
          if (state.phase == ProgressViewPhase.loading)
            const LinearProgressIndicator(),
          if (phases.isEmpty && state.phase != ProgressViewPhase.loading)
            Text(
              snapshot == null
                  ? 'Chưa tải được giai đoạn. Bạn vẫn có thể xem theo ngày.'
                  : 'Chưa có giai đoạn nào. Hãy chọn khoảng ngày.',
            ),
          for (final p in phases)
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                selected: selected?.phase?.id == p.id,
                title: Text(p.name),
                subtitle: Text('${p.range.start} → ${p.range.end}'),
                trailing: Icon(
                  selected?.phase?.id == p.id
                      ? Icons.check_circle
                      : Icons.chevron_right,
                ),
                onTap: () => host.select(_phase(p)),
              ),
            ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            onPressed: () => _custom(context),
            icon: const Icon(Icons.date_range_rounded),
            label: const Text('Chọn khoảng ngày'),
          ),
          if (host.loadingPhase) const LinearProgressIndicator(),
          if (host.message case final message?) Text(message),
          if (selected != null) ...[
            TextButton.icon(
              onPressed: () => host.select(selected),
              icon: const Icon(Icons.refresh),
              label: const Text('Tải lại tổng kết'),
            ),
            if (selected.selectedDays > host.maxDays)
              Text(
                'Dinh dưỡng hỗ trợ tối đa ${host.maxDays} ngày mỗi lượt đọc. Hãy chọn khoảng ngắn hơn để xem phần này.',
              ),
          ] else if (!host.loadingPhase)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: Text(
                'Xem dinh dưỡng, buổi tập và thay đổi chỉ số trong cùng khoảng ngày. Bạn có thể chọn hai mốc ảnh trong phần Chỉ số và ảnh.',
              ),
            ),
        ],
      );
    },
  );
}
