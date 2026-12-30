part of 'calendar.dart';

String _reminder(int minutes) => minutes < 0
    ? 'Tắt nhắc'
    : minutes == 0
    ? 'Đến giờ'
    : 'Nhắc trước $minutes phút';

Future<CalendarScope?> _scope(
  BuildContext context,
  PlanBook book,
  CalendarSlot slot,
) async {
  if (slot.original.isBefore(calendarDate(book.today)) ||
      !CalendarDraft(book.calendar).series(slot)) {
    return CalendarScope.one;
  }
  return _choose(
    context,
    book,
    'Áp dụng cho',
    {
      CalendarScope.one: 'Chỉ buổi này',
      CalendarScope.following: 'Buổi này và các lần lặp tiếp theo',
      CalendarScope.allUpcoming: 'Tất cả lần lặp từ hôm nay',
    },
    detail:
        'Buổi đã hoàn thành và buổi đã bỏ qua được giữ nguyên. Sửa theo chuỗi sẽ thay cả lịch riêng chưa tập trong chuỗi.',
  );
}

Future<int?> _pickTime(BuildContext context, int minute) async {
  FocusManager.instance.primaryFocus?.unfocus();
  final result = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
    helpText: 'Chọn giờ tập',
    cancelText: 'Hủy',
    confirmText: 'Chọn',
    builder: (ctx, child) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  return result == null ? null : result.hour * 60 + result.minute;
}

class _Length extends StatelessWidget {
  const _Length(this.value, this.change, this.min, this.until);
  final int value;
  final void Function(int weeks, DateTime? until) change;
  final DateTime min;
  final DateTime? until;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text('Lặp mỗi tuần', style: Theme.of(context).textTheme.titleMedium),
      Wrap(
        spacing: 6,
        children: [
          for (final n in [1, 4, 8, 12, 0])
            ChoiceChip(
              label: Text(n == 0 ? 'Đến khi dừng' : '$n tuần'),
              selected: value == n,
              onSelected: (_) => change(n, null),
            ),
          ChoiceChip(
            label: Text(
              until == null ? 'Đến ngày…' : 'Đến ${calendarDayLabel(until!)}',
            ),
            selected: value == -1,
            onSelected: (_) async {
              FocusManager.instance.primaryFocus?.unfocus();
              final day = await _pickDate(
                context,
                until ?? shiftDay(min, 28),
                min,
              );
              if (day != null && context.mounted) change(-1, day);
            },
          ),
        ],
      ),
    ],
  );
}

class _CalendarEdit extends StatefulWidget {
  const _CalendarEdit({
    required this.book,
    required this.day,
    this.slot,
    this.template,
    this.program,
  });
  final PlanBook book;
  final DateTime day;
  final CalendarSlot? slot;
  final String? template, program;
  @override
  State<_CalendarEdit> createState() => _CalendarEditState();
}

class _CalendarEditState extends State<_CalendarEdit> {
  PlanBook get book => widget.book;
  CalendarSlot? get slot => widget.slot;
  DateTime get today => calendarDate(book.today);
  late final CalendarJson base;
  @override
  void initState() {
    super.initState();
    base = book.calendar;
  }

  late DateTime day = widget.day.isBefore(today) ? today : widget.day;
  late String? program = widget.program;
  late String? template = slot?.templateId ?? widget.template;
  late int minute = slot?.minute ?? 1080;
  late int reminder = slot == null ? 30 : slot!.reminderMinutes ?? -1;
  late bool rotate = slot?.rotate ?? false;
  late final name = TextEditingController(text: slot?.title ?? 'Tập tự do');
  late int weeks = program == null ? 1 : 4;
  DateTime? until;
  late final weekdays = <int>{day.weekday};
  final times = <int, int>{};
  String? issue;
  bool saving = false;
  PlanProgram? get plan =>
      book.programs.where((p) => p.id == program).firstOrNull;
  PlanTemplate? find(String? id) =>
      book.templates.where((t) => t.id == id).firstOrNull;
  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _select() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final value = await _choose(context, book, 'Chọn buổi hoặc chương trình', {
      'free': 'Tập tự do',
      if (slot == null)
        for (final p in book.programs) 'p:${p.id}': '${p.name} · Chương trình',
      for (final t in book.templates)
        't:${t.id}': '${t.name} · ${t.moves.length} bài',
    });
    if (value == null || !mounted) return;
    setState(() {
      template = value.startsWith('t:') ? value.substring(2) : null;
      program = value.startsWith('p:') ? value.substring(2) : null;
      if (program != null && weeks == 1) weeks = 4;
      if (template == null) name.text = 'Tập tự do';
      times.clear();
      issue = null;
    });
  }

  List<int> get activeDays => [
    for (var i = 0; i < 7; i++)
      if (plan == null ? weekdays.contains(i + 1) : plan!.days[i] != null)
        i + 1,
  ];
  DateTime dayFor(int weekday) =>
      shiftDay(day, (weekday - day.weekday + 7) % 7);
  DateTime? get end => weeks == 0
      ? null
      : weeks == -1
      ? until
      : shiftDay(day, weeks * 7 - 1);
  Future<void> _save() async {
    FocusManager.instance.primaryFocus?.unfocus();
    if (saving || !book.active) return;
    if (!identical(base, book.calendar)) {
      setState(() => issue = 'Lịch đã thay đổi. Hãy đóng và mở lại buổi tập.');
      return;
    }
    setState(() {
      saving = true;
      issue = null;
    });
    try {
      final group = slot?.group ?? calendarId();
      final selected = activeDays;
      final draft = CalendarDraft(base);
      if (selected.isEmpty) {
        setState(() => issue = 'Hãy chọn ít nhất một ngày tập.');
        return;
      }
      for (final weekday in selected) {
        final first = dayFor(weekday);
        if (end != null && first.isAfter(end!)) continue;
        final id = plan == null ? template ?? '' : plan!.days[weekday - 1]!;
        final t = find(id);
        if (id.isNotEmpty && t == null) {
          setState(() => issue = 'Mẫu buổi này không còn, hãy chọn mẫu khác.');
          return;
        }
        final title = t?.name ?? name.text.trim();
        if (title.isEmpty) {
          setState(() => issue = 'Hãy đặt tên buổi.');
          return;
        }
        final values = {
          'group': group,
          'title': title,
          'templateId': id,
          'minute': times[weekday] ?? minute,
          'rotate': rotate,
          'reminder': reminder < 0 ? null : reminder,
        };
        if (slot == null) {
          draft.add(first, end, values);
        } else {
          final scope = await _scope(context, book, slot!);
          if (scope == null || !mounted) return;
          draft.change(slot!, day, values, scope: scope, today: today);
        }
      }
      if (draft.preview.isEmpty) {
        setState(() => issue = 'Khoảng ngày chưa có buổi tập. Hãy chọn lại.');
        return;
      }
      if (!mounted) return;
      final confirmed = await _confirm(context, book, draft);
      if (confirmed && mounted && book.active) {
        final earliest = selected
            .map(dayFor)
            .reduce((a, b) => a.isBefore(b) ? a : b);
        Navigator.pop(context, earliest);
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = activeDays;
    final label = plan?.name ?? find(template)?.name ?? 'Tập tự do';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.fitness_center),
          title: Text(label),
          subtitle: Text(
            plan != null
                ? 'Chương trình'
                : slot == null
                ? 'Chọn mẫu hoặc chương trình'
                : 'Chọn mẫu',
          ),
          trailing: const Icon(Icons.expand_more),
          onTap: _select,
        ),
        if (plan == null && find(template) == null)
          TextField(
            controller: name,
            maxLength: 60,
            decoration: const InputDecoration(labelText: 'Tên buổi'),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(calendarDayLabel(day)),
              onPressed: () async {
                FocusManager.instance.primaryFocus?.unfocus();
                final newDay = await _pickDate(context, day, today);
                if (newDay != null && mounted) {
                  setState(() {
                    if (weekdays.length == 1 || slot != null) {
                      weekdays
                        ..clear()
                        ..add(newDay.weekday);
                    }
                    day = newDay;
                    if (until != null && day.isAfter(until!)) {
                      until = null;
                      weeks = 1;
                    }
                  });
                }
              },
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(calendarTime(minute)),
              onPressed: () async {
                final newTime = await _pickTime(context, minute);
                if (mounted && newTime != null && newTime != minute) {
                  setState(() {
                    minute = newTime;
                    times.clear();
                  });
                }
              },
            ),
          ],
        ),
        if (slot == null) ...[
          const SizedBox(height: 12),
          if (plan == null) ...[
            Text('Ngày tập', style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 5,
              children: [
                for (var i = 1; i <= 7; i++)
                  FilterChip(
                    label: Text(weekdayNames[i - 1]),
                    selected: weekdays.contains(i),
                    showCheckmark: false,
                    onSelected: (v) => setState(() {
                      if (v) {
                        weekdays.add(i);
                      } else {
                        weekdays.remove(i);
                      }
                    }),
                  ),
              ],
            ),
          ],
          if (active.length > 1 || plan != null)
            for (final i in active)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${weekdayNames[i - 1]} · ${plan == null ? label : find(plan!.days[i - 1])?.name ?? "Thiếu mẫu"}',
                ),
                trailing: Text(calendarTime(times[i] ?? minute)),
                onTap: () async {
                  final time = await _pickTime(context, times[i] ?? minute);
                  if (time != null && mounted) setState(() => times[i] = time);
                },
              ),
          const SizedBox(height: 10),
          _Length(
            weeks,
            (n, date) => setState(() {
              weeks = n;
              until = date;
            }),
            day,
            until,
          ),
        ],
        const SizedBox(height: 10),
        OutlinedButton.icon(
          icon: Icon(
            reminder < 0
                ? Icons.notifications_off_outlined
                : Icons.notifications_none,
          ),
          label: Text(_reminder(reminder)),
          onPressed: () async {
            FocusManager.instance.primaryFocus?.unfocus();
            final value = await _choose(context, book, 'Thông báo', {
              for (final v in [-1, 0, 10, 15, 30, 60]) v: _reminder(v),
            });
            if (value != null && mounted) setState(() => reminder = value);
          },
        ),
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          value: rotate,
          title: const Text('Lịch xoay vòng'),
          subtitle: const Text(
            'Ưu tiên tập bù theo thứ tự khi lỡ buổi. Bạn xem trước và xác nhận mỗi lần đổi lịch.',
          ),
          onChanged: (value) => setState(() => rotate = value),
        ),
        if (issue != null)
          Text(issue!, style: TextStyle(color: AppColors.of(context).error)),
        FilledButton(
          key: const Key('calendar-preview'),
          onPressed: saving ? null : _save,
          child: const Text('Xem trước lịch'),
        ),
      ],
    );
  }
}

class _CopyWeek extends StatefulWidget {
  const _CopyWeek({required this.book, required this.start});
  final PlanBook book;
  final DateTime start;
  @override
  State<_CopyWeek> createState() => _CopyWeekState();
}

class _CopyWeekState extends State<_CopyWeek> {
  late final base = widget.book.calendar;
  late final rows = calendarDays(
    base,
    widget.start,
    shiftDay(widget.start, 6),
  ).where((s) => !s.skipped).toList();
  late final earliest = calendarMonday(widget.book.today);
  late DateTime start = widget.start.isBefore(earliest)
      ? shiftDay(earliest, 7)
      : shiftDay(widget.start, 7);
  final extra = <DateTime>{};
  DateTime? until;
  int weeks = 1;
  bool saving = false;
  Future<void> _save() async {
    if (saving || !widget.book.active) return;
    setState(() => saving = true);
    try {
      final draft = CalendarDraft(base);
      final weeksToCopy = extra.isEmpty ? [start] : ([start, ...extra]..sort());
      final newGroups = <String, String>{};
      for (final monday in weeksToCopy) {
        for (final src in rows) {
          final day = shiftDay(monday, src.day.weekday - 1);
          final last = extra.isNotEmpty
              ? shiftDay(monday, 6)
              : weeks == 0
              ? null
              : weeks == -1
              ? until
              : shiftDay(monday, weeks * 7 - 1);
          if (last != null && last.isBefore(day)) continue;
          draft.add(day, last, {
            ...src.values,
            'group': newGroups.putIfAbsent(src.group, calendarId),
          });
        }
      }
      if (draft.preview.isEmpty) {
        _message(context, 'Khoảng chọn không có buổi tập.');
        return;
      }
      final ok = await _confirm(context, widget.book, draft);
      if (mounted && ok) Navigator.pop(context, weeksToCopy.first);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _pick(bool add) async {
    final min = shiftDay(earliest, 7);
    final picked = await _pickDate(context, start, min);
    if (!mounted || picked == null) return;
    final value = calendarMonday(picked);
    setState(() {
      if (add) {
        if (value != start) extra.add(value);
      } else {
        start = value;
        extra.remove(value);
        if (until != null && until!.isBefore(start)) {
          weeks = 1;
          until = null;
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        '${rows.length} buổi tuần ${calendarDayLabel(widget.start)}. Không sao chép dấu đã tập hay bản ghi lịch sử.',
      ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.date_range),
        onPressed: () => _pick(false),
        label: Text('Tuần từ ${calendarDayLabel(start)}'),
      ),
      if (extra.isEmpty)
        _Length(
          weeks,
          (n, d) => setState(() {
            weeks = n;
            until = d;
          }),
          start,
          until,
        )
      else
        Wrap(
          children: [
            for (final target in extra)
              InputChip(
                label: Text(calendarDayLabel(target)),
                onDeleted: () => setState(() => extra.remove(target)),
              ),
          ],
        ),
      TextButton.icon(
        icon: const Icon(Icons.add),
        onPressed: () => _pick(true),
        label: const Text('Chọn thêm tuần riêng lẻ'),
      ),
      FilledButton(
        key: const Key('calendar-copy-preview'),
        onPressed: saving ? null : _save,
        child: const Text('Xem trước lịch'),
      ),
    ],
  );
}
