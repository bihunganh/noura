part of 'templates.dart';

class _TemplateEditor extends StatefulWidget {
  const _TemplateEditor({
    required this.book,
    required this.draft,
    required this.persist,
  });
  final PlanBook book;
  final PlanTemplate draft;
  final bool persist;
  @override
  State<_TemplateEditor> createState() => _TemplateEditorState();
}

class _TemplateEditorState extends State<_TemplateEditor> {
  PlanBook get book => widget.book;
  late final name = TextEditingController(text: widget.draft.name);
  late final moves = List<PlanMove>.of(widget.draft.moves);
  String? error;
  bool busy = false;

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _add([int? at]) async {
    final chosen = await _open<List<PlanMove>>(
      context,
      book,
      _SelectExercises(book: book, limit: at == null ? 50 - moves.length : 1),
    );
    if (!mounted || chosen == null || chosen.isEmpty) {
      return;
    }
    setState(() {
      error = null;
      if (at == null) {
        moves.addAll(chosen);
      } else {
        // A replacement may have different load and side semantics.
        moves[at] = chosen.single;
      }
    });
  }

  Future<void> _edit(int index) async {
    final move = moves[index];
    final option = planCatalogMatch(book.catalog, move);
    if (option == null) {
      await _add(index);
      return;
    }
    final changed = await _open<PlanMove>(
      context,
      book,
      _MoveSettings(move, option),
    );
    if (!mounted || changed == null) {
      return;
    }
    setState(() {
      moves[index] = changed;
      error = null;
    });
  }

  Future<void> _save() async {
    if (busy || !book.active) {
      return;
    }
    final result = PlanTemplate(
      id: widget.draft.id,
      name: name.text.trim(),
      moves: List.of(moves),
    );
    final issue = validateTemplate(result, book.catalog);
    if (issue != null) {
      setState(() => error = issue);
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (widget.persist) {
        await book.saveTemplate(result);
      }
      if (mounted && book.active) {
        Navigator.pop(context, result);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = 'Chưa lưu được mẫu. Kiểm tra lại rồi thử lại.';
        });
      }
    }
  }

  void _move(int from, int to) => setState(() {
    final item = moves.removeAt(from);
    moves.insert(to, item);
  });

  @override
  Widget build(BuildContext context) {
    final shared = book.templates.any((t) => t.id == widget.draft.id);
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Mẫu buổi tập')),
        body: SafeArea(
          child: AbsorbPointer(
            absorbing: busy,
            child: ReorderableListView.builder(
              padding: const EdgeInsets.all(12),
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    key: const Key('plan-template-name'),
                    controller: name,
                    maxLength: 60,
                    textInputAction: TextInputAction.done,
                    decoration: const InputDecoration(
                      labelText: 'Tên buổi tập',
                      hintText: 'Ví dụ Push A',
                    ),
                  ),
                  if (shared)
                    const Text(
                      'Chương trình dùng mẫu này cũng sẽ nhận thay đổi.',
                    ),
                  if (moves.isEmpty)
                    const Text(
                      'Thêm bài, sau đó chạm vào từng bài để chọn số hiệp, số lần và thời gian nghỉ.',
                    )
                  else
                    const Text(
                      'Chạm bài để chỉnh mục tiêu. Kéo tay nắm để đổi thứ tự.',
                    ),
                  _gap,
                ],
              ),
              footer: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    key: const Key('plan-choose-moves'),
                    onPressed: moves.length < 50 ? () => _add() : null,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Thêm bài tập'),
                  ),
                  _gap,
                  if (error != null)
                    Text(
                      error!,
                      style: TextStyle(color: AppColors.of(context).error),
                    ),
                  FilledButton(
                    key: const Key('plan-save-template'),
                    onPressed: busy ? null : _save,
                    child: Text(
                      busy
                          ? 'Đang lưu…'
                          : widget.persist
                          ? 'Lưu mẫu'
                          : 'Dùng cho ngày này',
                    ),
                  ),
                ],
              ),
              itemCount: moves.length,
              buildDefaultDragHandles: false,
              onReorderItem: _move,
              itemBuilder: (context, i) {
                final m = moves[i];
                final missing = planCatalogMatch(book.catalog, m) == null;
                return Card(
                  key: ValueKey((m, i)),
                  margin: const EdgeInsets.only(bottom: 10),
                  child: Row(
                    children: [
                      ReorderableDragStartListener(
                        index: i,
                        child: const SizedBox.square(
                          dimension: 48,
                          child: Icon(Icons.drag_handle_rounded),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () => _edit(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                WorkoutExerciseTitle(m.exerciseId, m.name),
                                const SizedBox(height: 4),
                                if (missing)
                                  Text(
                                    'Chọn bài thay thế',
                                    style: TextStyle(
                                      color: AppColors.of(context).warning,
                                    ),
                                  )
                                else
                                  Text(
                                    _moveSummary(m),
                                    style: Theme.of(
                                      context,
                                    ).textTheme.bodySmall,
                                  ),
                                if (m.note.isNotEmpty) Text(m.note),
                              ],
                            ),
                          ),
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Tùy chọn bài ${i + 1}',
                        onSelected: (action) {
                          switch (action) {
                            case 'edit':
                              _edit(i);
                            case 'replace':
                              _add(i);
                            case 'up':
                              _move(i, i - 1);
                            case 'down':
                              _move(i, i + 1);
                            case 'remove':
                              setState(() {
                                moves.removeAt(i);
                                error = null;
                              });
                          }
                        },
                        itemBuilder: (_) => [
                          if (!missing)
                            const PopupMenuItem(
                              value: 'edit',
                              child: Text('Chỉnh mục tiêu'),
                            ),
                          const PopupMenuItem(
                            value: 'replace',
                            child: Text('Đổi bài và đặt lại mục tiêu'),
                          ),
                          if (i > 0)
                            const PopupMenuItem(
                              value: 'up',
                              child: Text('Đưa lên'),
                            ),
                          if (i < moves.length - 1)
                            const PopupMenuItem(
                              value: 'down',
                              child: Text('Đưa xuống'),
                            ),
                          const PopupMenuItem(
                            value: 'remove',
                            child: Text('Bỏ khỏi mẫu'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _SelectExercises extends StatefulWidget {
  const _SelectExercises({required this.book, required this.limit});
  final PlanBook book;
  final int limit;
  @override
  State<_SelectExercises> createState() => _SelectExercisesState();
}

class _SelectExercisesState extends State<_SelectExercises> {
  String search = '';
  String? muscle, equipment;
  final chosen = <WorkoutExerciseKey, PlanMove>{};

  @override
  Widget build(BuildContext context) {
    final matches = widget.book.catalog.where((o) {
      final guide = WorkoutLibrary.describe(o);
      return WorkoutLibrary.matches(o, search) &&
          (muscle == null || muscle == guide?.muscle) &&
          (equipment == null || equipment == guide?.equipment);
    }).toList();
    WorkoutLibrary.prioritizeNames(
      matches,
      search,
      (o) => workoutEnglishName(o.exerciseId, o.displayName) ?? o.displayName,
    );
    final rows = [
      for (final o in matches)
        for (final side in o.allowedSides) (o, side),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('Chọn bài tập')),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          TextField(
                            decoration: const InputDecoration(
                              prefixIcon: Icon(Icons.search_rounded),
                              hintText: 'Tìm bài tập',
                            ),
                            onChanged: (v) => setState(() => search = v),
                          ),
                          WorkoutLibraryFilters(
                            muscle: muscle,
                            equipment: equipment,
                            enabled: true,
                            update: (m, e) => setState(() {
                              muscle = m;
                              equipment = e;
                            }),
                          ),
                          if (rows.isEmpty)
                            const Text('Không tìm thấy bài tập phù hợp.'),
                        ],
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final (option, side) = rows[i];
                      final key = (
                        exerciseId: option.exerciseId,
                        basisId: option.basisId,
                        side: side,
                        mode: option.mode,
                      );
                      final selected = chosen.containsKey(key);
                      final details = [
                        if (_side(side).isNotEmpty) _side(side),
                        option.basisLabel,
                      ];
                      return CheckboxListTile(
                        value: selected,
                        isThreeLine: true,
                        title: WorkoutExerciseTitle(
                          option.exerciseId,
                          option.displayName,
                        ),
                        subtitle: Text(details.join(' · ')),
                        onChanged: !selected && chosen.length >= widget.limit
                            ? null
                            : (checked) => setState(() {
                                if (checked == true) {
                                  chosen[key] = planMoveFor(option, side);
                                } else {
                                  chosen.remove(key);
                                }
                              }),
                      );
                    },
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('plan-add-moves'),
                  onPressed: chosen.isEmpty
                      ? null
                      : () => Navigator.pop(context, chosen.values.toList()),
                  child: Text('Chọn ${chosen.length} mục'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MoveSettings extends StatefulWidget {
  const _MoveSettings(this.move, this.option);
  final PlanMove move;
  final WorkoutCatalogOption option;
  @override
  State<_MoveSettings> createState() => _MoveSettingsState();
}

class _MoveSettingsState extends State<_MoveSettings> {
  late int sets = widget.move.sets,
      warmups = widget.move.warmups,
      low = widget.move.low,
      high = widget.move.high,
      rest = widget.move.rest;
  late String load = widget.move.load, group = widget.move.group;
  late bool drop = widget.move.drop;
  late final note = TextEditingController(text: widget.move.note);
  bool get withLoad => widget.option.mode == WorkoutLoadMode.externalTotal;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  Widget _number(
    String label,
    int n,
    int min,
    int max,
    List<int> preset,
    ValueChanged<int> set,
  ) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing: Text('$n  ⌄', style: Theme.of(context).textTheme.titleMedium),
      onTap: () async {
        final result = await pickBodyValue(
          context,
          label: label,
          unit: '',
          value: '$n',
          seedHundredths: n * 100,
          minHundredths: min * 100,
          maxHundredths: max * 100,
          integer: true,
          choices: preset.where((v) => v >= min && v <= max).toList(),
        );
        final parsed = int.tryParse(result ?? '');
        if (mounted && parsed != null) {
          setState(() => set(parsed));
        }
      },
    );
  }

  Future<void> _weight() async {
    final result = await pickBodyValue(
      context,
      label: 'Mức tạ mục tiêu',
      unit: 'kg',
      value: load,
      seedHundredths: 1000,
      minHundredths: 1,
      maxHundredths: 100000,
      choices: const [5, 10, 20, 40, 60],
    );
    if (mounted && result != null) {
      setState(
        () => load = result.isEmpty ? '' : WorkoutLoad.parse(result).decimal,
      );
    }
  }

  void _use() {
    final m = widget.move;
    Navigator.pop(
      context,
      PlanMove(
        exerciseId: m.exerciseId,
        basisId: m.basisId,
        name: m.name,
        side: m.side,
        sets: sets,
        warmups: warmups,
        low: low,
        high: high,
        rest: rest,
        load: withLoad ? load : '',
        note: note.text.trim(),
        group: group,
        drop: drop,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Mục tiêu bài tập')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          WorkoutExerciseTitle(widget.move.exerciseId, widget.move.name),
          Text(
            [
              if (_side(widget.move.side).isNotEmpty) _side(widget.move.side),
              widget.option.basisLabel,
            ].join(' · '),
          ),
          _gap,
          _card([
            _number('Sets · Hiệp chính', sets, 1, 20 - warmups, [
              2,
              3,
              4,
              5,
            ], (v) => sets = v),
            _number('Warm-up · Khởi động', warmups, 0, 20 - sets, [
              0,
              1,
              2,
              3,
            ], (v) => warmups = v),
            _number('Reps · Tối thiểu', low, 1, 1000, [5, 6, 8, 10, 12, 15], (
              v,
            ) {
              low = v;
              if (high < v) {
                high = v;
              }
            }),
            _number('Reps · Tối đa', high, low, 1000, [
              8,
              10,
              12,
              15,
              20,
            ], (v) => high = v),
            _number('Nghỉ giữa hiệp (giây)', rest, 0, 600, [
              0,
              30,
              60,
              90,
              120,
              180,
            ], (v) => rest = v),
            if (withLoad)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tạ mục tiêu'),
                subtitle: Text(
                  load.isEmpty ? 'Chưa đặt' : '${load.replaceAll('.', ',')} kg',
                ),
                trailing: const Icon(Icons.unfold_more_rounded),
                onTap: _weight,
              ),
          ]),
          _card([
            Text(
              'Superset · Ghép bài',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const Text('Chọn cùng chữ cái cho các bài tập cùng nhóm.'),
            Wrap(
              spacing: 6,
              children: [
                for (final code in {'', 'A', 'B', 'C', 'D', 'E', 'F', group})
                  ChoiceChip(
                    label: Text(code.isEmpty ? 'Không ghép' : code),
                    selected: group == code,
                    onSelected: (_) => setState(() => group = code),
                  ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Drop Set · Giảm tạ'),
              value: drop,
              onChanged: (v) => setState(() => drop = v),
            ),
          ]),
          TextField(
            controller: note,
            maxLength: 240,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Ghi chú kỹ thuật'),
          ),
          FilledButton(onPressed: _use, child: const Text('Áp dụng cho mẫu')),
        ],
      ),
    ),
  );
}
