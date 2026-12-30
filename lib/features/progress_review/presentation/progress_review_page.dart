import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../progress/domain/progress.dart';
import '../../progress/presentation/widgets/m6_1g_info_toggle.dart';
import '../../workout/domain/workout.dart';
import '../../workout/domain/workout_summary.dart';
import '../../workout/presentation/widgets/workout_exercise_title.dart';
import '../application/review_controller.dart';
import '../domain/progress_review.dart';
import 'review_nutrition_format.dart';
import 'review_display.dart';
import 'review_pages.dart';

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

  bool get _loading =>
      controller.nutrition.status == ReviewStatus.loading ||
      controller.workout.status == ReviewStatus.loading ||
      controller.progress.status == ReviewStatus.loading;

  @override
  Widget build(BuildContext context) {
    final compact =
        filters != null &&
        (MediaQuery.sizeOf(context).width < 380 ||
            MediaQuery.textScalerOf(context).scale(1) > 1.15);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: compact ? 4 : null,
        toolbarHeight: compact
            ? MediaQuery.textScalerOf(
                context,
              ).scale(52).clamp(60, 108).toDouble()
            : null,
        title: Text(
          filters == null ? 'Progress Review' : 'Tổng kết giai đoạn',
          softWrap: true,
          maxLines: 2,
          style: compact
              ? const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)
              : null,
        ),
        actions: [
          if (onSelect != null)
            ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final current = controller.selection;
                if (current == null) return const SizedBox.shrink();
                return IconButton(
                  tooltip: 'Tải lại tổng kết',
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _loading
                      ? null
                      : () {
                          if (!_loading &&
                              identical(current, controller.selection)) {
                            onSelect!(current);
                          }
                        },
                );
              },
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: ListenableBuilder(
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
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.all(16),
              children: [
                if (selection != null && filters != null)
                  _ReviewOverview(
                    selection: selection,
                    nutrition: n.value,
                    workout: w.value,
                  ),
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
                if (selection != null && filters != null)
                  ..._summary(context, selection, endpoints!, n, w, p)
                else if (selection != null) ...[
                  Text('User mock: ${selection.owner}'),
                  Text(
                    selection.phase == null
                        ? 'Khoảng ngày tùy chọn'
                        : 'Giai đoạn: ${selection.phase!.id} • v${selection.phase!.version}',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  Text(
                    '${selection.range.start} → ${selection.range.end} • ${selection.selectedDays} ngày, gồm hai biên',
                  ),
                  Text('Mốc so sánh: ${endpoints![0]} → ${endpoints[1]}'),
                  _section(context, 'Dinh dưỡng', n, [
                    if (n.value case final v?) ...[
                      Text(
                        'Ngày có log: ${v.loggedDays}/${v.selectedDays} ngày',
                      ),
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
                      Text(v.adherenceText),
                      if (v.adherence case final a?)
                        ExpansionTile(
                          key: ValueKey(a),
                          title: const Text('Xem từng ngày'),
                          children: [
                            for (final line in a.details)
                              ListTile(title: Text(line)),
                          ],
                        ),
                    ],
                  ]),
                  _section(context, 'Tập luyện', w, [
                    if (w.value case final v?) ...[
                      Text('Buổi đã ghi hoàn tất: ${v.sessionCount}'),
                      Text(
                        'Working sets: ${v.workingSets} • có tải ${v.loadedWorkingSets} • reps-only ${v.repsOnlyWorkingSets}',
                      ),
                      Text(
                        'Volume tải ngoài: ${v.externalVolumeDecimal ?? 'chưa có tải ngoài'} kg·rep',
                      ),
                      const Text('PR trong khoảng đã chọn'),
                      for (final e in v.perExercise.entries)
                        Text(
                          '${e.key.exerciseId}/${e.key.basisId}/${e.key.side.name}/${e.key.mode.name}: '
                          '${_prLabel(e.value.best)} • ${e.value.best.session.date.value}',
                        ),
                    ],
                  ]),
                  _section(context, 'Chỉ số và ảnh', p, [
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
                  const Text(
                    'Mỗi miền có revision và thời điểm đọc riêng; không phải snapshot giao dịch liên miền.',
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }

  List<Widget> _summary(
    BuildContext context,
    ReviewSelection selection,
    List<ProgressDate> endpoints,
    ReviewDomain<ReviewNutrition> nutrition,
    ReviewDomain<WorkoutSummary> workout,
    ReviewDomain<ReviewProgress> progress,
  ) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 6),
      _section(context, 'Dinh dưỡng', nutrition, [
        if (nutrition.value case final n?) ...[
          Text('Đã ghi nhật ký ${n.loggedDays}/${n.selectedDays} ngày'),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: n.loggedDays / n.selectedDays,
            minHeight: 6,
            borderRadius: BorderRadius.circular(8),
            semanticsLabel: 'Tỷ lệ ngày có nhật ký',
          ),
          const SizedBox(height: 12),
          if (n.averageText case final avg?) ...[
            Text(
              '${reviewDecimal(avg['kcal']!)} kcal',
              style: theme.textTheme.headlineSmall,
            ),
            if (n.loggedDays < n.selectedDays)
              M61gInfoSection(
                toggleKey: const Key('review-nutrition-avg-info'),
                tooltip: 'Cách tính trung bình dinh dưỡng',
                summary: 'Trung bình trên ${n.loggedDays} ngày đã ghi',
                details:
                    'Ngày chưa ghi không được tính là 0. Nếu còn thiếu món, số trung bình chỉ phản ánh một phần bữa ăn.',
              )
            else
              Text('Trung bình trên ${n.loggedDays} ngày đã ghi'),
            const SizedBox(height: 8),
            Text(
              'Tổng năng lượng · ${reviewDecimal(n.totalText['kcal']!)} kcal',
            ),
            const Divider(height: 24),
            ExpansionTile(
              key: ObjectKey(n),
              tilePadding: EdgeInsets.zero,
              expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
              title: const Text('Chi tiết dưỡng chất'),
              children: [
                for (final entry in const {
                  'protein': 'Chất đạm',
                  'carb': 'Tinh bột và đường',
                  'fat': 'Chất béo',
                }.entries)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.circle,
                              size: 10,
                              color: switch (entry.key) {
                                'protein' => AppColors.of(
                                  context,
                                ).metricProtein,
                                'carb' => AppColors.of(
                                  context,
                                ).metricCarbohydrate,
                                _ => AppColors.of(context).metricFat,
                              },
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                entry.value,
                                style: theme.textTheme.labelLarge,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          'Tổng ${reviewDecimal(n.totalText[entry.key]!)} g  ·  Trung bình ${reviewDecimal(avg[entry.key]!)} g',
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ] else
            const Text('Chưa có dữ liệu để tính trung bình.'),
          if (n.loggedDays == 0)
            const Text('Bạn có thể bắt đầu ở Hôm nay → Ghi món ăn.'),
          const Divider(height: 24),
          Text(reviewDetails(n.adherenceText)),
          if (n.adherence case final a?)
            ExpansionTile(
              key: ValueKey(a),
              tilePadding: EdgeInsets.zero,
              title: const Text('Xem từng ngày'),
              children: [
                for (final line in a.details)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(reviewDetails(line)),
                  ),
              ],
            ),
        ],
      ], icon: Icons.restaurant_outlined),
      _section(context, 'Tập luyện', workout, [
        if (workout.value case final w?) ...[
          M61gInfoSection(
            toggleKey: const Key('review-workout-scope-info'),
            tooltip: 'Cách tính buổi tập hoàn tất',
            summary:
                '${w.sessionCount} buổi hoàn tất · ${w.workingSets} hiệp chính',
            summaryStyle: theme.textTheme.titleMedium,
            details:
                'Chỉ tính buổi đã lưu và hoàn thành. Ngày trống có thể là ngày bạn chưa ghi lại.',
          ),
          if (w.workingSets > 0) ...[
            const SizedBox(height: 12),
            _SetBreakdown(summary: w),
          ],
          if (w.externalVolumeDecimal case final volume?) ...[
            const SizedBox(height: 12),
            M61gInfoSection(
              toggleKey: const Key('review-workout-volume-info'),
              tooltip: 'Cách tính tổng khối lượng tập',
              summary: 'Tổng khối lượng tập',
              summaryChild: Wrap(
                spacing: 6,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text('Tổng khối lượng tập'),
                  Text(
                    '${reviewDecimal(volume)} kg·lần',
                    style: theme.textTheme.titleSmall,
                  ),
                ],
              ),
              details: 'Cộng mức tạ × số lần của từng hiệp chính có tạ.',
            ),
          ],
          if (w.perExercise.isNotEmpty) ...[
            const Divider(height: 24),
            Text('Hiệp tốt nhất mỗi bài', style: theme.textTheme.titleSmall),
            ReviewPages(
              key: ObjectKey(w),
              items: w.perExercise.values,
              buildPage: (rows) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _exercise(row.best, theme.textTheme),
                          Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                _performance(row.best),
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: AppColors.of(context).fitnessSuccess,
                                ),
                              ),
                              Text(
                                reviewDate(row.best.session.date.value),
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ], icon: Icons.fitness_center_rounded),
      _section(context, 'Số đo và ảnh', progress, [
        if (progress.value case final v?) ...[
          if (v.comparison case final comparison?) ...[
            Text('Thay đổi giữa hai mốc', style: theme.textTheme.titleSmall),
            Text(
              reviewPeriod(comparison.start.value, comparison.end.value),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Text(
              comparison.weightDelta == null
                  ? comparison.weightLabel
                  : 'Cân nặng · ${reviewDetails(comparison.weightLabel)}',
            ),
            Text(
              comparison.waistDelta == null
                  ? comparison.waistLabel
                  : 'Vòng eo · ${reviewDetails(comparison.waistLabel)}',
            ),
            const Divider(height: 24),
          ] else
            const Text('Chọn hai ngày khác nhau để so sánh số đo.'),
          LayoutBuilder(
            builder: (context, box) {
              final days = endpoints.toSet().toList()..sort();
              final wide =
                  days.length == 2 &&
                  box.maxWidth >= 258 &&
                  MediaQuery.textScalerOf(context).scale(1) <= 1.3;
              final blocks = [
                for (final day in days)
                  Container(
                    width: wide ? (box.maxWidth - 8) / 2 : box.maxWidth,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: day == days.last
                          ? AppColors.of(context).paleMint
                          : AppColors.of(context).surfaceInteractive,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (days.length == 2)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: day == days.first
                                  ? AppColors.of(context).lilac
                                  : AppColors.of(context).mint,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                day == days.first ? 'Trước' : 'Sau',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  color: AppColors.of(context).onAccent,
                                ),
                              ),
                            ),
                          ),
                        _measurementDay(context, v.snapshot, day),
                      ],
                    ),
                  ),
              ];
              return Wrap(spacing: 8, runSpacing: 8, children: blocks);
            },
          ),
          if (onSelect != null)
            _PhotoChoices(
              key: ObjectKey(v),
              progress: v,
              selection: selection,
              select: onSelect!,
            ),
          if (onSelect != null && GoRouter.maybeOf(context) != null)
            OutlinedButton.icon(
              key: const Key('review-open-album'),
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Mở album để xem và so sánh ảnh'),
              onPressed: () =>
                  context.go('${AppRoutes.progressPath}?section=photos'),
            ),
        ],
      ], icon: Icons.straighten_rounded),
      Text(
        'Ngày trống có thể do chưa ghi nhật ký. Số đo và ảnh không cho biết nguyên nhân thay đổi hay tỷ lệ cơ, mỡ.',
        style: theme.textTheme.bodySmall,
      ),
      const SizedBox(height: 20),
    ];
  }

  Widget _measurementDay(
    BuildContext context,
    ProgressSnapshot snapshot,
    ProgressDate date,
  ) {
    final row = snapshot.metricOn(date);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            reviewDate(date.value),
            style: Theme.of(context).textTheme.labelLarge,
          ),
          if (row == null || row.deleted)
            const Text('Chưa có số đo')
          else ...[
            Text(
              row.weight == null
                  ? 'Thiếu cân nặng'
                  : '${reviewDecimal(row.weight!.decimal)} kg',
            ),
            Text(
              row.waist == null
                  ? 'Thiếu vòng eo'
                  : '${reviewDecimal(row.waist!.decimal)} cm',
            ),
          ],
        ],
      ),
    );
  }

  String _performance(WorkoutPerformance p) => p.set.load == null
      ? '${p.set.reps} lần · không dùng tạ'
      : '${reviewDecimal(p.set.load!.decimal)} kg × ${p.set.reps} lần';

  Widget _exercise(WorkoutPerformance p, TextTheme theme) {
    final e = p.session.exercises.firstWhere((e) => e.sets.contains(p.set));
    final label =
        e.displayName +
        switch (e.side) {
          WorkoutSide.left => ' (trái)',
          WorkoutSide.right => ' (phải)',
          WorkoutSide.bilateral => '',
        };
    final english = workoutEnglishName(e.exerciseId, e.displayName);
    if (english == null) return Text(label, style: theme.titleMedium);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(english, style: theme.titleMedium),
        Text(label, style: theme.bodySmall),
      ],
    );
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
    BuildContext context,
    String title,
    ReviewDomain<T> domain,
    List<Widget> children, {
    IconData? icon,
  }) => Card(
    color: filters == null ? null : AppColors.of(context).surfaceElevated,
    shape: filters == null
        ? null
        : RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: AppColors.of(context).divider),
          ),
    margin: filters == null ? null : const EdgeInsets.symmetric(vertical: 8),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Row(
              children: [
                if (icon != null) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: switch (icon) {
                        Icons.restaurant_outlined => AppColors.of(context).mint,
                        Icons.fitness_center_rounded => AppColors.of(
                          context,
                        ).peach,
                        _ => AppColors.of(context).lilac,
                      },
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(9),
                      child: Icon(
                        icon,
                        size: 22,
                        color: AppColors.of(context).onAccent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (filters != null) const SizedBox(height: 6),
          if (filters == null || domain.status != ReviewStatus.ready)
            Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    switch (domain.status) {
                      ReviewStatus.unavailable => Icons.cloud_off_outlined,
                      ReviewStatus.loading => Icons.hourglass_top_rounded,
                      ReviewStatus.empty => Icons.event_busy_outlined,
                      ReviewStatus.ready => Icons.check_circle_outline_rounded,
                    },
                    size: 20,
                    color: domain.status == ReviewStatus.unavailable
                        ? AppColors.of(context).warning
                        : AppColors.of(context).textSecondary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(switch (domain.status) {
                      ReviewStatus.loading => 'Đang tải',
                      ReviewStatus.ready => 'Có dữ liệu',
                      ReviewStatus.empty => 'Chưa có dữ liệu ghi nhận',
                      ReviewStatus.unavailable =>
                        filters == null
                            ? 'Không tải được dữ liệu đầy đủ; thử lại lựa chọn'
                            : 'Không tải được dữ liệu đầy đủ. Hãy chọn “Tải lại tổng kết”.',
                    }),
                  ),
                ],
              ),
            ),
          if (filters != null && domain.loadedAt != null)
            Text(
              'Cập nhật lúc ${domain.loadedAt!.toLocal().toString().substring(11, 16)} · ${reviewDate(domain.loadedAt!.toLocal().toString().substring(0, 10))}',
              style: const TextStyle(fontSize: 12),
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
      final day = reviewDate(p.date.value);
      return byDate[p.date] == 1 ? day : '$day • ảnh $i';
    }

    // Number same-day photos before paging so their labels remain stable.
    final labels = {for (final photo in ready) photo: label(photo)};
    final pair = widget.progress.photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        const Divider(height: 24),
        Text('Mốc ảnh', style: Theme.of(context).textTheme.titleSmall),
        if (pair.length == 2)
          Text(
            'Hai ảnh đã chọn • ${reviewDate(pair.first.date.value)} và ${reviewDate(pair.last.date.value)}',
          ),
        if (ready.isEmpty)
          const Text('Chưa có ảnh sẵn sàng trong khoảng này.')
        else if (byDate.length == 1) ...[
          Text(
            '${ready.length} ảnh sẵn sàng ngày ${reviewDate(byDate.keys.single.value)}',
          ),
          const Text('Cần ảnh ở hai ngày khác nhau để so sánh.'),
        ] else ...[
          const Text(
            'Chọn hai ngày chụp để đối chiếu số đo. Xem ảnh riêng tư ở Tiến trình → Ảnh khi được phép.',
          ),
          Text(
            'Đã chọn ${chosen.length}/2 mốc',
            style: Theme.of(context).textTheme.labelLarge,
          ),
          if (ready.length > 6 && chosen.isNotEmpty)
            Wrap(
              spacing: 6,
              children: [
                for (final photo in chosen)
                  InputChip(
                    label: Text(labels[photo]!),
                    deleteButtonTooltipMessage: 'Bỏ mốc ${labels[photo]}',
                    onDeleted: () => setState(() => chosen.remove(photo)),
                  ),
              ],
            ),
          ReviewPages(
            items: ready,
            buildPage: (rows) => Wrap(
              spacing: 6,
              children: [
                for (final p in rows)
                  FilterChip(
                    label: Text(labels[p]!),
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

// Summary uses the already validated, request-specific values. An unavailable
// source leaves its figure blank rather than being displayed as a zero.
class _ReviewOverview extends StatelessWidget {
  const _ReviewOverview({
    required this.selection,
    required this.nutrition,
    required this.workout,
  });

  final ReviewSelection selection;
  final ReviewNutrition? nutrition;
  final WorkoutSummary? workout;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final range = selection.range;
    final period = reviewPeriod(range.start.value, range.end.value);
    final food = nutrition;
    final training = workout;
    return Container(
      padding: const EdgeInsets.all(18),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: AppColors.of(context).hero,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              selection.phase?.name ?? 'Tổng quan',
              style: text.headlineSmall?.copyWith(
                color: AppColors.of(context).onHero,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '$period · ${selection.selectedDays} ngày',
            style: text.labelLarge?.copyWith(color: AppColors.of(context).lime),
          ),
          if (food != null || training != null) ...[
            Divider(
              color: AppColors.of(context).onHero.withValues(alpha: 0.24),
              height: 28,
            ),
            Wrap(
              spacing: 24,
              runSpacing: 10,
              children: [
                if (food != null)
                  _figure(
                    context,
                    '${food.loggedDays}/${food.selectedDays}',
                    'Ngày ghi bữa ăn',
                  ),
                if (training != null)
                  _figure(
                    context,
                    '${training.sessionCount}',
                    'Buổi hoàn thành',
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _figure(BuildContext context, String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          color: AppColors.of(context).onHero,
          fontWeight: FontWeight.w800,
        ),
      ),
      Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.bodyMedium?.copyWith(color: AppColors.of(context).onHero),
      ),
    ],
  );
}

class _SetBreakdown extends StatelessWidget {
  const _SetBreakdown({required this.summary});
  final WorkoutSummary summary;

  @override
  Widget build(BuildContext context) {
    final loaded = summary.loadedWorkingSets;
    final countOnly = summary.repsOnlyWorkingSets;
    final color = AppColors.of(context).kg;
    final other = AppColors.of(context).reps;
    Widget label(Color c, String name) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          child: const SizedBox.square(dimension: 9),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(name, style: Theme.of(context).textTheme.bodyMedium),
        ),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: 12,
            child: Row(
              children: [
                if (loaded > 0)
                  Expanded(
                    flex: loaded,
                    child: ColoredBox(
                      color: color,
                      child: const SizedBox.expand(),
                    ),
                  ),
                if (countOnly > 0)
                  Expanded(
                    flex: countOnly,
                    child: ColoredBox(
                      color: other,
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 16,
          runSpacing: 4,
          children: [
            if (loaded > 0) label(color, '$loaded hiệp có tạ'),
            if (countOnly > 0) label(other, '$countOnly hiệp chỉ đếm số lần'),
          ],
        ),
      ],
    );
  }
}
