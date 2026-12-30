import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/progress_value_picker.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../application/workout_catalog_option.dart';
import '../application/workout_library.dart';
import '../domain/workout.dart';
import '../presentation/widgets/workout_exercise_title.dart';
import '../presentation/widgets/workout_library_filters.dart';
import 'book.dart';
import 'templates_rules.dart';

part 'templates_editor.dart';
part 'templates_program.dart';

const _days = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];
const _gap = SizedBox(height: 12);

String _copyName(String name) {
  final result = 'Bản sao · $name';
  // Do not split a UTF-16 surrogate pair at the name limit.
  return result.length <= 60
      ? result
      : result
            .substring(0, 60)
            .replaceFirst(RegExp(r'[\uD800-\uDBFF]$'), '')
            .trimRight();
}

String _side(WorkoutSide side) => switch (side) {
  WorkoutSide.left => 'Trái',
  WorkoutSide.right => 'Phải',
  WorkoutSide.bilateral => '',
};

String _moveSummary(PlanMove m) => [
  if (_side(m.side).isNotEmpty) _side(m.side),
  if (m.warmups > 0) '${m.warmups} khởi động',
  '${m.sets} × ${m.low}${m.low == m.high ? '' : '–${m.high}'}',
  if (m.load.isNotEmpty) '${m.load.replaceAll('.', ',')} kg',
  'Nghỉ ${m.rest} s',
  if (m.group.isNotEmpty) 'Superset ${m.group}',
  if (m.drop) 'Drop Set',
].join(' · ');

String _templateSummary(PlanTemplate template) {
  final sets = template.moves.fold(0, (n, move) => n + move.sets);
  return '${template.moves.length} bài · $sets hiệp chính';
}

Widget _card(List<Widget> children, {Color? color}) => Card(
  margin: const EdgeInsets.only(bottom: 10),
  color: color,
  child: Padding(
    padding: const EdgeInsets.all(12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  ),
);

/// Editor routes only present a draft owned by the active book. A session
/// change invalidates both pending editor results and route contents.
Future<T?> _open<T>(BuildContext context, PlanBook book, Widget child) async {
  if (!book.active) {
    return null;
  }
  final result = await Navigator.of(context).push<T>(
    MaterialPageRoute(
      builder: (context) => ListenableBuilder(
        listenable: book,
        builder: (context, _) => book.active
            ? child
            : Scaffold(
                appBar: AppBar(title: const Text('Giáo án')),
                body: const Center(child: Text('Phiên đã kết thúc.')),
              ),
      ),
    ),
  );
  return book.active && context.mounted ? result : null;
}

Future<PlanTemplate?> editPlanTemplate(
  BuildContext context,
  PlanBook book,
  PlanTemplate draft,
) => _open<PlanTemplate>(
  context,
  book,
  _TemplateEditor(book: book, draft: draft, persist: true),
);

class TemplatesPanel extends StatefulWidget {
  const TemplatesPanel({
    super.key,
    required this.book,
    required this.onScheduleTemplate,
    required this.onScheduleProgram,
    required this.onStart,
    required this.onLibrary,
  });
  final PlanBook book;
  final ValueChanged<String> onScheduleTemplate, onScheduleProgram;
  final ValueChanged<PlanTemplate> onStart;
  final VoidCallback onLibrary;
  @override
  State<TemplatesPanel> createState() => _TemplatesPanelState();
}

class _TemplatesPanelState extends State<TemplatesPanel> {
  PlanBook get book => widget.book;
  bool programs = true;
  String filter = '';
  int limit = 8;
  @override
  void didUpdateWidget(covariant TemplatesPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(book, oldWidget.book)) {
      programs = true;
      filter = '';
      limit = 8;
    }
  }

  Future<void> _edit({PlanTemplate? source, bool copy = false}) async {
    final ownerBook = book;
    final draft = PlanTemplate(
      id: source == null || copy ? book.newId() : source.id,
      name: source == null
          ? ''
          : copy
          ? _copyName(source.name)
          : source.name,
      moves: source?.moves ?? [],
    );
    final result = await editPlanTemplate(context, ownerBook, draft);
    if (!mounted || result == null || !identical(ownerBook, book)) {
      return;
    }
    _saved(
      'Đã lưu mẫu ${result.name}',
      () => widget.onScheduleTemplate(result.id),
    );
  }

  Future<void> _program({PlanProgram? source, bool copy = false}) async {
    final ownerBook = book;
    if (source == null) {
      final split = await _open<TemplateSplit>(context, book, const _Splits());
      if (!mounted || split == null || !identical(ownerBook, book)) {
        return;
      }
      final starter = prepareSplit(split, book.catalog, book.newId);
      final created = await _open<PlanProgram>(
        context,
        book,
        _ProgramEditor(
          book: book,
          program: starter.program,
          templates: starter.templates,
          missing: starter.missing,
        ),
      );
      if (!mounted || created == null || !identical(ownerBook, book)) {
        return;
      }
      _saved(
        'Đã lưu ${created.name}',
        () => widget.onScheduleProgram(created.id),
      );
    } else {
      final draft = copy
          ? PlanProgram(
              id: book.newId(),
              name: _copyName(source.name),
              days: source.days,
            )
          : source;
      final edited = await _open<PlanProgram>(
        context,
        book,
        _ProgramEditor(
          book: book,
          program: draft,
          templates: const [],
          missing: 0,
        ),
      );
      if (!mounted || edited == null || !identical(ownerBook, book)) {
        return;
      }
      _saved(
        'Đã lưu ${edited.name}',
        () => widget.onScheduleProgram(edited.id),
      );
    }
  }

  void _saved(String message, VoidCallback schedule) {
    final ownerBook = book;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Lên lịch',
            onPressed: () {
              if (mounted && ownerBook.active && identical(book, ownerBook)) {
                schedule();
              }
            },
          ),
        ),
      );
  }

  Future<void> _delete(PlanEntry item) async {
    final owner = book;
    bool current() => mounted && owner.active && identical(book, owner);
    final program = item is PlanProgram;
    final label = program ? 'chương trình' : 'mẫu buổi tập';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => ListenableBuilder(
        listenable: owner,
        builder: (ctx, _) {
          final problem = current()
              ? owner.deletionProblem(item)
              : 'Phiên đã kết thúc.';
          void close(bool result) {
            if (ModalRoute.of(ctx)?.isCurrent == true) {
              Navigator.pop(ctx, result);
            }
          }

          return AlertDialog(
            scrollable: true,
            title: Text(
              problem == null ? 'Xóa $label?' : 'Chưa thể xóa $label',
            ),
            content: Text(
              problem ??
                  (program
                      ? 'Xóa “${item.name}”? Các mẫu buổi tập, lịch đã lên, lời nhắc và lịch sử tập vẫn được giữ lại.'
                      : 'Xóa “${item.name}”? Lịch sử tập vẫn được giữ lại.'),
            ),
            actions: [
              TextButton(
                onPressed: () => close(false),
                child: Text(problem == null ? 'Hủy' : 'Đóng'),
              ),
              if (problem == null)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Theme.of(ctx).colorScheme.error,
                    foregroundColor: Theme.of(ctx).colorScheme.onError,
                  ),
                  onPressed: () => close(true),
                  child: const Text('Xóa'),
                ),
            ],
          );
        },
      ),
    );
    if (!current() || confirmed != true) return;
    String message;
    try {
      await owner.deleteEntry(item);
      message = 'Đã xóa $label.';
    } catch (_) {
      message = 'Chưa xác minh được việc xóa. Hãy tải lại giáo án để kiểm tra.';
    }
    if (!mounted || !current()) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _actions(
    PlanEntry item, {
    required VoidCallback edit,
    required VoidCallback copy,
  }) {
    final owner = book;
    return PopupMenuButton<VoidCallback>(
      tooltip: 'Tùy chọn',
      onSelected: (action) {
        if (mounted && identical(book, owner) && owner.active) action();
      },
      itemBuilder: (_) => [
        PopupMenuItem(value: edit, child: const Text('Chỉnh sửa')),
        PopupMenuItem(value: copy, child: const Text('Nhân bản')),
        PopupMenuItem(value: () => _delete(item), child: const Text('Xóa')),
      ],
    );
  }

  Widget _programCard(PlanProgram p) {
    final templates = {for (final t in book.templates) t.id: t};
    final valid = p.days.whereType<String>().every(
      (id) =>
          templates[id] != null &&
          validateTemplate(templates[id]!, book.catalog) == null,
    );
    return _card([
      Row(
        children: [
          Expanded(
            child: Text(p.name, style: Theme.of(context).textTheme.titleMedium),
          ),
          _actions(
            p,
            edit: () => _program(source: p),
            copy: () => _program(source: p, copy: true),
          ),
        ],
      ),
      for (final (i, id) in p.days.indexed)
        if (id != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                SizedBox(
                  width: 42,
                  child: Text(
                    _days[i],
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                Expanded(
                  child: Text(templates[id]?.name ?? 'Mẫu không khả dụng'),
                ),
              ],
            ),
          ),
      if (!valid)
        Text(
          'Hãy kiểm tra các mẫu trong chương trình trước khi lên lịch.',
          style: TextStyle(color: AppColors.of(context).warning),
        ),
      _gap,
      FilledButton.icon(
        onPressed: valid ? () => widget.onScheduleProgram(p.id) : null,
        icon: const Icon(Icons.event_repeat_rounded),
        label: const Text('Lên lịch'),
      ),
    ]);
  }

  Widget _templateCard(PlanTemplate template) {
    final error = validateTemplate(template, book.catalog);
    return _card([
      Row(
        children: [
          Expanded(
            child: Text(
              template.name,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          _actions(
            template,
            edit: () => _edit(source: template),
            copy: () => _edit(source: template, copy: true),
          ),
        ],
      ),
      ExpansionTile(
        tilePadding: EdgeInsets.zero,
        title: Text(
          _templateSummary(template),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        children: [
          for (final m in template.moves)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  WorkoutExerciseTitle(m.exerciseId, m.name),
                  Text(_moveSummary(m)),
                  if (m.note.isNotEmpty) Text(m.note),
                ],
              ),
            ),
        ],
      ),
      if (error != null)
        Text(error, style: TextStyle(color: AppColors.of(context).warning)),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            onPressed: error == null ? () => widget.onStart(template) : null,
            child: const Text('Bắt đầu tập'),
          ),
          OutlinedButton(
            onPressed: error == null
                ? () => widget.onScheduleTemplate(template.id)
                : null,
            child: const Text('Lên lịch'),
          ),
        ],
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: book,
    builder: (context, _) {
      if (!book.active) {
        return const SizedBox.shrink();
      }
      bool match(String name) => foldVietnamese(name).contains(filter);
      final entries = programs
          ? book.programs.reversed.where((p) => match(p.name)).map(_programCard)
          : book.templates.reversed
                .where(
                  (t) =>
                      match(t.name) ||
                      t.moves.any(
                        (m) =>
                            match(m.name) ||
                            match(
                              workoutEnglishName(m.exerciseId, m.name) ?? '',
                            ),
                      ),
                )
                .map(_templateCard);
      final count = programs ? book.programs.length : book.templates.length;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final isProgram in [true, false])
                ChoiceChip(
                  label: Text(isProgram ? 'Chương trình' : 'Mẫu buổi tập'),
                  selected: programs == isProgram,
                  showCheckmark: false,
                  onSelected: (_) => setState(() {
                    programs = isProgram;
                    filter = '';
                    limit = 8;
                  }),
                ),
            ],
          ),
          _gap,
          FilledButton.icon(
            key: const Key('plan-add'),
            onPressed: () => programs ? _program() : _edit(),
            icon: const Icon(Icons.add_rounded),
            label: Text(programs ? 'Tạo chương trình' : 'Tạo mẫu buổi tập'),
          ),
          TextButton.icon(
            onPressed: widget.onLibrary,
            icon: const Icon(Icons.fitness_center_rounded),
            label: const Text('Thư viện bài tập'),
          ),
          if (count == 0)
            _card([
              Icon(
                programs
                    ? Icons.calendar_month_outlined
                    : Icons.view_list_outlined,
                color: AppColors.of(context).secondary,
                size: 30,
              ),
              _gap,
              Text(
                programs ? 'Xếp lịch theo tuần' : 'Lưu buổi tập thường dùng',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 6),
              Text(
                programs
                    ? 'Chọn Push Pull Legs, Upper Lower, Full Body, Bro Split, Arnold Split hoặc tự sắp xếp từng ngày.'
                    : 'Chọn bài, đặt số hiệp và thời gian nghỉ. Bạn cũng có thể lưu một buổi đã tập từ Lịch sử.',
                textAlign: TextAlign.center,
              ),
            ], color: AppColors.of(context).paleMint)
          else ...[
            if (count > 4 || filter.isNotEmpty) ...[
              TextField(
                key: ValueKey((book, programs)),
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: programs
                      ? 'Tìm chương trình'
                      : 'Tìm mẫu hoặc bài tập',
                ),
                onChanged: (v) => setState(() {
                  filter = foldVietnamese(v).trim();
                  limit = 8;
                }),
              ),
              _gap,
            ],
            if (entries.isEmpty) const Text('Không có kết quả phù hợp.'),
            ...entries.take(limit),
            if (entries.length > limit)
              TextButton(
                onPressed: () => setState(() => limit += 8),
                child: const Text('Xem thêm'),
              ),
          ],
        ],
      );
    },
  );
}
