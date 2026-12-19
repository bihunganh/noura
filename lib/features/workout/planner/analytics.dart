import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/progress_value_picker.dart';
import '../../assistant/application/review_assistant.dart' show foldVietnamese;
import '../application/workout_library.dart';
import '../application/workout_personal.dart';
import '../domain/workout.dart';
import '../domain/workout_summary.dart';
import '../presentation/widgets/workout_exercise_title.dart';
import 'book.dart';
import 'calendar_engine.dart';

final _whole = NumberFormat.decimalPattern('vi');
String _amount(int n) {
  final fraction = n.abs() % 100;
  final digits = fraction == 0
      ? ''
      : ',${fraction.toString().padLeft(2, '0').replaceFirst(RegExp(r'0$'), '')}';
  return '${n < 0 ? '−' : ''}${_whole.format(n.abs() ~/ 100)}$digits';
}

String _delta(int n) => '${n > 0 ? '+' : ''}$n';
String _when(DateTime d) =>
    '${calendarNumber(d.day)}/${calendarNumber(d.month)}';
String trainingElapsed(int seconds) {
  final hours = seconds ~/ 3600;
  final minutes = seconds ~/ 60 % 60;
  final remaining = seconds % 60;
  return [
    if (hours > 0) '$hours giờ',
    if (minutes > 0) '$minutes phút',
    if (remaining > 0 || seconds == 0) '$remaining giây',
  ].join(' ');
}

int _longest(Set<DateTime> days, int interval) {
  final dates = days.toList()..sort();
  int max = 0, run = 0;
  DateTime? previous;
  for (final day in dates) {
    run = previous != null && day.difference(previous).inDays == interval
        ? run + 1
        : 1;
    max = math.max(max, run);
    previous = day;
  }
  return max;
}

bool _improved(WorkoutSet current, WorkoutSet previous) {
  final diff =
      (current.load?.hundredths ?? 0) - (previous.load?.hundredths ?? 0);
  return diff > 0 || diff == 0 && current.reps > previous.reps;
}

/// Never manufacture a set, duration or load from a calendar check mark.
/// One recorded set counts once, assigned exclusively to its primary muscle.
class TrainingStats {
  TrainingStats(
    PlanBook book,
    Iterable<WorkoutSession> sessions,
    DateTime start,
    DateTime end,
  ) {
    final from = calendarDate(start), to = calendarDate(end);
    final slots = calendarDays(book.calendar, from, to);
    planned = slots.length;
    done = slots.where((s) => s.done).length;
    checked = slots.where((s) => s.done && s.sessionId == null).length;
    final days = {
      for (final s in slots)
        if (s.done && s.sessionId == null) s.day,
    };
    final entries = sessions
        .where(
          (s) =>
              s.status == WorkoutStatus.completed &&
              s.ownerId == book.ownerId &&
              !s.date.calendar.isBefore(from) &&
              !s.date.calendar.isAfter(to),
        )
        .toList();
    summary = WorkoutSummary.calculate(
      ownerId: book.ownerId,
      sessions: entries,
      from: WorkoutDate.parse(calendarKey(from)),
      to: WorkoutDate.parse(calendarKey(to)),
    );
    final groups = <WorkoutExerciseKey, String>{};
    for (final option in book.catalog) {
      final guide = WorkoutLibrary.describe(option);
      if (guide == null) {
        continue;
      }
      for (final side in option.allowedSides) {
        final key = (
          exerciseId: option.exerciseId,
          basisId: option.basisId,
          side: side,
          mode: option.mode,
        );
        groups[key] = guide.muscle;
        basis[key] = option.basisLabel;
      }
    }
    for (final session in entries) {
      final day = session.date.calendar;
      days.add(day);
      final timing = book.metadata(session.id)['seconds'];
      if (timing is int && timing > 0) {
        seconds += timing;
        timed++;
      }
      for (final exercise in session.exercises) {
        final key = exercise.key;
        final muscle = groups[key] ?? 'Khác';
        final count = exercise.sets.where((s) => s.eligibleWorking).length;
        performed += exercise.sets.where((s) => s.performed).length;
        if (count == 0) {
          continue;
        }
        labels[key] = exercise.displayName;
        muscles.update(muscle, (n) => n + count, ifAbsent: () => count);
        final byWeek = weeks.putIfAbsent(calendarMonday(day), () => {});
        byWeek.update(muscle, (n) => n + count, ifAbsent: () => count);
      }
    }
    dayRun = _longest(days, 1);
    weekRun = _longest(days.map(calendarMonday).toSet(), 7);
  }
  late final WorkoutSummary summary;
  late final int planned, done, checked, dayRun, weekRun;
  int seconds = 0, timed = 0, performed = 0;
  final muscles = <String, int>{};
  final weeks = <DateTime, Map<String, int>>{};
  final labels = <WorkoutExerciseKey, String>{};
  final basis = <WorkoutExerciseKey, String>{};
  int improvedOver(WorkoutSummary old) {
    var count = 0;
    for (final entry in summary.perExercise.entries) {
      final before = old.perExercise[entry.key];
      if (before != null && _improved(entry.value.best.set, before.best.set)) {
        count++;
      }
    }
    return count;
  }
}

/// One comparable result per session. Use an exact integer load (hundredths
/// of a kilogram) for same-weight comparisons and never bridge equipment/sides.
List<WorkoutPerformance> sessionBests(
  WorkoutExerciseSummary exercise, {
  int? atLoad,
}) {
  final bySession = <String, WorkoutPerformance>{};
  for (final p in exercise.performances) {
    if (atLoad != null && p.set.load?.hundredths != atLoad) {
      continue;
    }
    final last = bySession[p.session.id];
    if (last == null || p.compareTo(last) < 0) {
      bySession[p.session.id] = p;
    }
  }
  return bySession.values.toList()..sort((a, b) {
    var cmp = b.session.date.compareTo(a.session.date);
    if (cmp == 0) {
      cmp = b.session.createdAt.compareTo(a.session.createdAt);
    }
    if (cmp == 0) {
      cmp = b.session.id.compareTo(a.session.id);
    }
    return cmp;
  });
}

class TrainingAnalytics extends StatefulWidget {
  const TrainingAnalytics({
    super.key,
    required this.book,
    required this.sessions,
    required this.previous,
    required this.start,
    required this.end,
  });
  final PlanBook book;
  final List<WorkoutSession> sessions;
  final List<WorkoutSession>? previous;
  final DateTime start, end;
  @override
  State<TrainingAnalytics> createState() => _TrainingAnalyticsState();
}

class _TrainingAnalyticsState extends State<TrainingAnalytics> {
  WorkoutExerciseKey? exercise;
  int? weight;
  int page = 0;
  DateTime? monday;
  bool saving = false;
  TrainingStats? _stats;
  WorkoutSummary? _before;
  void _invalidate() => _stats = null;
  @override
  void initState() {
    super.initState();
    book.addListener(_invalidate);
  }

  @override
  void dispose() {
    book.removeListener(_invalidate);
    super.dispose();
  }

  PlanBook get book => widget.book;

  @override
  void didUpdateWidget(covariant TrainingAnalytics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(book, oldWidget.book)) {
      oldWidget.book.removeListener(_invalidate);
      book.addListener(_invalidate);
    }
    if (!identical(widget.previous, oldWidget.previous)) {
      _before = null;
    }
    if (!identical(widget.sessions, oldWidget.sessions)) {
      _invalidate();
    }
    if (!identical(book, oldWidget.book) ||
        widget.start != oldWidget.start ||
        widget.end != oldWidget.end) {
      _invalidate();
      _before = null;
      exercise = null;
      weight = null;
      page = 0;
      monday = null;
    }
  }

  Map<String, int> get goals {
    final data = book.settings['goals'];
    return data is Map
        ? {
            for (final e in data.entries)
              if (e.key is String && e.value is int && e.value > 0)
                e.key as String: e.value as int,
          }
        : {};
  }

  Future<void> _setGoal(String group) async {
    final owner = book;
    if (saving || !owner.active) {
      return;
    }
    final value = await pickBodyValue(
      context,
      label: '$group · Hiệp chính mỗi tuần',
      unit: 'hiệp',
      value: goals[group]?.toString() ?? '',
      seedHundredths: 600,
      minHundredths: 100,
      maxHundredths: 100000,
      integer: true,
      choices: const [4, 6, 8, 10, 12, 16],
    );
    if (!mounted ||
        !identical(owner, book) ||
        !owner.active ||
        value == null ||
        saving) {
      return;
    }
    setState(() => saving = true);
    final next = goals;
    if (value.isEmpty) {
      next.remove(group);
    } else {
      next[group] = int.parse(value);
    }
    try {
      await owner.preferences({'goals': next});
    } catch (_) {
      if (mounted && owner.active && identical(owner, book)) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Chưa lưu được mục tiêu tuần.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.book,
    builder: (context, _) {
      if (!book.active) {
        return const SizedBox.shrink();
      }
      final stats = _stats ??= TrainingStats(
        book,
        widget.sessions,
        widget.start,
        widget.end,
      );
      final previous = widget.previous;
      final old = previous == null
          ? null
          : (_before ??= WorkoutSummary.calculate(
              ownerId: book.ownerId,
              sessions: previous,
            ));
      final summary = stats.summary;
      final vol = summary.externalVolumeHundredths;
      final oldVol = old?.externalVolumeHundredths;
      final improved = old == null ? null : stats.improvedOver(old);
      return Card(
        margin: const EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Thống kê kỳ này',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              Text(
                stats.planned == 0
                    ? 'Chưa lên lịch trong kỳ'
                    : 'Đã tập theo lịch · ${stats.done}/${stats.planned} · ${(100 * stats.done / stats.planned).round()}%',
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: AppColors.of(context).secondary,
                ),
              ),
              if (stats.planned > 0) ...[
                const SizedBox(height: 8),
                LinearProgressIndicator(
                  value: stats.done / stats.planned,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(6),
                ),
                if (stats.checked > 0)
                  Text(
                    '${stats.checked} buổi chỉ đánh dấu đã tập, không cộng hiệp hoặc tạ.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
              const SizedBox(height: 8),
              _metric(
                'Buổi có ghi hiệp',
                '${summary.sessionCount}',
                old == null
                    ? null
                    : _delta(summary.sessionCount - old.sessionCount),
              ),
              _metric(
                'Hiệp chính',
                '${summary.workingSets}',
                old == null
                    ? null
                    : _delta(summary.workingSets - old.workingSets),
              ),
              _metric(
                'Tổng tải hiệp chính',
                vol == null ? '—' : '${_amount(vol)} kg·lần',
                vol == null || oldVol == null
                    ? null
                    : '${vol > oldVol ? '+' : ''}${_amount(vol - oldVol)}',
              ),
              Text(
                old == null
                    ? 'Chưa có dữ liệu đối chiếu kỳ trước.'
                    : 'Số trong ngoặc là thay đổi so với kỳ trước.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (stats.timed > 0)
                Text(
                  '${trainingElapsed(stats.seconds)} · ${stats.timed}/${summary.sessionCount} buổi có bấm giờ',
                ),
              if (summary.sessionCount > 0)
                Text(
                  '${stats.performed} hiệp đã tập, gồm ${stats.performed - summary.workingSets} hiệp khởi động.',
                ),
              if (stats.dayRun > 0)
                Text(
                  'Chuỗi dài nhất trong kỳ · ${stats.dayRun} ngày, ${stats.weekRun} tuần liên tiếp',
                ),
              if (improved != null && improved > 0)
                Text(
                  '$improved thành tích vượt kỳ trước',
                  style: TextStyle(
                    color: AppColors.of(context).secondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              _muscleCard(stats),
              if (summary.workingSets > 0) _exerciseCard(stats, old),
            ],
          ),
        ),
      );
    },
  );

  Widget _metric(String label, String amount, String? change) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 8,
      children: [
        Text(label),
        Text(
          '$amount${change == null ? '' : ' ($change)'}',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ],
    ),
  );

  Widget _muscleCard(TrainingStats stats) {
    final first = calendarDate(widget.start), last = calendarDate(widget.end);
    final today = calendarDate(book.today);
    final day =
        monday ??
        calendarMonday(
          today.isBefore(first)
              ? first
              : today.isAfter(last)
              ? last
              : today,
        );
    final sunday = shiftDay(day, 6);
    final from = day.isBefore(first) ? first : day;
    final to = sunday.isAfter(last) ? last : sunday;
    final week = stats.weeks[day] ?? const <String, int>{};
    final targets = goals;
    final weeklyCount = week.values.fold(0, (n, v) => n + v);
    final groups =
        {
          ...WorkoutPersonalRequest.groups,
          ...stats.muscles.keys,
          ...targets.keys,
        }.toList()..sort((a, b) {
          final diff = (stats.muscles[b] ?? 0) - (stats.muscles[a] ?? 0);
          return diff != 0 ? diff : a.compareTo(b);
        });
    return ExpansionTile(
      key: const Key('analytics-muscle'),
      tilePadding: EdgeInsets.zero,
      title: const Text('Hiệp theo nhóm cơ'),
      children: [
        const Text(
          'Hiệp chính chỉ tính cho nhóm cơ chính. Thanh màu thể hiện tỷ trọng trong tuần. Chạm từng nhóm để đặt mục tiêu.',
        ),
        Row(
          children: [
            IconButton(
              tooltip: 'Tuần trước',
              onPressed: day.isAfter(first)
                  ? () => setState(() => monday = shiftDay(day, -7))
                  : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Text(
                '${_when(from)} – ${_when(to)}',
                textAlign: TextAlign.center,
              ),
            ),
            IconButton(
              tooltip: 'Tuần sau',
              onPressed: sunday.isBefore(last)
                  ? () => setState(() => monday = shiftDay(day, 7))
                  : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
        if (day != from || sunday != to)
          const Text('Tuần này chỉ tính các ngày trong kỳ đã chọn.'),
        for (final group in groups)
          _muscleLine(
            group,
            week[group] ?? 0,
            stats.muscles[group] ?? 0,
            targets[group],
            weeklyCount,
          ),
      ],
    );
  }

  Widget _muscleLine(
    String group,
    int week,
    int total,
    int? goal,
    int weeklyCount,
  ) => InkWell(
    key: ValueKey('analytics-goal-$group'),
    onTap: saving ? null : () => _setGoal(group),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$group · $total hiệp cả kỳ',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
              ),
              Icon(
                Icons.edit_outlined,
                size: 18,
                color: AppColors.of(context).secondary,
              ),
            ],
          ),
          Text(
            goal == null
                ? 'Tuần đang xem · $week hiệp'
                : 'Tuần đang xem · $week/$goal hiệp',
          ),
          if (week > 0)
            _bar(week / weeklyCount, AppColors.of(context).secondary),
        ],
      ),
    ),
  );

  Future<void> _chooseExercise(TrainingStats stats) async {
    final owner = book;
    var query = '';
    final key = await showModalBottomSheet<WorkoutExerciseKey>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (ctx) => ListenableBuilder(
        listenable: owner,
        builder: (ctx, _) {
          if (!owner.active) {
            return const SizedBox.shrink();
          }
          return StatefulBuilder(
            builder: (ctx, update) {
              final results = stats.labels.keys
                  .where(
                    (k) => foldVietnamese(
                      '${stats.labels[k]} ${workoutEnglishName(k.exerciseId, stats.labels[k]!) ?? ''}',
                    ).contains(query),
                  )
                  .toList();
              return SafeArea(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    16,
                    0,
                    16,
                    MediaQuery.viewInsetsOf(ctx).bottom,
                  ),
                  child: FractionallySizedBox(
                    heightFactor: .85,
                    child: Column(
                      children: [
                        TextField(
                          decoration: const InputDecoration(
                            hintText: 'Tìm bài trong kỳ',
                            prefixIcon: Icon(Icons.search),
                          ),
                          onChanged: (v) =>
                              update(() => query = foldVietnamese(v.trim())),
                        ),
                        if (results.isEmpty)
                          const Text('Không có bài phù hợp.'),
                        Expanded(
                          child: ListView.builder(
                            itemCount: results.length,
                            itemBuilder: (ctx, i) {
                              final k = results[i];
                              return ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: WorkoutExerciseTitle(
                                  k.exerciseId,
                                  stats.labels[k]!,
                                ),
                                subtitle: Text(_basis(stats, k)),
                                onTap: () => Navigator.pop(ctx, k),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
    if (mounted && owner.active && identical(owner, book) && key != null) {
      setState(() {
        exercise = key;
        page = 0;
        weight = null;
      });
    }
  }

  String _basis(TrainingStats stats, WorkoutExerciseKey key) => [
    if (key.side != WorkoutSide.bilateral)
      key.side == WorkoutSide.left ? 'Trái' : 'Phải',
    stats.basis[key] ?? key.basisId,
  ].join(' · ');

  String _result(WorkoutSet set) => set.load == null
      ? '${set.reps} reps'
      : '${_amount(set.load!.hundredths)} kg × ${set.reps}';

  Future<void> _selectLoad(List<int> loads) async {
    final owner = book;
    final value = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => ListenableBuilder(
        listenable: owner,
        builder: (ctx, _) {
          if (!owner.active) {
            return const SizedBox.shrink();
          }
          return SafeArea(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: loads.length + 1,
              itemBuilder: (ctx, i) {
                final kg = i == 0 ? null : loads[i - 1];
                return ListTile(
                  title: Text(kg == null ? 'Mọi mức tạ' : '${_amount(kg)} kg'),
                  trailing: weight == kg
                      ? const Icon(Icons.check_rounded)
                      : null,
                  onTap: () => Navigator.pop(ctx, kg ?? 0),
                );
              },
            ),
          );
        },
      ),
    );
    if (mounted && identical(book, owner) && owner.active && value != null) {
      setState(() {
        weight = value == 0 ? null : value;
        page = 0;
      });
    }
  }

  Widget _exerciseCard(TrainingStats stats, WorkoutSummary? old) {
    final data = stats.summary.perExercise;
    final key = exercise != null && data.containsKey(exercise)
        ? exercise!
        : data.keys.first;
    final current = data[key]!;
    final before = old?.perExercise[key];
    final loads = current.bestRepsByLoadHundredths.keys.toList()
      ..sort((a, b) => b.compareTo(a));
    final filter = loads.contains(weight) ? weight : null;
    final all = sessionBests(current);
    final entries = filter == null
        ? all
        : sessionBests(current, atLoad: filter);
    const size = 6;
    final pages = (entries.length / size).ceil();
    final index = page.clamp(0, pages - 1);
    final shown = entries.skip(index * size).take(size).toList();
    final maxWeight = entries.fold(
      0,
      (n, p) => math.max(n, p.set.load?.hundredths ?? 0),
    );
    final maxReps = entries.fold(0, (n, p) => math.max(n, p.set.reps));
    final best = current.best;
    final last = entries.first.set;
    final prior = entries.length > 1 ? entries[1].set : null;
    final volume = current.externalVolumeHundredths;
    return ExpansionTile(
      key: const Key('analytics-exercise'),
      tilePadding: EdgeInsets.zero,
      title: const Text('Thành tích từng bài'),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: () => _chooseExercise(stats),
          icon: const Icon(Icons.search),
          label: const Text('Chọn bài tập'),
        ),
        const SizedBox(height: 12),
        WorkoutExerciseTitle(key.exerciseId, stats.labels[key]!),
        Text(_basis(stats, key), style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 10),
        Text(
          '${all.length} buổi · ${current.workingSets} hiệp chính${volume == null ? '' : ' · ${_amount(volume)} kg·lần'}',
        ),
        Text(
          'Tốt nhất kỳ này · ${_result(best.set)} (${_when(best.session.date.calendar)})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: AppColors.of(context).secondary,
          ),
        ),
        if (before != null)
          Text('Tốt nhất kỳ trước · ${_result(before.best.set)}'),
        const SizedBox(height: 10),
        if (loads.isNotEmpty)
          InkWell(
            onTap: () => _selectLoad(loads),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      filter == null
                          ? 'Mọi mức tạ'
                          : 'Cùng mức ${_amount(filter)} kg',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down_rounded),
                ],
              ),
            ),
          ),
        if (prior != null && prior.load?.hundredths == last.load?.hundredths)
          Text(
            last.reps == prior.reps
                ? 'Không đổi · ${last.reps} reps${last.load == null ? '' : ' ở ${_amount(last.load!.hundredths)} kg'}'
                : 'Hai buổi gần nhất · ${_delta(last.reps - prior.reps)} reps${last.load == null ? '' : ' ở ${_amount(last.load!.hundredths)} kg'}',
          ),
        const SizedBox(height: 8),
        Text(
          filter == null
              ? 'Hiệp tốt nhất từng buổi'
              : 'Nhiều reps nhất ở mức đã chọn',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 18,
          runSpacing: 8,
          children: [
            if (maxWeight > 0 && filter == null) _legend('Mức tạ', _weight),
            _legend('Số lần', _reps),
          ],
        ),
        for (final row in shown)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (row.session.title.isNotEmpty) Text(row.session.title),
                Text(
                  '${calendarDayLabel(row.session.date.calendar)} · ${_result(row.set)}',
                ),
                const SizedBox(height: 8),
                if (maxWeight > 0 && filter == null) ...[
                  _bar(row.set.load!.hundredths / maxWeight, _weight),
                  const SizedBox(height: 6),
                ],
                _bar(row.set.reps / maxReps, _reps),
              ],
            ),
          ),
        if (pages > 1)
          Row(
            children: [
              IconButton(
                tooltip: 'Buổi mới hơn',
                onPressed: index > 0
                    ? () => setState(() => page = index - 1)
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text('${index + 1}/$pages', textAlign: TextAlign.center),
              ),
              IconButton(
                tooltip: 'Buổi cũ hơn',
                onPressed: index + 1 < pages
                    ? () => setState(() => page = index + 1)
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
        Text(
          'Các trang dùng cùng thang đo theo mức cao nhất của từng chỉ số trong bộ lọc.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Color get _weight => AppColors.of(context).kg;
  Color get _reps => AppColors.of(context).reps;

  Widget _legend(String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 22,
        height: 12,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
        ),
      ),
      const SizedBox(width: 7),
      Flexible(
        child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
      ),
    ],
  );

  Widget _bar(double ratio, Color color) => LinearProgressIndicator(
    value: ratio,
    color: color,
    minHeight: 12,
    borderRadius: BorderRadius.circular(8),
    backgroundColor: AppColors.of(context).canvas,
  );
}
