import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/calendar_engine.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('noura/m6/training');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final start = shiftDay(DateTime.now(), 2);
  late PlanBook book;
  late List events;
  var permission = true;
  var failed = false;
  setUp(() {
    permission = true;
    failed = false;
    book = PlanBook('synthetic');
    messenger.setMockMethodCallHandler(channel, (call) async {
      events = call.arguments['events'] as List;
      if (failed) throw PlatformException(code: 'synthetic');
      return permission;
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    book.dispose();
  });

  Future<void> schedule(int count) async {
    final draft = CalendarDraft({});
    for (var i = 0; i < count; i++) {
      final day = shiftDay(start, i ~/ 4);
      draft.add(day, day, {
        'minute': 540 + i % 4 * 120,
        'title': 'QA',
        'group': '',
        'templateId': '',
        'reminder': 0,
      });
    }
    book.calendar = draft.value;
    await book.reminders();
  }

  test('257 events keep earliest 256 and tell me when to reopen', () async {
    await schedule(257);
    expect(events, hasLength(256));
    final last = shiftDay(start, 63);
    expect(
      events.last['time'],
      DateTime(last.year, last.month, last.day, 15).millisecondsSinceEpoch,
    );
    expect(book.warning, contains('256'));
    expect(book.warning, contains('Mở lại'));
    expect(book.warning, contains('15:00'));
    expect(book.warning, contains(calendarDayLabel(last)));
    await schedule(256);
    expect(events, hasLength(256));
    expect(book.warning, isNull);
  });
  test(
    'permission denial and scheduling error take priority over capacity',
    () async {
      permission = false;
      await schedule(257);
      expect(book.warning, startsWith('Thông báo đang tắt'));
      failed = true;
      await book.reminders();
      expect(book.warning, startsWith('Chưa đặt được'));
      failed = false;
      permission = true;
      await book.reminders();
      expect(book.warning, contains('256'));
      book.settings = {'enabled': false};
      await book.reminders();
      expect(events, isEmpty);
      expect(book.warning, isNull);
    },
  );
}
