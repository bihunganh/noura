import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/calendar.dart';

final _start = DateTime.utc(2026, 12, 28);
DateTime _d(int day) => shiftDay(_start, day);
CalendarJson _fields(String name, {int at = 1080}) => {
  'group': 'ppl',
  'minute': at,
  'templateId': name,
  'title': name,
  'rotate': true,
  'reminder': 30,
};
CalendarJson _ppl({int? weeks = 4}) {
  final draft = CalendarDraft({});
  for (final day in [0, 2, 4]) {
    draft.add(
      _d(day),
      weeks == null ? null : _d(weeks * 7 - 1),
      _fields(['Push', 'Pull', 'Legs'][day ~/ 2]),
    );
  }
  return jsonDecode(jsonEncode(draft.value));
}

class _TestBook extends PlanBook {
  _TestBook() : super('A', clock: _start) {
    templates = [
      for (final id in ['Push', 'Pull', 'Legs'])
        PlanTemplate(id: id, name: id, moves: const []),
    ];
    programs = [
      const PlanProgram(
        id: 'ppl',
        name: 'PPL',
        days: ['Push', null, 'Pull', null, 'Legs', null, null],
      ),
    ];
  }
  int writes = 0;
  @override
  Future<void> saveCalendar(CalendarJson value) async {
    writes++;
    calendar = jsonDecode(jsonEncode(value));
    notifyListeners();
  }
}

void main() {
  test('Deletion preview identifies the time among same-name sessions', () {
    final draft = CalendarDraft(_ppl())
      ..add(_d(0), _d(0), _fields('Push', at: 1070));
    final slot = calendarDays(draft.value, _d(0), _d(0)).last;
    for (final scope in CalendarScope.values) {
      final next = CalendarDraft(draft.value)
        ..change(
          slot,
          slot.day,
          slot.values,
          today: _d(0),
          remove: true,
          scope: scope,
        );
      expect(next.preview.single, contains('18:00'));
      expect(calendarDays(next.value, _d(0), _d(0)).single.time, '17:50');
    }
  });
  testWidgets('Calendar pickers do not reopen the session name keyboard', (
    t,
  ) async {
    final book = _TestBook();
    addTearDown(book.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: NouraTheme.dark,
        home: Scaffold(
          body: SingleChildScrollView(
            child: CalendarPanel(
              book: book,
              sessions: const [],
              onStart: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Future<void> tap(Finder target) async {
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    await tap(find.byKey(const Key('calendar-create')));
    for (final title in [
      'Nhắc trước 30 phút',
      '18:00',
      '28/12/2026',
      'Đến ngày…',
      'Chọn mẫu hoặc chương trình',
    ]) {
      await tap(find.byType(TextField));
      expect(t.testTextInput.isVisible, isTrue);
      await tap(find.text(title));
      if (title == 'Nhắc trước 30 phút') {
        await tap(find.text('Đến giờ'));
      } else {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      expect(t.testTextInput.isVisible, isFalse, reason: title);
      expect(
        t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
        isFalse,
        reason: title,
      );
    }
    expect(find.text('Đến giờ'), findsOneWidget);
    // A second weekday can have its own time. Confirming the existing
    // default must leave that override intact.
    await tap(find.widgetWithText(FilterChip, 'T3'));
    await tap(find.text('T3 · Tập tự do'));
    expect(find.byType(TimePickerDialog), findsOneWidget);
    t
        .state<NavigatorState>(find.byType(Navigator))
        .pop(const TimeOfDay(hour: 19, minute: 15));
    await t.pumpAndSettle();
    expect(find.text('19:15'), findsOneWidget);
    await tap(find.text('18:00').first);
    await tap(find.text('Chọn'));
    expect(find.text('19:15'), findsOneWidget);
    expect(book.writes, 0);
    await t.pumpWidget(const SizedBox.shrink());
  });

  test('Calendar computes only requested windows across year boundaries', () {
    final data = _ppl(weeks: null);
    expect((data['rules'] as List).length, 3);
    expect(calendarDays(data, _d(0), _d(6)).map((s) => s.title), [
      'Push',
      'Pull',
      'Legs',
    ]);
    final far = calendarDays(data, _d(70000), _d(70006));
    expect(far.length, 3);
    expect(far.last.time, '18:00');
    expect(far.last.reminderMinutes, 30);
    expect(far.last.at.isUtc, false);
    expect(calendarDays(data, _d(1), _d(1)), isEmpty);
    expect(calendarDays(_ppl(), _d(0), _d(365)), hasLength(12));
  });
  test('Calendar move once and same-day collision, no implicit write', () {
    final data = _ppl();
    final push = calendarDays(data, _d(0), _d(0)).single;
    final draft = CalendarDraft(data)
      ..change(push, _d(4), push.values, today: _d(0));
    expect(draft.conflicts, hasLength(1));
    expect(calendarDays(data, _d(0), _d(0)), hasLength(1));
    final moved = CalendarDraft(data)
      ..change(push, _d(4), _fields('Push', at: 1020), today: _d(0));
    expect(moved.conflicts, isEmpty);
    expect(calendarDays(moved.value, _d(0), _d(0)), isEmpty);
    expect(calendarDays(moved.value, _d(4), _d(4)).map((s) => s.time), [
      '17:00',
      '18:00',
    ]);
    expect(calendarById(moved.value, push.id)!.moved, true);
    expect(calendarDays(moved.value, _d(7), _d(7)).single.time, '18:00');
  });
  test(
    'Calendar recurring collisions beyond visible month, even unbounded',
    () {
      final draft = CalendarDraft(_ppl(weeks: null))
        ..add(_d(56), null, _fields('Push'));
      expect(draft.conflicts, isNotEmpty);
      final second = CalendarDraft(_ppl())..add(_d(56), null, _fields('Push'));
      expect(second.conflicts, isEmpty);
    },
  );
  test(
    'Calendar series edit or stop preserves linked history and prior rows',
    () {
      final start = _ppl(weeks: null);
      final id = calendarDays(start, _d(0), _d(0)).first.id;
      final linked = linkSlot(start, id, 'session-a');
      expect(linkSlot(linked, id, 'session-a'), same(linked));
      final next = calendarDays(linked, _d(14), _d(14)).first;
      expect(() => linkSlot(linked, next.id, 'session-a'), throwsStateError);
      final edited = CalendarDraft(linked)
        ..change(
          next,
          _d(15),
          _fields('Push B'),
          scope: CalendarScope.following,
          today: _d(1),
        );
      expect(calendarById(edited.value, id)!.sessionId, 'session-a');
      expect(calendarDays(edited.value, _d(7), _d(7)).single.title, 'Push');
      expect(calendarDays(edited.value, _d(14), _d(14)), isEmpty);
      expect(calendarDays(edited.value, _d(22), _d(22)).single.title, 'Push B');
      final stopped = CalendarDraft(linked)
        ..change(
          next,
          _d(14),
          next.values,
          scope: CalendarScope.allUpcoming,
          today: _d(0),
          remove: true,
        );
      expect(calendarById(stopped.value, id)!.done, true);
      expect(calendarDays(stopped.value, _d(7), _d(7)), isEmpty);
    },
  );
  test('Calendar check-only never fabricates a session', () {
    final data = _ppl();
    final push = calendarDays(data, _d(0), _d(0)).single;
    final checked = CalendarDraft(data)..override(push, {'done': true});
    expect(calendarById(checked.value, push.id)!.done, true);
    expect(calendarLinks(checked.value), isEmpty);
    expect(calendarById(data, push.id)!.done, false);
  });
  for (final length in <int?>[4, null]) {
    test(
      'Calendar rotates missing Pull to Legs day and carries remainder, weeks $length',
      () {
        final data = _ppl(weeks: length);
        final legs = calendarDays(data, _d(4), _d(4)).single;
        final missed = precedingMissed(data, legs)!;
        expect(missed.title, 'Pull');
        final change = CalendarDraft(data)..recover(missed, legs, rotate: true);
        expect(change.conflicts, isEmpty);
        expect(calendarById(change.value, missed.id)!.skipped, true);
        expect(calendarDays(change.value, _d(4), _d(11)).map((s) => s.title), [
          'Pull',
          'Legs',
          'Push',
          'Pull',
        ]);
        expect(calendarDays(change.value, _d(28), _d(28)).single.title, 'Legs');
        expect(calendarById(data, legs.id)!.title, 'Legs');
      },
    );
  }
  test(
    'Calendar rotation across 52 weeks remains compact and carries final Legs',
    () {
      final data = _ppl(weeks: 52);
      final legs = calendarDays(data, _d(4), _d(4)).single;
      final draft = CalendarDraft(data)
        ..recover(precedingMissed(data, legs)!, legs, rotate: true);
      expect(draft.conflicts, isEmpty);
      expect(draft.rules.length, lessThan(10));
      expect(draft.edits.length, lessThan(10));
      expect(calendarDays(draft.value, _d(4), _d(11)).map((s) => s.title), [
        'Pull',
        'Legs',
        'Push',
        'Pull',
      ]);
      expect(calendarDays(draft.value, _d(364), _d(364)).single.title, 'Legs');
    },
  );
  test(
    'Calendar all-upcoming edit never collides with a completed occurrence',
    () {
      final data = _ppl();
      final first = calendarDays(data, _d(0), _d(0)).single;
      final linked = linkSlot(data, first.id, 'completed');
      final weekTwo = calendarDays(linked, _d(7), _d(7)).single;
      final draft = CalendarDraft(linked)
        ..change(
          weekTwo,
          weekTwo.day,
          _fields('Other'),
          today: _start,
          scope: CalendarScope.allUpcoming,
        );
      expect(draft.conflicts, isEmpty);
      expect(
        calendarDays(draft.value, _d(0), _d(0)).single.sessionId,
        'completed',
      );
      expect(calendarDays(draft.value, _d(7), _d(7)).single.title, 'Other');
    },
  );

  testWidgets(
    'Calendar narrow program preview saves only after confirmation and allows quick check',
    (tester) async {
      final book = _TestBook();
      tester.view.physicalSize = const Size(320, 690);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          theme: NouraTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              child: CalendarPanel(
                book: book,
                sessions: const [],
                initialProgramId: 'ppl',
                onStart: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.pumpAndSettle();
        await tester.tap(finder);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      await tap(find.byKey(const Key('calendar-preview')));
      expect(find.text('Thông báo · Nhắc trước 30 phút'), findsOneWidget);
      expect(book.writes, 0);
      await tap(find.byKey(const Key('calendar-apply')));
      expect(book.writes, 1);
      expect(calendarDays(book.calendar, _d(0), _d(28)), hasLength(12));
      await tap(find.text('Push'));
      await tap(find.text('✓ Đã tập'));
      await tap(find.text('Đã tập · không nhập hiệp'));
      expect(book.writes, 2);
      expect(calendarLinks(book.calendar), isEmpty);
      expect(calendarDays(book.calendar, _d(0), _d(0)).single.done, true);
      await tap(find.text('Tháng'));
      await tap(find.byKey(const Key('calendar-next')));
      expect(find.text('Tháng 1/2027'), findsOneWidget);
    },
  );
}
