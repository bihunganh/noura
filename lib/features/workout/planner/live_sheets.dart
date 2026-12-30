import 'package:flutter/material.dart';

import '../application/workout_catalog_option.dart';
import '../application/workout_library.dart';
import '../application/workout_session_draft.dart';
import '../domain/workout.dart';
import '../presentation/widgets/workout_exercise_title.dart';

/// All fields in these sheets remain private to the editor until Apply.
class EffortSheet extends StatefulWidget {
  const EffortSheet(this.initial, {required this.allowDrop, super.key});
  final Map<String, dynamic> initial;
  final bool allowDrop;
  @override
  State<EffortSheet> createState() => _EffortSheetState();
}

class _EffortSheetState extends State<EffortSheet> {
  late final data = Map.of(widget.initial);
  Widget scale(String key, String label, List<num> options) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        children: [
          for (final n in {...options, if (data[key] is num) data[key] as num})
            ChoiceChip(
              label: Text(n.toString().replaceFirst('.', ',')),
              selected: data[key] == n,
              onSelected: (on) => setState(() {
                if (on) {
                  data[key] = n;
                } else {
                  data.remove(key);
                }
              }),
            ),
        ],
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => _FormBody(
    title: 'Chi tiết hiệp',
    children: [
      scale('rir', 'RIR · Số lần còn có thể tập', [
        0,
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        8,
        9,
        10,
      ]),
      const SizedBox(height: 12),
      scale('rpe', 'RPE · Mức gắng sức', [
        1,
        2,
        3,
        4,
        5,
        6,
        7,
        7.5,
        8,
        8.5,
        9,
        9.5,
        10,
      ]),
      if (widget.allowDrop)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Drop Set · Hiệp giảm tạ'),
          subtitle: const Text(
            'Đánh dấu hiệp chính này là lần giảm tạ. Ghi mỗi mức tạ thành một hiệp riêng.',
          ),
          value: data['drop'] == true,
          onChanged: (on) => setState(() => data['drop'] = on),
        ),
      const Text(
        'Bấm lại số đã chọn để bỏ. Thông tin bổ sung được lưu theo tài khoản trên máy.',
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => Navigator.pop(context, data),
        child: const Text('Áp dụng'),
      ),
    ],
  );
}

class MovementSheet extends StatefulWidget {
  const MovementSheet(this.initial, {required this.groups, super.key});
  final Map<String, dynamic> initial;
  final List<String> groups;
  @override
  State<MovementSheet> createState() => _MovementSheetState();
}

class _MovementSheetState extends State<MovementSheet> {
  late final data = Map.of(widget.initial);
  @override
  Widget build(BuildContext context) => _FormBody(
    title: 'Cài đặt bài tập',
    children: [
      Text('Nghỉ sau hiệp', style: Theme.of(context).textTheme.titleMedium),
      Wrap(
        spacing: 6,
        children: [
          for (final sec in {
            ...[0, 30, 45, 60, 90, 120, 150, 180, 240, 300],
            data['rest'] as int,
          })
            ChoiceChip(
              label: Text(sec == 0 ? 'Tắt' : '$sec s'),
              selected: data['rest'] == sec,
              onSelected: (_) => setState(() => data['rest'] = sec),
            ),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        'Superset · Ghép bài',
        style: Theme.of(context).textTheme.titleMedium,
      ),
      const Text(
        'Gán cùng một chữ cho các bài muốn tập liên tiếp. Đồng hồ nghỉ chạy sau bài cuối mỗi vòng.',
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final group in {
            '',
            'A',
            'B',
            'C',
            'D',
            'E',
            'F',
            ...widget.groups,
          })
            ChoiceChip(
              label: Text(group.isEmpty ? 'Không ghép' : group),
              selected: data['group'] == group,
              onSelected: (_) => setState(() => data['group'] = group),
            ),
        ],
      ),
      const SizedBox(height: 14),
      TextFormField(
        initialValue: data['note'] as String?,
        minLines: 1,
        maxLines: 4,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Ghi chú kỹ thuật'),
        onChanged: (text) => data['note'] = text.trim(),
      ),
      const Text(
        'Chỉ áp dụng cho buổi này. Thông tin bổ sung lưu theo tài khoản trên máy.',
      ),
      const SizedBox(height: 12),
      FilledButton(
        onPressed: () => Navigator.pop(context, data),
        child: const Text('Áp dụng'),
      ),
    ],
  );
}

class _FormBody extends StatelessWidget {
  const _FormBody({required this.title, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        MediaQuery.viewInsetsOf(context).bottom + 16,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              CloseButton(onPressed: () => Navigator.pop(context)),
            ],
          ),
          const SizedBox(height: 12),
          ...children,
        ],
      ),
    ),
  );
}

typedef Substitution = ({
  WorkoutCatalogOption option,
  WorkoutSide side,
  bool future,
});

class SubstituteSheet extends StatefulWidget {
  const SubstituteSheet({
    required this.catalog,
    required this.original,
    required this.templateName,
    super.key,
  });
  final List<WorkoutCatalogOption> catalog;
  final WorkoutExerciseDraft original;
  final String? templateName;
  @override
  State<SubstituteSheet> createState() => _SubstituteSheetState();
}

class _SubstituteSheetState extends State<SubstituteSheet> {
  String query = '';
  bool future = false;
  WorkoutCatalogOption? selected;
  WorkoutSide? side;
  @override
  Widget build(BuildContext context) {
    final options = widget.catalog.where(
      (o) =>
          !o.retired &&
          (o.exerciseId != widget.original.exerciseId ||
              o.basisId != widget.original.basisId),
    );
    final original = widget.catalog
        .where(
          (o) =>
              o.exerciseId == widget.original.exerciseId &&
              o.basisId == widget.original.basisId,
        )
        .firstOrNull;
    final muscle = original == null
        ? null
        : WorkoutLibrary.describe(original)?.muscle;
    final matches = options
        .where((o) => WorkoutLibrary.matches(o, query))
        .toList();
    if (muscle != null) {
      final front = matches
          .where((o) => WorkoutLibrary.describe(o)?.muscle == muscle)
          .toList();
      matches.removeWhere(front.contains);
      matches.insertAll(0, front);
    }
    final chosen = selected;
    return _FormBody(
      title: 'Thay bài tập',
      children: [
        if (chosen == null) ...[
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Tìm bài thay thế',
            ),
            onChanged: (s) => setState(() => query = s),
          ),
          const SizedBox(height: 10),
          if (muscle != null && query.isEmpty) Text('Ưu tiên nhóm cơ $muscle'),
          if (matches.isEmpty) const Text('Chưa có bài phù hợp.'),
          for (final option in matches)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: WorkoutExerciseTitle(
                option.exerciseId,
                option.displayName,
              ),
              subtitle: Text(option.basisLabel),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                FocusScope.of(context).unfocus();
                setState(() {
                  selected = option;
                  side = option.allowedSides.length == 1
                      ? option.allowedSides.first
                      : null;
                });
              },
            ),
        ] else ...[
          Text('Thay ${widget.original.displayName} bằng'),
          const SizedBox(height: 6),
          WorkoutExerciseTitle(chosen.exerciseId, chosen.displayName),
          Text(chosen.basisLabel),
          if (chosen.allowedSides.length > 1)
            Wrap(
              spacing: 8,
              children: [
                for (final s in chosen.allowedSides)
                  ChoiceChip(
                    label: Text(switch (s) {
                      WorkoutSide.left => 'Bên trái',
                      WorkoutSide.right => 'Bên phải',
                      WorkoutSide.bilateral => 'Hai bên',
                    }),
                    selected: s == side,
                    onSelected: (_) => setState(() => side = s),
                  ),
              ],
            ),
          if (widget.original.sets.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text(
                'Giữ ${widget.original.sets.length} hiệp trống. Mức tạ, số lần và ghi chú của bài cũ sẽ bị bỏ khỏi bản nháp.',
              ),
            ),
          if (widget.templateName != null)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Cập nhật cả mẫu ${widget.templateName}'),
              subtitle: const Text(
                'Áp dụng cho các buổi sau dùng mẫu này. Xóa tạ mục tiêu và ghi chú cũ của bài.',
              ),
              value: future,
              onChanged: (on) => setState(() => future = on),
            ),
          FilledButton(
            onPressed: side == null
                ? null
                : () => Navigator.pop<Substitution>(context, (
                    option: chosen,
                    side: side!,
                    future: future,
                  )),
            child: Text(
              future ? 'Thay bài và cập nhật mẫu' : 'Chỉ thay trong buổi này',
            ),
          ),
          TextButton(
            onPressed: () => setState(() {
              selected = null;
              query = '';
              future = false;
            }),
            child: const Text('Chọn bài khác'),
          ),
        ],
      ],
    );
  }
}
