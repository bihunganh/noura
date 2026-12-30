import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';
import 'progress_metric_chart.dart';

/// Saved readings only. Nutrition, training and assistant access belong to
/// Review, where they are bound to a verified phase and session.
class ProgressPhaseCard extends StatelessWidget {
  const ProgressPhaseCard({
    super.key,
    required this.phase,
    required this.today,
    required this.snapshot,
    required this.detailed,
    required this.detailsKey,
    required this.editKey,
    required this.deleteKey,
    required this.onDetails,
    required this.onEdit,
    required this.onDelete,
    required this.onReview,
    required this.onMeasure,
    required this.onCompare,
  });
  final ProgressGoalPhase phase;
  final ProgressDate? today;
  final ProgressSnapshot snapshot;
  final bool detailed;
  final Key detailsKey, editKey, deleteKey;
  final VoidCallback? onDetails,
      onEdit,
      onDelete,
      onReview,
      onMeasure,
      onCompare;

  int _days(ProgressDate end) => DateTime.parse(
    '${end.value}T00:00:00Z',
  ).difference(DateTime.parse('${phase.range.start.value}T00:00:00Z')).inDays;

  @override
  Widget build(BuildContext context) {
    final scheme = AppColors.of(context);
    final theme = Theme.of(context).textTheme;
    final range = phase.range;
    final now = today;
    final total = _days(range.end) + 1;
    final elapsed = now == null ? null : _days(now).clamp(0, total);
    final future = now != null && now.compareTo(range.start) < 0;
    final complete = now != null && now.compareTo(range.end) > 0;
    final rows =
        snapshot.metrics
            .where((m) => !m.deleted && range.contains(m.date))
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));
    return NouraSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (elapsed != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: future
                      ? scheme.lilac
                      : complete
                      ? scheme.peach
                      : scheme.mint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 6,
                    horizontal: 12,
                  ),
                  child: Text(
                    future
                        ? 'Sắp tới'
                        : complete
                        ? 'Đã kết thúc'
                        : 'Đang diễn ra',
                    style: theme.labelLarge?.copyWith(color: scheme.onAccent),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          Text(phase.name, style: theme.titleLarge),
          Text(phase.objective, style: theme.bodyLarge),
          if (phase.note.isNotEmpty && detailed)
            Text(phase.note, style: theme.bodySmall),
          const SizedBox(height: 10),
          Text(
            '${range.start.displayDay} – ${range.end.displayDay}',
            style: theme.bodyMedium,
          ),
          if (elapsed != null) ...[
            const SizedBox(height: 8),
            LinearProgressIndicator(
              value: elapsed / total,
              semanticsLabel: 'Thời gian đã trôi qua',
              borderRadius: BorderRadius.circular(6),
              minHeight: 6,
            ),
            const SizedBox(height: 6),
            Text('Đã qua $elapsed trong $total ngày', style: theme.bodySmall),
          ],
          if (!detailed) ...[
            if (rows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${rows.length} ngày có số đo · Gần nhất ${rows.last.date.displayDay}',
              ),
              Text(
                [
                  if (rows.last.weight case final value?)
                    '${_number(value)} kg',
                  if (rows.last.waist case final value?)
                    'Eo ${_number(value)} cm',
                ].join(' · '),
                style: theme.titleSmall,
              ),
            ],
            const SizedBox(height: 12),
            FilledButton.icon(
              key: detailsKey,
              onPressed: onDetails,
              label: const Text('Xem chi tiết'),
              icon: const Icon(Icons.insights_rounded),
            ),
          ] else ...[
            const Divider(height: 28),
            if (rows.isEmpty) ...[
              const Text('Bạn chưa có số đo trong giai đoạn này.'),
              if (future) const Text('Bạn có thể ghi số đo từ ngày bắt đầu.'),
            ] else ...[
              ProgressMetricChart(key: ObjectKey(snapshot), metrics: rows),
              for (final kind in ProgressMetricKind.values) ...[
                const SizedBox(height: 12),
                _trend(context, rows, kind),
              ],
            ],
            const SizedBox(height: 12),
            if (onMeasure != null)
              FilledButton.icon(
                onPressed: onMeasure,
                icon: const Icon(Icons.add),
                label: Text(rows.isEmpty ? 'Ghi số đo đầu tiên' : 'Ghi số đo'),
              ),
            if (onMeasure != null && onCompare != null)
              const SizedBox(height: 8),
            if (onCompare != null)
              OutlinedButton.icon(
                onPressed: onCompare,
                icon: const Icon(Icons.compare_rounded),
                label: const Text('So sánh trước và sau'),
              ),
            if (onReview != null) ...[
              const SizedBox(height: 10),
              Text(
                'Xem dinh dưỡng, buổi tập và hỏi trợ lý về giai đoạn này.',
                style: theme.bodyMedium,
              ),
              const SizedBox(height: 8),
              FilledButton.tonalIcon(
                key: const Key('progress-phase-review'),
                onPressed: onReview,
                icon: const Icon(Icons.insights_rounded),
                label: const Text('Xem tổng kết chi tiết'),
              ),
            ],
          ],
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              TextButton.icon(
                key: editKey,
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Sửa giai đoạn'),
              ),
              IconButton(
                key: deleteKey,
                tooltip: 'Xóa giai đoạn',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: onDelete,
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _number(ProgressValue value) => value.decimal.replaceAll('.', ',');

  Widget _trend(
    BuildContext context,
    List<ProgressDailyMetric> rows,
    ProgressMetricKind kind,
  ) {
    final weight = kind == ProgressMetricKind.weight;
    final title = weight ? 'Cân nặng' : 'Vòng eo';
    final unit = weight ? 'kg' : 'cm';
    ProgressValue? reading(ProgressDailyMetric m) =>
        weight ? m.weight : m.waist;
    final data = rows.where((m) => reading(m) != null).toList();
    if (data.isEmpty) return Text('Chưa ghi ${title.toLowerCase()}.');
    final first = data.first, last = data.last;
    final comparison = first == last
        ? null
        : ProgressComparison.fromSnapshot(snapshot, first.date, last.date);
    final label = weight ? comparison?.weightLabel : comparison?.waistLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label == null ? title : '$title · ${label.replaceAll('.', ',')}',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        Text('${first.date.displayDay} · ${_number(reading(first)!)} $unit'),
        if (comparison == null)
          const Text('Ghi thêm một ngày để xem thay đổi.')
        else
          Text('${last.date.displayDay} · ${_number(reading(last)!)} $unit'),
      ],
    );
  }
}
