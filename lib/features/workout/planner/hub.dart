import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';
import '../application/workout_workspace_controller.dart';
import '../application/workout_history_controller.dart';
import '../domain/workout.dart';
import '../presentation/widgets/workout_beginner_guide.dart';
import 'book.dart';
import 'templates.dart';
import 'calendar.dart';
import 'history.dart';

class TrainingHub extends StatefulWidget {
  static const historyTab = 3;
  const TrainingHub({
    super.key,
    required this.book,
    required this.controller,
    required this.start,
    required this.browse,
    required this.initial,
    this.initialPeriod,
    this.rememberPeriod,
  });
  final PlanBook book;
  final WorkoutWorkspaceController controller;
  final void Function(
    PlanTemplate? t,
    CalendarSlot? slot,
    WorkoutSession? repeat,
  )
  start;
  final VoidCallback browse;
  final int initial;
  final HistoryPeriod? initialPeriod;
  final ValueChanged<HistoryPeriod>? rememberPeriod;
  @override
  State<TrainingHub> createState() => _TrainingHubState();
}

class _TrainingHubState extends State<TrainingHub> {
  PlanBook get book => widget.book;
  late int tab = widget.initial;
  late HistoryPeriod? period = widget.initialPeriod;
  String? template, program;
  DateTime? selectedDay;
  late final Timer timer;
  @override
  void initState() {
    super.initState();
    timer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && tab == 0) setState(() {});
    });
  }

  @override
  void dispose() {
    timer.cancel();
    super.dispose();
  }

  void _tab(int t, {String? item, String? plan, DateTime? focus}) {
    setState(() {
      tab = t;
      selectedDay = focus;
      period = null;
      template = item;
      program = plan;
    });
    Scrollable.maybeOf(context)?.position.jumpTo(0);
  }

  void _open(CalendarSlot s) {
    final t = book.templates.where((t) => t.id == s.templateId).firstOrNull;
    if (s.templateId.isNotEmpty && t == null) {
      _tell('Chưa tìm thấy mẫu. Hãy kiểm tra lại giáo án.');
      return;
    }
    widget.start(t, s, null);
  }

  void _tell(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> _begin(CalendarSlot s) async {
    final resolved = await resolveMissed(
      context,
      book,
      s,
      book.previous,
      loadSessions: widget.controller.readRange,
    );
    if (mounted && book.active && resolved != null) _open(resolved);
  }

  Future<void> _notify() async {
    final settings = {...book.settings};
    bool enabled = settings['enabled'] != false;
    int quietStart = settings['quietStart'] ?? 22,
        quietEnd = settings['quietEnd'] ?? 7;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, change) {
          Widget option(String key, String label, bool fallback) =>
              SwitchListTile(
                title: Text(label),
                value: settings[key] ?? fallback,
                onChanged: enabled
                    ? (v) => change(() => settings[key] = v)
                    : null,
              );
          Widget hour(bool start) => DropdownButton<int>(
            value: start ? quietStart : quietEnd,
            items: [
              for (int i = 0; i < 24; i++)
                DropdownMenuItem(value: i, child: Text(calendarTime(i * 60))),
            ],
            onChanged: (v) => change(() {
              if (v == null) return;
              if (start) {
                quietStart = v;
              } else {
                quietEnd = v;
              }
            }),
          );
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('Nhắc tập', style: Theme.of(ctx).textTheme.titleLarge),
                  SwitchListTile(
                    title: const Text('Nhận thông báo'),
                    value: enabled,
                    onChanged: (v) => change(() => enabled = v),
                  ),
                  const Text(
                    'Chọn thời gian nhắc trước trong từng buổi. Lịch theo giờ trên máy. Android có thể trì hoãn thông báo khi tiết kiệm pin.',
                  ),
                  option('onTime', 'Nhắc thêm lúc bắt đầu', true),
                  option('after', 'Hỏi lại sau 2 giờ', false),
                  option('weekly', 'Tổng kết 20 giờ Chủ nhật', false),
                  const Text('Giờ yên lặng · đặt trùng giờ để tắt'),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 14,
                    children: [hour(true), const Text('đến'), hour(false)],
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Lưu nhắc tập'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || ok != true || !book.active) return;
    if (enabled && !await book.request()) {
      _tell('Chưa có quyền thông báo. Mở cài đặt Android để bật.');
      return;
    }
    if (!mounted || !book.active) return;
    try {
      await book.preferences({
        ...settings,
        'enabled': enabled,
        'quietStart': quietStart,
        'quietEnd': quietEnd,
      });
      _tell('Đã cập nhật nhắc tập.');
    } catch (_) {
      _tell('Chưa lưu được tùy chọn.');
    }
  }

  Widget _overview() {
    final today = calendarDate(book.today);
    final start = calendarMonday(today), end = shiftDay(start, 6);
    final slots = calendarDays(book.calendar, start, end);
    final current = slots.where((s) => s.day == today && s.planned);
    final planned = slots.length;
    final completed = slots.where((s) => s.done).length;
    final upcoming = calendarDays(
      book.calendar,
      shiftDay(today, 1),
      shiftDay(today, 90),
    ).where((s) => s.planned).firstOrNull;
    final history = widget.controller.state.history;
    final rows = history.sessions
        .where(
          (s) =>
              !s.date.calendar.isBefore(start) && !s.date.calendar.isAfter(end),
        )
        .toList();
    final sets = rows
        .expand((s) => s.exercises)
        .expand((e) => e.sets)
        .where((s) => s.performed && s.kind == WorkoutSetKind.working);
    final volume =
        sets.fold<int>(0, (n, s) => n + (s.load?.hundredths ?? 0) * s.reps) /
        100;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Tuần của bạn',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            IconButton(
              tooltip: 'Nhắc tập',
              icon: const Icon(Icons.notifications_outlined),
              onPressed: _notify,
            ),
          ],
        ),
        Row(
          children: [
            for (int i = 0; i < 7; i++)
              Expanded(
                child: Builder(
                  builder: (context) {
                    final d = shiftDay(start, i);
                    final ink = d == today
                        ? AppColors.of(context).onAccent
                        : null;
                    final events = slots.where((s) => s.day == d);
                    final checked =
                        events.any((s) => s.done) ||
                        rows.any((s) => s.date.calendar == d);
                    return InkWell(
                      onTap: () => _tab(1, focus: d),
                      child: Container(
                        key: d == today ? const Key('training-today') : null,
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          color: d == today ? AppColors.of(context).lime : null,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Column(
                          children: [
                            FittedBox(
                              child: Text(
                                weekdayNames[i],
                                style: TextStyle(color: ink),
                              ),
                            ),
                            Text(
                              '${d.day}',
                              style: TextStyle(
                                color: ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Icon(
                              checked
                                  ? Icons.check_circle
                                  : events.any((s) => s.planned)
                                  ? Icons.circle
                                  : Icons.remove,
                              size: 14,
                              color:
                                  ink ??
                                  (checked
                                      ? AppColors.of(context).fitnessSuccess
                                      : AppColors.of(context).primary),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (current.isEmpty)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    slots.any((s) => s.day == today && s.done) ||
                            rows.any((s) => s.date.calendar == today)
                        ? 'Hôm nay đã tập'
                        : book.calendar.isEmpty
                        ? 'Bắt đầu với lịch tập'
                        : 'Hôm nay không còn lịch tập',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    upcoming == null
                        ? 'Tạo một buổi hoặc chọn giáo án tập nhiều tuần.'
                        : 'Tiếp theo · ${upcoming.title} · ${calendarDayLabel(upcoming.day)} · ${upcoming.time}',
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => _tab(book.templates.isEmpty ? 2 : 1),
                    icon: const Icon(Icons.calendar_month_outlined),
                    label: Text(
                      book.templates.isEmpty ? 'Chọn giáo án' : 'Xem lịch tập',
                    ),
                  ),
                ],
              ),
            ),
          ),
        for (final s in current) _hero(s),
        const SizedBox(height: 8),
        FilledButton.icon(
          key: const Key('planner-free'),
          onPressed: () => widget.start(null, null, null),
          icon: const Icon(Icons.add),
          label: const Text('Buổi tập mới'),
        ),
        if (history.sessions.isNotEmpty) const SizedBox(height: 8),
        if (history.sessions.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => widget.start(null, null, history.sessions.first),
            icon: const Icon(Icons.replay),
            label: const Text('Tập lại buổi gần nhất'),
          ),
        const SizedBox(height: 12),
        if (planned > 0) ...[
          Text('Đã hoàn thành $completed/$planned buổi theo lịch'),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: completed / planned,
            minHeight: 7,
            borderRadius: BorderRadius.circular(8),
          ),
          const SizedBox(height: 12),
        ],
        if (history.phase == WorkoutHistoryPhase.ready)
          Text(
            '${rows.length} buổi ghi chi tiết · ${sets.length} hiệp chính · ${volume.toStringAsFixed(1).replaceAll('.', ',')} kg·lần',
          )
        else if (history.phase == WorkoutHistoryPhase.failed)
          TextButton(
            onPressed: () => widget.controller.refreshHistory(),
            child: const Text('Tải lại lịch sử tuần'),
          )
        else
          const LinearProgressIndicator(),
        TextButton.icon(
          onPressed: widget.browse,
          icon: const Icon(Icons.fitness_center),
          label: const Text('Thư viện bài tập'),
        ),
        Card(
          color: AppColors.of(context).surfacePrimary,
          clipBehavior: Clip.antiAlias,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: WorkoutBeginnerGuide(catalog: book.catalog),
          ),
        ),
      ],
    );
  }

  Widget _hero(CalendarSlot slot) {
    final t = book.templates.where((e) => e.id == slot.templateId).firstOrNull;
    return Card(
      color: AppColors.of(context).hero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'HÔM NAY  ·  ${slot.time}',
              style: TextStyle(
                color: AppColors.of(context).lime,
                fontWeight: FontWeight.w700,
              ),
            ),
            Text(
              slot.title,
              style: Theme.of(
                context,
              ).textTheme.headlineSmall?.copyWith(color: Colors.white),
            ),
            if (t != null) ...[
              Text(
                '${t.moves.length} bài · ${t.moves.fold(0, (n, m) => n + m.sets)} hiệp',
                style: const TextStyle(color: Colors.white),
              ),
              Text(
                t.moves.take(3).map((m) => m.name).join(' · '),
                style: const TextStyle(color: Colors.white70),
              ),
            ],
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.of(context).lime,
                foregroundColor: AppColors.of(context).onAccent,
              ),
              onPressed: () => _begin(slot),
              child: const Text('Bắt đầu tập'),
            ),
            Wrap(
              alignment: WrapAlignment.spaceAround,
              children: [
                TextButton(
                  onPressed: () =>
                      checkCalendarSlot(context, book, slot, book.previous),
                  child: const Text(
                    '✓ Đã tập',
                    style: TextStyle(color: Colors.white),
                  ),
                ),
                TextButton(
                  onPressed: () => _tab(1),
                  child: const Text(
                    'Đổi lịch',
                    style: TextStyle(color: Colors.white),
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
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: book,
      builder: (context, _) {
        if (!book.active) return const SizedBox.shrink();
        if (!book.ready && !book.failed) return const LinearProgressIndicator();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              spacing: 2,
              children: [
                for (final (i, title) in [
                  'Tổng quan',
                  'Lịch tập',
                  'Giáo án',
                  'Lịch sử',
                ].indexed)
                  TextButton(
                    key: Key('training-tab-$i'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      minimumSize: const Size(48, 46),
                      backgroundColor: i == tab
                          ? AppColors.of(context).primary
                          : null,
                      foregroundColor: i == tab
                          ? AppColors.of(context).onPrimary
                          : AppColors.of(context).primary,
                    ),
                    onPressed: () => _tab(i),
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (book.failed)
              TextButton(
                onPressed: book.load,
                child: const Text('Không đọc được lịch trên máy · Thử lại'),
              ),
            if (book.stale)
              TextButton(
                onPressed: book.refresh,
                child: const Text('Chưa đồng bộ. Tải lại lịch trước khi sửa.'),
              ),
            if (book.warning != null)
              TextButton(onPressed: _notify, child: Text(book.warning!)),
            if (book.ready)
              switch (tab) {
                1 => CalendarPanel(
                  book: book,
                  sessions: book.previous,
                  history: widget.controller.state.history,
                  onStart: _open,
                  loadSessions: widget.controller.readRange,
                  initialDate: selectedDay,
                  onHistory: (day) => _tab(TrainingHub.historyTab, focus: day),
                  initialTemplateId: template,
                  initialProgramId: program,
                ),
                2 => TemplatesPanel(
                  book: book,
                  onScheduleTemplate: (id) => _tab(1, item: id),
                  onScheduleProgram: (id) => _tab(1, plan: id),
                  onLibrary: widget.browse,
                  onStart: (t) => widget.start(t, null, null),
                ),
                TrainingHub.historyTab => TrainingHistory(
                  initialPeriod: period,
                  rememberPeriod: widget.rememberPeriod,
                  initialDate: selectedDay,
                  book: book,
                  read: widget.controller.readRange,
                  onOpen: (id) {
                    book.currentTemplate = null;
                    widget.controller.openSession(id);
                  },
                  onRepeat: (s) => widget.start(null, null, s),
                ),
                _ => _overview(),
              }
            else
              FilledButton(
                onPressed: () => widget.start(null, null, null),
                child: const Text('Buổi tập mới'),
              ),
          ],
        );
      },
    );
  }
}
