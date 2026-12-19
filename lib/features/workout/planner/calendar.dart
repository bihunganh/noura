import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../application/workout_history_controller.dart';
import '../domain/workout.dart';
import 'book.dart';
import 'calendar_engine.dart';
import 'reminder_policy.dart';

export 'calendar_engine.dart';
part 'calendar_edit.dart';

typedef CalendarSessionLoader =
    Future<List<WorkoutSession>> Function(DateTime from, DateTime to);

void _message(BuildContext context, String text) {
  if (context.mounted) {
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
}

Future<T?> _sheet<T>(
  BuildContext context,
  PlanBook book,
  String title,
  Widget body,
) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  constraints: BoxConstraints(
    maxWidth: 520,
    maxHeight: MediaQuery.sizeOf(context).height * .9,
  ),
  builder: (ctx) => ListenableBuilder(
    listenable: book,
    builder: (ctx, _) {
      if (!book.active) return const SizedBox.shrink();
      return SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            18,
            0,
            18,
            18 + MediaQuery.viewInsetsOf(ctx).bottom,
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
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Đóng',
                    onPressed: () => Navigator.pop(ctx),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              body,
            ],
          ),
        ),
      );
    },
  ),
);

Future<T?> _choose<T>(
  BuildContext context,
  PlanBook book,
  String title,
  Map<T, String> options, {
  String? detail,
}) => _sheet<T>(
  context,
  book,
  title,
  Builder(
    builder: (ctx) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (detail != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(detail),
          ),
        for (final e in options.entries)
          ListTile(
            minVerticalPadding: 12,
            contentPadding: EdgeInsets.zero,
            title: Text(e.value),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.pop(ctx, e.key),
          ),
      ],
    ),
  ),
);

Future<bool> _commit(
  BuildContext context,
  PlanBook book,
  CalendarJson before,
  CalendarJson next,
) async {
  if (!context.mounted || !book.active) return false;
  if (!identical(before, book.calendar)) {
    _message(context, 'Lịch đã thay đổi. Hãy kiểm tra lại.');
    return false;
  }
  try {
    await book.saveCalendar(next);
    return book.active;
  } catch (_) {
    if (context.mounted && book.active) {
      _message(context, 'Chưa lưu được lịch. Hãy thử lại.');
    }
    return false;
  }
}

Future<bool> _confirm(
  BuildContext context,
  PlanBook book,
  CalendarDraft draft,
) async {
  final now = book.clock ?? DateTime.now();
  final reminders = {
    for (final slot in draft.previewSlots)
      _reminder(slot.reminderMinutes ?? -1),
  };
  final warnings = <String>{
    for (final slot in draft.previewSlots)
      if (reminderProblem(slot, book.settings, now) case final reason?)
        '${calendarDayLabel(slot.day)} · ${slot.time} — $reason',
  };
  final ok = await _sheet<bool>(
    context,
    book,
    'Xem trước lịch',
    Builder(
      builder: (ctx) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (draft.conflicts.isNotEmpty) ...[
            Text(
              'Đã có buổi cùng giờ',
              style: TextStyle(
                color: AppColors.of(context).warning,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(draft.conflicts.take(8).join('\n')),
            const Text(
              'Quay lại để chọn giờ khác. Lịch hiện tại vẫn được giữ.',
            ),
            const Divider(),
          ],
          if (reminders.length == 1) Text('Thông báo · ${reminders.single}'),
          if (warnings.isNotEmpty)
            Text(
              warnings.join('\n'),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          for (final text in draft.preview.take(14))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(text),
            ),
          if (draft.preview.length > 14)
            ExpansionTile(
              title: Text('Xem ${draft.preview.length - 14} thay đổi khác'),
              children: [Text(draft.preview.skip(14).join('\n'))],
            ),
          const SizedBox(height: 14),
          FilledButton(
            key: const Key('calendar-apply'),
            onPressed: draft.conflicts.isEmpty
                ? () => Navigator.pop(ctx, true)
                : null,
            child: const Text('Áp dụng lịch'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Quay lại'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted || !book.active) return false;
  return _commit(context, book, draft.base, draft.value);
}

Future<DateTime?> _pickDate(
  BuildContext context,
  DateTime initial,
  DateTime min,
) async {
  final from = calendarDate(min);
  final day = calendarDate(initial);
  final date = await showDatePicker(
    context: context,
    initialDate: day.isBefore(from) ? from : day,
    firstDate: from,
    lastDate: DateTime.utc(9999, 12, 31),
    helpText: 'Chọn ngày tập',
    cancelText: 'Hủy',
    confirmText: 'Chọn',
  );
  return date == null ? null : calendarDate(date);
}

Future<bool> checkCalendarSlot(
  BuildContext context,
  PlanBook book,
  CalendarSlot slot,
  List<WorkoutSession> sessions,
) => _check(context, book, slot, sessions, manual: true);

Future<bool> _check(
  BuildContext context,
  PlanBook book,
  CalendarSlot slot,
  List<WorkoutSession> sessions, {
  bool manual = false,
  CalendarSessionLoader? load,
}) async {
  if (!book.active || slot.day.isAfter(calendarDate(book.today))) return false;
  final before = book.calendar;
  final live = calendarById(before, slot.id);
  if (live == null ||
      live.minute != slot.minute ||
      live.templateId != slot.templateId ||
      live.title != slot.title ||
      live.day != slot.day ||
      live.skipped ||
      live.sessionId != null ||
      live.done && manual) {
    return false;
  }
  final links = calendarLinks(before);
  var choices = sessions;
  if (!manual && load != null) {
    try {
      choices = await load(slot.day, slot.day);
    } catch (_) {
      if (context.mounted && book.active) {
        _message(context, 'Chưa tải được lịch sử cho ngày này.');
      }
      return false;
    }
  }
  if (!context.mounted || !book.active) return false;
  final eligible = choices.where(
    (s) =>
        s.ownerId == book.ownerId &&
        s.status == WorkoutStatus.completed &&
        s.date.calendar == slot.day &&
        !links.contains(s.id),
  );
  if (!manual && eligible.isEmpty) {
    _message(context, 'Không có bản ghi chưa ghép trong ngày này.');
    return false;
  }
  final action = await _choose(
    context,
    book,
    manual ? 'Xác nhận đã tập' : 'Ghép buổi đã tập',
    {
      if (manual) 'check': 'Đã tập · không nhập hiệp',
      if (!manual)
        for (final s in eligible)
          s.id:
              '${calendarDayLabel(slot.day)} · ${s.exercises.map((e) => e.displayName).take(3).join(" · ")} · ${s.exercises.fold<int>(0, (n, e) => n + e.sets.where((s) => s.performed).length)} hiệp',
    },
    detail: manual
        ? 'Chỉ đánh dấu trên lịch. Không tạo số hiệp, mức tạ hay kỷ lục.'
        : 'Chọn bản ghi cùng ngày. Bản ghi gốc vẫn được giữ nguyên.',
  );
  if (action == null || !context.mounted) return false;
  final next = action == 'check'
      ? (CalendarDraft(before)..override(slot, {'done': true})).value
      : linkSlot(before, slot.id, action);
  return _commit(context, book, before, next);
}

/// Called from both the overview and the calendar immediately before starting.
/// Never move a plan or record a missed workout without an explicit choice.
Future<CalendarSlot?> resolveMissed(
  BuildContext context,
  PlanBook book,
  CalendarSlot slot,
  List<WorkoutSession> sessions, {
  CalendarSessionLoader? loadSessions,
}) async {
  final base = book.calendar;
  final missed = precedingMissed(base, slot);
  if (missed == null || slot.day != calendarDate(book.today)) return slot;
  final question = await _choose(
    context,
    book,
    'Hôm nay bạn tập gì?',
    {
      if (slot.rotate)
        'rotate': 'Tập ${missed.title} · xoay các buổi tiếp theo',
      'current': 'Giữ ${slot.title} hôm nay',
      'missed': 'Tập ${missed.title} thay thế',
      'check': 'Tôi đã tập ${missed.title}',
      'link': 'Ghép ${missed.title} với lịch sử',
      'move': 'Dời ${missed.title} sang ngày khác',
    },
    detail:
        '${missed.title} ngày ${calendarDayLabel(missed.day)} chưa được xác nhận.',
  );
  if (question == null ||
      !context.mounted ||
      !book.active ||
      !identical(base, book.calendar)) {
    return null;
  }
  if (question == 'link' || question == 'check') {
    final saved = await _check(
      context,
      book,
      missed,
      sessions,
      manual: question == 'check',
      load: loadSessions,
    );
    return saved ? slot : null;
  }
  final draft = CalendarDraft(base);
  if (question == 'current') {
    final response = await _choose(context, book, 'Xử lý ${missed.title}', {
      'skip': 'Bỏ qua buổi cũ',
      'later': 'Để sau',
    });
    if (!context.mounted || response == null) return null;
    if (response == 'later') return slot;
    draft.override(missed, {'skipped': true});
    draft.preview.add(
      'Bỏ qua ${missed.title} · ${calendarDayLabel(missed.day)}',
    );
  } else if (question == 'move') {
    final min = shiftDay(slot.day, 1);
    final day = await _pickDate(context, min, min);
    if (day == null || !context.mounted) return null;
    draft.change(missed, day, missed.values, today: book.today);
  } else {
    final how = question == 'rotate'
        ? 'rotate'
        : await _choose(context, book, 'Còn ${slot.title} hôm nay?', {
            'later': 'Dời đến ngày khác',
            'rotate': 'Xoay thứ tự các buổi tiếp theo',
            'skip': 'Bỏ qua buổi hôm nay',
          });
    if (how == null || !context.mounted) return null;
    final min = shiftDay(slot.day, 1);
    final next = how == 'later' ? await _pickDate(context, min, min) : null;
    if (!context.mounted || (how == 'later' && next == null)) return null;
    draft.recover(missed, slot, postpone: next, rotate: how == 'rotate');
  }
  if (!await _confirm(context, book, draft) || !book.active) return null;
  return calendarDays(book.calendar, slot.day, slot.day)
      .where(
        (s) => s.minute == slot.minute && s.group == slot.group && s.planned,
      )
      .firstOrNull;
}

class CalendarPanel extends StatefulWidget {
  const CalendarPanel({
    required this.book,
    required this.sessions,
    required this.onStart,
    this.initialDate,
    this.onHistory,
    this.initialTemplateId,
    this.initialProgramId,
    this.loadSessions,
    this.history,
    super.key,
  });
  final PlanBook book;
  final List<WorkoutSession> sessions;
  final void Function(CalendarSlot) onStart;
  final String? initialTemplateId, initialProgramId;
  final DateTime? initialDate;
  final ValueChanged<DateTime>? onHistory;
  final CalendarSessionLoader? loadSessions;
  final WorkoutHistoryState? history;
  @override
  State<CalendarPanel> createState() => _CalendarPanelState();
}

class _CalendarPanelState extends State<CalendarPanel> {
  PlanBook get book => widget.book;
  DateTime get today => calendarDate(book.today);
  late DateTime selected = calendarDate(widget.initialDate ?? today);
  // The opening snapshot covers only recent months. Keep counts for this
  // viewport only. Never infer a missed workout from an unavailable read.
  int _generation = 0;
  bool _loading = false, _failed = false;
  Map<DateTime, int> _counts = {};
  int _recorded(DateTime date) => _counts[date] ?? 0;

  void _index(List<WorkoutSession> rows) {
    final counts = <DateTime, int>{};
    for (final s in rows) {
      if (s.ownerId != book.ownerId || s.status != WorkoutStatus.completed) {
        continue;
      }
      final d = s.date.calendar;
      counts[d] = (counts[d] ?? 0) + 1;
    }
    _counts = counts;
  }

  bool _covers(WorkoutHistoryState? snapshot) {
    final scope = snapshot?.scope;
    final to = last.isAfter(today) ? today : last;
    return scope != null &&
        scope.exerciseId == null &&
        (scope.from == null ||
            (!first.isBefore(scope.from!.calendar) &&
                !to.isAfter(scope.to!.calendar)));
  }

  void _updateWindow() {
    final n = ++_generation;
    final owner = book;
    final read = widget.loadSessions;
    final snapshot = widget.history;
    final from = first, to = last.isAfter(today) ? today : last;
    _loading = false;
    _failed = false;
    _counts = {};
    if (!owner.active || from.isAfter(to)) return;
    if (read == null) {
      _index(widget.sessions);
      return;
    }
    if (snapshot != null && _covers(snapshot)) {
      if (snapshot.phase == WorkoutHistoryPhase.ready) {
        _index(snapshot.sessions);
        return;
      }
      if (snapshot.phase == WorkoutHistoryPhase.loading) {
        _loading = true;
        return;
      }
    }
    _loading = true;
    bool current() =>
        mounted && n == _generation && identical(book, owner) && owner.active;
    Future<void> fetch() async {
      try {
        final rows = await read(from, to);
        if (!current()) return;
        setState(() {
          _index(rows);
          _loading = false;
        });
      } catch (_) {
        if (!current()) return;
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }

    fetch();
  }

  void _select(DateTime date, {bool? showMonth}) {
    final start = first, end = last;
    setState(() {
      selected = date;
      month = showMonth ?? month;
      if (start != first || end != last) _updateWindow();
    });
  }

  Widget _historyButton(DateTime date) => TextButton.icon(
    onPressed: () => widget.onHistory?.call(date),
    icon: const Icon(Icons.history, size: 18),
    label: Text('Xem ${_recorded(date)} buổi đã ghi'),
  );

  bool month = false, busy = false;
  DateTime get first => month
      ? DateTime.utc(selected.year, selected.month)
      : calendarMonday(selected);
  DateTime get last => month
      ? DateTime.utc(selected.year, selected.month + 1, 0)
      : shiftDay(first, 6);
  @override
  void initState() {
    super.initState();
    _updateWindow();
    _initial();
  }

  @override
  void didUpdateWidget(CalendarPanel old) {
    super.didUpdateWidget(old);
    if (old.book != book || old.initialDate != widget.initialDate) {
      selected = calendarDate(widget.initialDate ?? today);
      _updateWindow();
    } else if ((old.history != widget.history &&
            (_covers(old.history) || _covers(widget.history))) ||
        (widget.loadSessions == null && old.sessions != widget.sessions) ||
        (widget.loadSessions == null) != (old.loadSessions == null)) {
      _updateWindow();
    }
    if (old.book != book ||
        widget.initialTemplateId != old.initialTemplateId ||
        widget.initialProgramId != old.initialProgramId) {
      _initial();
    }
  }

  void _initial() {
    if (widget.initialTemplateId != null || widget.initialProgramId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && book.active) {
          _edit(
            today,
            template: widget.initialTemplateId,
            program: widget.initialProgramId,
          );
        }
      });
    }
  }

  Future<void> _edit(
    DateTime day, {
    CalendarSlot? slot,
    String? template,
    String? program,
  }) async {
    if (!book.active || busy) return;
    final current = book;
    final date = await _sheet<DateTime>(
      context,
      book,
      slot == null ? 'Lên lịch tập' : 'Sửa buổi tập',
      _CalendarEdit(
        book: book,
        day: day,
        slot: slot,
        template: template,
        program: program,
      ),
    );
    if (mounted && date != null && current == book && current.active) {
      _select(date);
      _message(context, 'Đã cập nhật lịch tập.');
    }
  }

  Future<void> _copy() async {
    final current = book;
    final date = await _sheet<DateTime>(
      context,
      current,
      'Sao chép tuần',
      _CopyWeek(book: current, start: calendarMonday(selected)),
    );
    if (mounted && date != null && current == book && book.active) {
      _select(date);
      _message(context, 'Đã sao chép lịch.');
    }
  }

  void _shift(int by) => _select(
    month
        ? DateTime.utc(selected.year, selected.month + by)
        : shiftDay(selected, 7 * by),
  );
  Future<void> _open(CalendarSlot slot, {bool resolved = false}) async {
    if (busy || !book.active) return;
    final current = book;
    final base = book.calendar;
    setState(() => busy = true);
    try {
      final template = book.templates
          .where((t) => t.id == slot.templateId)
          .firstOrNull;
      final item = await _choose(
        context,
        book,
        slot.title,
        {
          if (slot.planned &&
              slot.day == today &&
              (slot.templateId.isEmpty || template != null))
            'start': 'Bắt đầu tập',
          if (slot.planned && !slot.day.isAfter(today)) 'check': '✓ Đã tập',
          if (!slot.skipped &&
              slot.sessionId == null &&
              !slot.day.isAfter(today))
            'link': 'Liên kết buổi đã ghi',
          if (slot.planned) 'edit': 'Sửa hoặc dời lịch',
          if (slot.planned) 'skip': 'Bỏ qua buổi này',
          if (slot.planned) 'delete': 'Xóa khỏi lịch',
          if (!slot.planned)
            'restore': slot.sessionId == null
                ? 'Bỏ đánh dấu'
                : 'Gỡ liên kết lịch sử',
        },
        detail: [
          '${calendarDayLabel(slot.day)} · ${slot.time}',
          if (slot.reminderMinutes != null) _reminder(slot.reminderMinutes!),
          ?_reminderDetail(slot),
          if (slot.moved) 'Dời từ ${calendarDayLabel(slot.original)}',
          if (template != null)
            ...template.moves.map(
              (m) => '${m.name} · ${m.sets} sets × ${m.low}–${m.high} reps',
            ),
          if (template == null && slot.templateId.isNotEmpty)
            'Mẫu không còn khả dụng. Chọn lại mẫu trước khi tập.',
        ].join('\n'),
      );
      if (!mounted ||
          item == null ||
          book != current ||
          !book.active ||
          !identical(base, book.calendar)) {
        return;
      }
      final draft = CalendarDraft(base);
      switch (item) {
        case 'start':
          final ready = resolved
              ? slot
              : await resolveMissed(
                  context,
                  book,
                  slot,
                  widget.sessions,
                  loadSessions: widget.loadSessions,
                );
          if (ready != null && mounted && book == current && book.active) {
            widget.onStart(ready);
          }
        case 'check':
        case 'link':
          await _check(
            context,
            book,
            slot,
            widget.sessions,
            manual: item == 'check',
            load: widget.loadSessions,
          );
        case 'edit':
          busy = false;
          await _edit(slot.day, slot: slot);
        case 'skip':
          draft.override(slot, {'skipped': true});
          await _commit(context, book, base, draft.value);
        case 'restore':
          final occupied = calendarDays(base, slot.day, slot.day).any(
            (other) =>
                other.id != slot.id &&
                !other.skipped &&
                other.minute == slot.minute,
          );
          if (occupied) {
            _message(
              context,
              'Đã có buổi khác cùng giờ. Hãy dời buổi đó trước khi khôi phục.',
            );
            return;
          }
          draft.override(slot, {
            'skipped': false,
            'done': false,
            'sessionId': null,
            'replaced': false,
          });
          await _commit(context, book, base, draft.value);
        case 'delete':
          final choice = await _scope(context, book, slot);
          if (choice == null || !mounted) return;
          draft.change(
            slot,
            slot.day,
            slot.values,
            today: today,
            scope: choice,
            remove: true,
          );
          await _confirm(context, book, draft);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String? _reminderDetail(CalendarSlot slot) {
    final reason = reminderProblem(
      slot,
      book.settings,
      book.clock ?? DateTime.now(),
    );
    if (reason != pastTrainingReminder) return reason;
    return '$pastTrainingReminder Nếu đã chọn “Nhắc sau 10 phút”, bạn vẫn có thể nhận nhắc lại.';
  }

  String _status(CalendarSlot slot) {
    if (slot.done) return slot.sessionId == null ? 'Đã tập' : 'Đã ghép';
    if (slot.skipped) return 'Bỏ qua';
    if (slot.day.isBefore(today)) return 'Chưa xác nhận';
    if (slot.moved) return 'Đã dời';
    return slot.rotate ? 'Xoay vòng' : 'Đã lên lịch';
  }

  Color _color(CalendarSlot slot) => slot.done
      ? AppColors.of(context).fitnessSuccess
      : slot.skipped
      ? AppColors.of(context).textSecondary
      : slot.day.isBefore(today)
      ? AppColors.of(context).warning
      : AppColors.of(context).primary;
  IconData _icon(CalendarSlot slot) => slot.done
      ? Icons.check_circle
      : slot.skipped
      ? Icons.remove_circle_outline
      : slot.day.isBefore(today)
      ? Icons.error_outline
      : slot.moved
      ? Icons.redo
      : Icons.schedule;
  Widget _row(CalendarSlot slot) {
    final problem = reminderProblem(
      slot,
      book.settings,
      book.clock ?? DateTime.now(),
    );
    final tile = InkWell(
      key: ValueKey('calendar-slot-${slot.id}'),
      onTap: busy ? null : () => _open(slot),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Icon(_icon(slot), color: _color(slot), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    slot.title,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    '${slot.time} · ${_status(slot)}',
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: _color(slot)),
                  ),
                ],
              ),
            ),
            if (slot.planned && slot.reminderMinutes != null)
              Icon(
                switch (problem) {
                  null => Icons.notifications_none,
                  pastTrainingReminder => Icons.history,
                  _ => Icons.notifications_off_outlined,
                },
                semanticLabel: problem ?? 'Đã chọn nhắc tập',
                size: 16,
              ),
            const Icon(Icons.chevron_right, size: 18),
          ],
        ),
      ),
    );
    if (!slot.planned || month || busy) return tile;
    return LongPressDraggable<CalendarSlot>(
      data: slot,
      feedback: Material(
        elevation: 3,
        color: AppColors.of(context).secondaryContainer,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 200),
          padding: const EdgeInsets.all(12),
          child: Text(
            '${slot.time} · ${slot.title}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: .4, child: tile),
      child: tile,
    );
  }

  Future<void> _move(CalendarSlot slot, DateTime target) async {
    if (busy || target.isBefore(today) || slot.day == target || !slot.planned) {
      return;
    }
    final base = book.calendar;
    if (calendarById(base, slot.id) == null) return;
    final draft = CalendarDraft(base)
      ..change(slot, target, slot.values, today: today);
    if (await _confirm(context, book, draft) && mounted) {
      _select(target);
    }
  }

  Widget _day(DateTime date, List<CalendarSlot> slots) {
    final canAdd = !date.isBefore(today);
    return DragTarget<CalendarSlot>(
      onWillAcceptWithDetails: (v) =>
          canAdd &&
          v.data.day != date &&
          calendarById(book.calendar, v.data.id) != null,
      onAcceptWithDetails: (v) => _move(v.data, date),
      builder: (context, candidates, _) => Card(
        key: ValueKey('calendar-day-${calendarKey(date)}'),
        color: candidates.isNotEmpty
            ? AppColors.of(context).surfaceSelected
            : date == today
            ? AppColors.of(context).paleMint
            : AppColors.of(context).surfacePrimary,
        child: Row(
          children: [
            SizedBox(
              width: 54,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    weekdayNames[date.weekday - 1],
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
                  Text(
                    calendarNumber(date.day),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ],
              ),
            ),
            Expanded(
              child: slots.isEmpty
                  ? InkWell(
                      onTap: _recorded(date) > 0 && widget.onHistory != null
                          ? () => widget.onHistory!(date)
                          : canAdd
                          ? () => _edit(date)
                          : null,
                      child: Container(
                        alignment: Alignment.centerLeft,
                        constraints: const BoxConstraints(minHeight: 62),
                        child: Text(
                          _recorded(date) > 0 && widget.onHistory != null
                              ? '✓  ${_recorded(date)} buổi đã ghi  ›'
                              : canAdd
                              ? 'Nghỉ · Thêm buổi'
                              : 'Không có lịch',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    )
                  : Column(children: [for (final slot in slots) _row(slot)]),
            ),
            if (canAdd)
              IconButton(
                icon: const Icon(Icons.add_circle_outline, size: 21),
                tooltip: 'Thêm buổi ${calendarDayLabel(date)}',
                onPressed: () => _edit(date),
              )
            else
              const SizedBox(width: 10),
          ],
        ),
      ),
    );
  }

  Widget _grid(Map<DateTime, List<CalendarSlot>> groups) {
    final start = calendarMonday(first);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 3),
        child: Column(
          children: [
            Row(
              children: [
                for (final name in weekdayNames)
                  Expanded(
                    child: Center(
                      child: Text(
                        name,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                    ),
                  ),
              ],
            ),
            for (var i = 0; i <= last.difference(start).inDays; i += 7)
              Row(
                children: [
                  for (var j = 0; j < 7; j++)
                    Expanded(
                      child: Builder(
                        builder: (context) {
                          final d = shiftDay(start, i + j);
                          if (d.month != selected.month) {
                            return const SizedBox();
                          }
                          final slots = groups[d] ?? <CalendarSlot>[];
                          return Semantics(
                            label:
                                '${calendarDayLabel(d)} · ${slots.length} buổi',
                            selected: selected == d,
                            child: InkWell(
                              onTap: () => _select(d),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                decoration: BoxDecoration(
                                  color: selected == d
                                      ? AppColors.of(context).primary
                                      : d == today
                                      ? AppColors.of(context).surfaceSelected
                                      : null,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    FittedBox(
                                      child: Text(
                                        '${d.day}',
                                        style: TextStyle(
                                          color: selected == d
                                              ? AppColors.of(context).onPrimary
                                              : AppColors.of(context).primary,
                                          fontWeight: slots.isNotEmpty
                                              ? FontWeight.bold
                                              : null,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: 14,
                                      child: FittedBox(
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (_recorded(d) > 0 &&
                                                !slots.any((s) => s.done))
                                              Icon(
                                                Icons.check_circle,
                                                size: 13,
                                                color: selected == d
                                                    ? AppColors.of(
                                                        context,
                                                      ).onPrimary
                                                    : AppColors.of(
                                                        context,
                                                      ).fitnessSuccess,
                                              ),
                                            for (final s in slots.take(2))
                                              Icon(
                                                _icon(s),
                                                size: 13,
                                                color: selected == d
                                                    ? AppColors.of(
                                                        context,
                                                      ).onPrimary
                                                    : _color(s),
                                              ),
                                            if (slots.length > 2)
                                              Text(
                                                '+${slots.length - 2}',
                                                style: TextStyle(
                                                  color: selected == d
                                                      ? AppColors.of(
                                                          context,
                                                        ).onPrimary
                                                      : AppColors.of(
                                                          context,
                                                        ).primary,
                                                  fontSize: 11,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: book,
    builder: (context, _) {
      if (!book.active) return const SizedBox.shrink();
      final slots = calendarDays(book.calendar, first, last);
      final groups = <DateTime, List<CalendarSlot>>{};
      for (final item in slots) {
        groups.putIfAbsent(item.day, () => []).add(item);
      }
      final current = slots
          .where((s) => s.planned && s.day == today)
          .firstOrNull;
      final missed = current == null
          ? null
          : precedingMissed(book.calendar, current);
      final label = month
          ? 'Tháng ${selected.month}/${selected.year}'
          : '${calendarNumber(first.day)}/${calendarNumber(first.month)} – ${calendarDayLabel(last)}';
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 4,
            runSpacing: 6,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Tuần')),
                  ButtonSegment(value: true, label: Text('Tháng')),
                ],
                showSelectedIcon: false,
                selected: {month},
                onSelectionChanged: (v) =>
                    _select(selected, showMonth: v.single),
              ),
              TextButton(
                onPressed: () => _select(today),
                child: const Text('Hôm nay'),
              ),
            ],
          ),
          GestureDetector(
            onHorizontalDragEnd: (e) {
              final velocity = e.primaryVelocity ?? 0;
              if (velocity.abs() > 100) _shift(velocity < 0 ? 1 : -1);
            },
            behavior: HitTestBehavior.translucent,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    IconButton(
                      key: const Key('calendar-prev'),
                      tooltip: month ? 'Tháng trước' : 'Tuần trước',
                      onPressed: first.year > 1 ? () => _shift(-1) : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: () async {
                          final date = await _pickDate(
                            context,
                            selected,
                            DateTime.utc(1),
                          );
                          if (mounted && date != null) {
                            _select(date);
                          }
                        },
                        child: Text(label, textAlign: TextAlign.center),
                      ),
                    ),
                    IconButton(
                      key: const Key('calendar-next'),
                      tooltip: month ? 'Tháng sau' : 'Tuần sau',
                      onPressed: last.year < 9999 ? () => _shift(1) : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                if (_loading)
                  const LinearProgressIndicator()
                else if (_failed)
                  OutlinedButton.icon(
                    onPressed: () => setState(_updateWindow),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tải lại buổi đã ghi'),
                  ),
                if (month) ...[
                  _grid(groups),
                  const SizedBox(height: 12),
                  Text(
                    calendarDayLabel(selected),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  _day(selected, groups[selected] ?? []),
                  if (_recorded(selected) > 0 &&
                      groups[selected]?.isNotEmpty == true &&
                      widget.onHistory != null)
                    _historyButton(selected),
                ],
                const SizedBox(height: 10),
                FilledButton.icon(
                  key: const Key('calendar-create'),
                  onPressed: busy
                      ? null
                      : () =>
                            _edit(selected.isBefore(today) ? today : selected),
                  icon: const Icon(Icons.add),
                  label: const Text('Lên lịch tập'),
                ),
                if (book.templates.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 10),
                    child: Text(
                      'Bạn có thể đặt lịch tập tự do hoặc tạo mẫu và chương trình trong Giáo án.',
                    ),
                  ),
                if (current != null &&
                    missed != null &&
                    (!month || selected == today))
                  Card(
                    color: AppColors.of(
                      context,
                    ).warning.withValues(alpha: 0.12),
                    child: ListTile(
                      title: Text('${missed.title} chưa xác nhận'),
                      subtitle: const Text('Chọn buổi hôm nay hoặc đổi lịch'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: busy
                          ? null
                          : () async {
                              final chosen = await resolveMissed(
                                context,
                                book,
                                current,
                                widget.sessions,
                                loadSessions: widget.loadSessions,
                              );
                              if (mounted && book.active && chosen != null) {
                                _open(chosen, resolved: true);
                              }
                            },
                    ),
                  ),
                if (!month) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Text(
                      'Chạm để xem buổi. Giữ và kéo để đổi ngày.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  for (var i = 0; i < 7; i++) ...[
                    _day(shiftDay(first, i), groups[shiftDay(first, i)] ?? []),
                    if (_recorded(shiftDay(first, i)) > 0 &&
                        groups[shiftDay(first, i)]?.isNotEmpty == true &&
                        widget.onHistory != null)
                      _historyButton(shiftDay(first, i)),
                    const SizedBox(height: 6),
                  ],
                  if (slots.any((s) => !s.skipped))
                    OutlinedButton.icon(
                      key: const Key('calendar-copy'),
                      onPressed: _copy,
                      icon: const Icon(Icons.copy),
                      label: const Text('Sao chép tuần này'),
                    ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}
