import 'package:flutter/material.dart';

import 'workout_exercise_title.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/catalog_art.dart';
import '../../application/workout_catalog_option.dart';
import '../../domain/workout.dart';

/// Inline so unavailable or switched accounts cannot leave a stale route open.
class WorkoutBeginnerGuide extends StatelessWidget {
  const WorkoutBeginnerGuide({required this.catalog, super.key});
  final List<WorkoutCatalogOption> catalog;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final heading = typography.titleSmall?.copyWith(
      color: AppColors.of(context).primary,
    );
    final copy = typography.bodyMedium?.copyWith(
      color: AppColors.of(context).textPrimary,
    );
    final active = catalog.where((e) => !e.retired);
    Widget section(String label, List<Widget> body, {Key? key}) =>
        ExpansionTile(
          key: key,
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: EdgeInsets.zero,
          childrenPadding: const EdgeInsets.only(bottom: 10),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          iconColor: AppColors.of(context).primary,
          collapsedIconColor: AppColors.of(context).textPrimary,
          title: Text(
            label,
            style: typography.titleMedium?.copyWith(
              color: AppColors.of(context).textPrimary,
            ),
          ),
          children: body,
        );
    Widget term(String label, String explanation, {String? english}) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (english != null) ...[
            Text(english, style: heading),
            Text(
              label,
              style: typography.bodySmall?.copyWith(
                color: AppColors.of(context).textPrimary,
              ),
            ),
          ] else
            Text(label, style: heading),
          const SizedBox(height: 3),
          Text(explanation, style: copy),
        ],
      ),
    );
    return section('Lần đầu ghi buổi tập?', [
      Text(
        'Bấm “Buổi tập mới”, chọn bài rồi ghi từng hiệp. Kiểm tra ngày và các hiệp đã tập trước khi lưu.',
        style: copy,
      ),
      const SizedBox(height: 14),
      term(
        'Hiệp và số lần',
        'Mỗi lần là một lượt làm động tác. Một hiệp gồm các lần liên tiếp. Ví dụ 3 hiệp × 10 lần là làm 10 lần mỗi hiệp, tổng cộng 3 hiệp.',
        english: 'Sets & Reps',
      ),
      term(
        'Mức tạ mỗi lần',
        'Nâng một quả tạ 10 kg trong 10 lần? Nhập 10 vào ô kg và 10 vào ô số lần.',
      ),
      if (active.isNotEmpty)
        section('Khám phá bài tập', [
          Builder(
            builder: (context) => _GuidePages(
              catalog: active.toList(),
              heading: heading,
              copy: copy,
            ),
          ),
        ]),
      section('Các kiểu tập và kỷ lục', [
        term(
          'Bài tự trọng',
          'Bạn dùng trọng lượng cơ thể, chỉ cần ghi số lần.',
        ),
        term(
          'Bài một bên',
          'Ghi riêng bên trái và bên phải. Với bài có tạ, nhập mức tạ của bên đang tập.',
        ),
        term(
          'Hiệp khởi động và hiệp chính',
          'Hiệp khởi động giúp bạn làm quen với động tác. Chỉ hiệp chính đã tập mới được tính vào thống kê khi hoàn thành buổi.',
        ),
        term(
          'Tổng khối lượng tập',
          'Mỗi hiệp có tạ được tính bằng mức tạ nhân số lần. Ví dụ 10 kg × 10 lần = 100 kg·lần. Cộng các hiệp chính đã tập có tạ để ra tổng.',
        ),
        term(
          'Kỷ lục cá nhân',
          'Xem hiệp chính tốt nhất trong lịch sử. Mỗi bài, thiết bị, bên tập và cách tính tạ có kỷ lục riêng.',
        ),
      ]),
    ], key: const Key('workout-beginner-guide'));
  }
}

class _GuidePages extends StatefulWidget {
  const _GuidePages({
    required this.catalog,
    required this.heading,
    required this.copy,
  });
  final List<WorkoutCatalogOption> catalog;
  final TextStyle? heading, copy;
  @override
  State<_GuidePages> createState() => _GuidePagesState();
}

class _GuidePagesState extends State<_GuidePages> {
  int page = 0;
  @override
  Widget build(BuildContext context) {
    final heading = widget.heading, copy = widget.copy;
    const size = 6;
    final pages = (widget.catalog.length / size).ceil();
    final index = page.clamp(0, pages - 1);
    return Column(
      children: [
        if (pages > 1)
          WorkoutLibraryPager(
            page: index,
            count: pages,
            onPage: (value) => setState(() => page = value),
          ),
        for (final option in widget.catalog.skip(index * size).take(size))
          ExpansionTile(
            key: ObjectKey(option),
            tilePadding: EdgeInsets.zero,
            shape: const Border(),
            collapsedShape: const Border(),
            iconColor: AppColors.of(context).primary,
            collapsedIconColor: AppColors.of(context).textPrimary,
            leading: ExerciseIllustration(option.displayName, size: 54),
            title: WorkoutExerciseTitle(
              option.exerciseId,
              option.displayName,
              style: heading,
            ),
            subtitle: Text(
              option.mode == WorkoutLoadMode.repsOnly
                  ? 'Chỉ đếm số lần'
                  : option.basisLabel,
              style: copy,
            ),
            childrenPadding: const EdgeInsets.only(top: 6, bottom: 16),
            children: [
              Center(
                child: ExerciseIllustration(option.displayName, size: 196),
              ),
            ],
          ),
      ],
    );
  }
}

class WorkoutLibraryPager extends StatelessWidget {
  const WorkoutLibraryPager({
    super.key,
    required this.page,
    required this.count,
    required this.onPage,
  });
  final int page, count;
  final ValueChanged<int>? onPage;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Trang bài tập trước',
        onPressed: page == 0 || onPage == null ? null : () => onPage!(page - 1),
        icon: const Icon(Icons.chevron_left_rounded),
      ),
      Expanded(
        child: Text('Trang ${page + 1}/$count', textAlign: TextAlign.center),
      ),
      IconButton(
        tooltip: 'Trang bài tập sau',
        onPressed: page + 1 >= count || onPage == null
            ? null
            : () => onPage!(page + 1),
        icon: const Icon(Icons.chevron_right_rounded),
      ),
    ],
  );
}
