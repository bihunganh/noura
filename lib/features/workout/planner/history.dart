import 'package:flutter/material.dart';
import '../../progress_review/presentation/review_records.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../application/workout_guide_data.dart';
import '../application/workout_history_controller.dart';
import '../domain/workout.dart';
import 'book.dart';
import 'calendar_engine.dart';
import 'templates.dart';
import 'analytics.dart';

String exerciseName(WorkoutExercise e) =>
    workoutGuides[e.exerciseId]?.english ?? e.displayName;
String trainingTitle(WorkoutSession s) => s.title.trim().isNotEmpty
    ? s.title
    : s.exercises.map(exerciseName).toSet().take(2).join(' · ');

PlanTemplate repeatTemplate(WorkoutSession session, PlanBook book) {
  final moves = <PlanMove>[];
  final meta = book.metadata(session.id);
  for (final e in session.exercises) {
    final rows = e.sets
        .where((s) => s.performed && s.kind == WorkoutSetKind.working)
        .toList();
    final warm = e.sets
        .where((s) => s.performed && s.kind == WorkoutSetKind.warmup)
        .length;
    final row = rows.firstOrNull;
    final notes = meta['entries']?[e.entryId];
    if (row == null) continue;
    moves.add(
      PlanMove(
        exerciseId: e.exerciseId,
        basisId: e.basisId,
        side: e.side,
        name: e.displayName,
        sets: rows.length,
        warmups: warm,
        low: row.reps,
        high: row.reps,
        load: row.load?.decimal ?? '',
        note: notes?['note'] ?? '',
        rest: notes?['rest'] ?? 90,
        group: notes?['group'] ?? '',
        drop: rows.any((s) => meta['sets']?[s.id]?['drop'] == true),
      ),
    );
  }
  return PlanTemplate(
    id: book.newId(),
    name: String.fromCharCodes(trainingTitle(session).runes.take(55)),
    moves: moves,
  );
}

typedef HistoryRead = Future<List<WorkoutSession>> Function(DateTime, DateTime);

/// No unbounded history call. Server validates the exact date range of each read.
Future<List<WorkoutSession>> readMonths(
  HistoryRead read,
  DateTime start,
  DateTime end,
  bool Function() valid,
) async {
  var day = calendarDate(start);
  final last = calendarDate(end);
  final rows = <WorkoutSession>[];
  final seen = <String>{};
  while (!day.isAfter(last)) {
    if (!valid()) throw StateError('Phiên đã đổi');
    final next = DateTime.utc(day.year, day.month + 1);
    final stop = next.isAfter(last) ? last : shiftDay(next, -1);
    final chunk = await read(day, stop);
    if (!valid()) throw StateError('Phiên đã đổi');
    for (final s in chunk) {
      if (s.date.calendar.isBefore(day) ||
          s.date.calendar.isAfter(stop) ||
          !seen.add(s.id)) {
        throw StateError('Lịch sử không nhất quán');
      }
      rows.add(s);
    }
    day = next;
  }
  return rows..sort(compareWorkoutHistory);
}

// Navigation only. Never retain loaded sessions or search text in the editor.
typedef HistoryPeriod = ({
  int mode,
  DateTime anchor,
  DateTimeRange? custom,
  String? day,
});

class TrainingHistory extends StatefulWidget {
  const TrainingHistory({
    super.key,
    required this.book,
    this.initialDate,
    this.initialPeriod,
    this.rememberPeriod,
    required this.read,
    required this.onOpen,
    required this.onRepeat,
  });
  final PlanBook book;
  final DateTime? initialDate;
  final HistoryPeriod? initialPeriod;
  final ValueChanged<HistoryPeriod>? rememberPeriod;
  final HistoryRead read;
  final ValueChanged<String> onOpen;
  final ValueChanged<WorkoutSession> onRepeat;
  @override
  State<TrainingHistory> createState() => _TrainingHistoryState();
}

class _TrainingHistoryState extends State<TrainingHistory> {
  late DateTime anchor = calendarDate(widget.initialDate ?? widget.book.today);
  late DateTime start, end;
  List<WorkoutSession> sessions = [];
  List<WorkoutSession>? previous;
  int mode = 1, generation = 0, page = 0;
  bool loading = false, error = false;
  String filter = '';
  String? day;
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    final period = widget.initialPeriod;
    if (period != null) {
      mode = period.mode;
      anchor = period.anchor;
    }
    _fetch(custom: period?.custom);
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> _fetch({DateTimeRange? custom, bool keepDay = false}) async {
    final n = ++generation;
    if (mode == 0) {
      start = calendarMonday(anchor);
      end = shiftDay(start, 6);
    }
    if (mode == 1) {
      start = DateTime.utc(anchor.year, anchor.month);
      end = DateTime.utc(anchor.year, anchor.month + 1, 0);
    }
    if (mode == 2) {
      start = DateTime.utc(anchor.year);
      end = DateTime.utc(anchor.year, 12, 31);
    }
    if (mode == 3 && custom != null) {
      start = calendarDate(custom.start);
      end = calendarDate(custom.end);
    }
    bool current() => mounted && n == generation && widget.book.active;
    setState(() {
      loading = true;
      day = keepDay
          ? day
          : n == 1
          ? widget.initialPeriod?.day ??
                (widget.initialDate == null
                    ? null
                    : calendarKey(widget.initialDate!))
          : null;
      page = 0;
      error = false;
      previous = null;
      sessions = [];
    });
    try {
      final result = await readMonths(widget.read, start, end, current);
      if (!current()) return;
      setState(() {
        sessions = result;
        if ((keepDay || widget.initialPeriod != null) &&
            day != null &&
            !result.any((s) => s.date.value == day)) {
          day = null;
        }
        loading = false;
      });
      if (mode == 2) return;
      final earlier = mode == 1
          ? DateTime.utc(start.year, start.month - 1)
          : shiftDay(start, -end.difference(start).inDays - 1);
      try {
        final p = await readMonths(
          widget.read,
          earlier,
          shiftDay(start, -1),
          current,
        );
        if (current()) setState(() => previous = p);
      } catch (_) {
        /* Current period remains independently verified. */
      }
    } catch (_) {
      if (current()) {
        setState(() {
          loading = false;
          error = true;
        });
      }
    }
  }

  void _move(int delta) {
    anchor = switch (mode) {
      0 => shiftDay(anchor, 7 * delta),
      1 => DateTime.utc(anchor.year, anchor.month + delta),
      _ => DateTime.utc(anchor.year + delta),
    };
    _fetch();
  }

  Future<void> _pick(int i) async {
    if (i == 3) {
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
        helpText: 'Khoảng lịch sử',
      );
      if (!mounted || r == null) return;
      if (r.duration.inDays > 365) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chọn tối đa 366 ngày mỗi lần.')),
        );
        return;
      }
      mode = 3;
      _fetch(custom: r);
      return;
    }
    mode = i;
    _fetch();
  }

  Future<void> _jump() async {
    if (mode == 3) {
      await _pick(3);
      return;
    }
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      initialDate: anchor.isAfter(DateTime.now()) ? DateTime.now() : anchor,
      initialDatePickerMode: DatePickerMode.year,
    );
    if (mounted && d != null) {
      anchor = calendarDate(d);
      _fetch();
    }
  }

  Widget _session(WorkoutSession s) {
    final names = s.exercises.map(exerciseName).toSet().join(' · ');
    final seconds = widget.book.metadata(s.id)['seconds'];
    final sets = s.exercises
        .expand((e) => e.sets)
        .where((v) => v.performed)
        .length;
    void edit() {
      if (!mounted || !widget.book.active || widget.book.ownerId != s.ownerId) {
        return;
      }
      widget.rememberPeriod?.call((
        mode: mode,
        anchor: anchor,
        custom: mode == 3 ? DateTimeRange(start: start, end: end) : null,
        day: day,
      ));
      widget.onOpen(s.id);
    }

    return Card(
      child: ListTile(
        onTap: edit,
        title: Text(trainingTitle(s)),
        subtitle: Text(
          [
            if (s.title.isNotEmpty) names,
            '${s.exercises.length} bài · $sets hiệp',
            if (seconds is int && seconds > 0) trainingElapsed(seconds),
          ].join('\n'),
        ),
        trailing: PopupMenuButton<String>(
          tooltip: 'Tùy chọn buổi tập',
          onSelected: (value) async {
            if (!widget.book.active) return;
            if (value == 'edit') {
              edit();
              return;
            }
            if (value == 'remove') {
              final book = widget.book;
              bool active() =>
                  mounted &&
                  identical(book, widget.book) &&
                  book.active &&
                  book.ownerId == s.ownerId;
              if (!active() || s.status != WorkoutStatus.completed) return;
              if (!book.stale && calendarLinks(book.calendar).contains(s.id)) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text(linkedWorkoutMessage)),
                );
                return;
              }
              final removed = await showDialog<bool>(
                barrierDismissible: false,
                context: context,
                builder: (ctx) => AlertDialog(
                  scrollable: true,
                  title: const Text('Xóa buổi tập?'),
                  content: SizedBox(
                    width: 340,
                    child: ReviewRecords.workout(workout: s, isActive: active),
                  ),
                ),
              );
              if (active() && removed == true) {
                await _fetch(
                  keepDay: true,
                  custom: mode == 3
                      ? DateTimeRange(start: start, end: end)
                      : null,
                );
              }
              return;
            }
            if (value == 'copy') {
              widget.onRepeat(s);
              return;
            }
            final saved = await editPlanTemplate(
              context,
              widget.book,
              repeatTemplate(s, widget.book),
            );
            if (mounted && saved != null && widget.book.active) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Đã lưu mẫu trong Giáo án.')),
              );
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'edit', child: Text('Sửa buổi tập')),
            const PopupMenuItem(value: 'copy', child: Text('Tập lại')),
            const PopupMenuItem(value: 'save', child: Text('Lưu thành mẫu')),
            if (const bool.fromEnvironment('NOURA_M5_RECORDS') &&
                s.status == WorkoutStatus.completed &&
                widget.book.ownerId == s.ownerId)
              const PopupMenuItem(value: 'remove', child: Text('Xóa buổi tập')),
          ],
        ),
      ),
    );
  }

  Widget _week(String key, List<WorkoutSession> rows, bool expanded) {
    final dates = rows.map((s) => s.date.value).toSet();
    return ExpansionTile(
      key: ValueKey('$generation-$day-$filter-$page-$key'),
      initiallyExpanded: expanded || mode == 0,
      title: Text('Tuần từ ${calendarDayLabel(DateTime.parse(key))}'),
      subtitle: Text('${rows.length} buổi · ${dates.length} ngày'),
      tilePadding: EdgeInsets.zero,
      children: [
        for (final date in dates)
          Builder(
            builder: (context) {
              final group = rows.where((s) => s.date.value == date).toList();
              final label = calendarDayLabel(DateTime.parse(date));
              if (group.length == 1) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(label, style: Theme.of(context).textTheme.labelLarge),
                    _session(group.single),
                  ],
                );
              }
              return ExpansionTile(
                key: ValueKey('group-$date-$page'),
                tilePadding: const EdgeInsets.symmetric(horizontal: 8),
                initiallyExpanded: day == date || group.length <= 2,
                title: Text('$label · ${group.length} buổi'),
                subtitle: Text(group.take(2).map(trainingTitle).join(' · ')),
                children: group.map(_session).toList(),
              );
            },
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    // Only aggregate the year in annual mode. Avoid twelve complete scans
    // and the hidden weekly page, without changing the read window.
    final counts = List<int>.filled(12, 0);
    if (mode == 2) {
      for (final session in sessions) {
        counts[session.date.calendar.month - 1]++;
      }
    }
    final query = foldVietnamese(filter.trim());
    final found = mode == 2
        ? const <WorkoutSession>[]
        : sessions
              .where(
                (s) =>
                    (day == null || day == s.date.value) &&
                    (query.isEmpty ||
                        foldVietnamese(
                          [
                            s.title,
                            for (final e in s.exercises)
                              '${exerciseName(e)} ${e.displayName} ${workoutGuides[e.exerciseId]?.muscle ?? ''}',
                          ].join(' '),
                        ).contains(query)),
              )
              .toList();
    final caption = switch (mode) {
      1 => 'Tháng ${anchor.month}/${anchor.year}',
      2 => 'Năm ${anchor.year}',
      _ => '${calendarDayLabel(start)} – ${calendarDayLabel(end)}',
    };
    final shown = found.skip(page * 20).take(20);
    final weeks = <String, List<WorkoutSession>>{};
    for (final s in shown) {
      (weeks[calendarKey(calendarMonday(s.date.calendar))] ??= []).add(s);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 6,
          children: [
            for (final (i, name) in [
              'Tuần',
              'Tháng',
              'Năm',
              'Tùy chọn',
            ].indexed)
              ChoiceChip(
                showCheckmark: false,
                label: Text(name),
                selected: mode == i,
                onSelected: (_) => _pick(i),
              ),
          ],
        ),
        Row(
          children: [
            if (mode != 3)
              IconButton(
                tooltip: 'Kỳ trước',
                onPressed: () => _move(-1),
                icon: const Icon(Icons.chevron_left),
              ),
            Expanded(
              child: TextButton(
                onPressed: _jump,
                child: Text(caption, textAlign: TextAlign.center),
              ),
            ),
            if (mode != 3)
              IconButton(
                tooltip: 'Kỳ sau',
                onPressed: !end.isBefore(calendarDate(widget.book.today))
                    ? null
                    : () => _move(1),
                icon: const Icon(Icons.chevron_right),
              ),
          ],
        ),
        if (loading)
          const LinearProgressIndicator()
        else if (error)
          OutlinedButton(
            onPressed: () => _fetch(),
            child: const Text('Chưa tải đủ lịch sử · Thử lại'),
          )
        else if (mode == 2) ...[
          Text(
            '${sessions.length} buổi đã ghi chi tiết',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, box) {
              final wide = MediaQuery.textScalerOf(context).scale(1) <= 1.2;
              final cols = wide && box.maxWidth >= 300 ? 3 : 2;
              final colors = Theme.of(context).colorScheme;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (int m = 1; m <= 12; m++)
                    SizedBox(
                      width: (box.maxWidth - 8 * (cols - 1)) / cols,
                      child: Material(
                        color: counts[m - 1] > 0
                            ? colors.primaryContainer
                            : colors.surface,
                        borderRadius: BorderRadius.circular(13),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            anchor = DateTime.utc(anchor.year, m);
                            mode = 1;
                            _fetch();
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Tháng $m',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                Text(
                                  '${counts[m - 1]} buổi ›',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 6),
                                LinearProgressIndicator(
                                  value: sessions.isEmpty
                                      ? 0
                                      : counts[m - 1] / sessions.length,
                                  minHeight: 6,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ] else ...[
          TrainingAnalytics(
            book: widget.book,
            sessions: sessions,
            previous: previous,
            start: start,
            end: end,
          ),
          const SizedBox(height: 12),
          TextField(
            controller: search,
            decoration: InputDecoration(
              hintText: 'Tìm buổi, bài hoặc nhóm cơ',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: filter.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        search.clear();
                        setState(() {
                          filter = '';
                          page = 0;
                        });
                      },
                      icon: const Icon(Icons.clear),
                    ),
            ),
            onChanged: (q) => setState(() {
              filter = q;
              page = 0;
            }),
          ),
          const SizedBox(height: 8),
          if (mode != 3)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Wrap(
                spacing: 5,
                children: [
                  for (final date in sessions.map((s) => s.date.value).toSet())
                    FilterChip(
                      label: Text(
                        calendarDayLabel(DateTime.parse(date)).substring(0, 5),
                      ),
                      selected: date == day,
                      onSelected: (yes) => setState(() {
                        day = yes ? date : null;
                        page = 0;
                      }),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 12),
          Text(
            'Buổi tập đã hoàn thành · ${found.length}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (found.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Text('Không có buổi tập chi tiết trong lựa chọn này.'),
            ),
          for (final (i, e) in weeks.entries.indexed)
            _week(e.key, e.value, i == 0),
          if (found.length > 20)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: page > 0 ? () => setState(() => page--) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Flexible(
                  child: Text(
                    'Trang ${page + 1}/${(found.length / 20).ceil()}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  onPressed: (page + 1) * 20 < found.length
                      ? () => setState(() => page++)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      ],
    );
  }
}
