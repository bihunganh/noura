// Dates represent wall calendar days. Use UTC only for date arithmetic so a
// daylight savings change cannot shift a recurring event to another weekday.
DateTime calendarDate(DateTime value) =>
    DateTime.utc(value.year, value.month, value.day);
DateTime shiftDay(DateTime value, int days) =>
    DateTime.utc(value.year, value.month, value.day + days);
DateTime calendarMonday(DateTime value) => shiftDay(value, 1 - value.weekday);
String calendarKey(DateTime value) =>
    calendarDate(value).toIso8601String().split('T').first;
String calendarNumber(int value) => value.toString().padLeft(2, '0');
String calendarDayLabel(DateTime d) =>
    '${calendarNumber(d.day)}/${calendarNumber(d.month)}/${d.year}';
String calendarTime(int minute) =>
    '${calendarNumber(minute ~/ 60)}:${calendarNumber(minute % 60)}';
const weekdayNames = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

typedef CalendarJson = Map<String, dynamic>;
DateTime _date(String key) => DateTime.parse('${key}T00:00:00Z');
String _origin(String key) => key.split('@').last;
int _counter = 0;
String calendarId() => '${DateTime.now().microsecondsSinceEpoch}-${++_counter}';

class CalendarSlot {
  CalendarSlot(this.id, CalendarJson v)
    : day = _date(v['day'] ?? _origin(id)),
      original = _date(_origin(id)),
      minute = v['minute'],
      title = v['title'],
      group = v['group'],
      templateId = v['templateId'],
      sessionId = v['sessionId'],
      done = v['done'] == true || v['sessionId'] != null,
      skipped = v['skipped'] == true,
      rotate = v['rotate'] == true,
      reminderMinutes = v['reminder'];
  final String id, group, title, templateId;
  final DateTime day, original;
  final int minute;
  final String? sessionId;
  final bool done, skipped, rotate;
  final int? reminderMinutes;
  bool get planned => !done && !skipped;
  bool get moved => day != original;
  String get time => calendarTime(minute);
  String get series => id.split('@').first;
  DateTime get at =>
      DateTime(day.year, day.month, day.day, minute ~/ 60, minute % 60);
  CalendarJson get values => {
    'group': group,
    'minute': minute,
    'title': title,
    'templateId': templateId,
    'rotate': rotate,
    'reminder': reminderMinutes,
  };
  CalendarJson get entry => {
    ...values,
    'day': calendarKey(day),
    if (done) 'done': true,
    if (skipped) 'skipped': true,
    if (sessionId != null) 'sessionId': sessionId,
  };
}

List<CalendarJson> _rules(CalendarJson book) =>
    (book['rules'] as List? ?? []).cast<CalendarJson>();
CalendarJson _exceptions(CalendarJson book) =>
    book['overrides'] ?? <String, dynamic>{};
DateTime? _last(CalendarJson rule) =>
    rule['last'] == null ? null : _date(rule['last']);

/// A moved or completed slot can still be restored. A null override is
/// deleted and must not keep a one-off template locked forever.
bool calendarUsesTemplate(CalendarJson calendar, String id) {
  final edits = _exceptions(calendar);
  for (final entry in edits.values) {
    if (entry != null && entry['templateId'] == id) return true;
  }
  for (final rule in _rules(calendar)) {
    if (rule['templateId'] != id) continue;
    final end = _last(rule);
    var day = _date(rule['first']);
    // Even for open-ended rules this takes at most edits.length + 1 checks.
    while (end == null || !day.isAfter(end)) {
      if (!edits.containsKey('${rule['id']}@${calendarKey(day)}')) return true;
      day = shiftDay(day, 7);
    }
  }
  return false;
}

/// One rule per weekday. Exceptions are keyed by original day, which keeps
/// moved events unique even across month boundaries.
List<CalendarSlot> calendarDays(
  CalendarJson calendar,
  DateTime start,
  DateTime end,
) {
  final first = calendarDate(start), last = calendarDate(end);
  final edits = _exceptions(calendar), out = <CalendarSlot>[];
  for (final rule in _rules(calendar)) {
    final from = _date(rule['first']), through = _last(rule);
    if (from.isAfter(last) || through != null && through.isBefore(first)) {
      continue;
    }
    final offset = first.isBefore(from) ? 0 : first.difference(from).inDays;
    var day = shiftDay(from, ((offset + 6) ~/ 7) * 7);
    for (
      ;
      !day.isAfter(last) && (through == null || !day.isAfter(through));
      day = shiftDay(day, 7)
    ) {
      final key = '${rule['id']}@${calendarKey(day)}';
      if (!edits.containsKey(key)) out.add(CalendarSlot(key, rule));
    }
  }
  final low = calendarKey(first), high = calendarKey(last);
  for (final pair in edits.entries) {
    final record = pair.value;
    if (record == null) continue;
    final date = record['day'] as String;
    if (date.compareTo(low) >= 0 && date.compareTo(high) <= 0) {
      out.add(CalendarSlot(pair.key, record));
    }
  }
  out.sort((a, b) {
    final n = a.day.compareTo(b.day);
    if (n != 0) return n;
    final t = a.minute.compareTo(b.minute);
    return t == 0 ? a.id.compareTo(b.id) : t;
  });
  return out;
}

CalendarSlot? calendarById(CalendarJson book, String id) {
  final edits = _exceptions(book);
  if (edits.containsKey(id)) {
    return edits[id] == null ? null : CalendarSlot(id, edits[id]);
  }
  if (!RegExp(r'^.+@\d{4}-\d\d-\d\d$').hasMatch(id)) return null;
  final day = _date(_origin(id));
  return calendarDays(book, day, day).where((s) => s.id == id).firstOrNull;
}

Set<String> calendarLinks(CalendarJson book) => {
  for (final v in _exceptions(book).values)
    if (v != null && v['sessionId'] is String) v['sessionId'] as String,
};

CalendarJson linkSlot(CalendarJson calendar, String slotId, String sessionId) {
  final slot = calendarById(calendar, slotId);
  if (slot == null ||
      slot.skipped ||
      sessionId.trim().isEmpty ||
      slot.sessionId != null && slot.sessionId != sessionId) {
    throw StateError('Buổi tập đã thay đổi.');
  }
  if (slot.sessionId == sessionId) return calendar;
  if (calendarLinks(calendar).contains(sessionId)) {
    throw StateError('Buổi này đã được liên kết.');
  }
  return (CalendarDraft(
    calendar,
  )..override(slot, {'done': true, 'sessionId': sessionId})).value;
}

enum CalendarScope { one, following, allUpcoming }

class CalendarDraft {
  CalendarDraft(this.base)
    : rules = [..._rules(base)],
      edits = {..._exceptions(base)};
  final CalendarJson base, edits;
  final List<CalendarJson> rules;
  final List<String> preview = [];
  final List<CalendarSlot> previewSlots = [];
  final Set<String> conflicts = {};
  CalendarJson get value => {...base, 'rules': rules, 'overrides': edits};
  void override(CalendarSlot slot, CalendarJson change) {
    edits[slot.id] = {...slot.entry, ...change};
  }

  void _inspect(
    CalendarSlot item,
    DateTime? end, {
    bool repeating = false,
    bool newRule = false,
  }) {
    final detail =
        '${calendarDayLabel(item.day)} · ${item.time} · ${item.title}';
    previewSlots.add(item);
    preview.add(
      repeating
          ? '$detail\nMỗi tuần ${end == null ? "đến khi dừng" : "đến ${calendarDayLabel(end)}"}'
          : detail,
    );
    bool covers(DateTime date) =>
        !date.isBefore(item.day) &&
        (end == null || !date.isAfter(end)) &&
        date.weekday == item.day.weekday;
    bool suppressed(DateTime date) =>
        newRule && edits.containsKey('${item.series}@${calendarKey(date)}');
    void note(CalendarSlot other) {
      if (other.id != item.id &&
          other.minute == item.minute &&
          !other.skipped) {
        conflicts.add(
          '${calendarDayLabel(other.day)} · ${item.time} · ${other.title}',
        );
      }
    }

    for (final r in rules) {
      if (r['minute'] != item.minute) continue;
      final begin = _date(r['first']), stop = _last(r);
      if (begin.weekday != item.day.weekday) continue;
      var at = begin.isBefore(item.day) ? item.day : begin;
      while (covers(at) && (stop == null || !at.isAfter(stop))) {
        final id = '${r['id']}@${calendarKey(at)}';
        if (!edits.containsKey(id) && !suppressed(at)) {
          note(CalendarSlot(id, r));
          break;
        }
        at = shiftDay(at, 7);
      }
    }
    for (final e in edits.entries) {
      if (e.value == null) continue;
      final other = CalendarSlot(e.key, e.value);
      if (covers(other.day) && !suppressed(other.day)) note(other);
    }
  }

  String add(
    DateTime start,
    DateTime? last,
    CalendarJson fields, {
    String? ruleId,
  }) {
    final id = ruleId ?? calendarId();
    final first = calendarKey(start);
    final slot = CalendarSlot('$id@$first', fields);
    _inspect(
      slot,
      last,
      repeating: last == null || !last.isBefore(shiftDay(start, 7)),
      newRule: true,
    );
    rules.add({
      ...fields,
      'id': id,
      'first': first,
      'last': last == null ? null : calendarKey(last),
    });
    return slot.id;
  }

  bool series(CalendarSlot slot) => rules.any(
    (r) =>
        r['id'] == slot.series &&
        (r['last'] == null ||
            !_last(r)!.isBefore(shiftDay(_date(r['first']), 7))),
  );

  void change(
    CalendarSlot slot,
    DateTime target,
    CalendarJson fields, {
    CalendarScope scope = CalendarScope.one,
    required DateTime today,
    bool remove = false,
    bool preserve = false,
  }) {
    if (!slot.planned) throw StateError('Buổi đã hoàn thành hoặc bỏ qua.');
    final first = calendarDate(today);
    if (scope == CalendarScope.one ||
        !series(slot) ||
        slot.original.isBefore(first)) {
      if (remove) {
        edits[slot.id] = null;
        preview.add(
          'Bỏ ${slot.title} · ${calendarDayLabel(slot.day)} · ${slot.time}',
        );
      } else {
        override(slot, {...fields, 'day': calendarKey(target)});
        _inspect(CalendarSlot(slot.id, edits[slot.id]), calendarDate(target));
      }
      return;
    }
    final rule = rules.firstWhere((r) => r['id'] == slot.series);
    final anchor = _date(rule['first']);
    final from = scope == CalendarScope.following
        ? slot.original
        : (first.isBefore(anchor)
              ? anchor
              : shiftDay(first, (anchor.weekday - first.weekday + 7) % 7));
    final delta = calendarDate(target).difference(slot.original).inDays;
    final until = _last(rule);
    rules.remove(rule);
    if (from.isAfter(anchor)) {
      rules.add({...rule, 'last': calendarKey(shiftDay(from, -7))});
    }
    if (remove) {
      preview.add(
        'Dừng ${slot.title} từ ${calendarDayLabel(from)} · ${slot.time}',
      );
    }
    final newId = calendarId();
    final effectiveFirst = shiftDay(from, delta);
    for (final key in edits.keys.toList()) {
      if (!key.startsWith('${slot.series}@')) continue;
      final date = _date(_origin(key));
      if (date.isBefore(from)) continue;
      final v = edits[key];
      if (v != null) {
        final old = CalendarSlot(key, v);
        if (shiftDay(date, delta).isBefore(first) && !remove) continue;
        if (old.planned &&
            !old.day.isBefore(first) &&
            (!preserve || key == slot.id)) {
          edits.remove(key);
          continue;
        }
      }
      if (!remove) edits['$newId@${calendarKey(shiftDay(date, delta))}'] = null;
    }
    if (!remove) {
      var next = effectiveFirst;
      if (next.isBefore(first)) {
        final count = (first.difference(next).inDays + 6) ~/ 7;
        final keepThrough = shiftDay(from, (count - 1) * 7);
        if (from.isAfter(anchor)) {
          rules.removeWhere((r) => r['id'] == slot.series);
        }
        rules.add({...rule, 'last': calendarKey(keepThrough)});
        next = shiftDay(next, count * 7);
      }
      final stop = until == null ? null : shiftDay(until, delta);
      if (stop == null || !next.isAfter(stop)) {
        add(next, stop, fields, ruleId: newId);
      }
    }
  }
}

CalendarSlot? precedingMissed(CalendarJson calendar, CalendarSlot current) {
  final previous = calendarDays(
    calendar,
    shiftDay(current.day, -56),
    shiftDay(current.day, -1),
  ).where((s) => s.planned);
  return previous.where((s) => s.group == current.group).lastOrNull ??
      (current.rotate ? null : previous.lastOrNull);
}

extension CalendarRecovery on CalendarDraft {
  /// Replace today's plan. The displaced plan may move once or rotate in
  /// calendar order. Only the active schedule is affected.
  void recover(
    CalendarSlot missed,
    CalendarSlot current, {
    DateTime? postpone,
    bool rotate = false,
  }) {
    if (!missed.planned ||
        !current.planned ||
        !missed.day.isBefore(current.day)) {
      throw StateError('Lịch đã thay đổi.');
    }
    this.override(missed, {'skipped': true, 'replaced': true});
    preview.add(
      '${calendarDayLabel(missed.day)} · ${missed.title} chuyển sang hôm nay',
    );
    CalendarSlot apply(CalendarSlot recipient, CalendarSlot incoming) {
      final fields = {
        ...recipient.values,
        'title': incoming.title,
        'templateId': incoming.templateId,
      };
      change(recipient, recipient.day, fields, today: current.day);
      return recipient;
    }

    if (!rotate) {
      apply(current, missed);
      if (postpone != null) {
        if (!calendarDate(postpone).isAfter(current.day)) {
          throw StateError('Chọn ngày sau hôm nay.');
        }
        add(postpone, postpone, current.values);
      } else {
        preview.add('Bỏ qua ${current.title} hôm nay');
      }
      return;
    }
    // Use finite sequence through the programme end. For endless series rotate
    // the recurring pattern once, retaining the original times on each day.
    final groupRules = rules.where((r) => r['group'] == current.group).toList();
    final endless = groupRules.any((r) => r['last'] == null);
    final end = groupRules
        .map(_last)
        .whereType<DateTime>()
        .fold<DateTime>(current.day, (a, b) => a.isAfter(b) ? a : b);
    // Long programmes stay compact. A weekly cycle shifts each weekday's
    // template once; per-date edits remain independent of later changes.
    final compact = endless || end.difference(current.day).inDays > 56;
    final tail = compact && !endless
        ? calendarDays(
            base,
            shiftDay(end, -6),
            end,
          ).where((s) => s.group == current.group && s.planned).lastOrNull
        : null;
    var displaced = missed;
    final upcoming =
        calendarDays(
              base,
              current.day,
              compact ? shiftDay(current.day, 6) : end,
            )
            .where((s) => s.group == current.group && s.planned)
            .skipWhile((s) => s.id != current.id)
            .toList();
    if (upcoming.isEmpty) throw StateError('Chọn cách dời khác.');
    for (final slot in upcoming) {
      if (compact && series(slot) && !slot.moved) {
        final settings = {
          ...slot.values,
          'title': displaced.title,
          'templateId': displaced.templateId,
        };
        change(
          slot,
          slot.day,
          settings,
          today: current.day,
          scope: CalendarScope.following,
          preserve: true,
        );
      } else {
        apply(slot, displaced);
      }
      displaced = slot;
    }
    if (!endless) {
      final last = tail?.day ?? upcoming.last.day;
      final weekdays = upcoming.take(7).map((s) => s.day.weekday).toSet();
      var next = shiftDay(last, 1);
      while (!weekdays.contains(next.weekday)) {
        next = shiftDay(next, 1);
      }
      add(next, next, (tail ?? displaced).values);
    }
  }
}
