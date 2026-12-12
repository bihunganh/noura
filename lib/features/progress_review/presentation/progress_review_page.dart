import 'package:flutter/material.dart';
import '../../progress/domain/progress.dart';
import '../../workout/domain/workout.dart';
import '../../workout/domain/workout_summary.dart';
import '../application/review_controller.dart';
import '../domain/progress_review.dart';
import 'review_nutrition_format.dart';

/// Fixture choices stay on the standalone surface. The protected app route
/// delegates all selections to the session bridge and never displays raw IDs.
class ProgressReviewPage extends StatelessWidget {
  const ProgressReviewPage({
    super.key,
    required this.controller,
    required this.choices,
  }) : filters = null,
       onSelect = null;
  const ProgressReviewPage.connected({
    super.key,
    required this.controller,
    required Widget controls,
    required this.onSelect,
  }) : filters = controls,
       choices = const {};
  final Widget? filters;
  final ValueChanged<ReviewSelection>? onSelect;
  final ReviewController controller;
  final Map<String, ReviewSelection> choices;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(filters == null ? 'Progress Review' : 'Tổng kết giai đoạn'),
    ),
    body: ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final selection = controller.selection;
        final endpoints = selection == null
            ? null
            : ([selection.firstDate, selection.secondDate]..sort());
        final n = controller.nutrition,
            w = controller.workout,
            p = controller.progress;
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (filters != null)
              filters!
            else ...[
              const Text('DỮ LIỆU MOCK • chưa tích hợp dữ liệu thật'),
              Wrap(
                spacing: 8,
                children: [
                  for (final c in choices.entries)
                    OutlinedButton(
                      onPressed: () => controller.select(c.value),
                      child: Text(c.key),
                    ),
                ],
              ),
            ],
            if (selection == null && filters == null)
              const Text('Chọn user và giai đoạn/khoảng ngày'),
            if (selection != null) ...[
              if (filters == null) Text('User mock: ${selection.owner}'),
              if (filters != null) const SizedBox(height: 16),
              Text(
                selection.phase == null
                    ? 'Khoảng ngày tùy chọn'
                    : filters == null
                    ? 'Giai đoạn: ${selection.phase!.id} • v${selection.phase!.version}'
                    : selection.phase!.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                '${selection.range.start} → ${selection.range.end} • ${selection.selectedDays} ngày, gồm hai biên',
              ),
              Text('Mốc so sánh: ${endpoints![0]} → ${endpoints[1]}'),
              _section('Dinh dưỡng', n, [
                if (n.value case final v?) ...[
                  Text('Ngày có log: ${v.loggedDays}/${v.selectedDays} ngày'),
                  if (filters != null) ...[
                    const SizedBox(height: 8),
                    LinearProgressIndicator(
                      value: v.loggedDays / v.selectedDays,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Text('Tổng kcal: ${v.totalText['kcal']}'),
                  Text(
                    'Tổng protein/carb/fat (g): ${v.totalText['protein']} / ${v.totalText['carb']} / ${v.totalText['fat']}',
                  ),
                  Text(
                    v.averageText == null
                        ? 'Chưa có dữ liệu để tính trung bình'
                        : 'Trung bình trên ${v.loggedDays} ngày có log: ${v.averageText!['kcal']} kcal',
                  ),
                  if (v.averageText case final a?)
                    Text(
                      'TB protein/carb/fat (g), mẫu số ${v.loggedDays} ngày: ${a['protein']} / ${a['carb']} / ${a['fat']}',
                    ),
                  const Text('Adherence: tạm chưa tính'),
                ],
              ]),
              _section('Tập luyện', w, [
                if (w.value case final v?) ...[
                  Text('Buổi đã ghi hoàn tất: ${v.sessionCount}'),
                  Text(
                    'Working sets: ${v.workingSets} • có tải ${v.loadedWorkingSets} • reps-only ${v.repsOnlyWorkingSets}',
                  ),
                  Text(
                    v.externalVolumeDecimal == null && filters != null
                        ? 'Chưa ghi nhận tải ngoài'
                        : 'Volume tải ngoài: ${v.externalVolumeDecimal ?? 'chưa có tải ngoài'} kg·rep',
                  ),
                  if (v.perExercise.isNotEmpty || filters == null)
                    const Text('PR trong khoảng đã chọn'),
                  for (final e in v.perExercise.entries)
                    Text(
                      '${filters == null ? '${e.key.exerciseId}/${e.key.basisId}/${e.key.side.name}/${e.key.mode.name}' : _exercise(e.value.best)}: '
                      '${_prLabel(e.value.best)} • ${e.value.best.session.date.value}',
                    ),
                ],
              ]),
              _section('Chỉ số và ảnh', p, [
                if (p.value case final v?) ...[
                  Text(
                    v.comparison?.weightLabel ??
                        'Cần hai ngày khác nhau để so sánh cân nặng',
                  ),
                  Text(
                    v.comparison?.waistLabel ??
                        'Cần hai ngày khác nhau để so sánh vòng eo',
                  ),
                  for (final date in endpoints.toSet())
                    _measurement(v.snapshot, date),
                  if (onSelect != null)
                    _PhotoChoices(
                      key: ObjectKey(v),
                      progress: v,
                      selection: selection,
                      select: onSelect!,
                    )
                  else
                    Text(
                      v.photos.isEmpty
                          ? 'Chưa đủ cặp ảnh đúng mốc đã chọn'
                          : 'Cặp ảnh mock (metadata): ${v.photos.map((r) => '${r.id} • ${r.date} • v${r.version}').join(' / ')}',
                    ),
                ],
              ]),
              const Text(
                'Ngày thiếu log không có nghĩa không ăn/không tập. Không suy ra nhân quả hoặc thành phần cơ thể từ số liệu/ảnh.',
              ),
              if (filters == null)
                const Text(
                  'Mỗi miền có revision và thời điểm đọc riêng; không phải snapshot giao dịch liên miền.',
                ),
            ],
          ],
        );
      },
    ),
  );

  String _exercise(WorkoutPerformance p) {
    final e = p.session.exercises.firstWhere((e) => e.sets.contains(p.set));
    return e.displayName +
        switch (e.side) {
          WorkoutSide.left => ' (trái)',
          WorkoutSide.right => ' (phải)',
          WorkoutSide.bilateral => '',
        };
  }

  Widget _measurement(ProgressSnapshot snapshot, ProgressDate date) {
    final row = snapshot.metricOn(date);
    return Text(
      row == null || row.deleted
          ? '$date • Chưa có số đo'
          : '${row.date} • v${row.version}: ${row.weight?.decimal ?? 'thiếu'} kg / ${row.waist?.decimal ?? 'thiếu'} cm',
    );
  }

  String _prLabel(WorkoutPerformance p) => p.set.load == null
      ? '${p.set.reps} reps • không có tải ngoài'
      : '${p.set.load!.decimal} kg × ${p.set.reps} reps';

  Widget _section<T>(
    String title,
    ReviewDomain<T> domain,
    List<Widget> children,
  ) => Card(
    margin: filters == null ? null : const EdgeInsets.symmetric(vertical: 10),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          Text(switch (domain.status) {
            ReviewStatus.loading => 'Đang tải',
            ReviewStatus.ready => 'Có dữ liệu',
            ReviewStatus.empty => 'Chưa có dữ liệu ghi nhận',
            ReviewStatus.unavailable =>
              'Không tải được dữ liệu đầy đủ; thử lại lựa chọn',
          }),
          if (filters != null && domain.loadedAt != null)
            Text(
              'Đọc lúc ${domain.loadedAt!.toLocal().toString().substring(0, 16)}',
            ),
          if (filters != null) const SizedBox(height: 10),
          if (filters == null && domain.revision != null)
            Text('${domain.revision} • ${domain.loadedAt!.toIso8601String()}'),
          ...children,
        ],
      ),
    ),
  );
}

class _PhotoChoices extends StatefulWidget {
  const _PhotoChoices({
    super.key,
    required this.progress,
    required this.selection,
    required this.select,
  });
  final ReviewProgress progress;
  final ReviewSelection selection;
  final ValueChanged<ReviewSelection> select;

  @override
  State<_PhotoChoices> createState() => _PhotoChoicesState();
}

class _PhotoChoicesState extends State<_PhotoChoices> {
  late final chosen = widget.progress.photos.toList();
  @override
  Widget build(BuildContext context) {
    final ready = widget.progress.snapshot.photos
        .where((p) => p.state == ProgressPhotoState.ready)
        .toList();
    final byDate = <ProgressDate, int>{};
    for (final photo in ready) {
      byDate.update(photo.date, (n) => n + 1, ifAbsent: () => 1);
    }
    final indices = <ProgressDate, int>{};
    String label(ProgressPhoto p) {
      final i = indices.update(p.date, (n) => n + 1, ifAbsent: () => 1);
      return byDate[p.date] == 1 ? p.date.value : '${p.date} • ảnh $i';
    }

    final pair = widget.progress.photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        if (pair.length == 2)
          Text('Hai ảnh đã chọn • ${pair.first.date} và ${pair.last.date}'),
        if (ready.isEmpty)
          const Text('Chưa có ảnh sẵn sàng trong khoảng này.')
        else if (byDate.length == 1) ...[
          Text('${ready.length} ảnh sẵn sàng ngày ${byDate.keys.single}'),
          const Text('Cần ảnh ở hai ngày khác nhau để so sánh.'),
        ] else ...[
          const Text('Chọn hai ngày có ảnh để so sánh chỉ số.'),
          Wrap(
            spacing: 6,
            children: [
              for (final p in ready)
                FilterChip(
                  label: Text(label(p)),
                  selected: chosen.contains(p),
                  onSelected:
                      !chosen.contains(p) &&
                          (chosen.length == 2 ||
                              chosen.any((c) => c.date == p.date))
                      ? null
                      : (checked) => setState(() {
                          if (checked) {
                            chosen.add(p);
                          } else {
                            chosen.remove(p);
                          }
                        }),
                ),
            ],
          ),
          if (chosen.length == 2 &&
              (pair.isEmpty || !pair.every(chosen.contains)))
            TextButton(
              onPressed: () {
                final s = widget.selection;
                widget.select(
                  ReviewSelection(
                    owner: s.owner,
                    range: s.range,
                    phase: s.phase,
                    expectedPhaseVersion: s.phase?.version,
                    firstDate: chosen.first.date,
                    secondDate: chosen.last.date,
                    firstPhotoId: chosen.first.id,
                    secondPhotoId: chosen.last.id,
                  ),
                );
              },
              child: const Text('So sánh hai mốc đã chọn'),
            ),
        ],
      ],
    );
  }
}
