import 'package:flutter/material.dart';

import 'workout_exercise_title.dart';

import '../../application/workout_guide.dart';
import '../../application/workout_guide_data.dart';

class WorkoutLibraryFilters extends StatelessWidget {
  const WorkoutLibraryFilters({
    required this.muscle,
    required this.equipment,
    required this.update,
    required this.enabled,
    super.key,
  });

  final String? muscle;
  final String? equipment;
  final void Function(String? muscle, String? equipment) update;
  final bool enabled;
  static const muscleKey = Key('workout-muscle-filter');
  static const equipmentKey = Key('workout-equipment-filter');

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      children: [
        for (final group in [true, false])
          _FilterChoice(
            key: group ? muscleKey : equipmentKey,
            enabled: enabled,
            label: group ? 'Nhóm cơ' : 'Dụng cụ',
            selected: group ? muscle : equipment,
            values: {
              for (final guide in workoutGuides.values)
                group ? guide.muscle : guide.equipment,
            },
            onChanged: (value) =>
                group ? update(value, equipment) : update(muscle, value),
          ),
      ],
    );
  }
}

class _FilterChoice extends StatelessWidget {
  const _FilterChoice({
    required super.key,
    required this.enabled,
    required this.label,
    required this.selected,
    required this.values,
    required this.onChanged,
  });

  final bool enabled;
  final String label;
  final String? selected;
  final Set<String> values;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      enabled: enabled,
      tooltip: 'Lọc theo ${label.toLowerCase()}',
      initialValue: selected ?? '',
      onSelected: (v) => onChanged(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        PopupMenuItem(value: '', child: Text('Tất cả ${label.toLowerCase()}')),
        for (final value in values)
          PopupMenuItem(value: value, child: Text(value)),
      ],
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                selected ?? label,
                style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: selected == null
                      ? null
                      : Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            const Icon(Icons.keyboard_arrow_down_rounded),
          ],
        ),
      ),
    );
  }
}

/// Read-only preview, never passed to the workout editor as a catalog option.
class WorkoutGuidePreview extends StatelessWidget {
  const WorkoutGuidePreview(this.guides, {super.key});
  final List<WorkoutGuide> guides;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      color: Colors.transparent,
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: const Icon(Icons.menu_book_outlined),
        title: Text(
          'Chỉ tham khảo (${guides.length})',
          style: theme.titleMedium,
        ),
        subtitle: const Text('Chưa thể thêm các bài này vào buổi tập.'),
        children: [
          for (final guide in guides)
            Container(
              alignment: Alignment.centerLeft,
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  WorkoutExerciseTitle(
                    guide.id,
                    guide.name,
                    style: theme.titleMedium,
                  ),
                  Text(
                    '${guide.muscle} · ${guide.equipment}',
                    style: theme.labelLarge,
                  ),
                  Text(guide.hint, style: theme.bodyMedium),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
