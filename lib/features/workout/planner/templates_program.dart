part of 'templates.dart';

class _Splits extends StatelessWidget {
  const _Splits();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Tạo chương trình')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Chọn mẫu khởi đầu. Bạn có thể đổi từng bài và từng ngày trước khi lưu.',
          ),
          _gap,
          for (final split in TemplateSplit.values)
            Card(
              color: split == TemplateSplit.custom
                  ? AppColors.of(context).paleMint
                  : null,
              margin: const EdgeInsets.only(bottom: 10),
              child: InkWell(
                key: ValueKey('plan-split-${split.name}'),
                onTap: () => Navigator.pop(context, split),
                borderRadius: BorderRadius.circular(18),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              split.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          Icon(
                            split == TemplateSplit.custom
                                ? Icons.add_rounded
                                : Icons.chevron_right_rounded,
                          ),
                        ],
                      ),
                      if (split != TemplateSplit.custom) ...[
                        Text(
                          '${split.week.whereType<String>().length} buổi mỗi tuần',
                        ),
                        _gap,
                        Wrap(
                          spacing: 4,
                          runSpacing: 6,
                          children: [
                            for (final (i, session) in split.week.indexed)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(10),
                                  color: session != null
                                      ? AppColors.of(context).primary
                                      : AppColors.of(context).canvas,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 6,
                                    horizontal: 7,
                                  ),
                                  child: Text(
                                    _days[i],
                                    style: Theme.of(context)
                                        .textTheme
                                        .labelMedium
                                        ?.copyWith(
                                          color: session != null
                                              ? AppColors.of(context).onPrimary
                                              : AppColors.of(
                                                  context,
                                                ).textSecondary,
                                        ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ProgramEditor extends StatefulWidget {
  const _ProgramEditor({
    required this.book,
    required this.program,
    required this.templates,
    required this.missing,
  });
  final PlanBook book;
  final PlanProgram program;
  final List<PlanTemplate> templates;
  final int missing;
  @override
  State<_ProgramEditor> createState() => _ProgramEditorState();
}

class _ProgramEditorState extends State<_ProgramEditor> {
  PlanBook get book => widget.book;
  late final _name = TextEditingController(text: widget.program.name);
  late final _daysInPlan = List.of(widget.program.days);
  late final _drafts = {for (final entry in widget.templates) entry.id: entry};
  Map<String, PlanTemplate> get _choices => {
    for (final entry in book.templates) entry.id: entry,
    ..._drafts,
  };
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _editDay(int day, PlanTemplate? template) async {
    // Reserved starter templates can be edited directly. Fork shared templates
    // so modifying a single weekday never rewrites an existing saved program.
    final fork =
        template != null &&
        (!_drafts.containsKey(template.id) ||
            _daysInPlan.where((id) => id == template.id).length > 1);
    final draft = PlanTemplate(
      id: template == null || fork ? book.newId() : template.id,
      name: template == null
          ? ''
          : fork
          ? _copyName(template.name)
          : template.name,
      moves: template?.moves ?? [],
    );
    final edited = await _open<PlanTemplate>(
      context,
      book,
      _TemplateEditor(book: book, draft: draft, persist: false),
    );
    if (!mounted || edited == null) {
      return;
    }
    setState(() {
      _drafts[edited.id] = edited;
      _daysInPlan[day] = edited.id;
      _error = null;
    });
  }

  Future<void> _choose(int day) async {
    final selected = _daysInPlan[day];
    final options = _choices.values.toList();
    final choice = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .8,
      ),
      builder: (context) => ListenableBuilder(
        listenable: book,
        builder: (context, _) {
          if (!book.active) {
            return const SizedBox.shrink();
          }
          return SafeArea(
            child: ListView.builder(
              itemCount: options.length + 3,
              shrinkWrap: true,
              itemBuilder: (context, index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 8,
                      horizontal: 16,
                    ),
                    child: Text(
                      'Chọn buổi cho ${_days[day]}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  );
                }
                if (index == 1) {
                  return ListTile(
                    leading: const Icon(Icons.bedtime_outlined),
                    title: const Text('Ngày nghỉ'),
                    onTap: () => Navigator.pop(context, -1),
                  );
                }
                if (index == 2) {
                  return ListTile(
                    leading: const Icon(Icons.add_rounded),
                    title: const Text('Tạo mẫu mới'),
                    onTap: () => Navigator.pop(context, -2),
                  );
                }
                final t = options[index - 3];
                return ListTile(
                  title: Text(t.name),
                  subtitle: Text(_templateSummary(t)),
                  selected: t.id == selected,
                  trailing: t.id == selected
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(context, index - 3),
                );
              },
            ),
          );
        },
      ),
    );
    if (!mounted || !book.active || choice == null) {
      return;
    }
    if (choice == -2) {
      await _editDay(day, null);
      return;
    }
    setState(() {
      _daysInPlan[day] = choice == -1 ? null : options[choice].id;
      _error = null;
    });
  }

  String? _validate() {
    if (_name.text.trim().isEmpty || _name.text.trim().length > 60) {
      return 'Đặt tên chương trình từ 1 đến 60 ký tự.';
    }
    if (_daysInPlan.every((id) => id == null)) {
      return 'Chọn ít nhất một buổi tập.';
    }
    for (final id in _daysInPlan.whereType<String>()) {
      final t = _choices[id];
      if (t == null) {
        return 'Một mẫu đã thay đổi. Hãy chọn lại.';
      }
      final issue = validateTemplate(t, book.catalog);
      if (issue != null) {
        return '${t.name} · $issue';
      }
    }
    return null;
  }

  Future<void> _save() async {
    if (_busy || !book.active) {
      return;
    }
    final issue = _validate();
    if (issue != null) {
      setState(() => _error = issue);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = PlanProgram(
        id: widget.program.id,
        name: _name.text.trim(),
        days: List.of(_daysInPlan),
      );
      final used = _drafts.values
          .where((t) => _daysInPlan.contains(t.id))
          .toList();
      if (used.isEmpty) {
        await book.saveProgram(result);
      } else {
        await book.savePreset(used, result);
      }
      if (!mounted || !book.active) {
        return;
      }
      Navigator.pop(context, result);
    } catch (_) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'Chưa lưu được chương trình. Kiểm tra lại rồi thử lại.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final templates = _choices;
    final used = _drafts.keys.where(_daysInPlan.contains).length;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Chương trình')),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: _busy,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextField(
                  controller: _name,
                  maxLength: 60,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    labelText: 'Tên chương trình',
                  ),
                ),
                Text(
                  '${_daysInPlan.whereType<String>().length} buổi mỗi tuần',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const Text(
                  'Chạm một ngày để đổi buổi. Nhấn bút để chỉnh riêng buổi đó.',
                ),
                if (widget.missing > 0)
                  Text(
                    'Kho hiện tại thiếu ${widget.missing} mục trong mẫu ban đầu. Kiểm tra lại các bài bên dưới.',
                    style: TextStyle(color: AppColors.of(context).warning),
                  ),
                _gap,
                for (final (i, id) in _daysInPlan.indexed)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    color: id == null
                        ? AppColors.of(context).surfaceInteractive
                        : null,
                    child: ListTile(
                      key: ValueKey('plan-day-$i'),
                      contentPadding: const EdgeInsets.only(left: 12, right: 4),
                      minLeadingWidth: 0,
                      horizontalTitleGap: 10,
                      leading: Text(
                        _days[i],
                        style: Theme.of(context).textTheme.labelLarge,
                      ),
                      title: Text(
                        id == null
                            ? 'Ngày nghỉ'
                            : templates[id]?.name ?? 'Chọn lại buổi',
                      ),
                      subtitle: templates[id] == null
                          ? null
                          : Text(
                              [
                                for (final m in templates[id]!.moves)
                                  workoutEnglishName(m.exerciseId, m.name) ??
                                      m.name,
                              ].join(' · '),
                            ),
                      trailing: templates[id] == null
                          ? const Icon(Icons.add_rounded)
                          : IconButton(
                              tooltip: 'Chỉnh riêng ${_days[i]}',
                              icon: const Icon(Icons.edit_outlined),
                              onPressed: () => _editDay(i, templates[id]),
                            ),
                      onTap: () => _choose(i),
                    ),
                  ),
                _gap,
                if (used > 0)
                  Text('$used mẫu mới sẽ được lưu cùng chương trình.'),
                const Text(
                  'Chọn ngày bắt đầu, giờ tập và số tuần trong bước Lên lịch.',
                ),
                _gap,
                if (_error != null)
                  Text(
                    _error!,
                    style: TextStyle(color: AppColors.of(context).error),
                  ),
                FilledButton(
                  key: const Key('plan-save-program'),
                  onPressed: _busy ? null : _save,
                  child: Text(_busy ? 'Đang lưu…' : 'Lưu chương trình'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
