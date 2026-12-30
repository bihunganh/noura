import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/templates.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const arm = PlanTemplate(id: 'a', name: 'Tay', moves: []);
const leg = PlanTemplate(id: 'b', name: 'Chân', moves: []);
const week = PlanProgram(
  id: 'w',
  name: 'Tuần nhẹ',
  days: ['a', null, null, null, null, null, null],
);
const day = '2031-01-01';
const entry = {
  'group': 'g',
  'title': 'Tay',
  'minute': 600,
  'templateId': 'a',
  'reminder': 20,
};
Map<String, dynamic> schedule({
  String? last = day,
  Map<String, dynamic> edits = const {},
}) => {
  'rules': [
    {...entry, 'id': 'r', 'first': day, 'last': last},
  ],
  'overrides': edits,
};

class _PanelBook extends PlanBook {
  _PanelBook() : super('qa') {
    ready = true;
    templates = [arm];
    programs = [week];
  }
  int writes = 0;
  @override
  Future<void> deleteEntry(PlanEntry item) async {
    expect(deletionProblem(item), isNull);
    writes++;
    if (item is PlanProgram) {
      programs = [];
    } else {
      templates = [];
    }
    notifyListeners();
  }
}

Future<void> panel(WidgetTester t, PlanBook book) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(320, 680);
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: NouraTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: TemplatesPanel(
            book: book,
            onScheduleTemplate: (_) {},
            onScheduleProgram: (_) {},
            onStart: (_) {},
            onLibrary: () {},
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> tap(WidgetTester t, Finder finder) async {
  await t.ensureVisible(finder);
  await t.tap(finder);
  await t.pumpAndSettle();
}

Future<void> prompt(WidgetTester t) async {
  await tap(t, find.byTooltip('Tùy chọn'));
  expect(find.text('Chỉnh sửa'), findsOneWidget);
  expect(find.text('Nhân bản'), findsOneWidget);
  await tap(t, find.text('Xóa'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Planner local persistence', () {
    late PlanBook book;
    late Database db;
    setUp(() async {
      sqfliteFfiInit();
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
      book = PlanBook('qa', database: db);
      await db.execute(
        'CREATE TABLE plans (owner TEXT NOT NULL, item TEXT NOT NULL, payload TEXT NOT NULL, PRIMARY KEY(owner,item))',
      );
      await book.load();
      await book.savePreset([arm, leg], week);
    });
    tearDown(() async {
      book.dispose();
      await db.close();
    });

    test(
      'Delete only program, preserve template, calendar, history metadata and other owner on reload',
      () async {
        final other = PlanBook('other', database: db);
        await other.load();
        await other.savePreset([arm], week);
        other.dispose();
        await book.saveCalendar(schedule());
        book.live('old')['seconds'] = 70;
        await book.saveLive('old');
        await expectLater(
          book.deleteEntry(book.templates.first),
          throwsStateError,
        );
        await book.deleteEntry(book.programs.single);
        await expectLater(
          book.deleteEntry(book.templates.first),
          throwsStateError,
        );
        final reload = PlanBook('qa', database: db);
        await reload.load();
        expect(reload.programs, isEmpty);
        expect(reload.templates.map((e) => e.id), ['a', 'b']);
        expect(reload.calendar, schedule());
        expect(reload.metadata('old')['seconds'], 70);
        reload.dispose();
        final verifyOther = PlanBook('other', database: db);
        await verifyOther.load();
        expect(verifyOther.programs.single.id, week.id);
        verifyOther.dispose();
      },
    );

    test(
      'Open recurrence, moved or linked records stay protected. Removed one-off allows cleanup',
      () async {
        await book.deleteEntry(book.programs.single);
        for (final calendar in [
          schedule(last: null, edits: {'r@$day': null}),
          schedule(
            edits: {
              'r@$day': {...entry, 'day': '2032-05-01'},
            },
          ),
          schedule(
            edits: {
              'r@$day': {...entry, 'day': day, 'sessionId': 'old'},
            },
          ),
          schedule(
            edits: {
              'r@$day': {...entry, 'day': day, 'skipped': true},
            },
          ),
        ]) {
          await book.saveCalendar(calendar);
          await expectLater(
            book.deleteEntry(book.templates.first),
            throwsStateError,
          );
        }
        final removed = schedule(edits: {'r@$day': null});
        await book.saveCalendar(removed);
        book.currentTemplate = book.templates.first;
        await book.deleteEntry(book.templates.first);
        expect(book.currentTemplate, isNull);
        expect(book.calendar, removed);
        expect(book.templates.single.id, 'b');
      },
    );

    test(
      'Queued save, same-id replacement and revocation cannot bypass deletion guard',
      () async {
        await book.deleteEntry(book.programs.single);
        final old = book.templates.first;
        final replacement = book.saveTemplate(
          const PlanTemplate(id: 'a', name: 'Mới', moves: []),
        );
        final rejected = expectLater(book.deleteEntry(old), throwsStateError);
        await replacement;
        await rejected;
        expect(book.templates.first.name, 'Mới');
        final deletion = book.deleteEntry(book.templates.first);
        final staleSchedule = expectLater(
          book.saveCalendar(schedule()),
          throwsStateError,
        );
        await deletion;
        await staleSchedule;
        expect(book.calendar, isEmpty);
        book.revoke();
        await expectLater(
          book.deleteEntry(book.templates.single),
          throwsStateError,
        );
      },
    );
  });
  testWidgets('Cancel then confirm once per entry at 320 px', (t) async {
    final book = _PanelBook();
    await panel(t, book);
    await prompt(t);
    expect(find.text('Xóa chương trình?'), findsOneWidget);
    await tap(t, find.text('Hủy'));
    expect(book.writes, 0);
    await prompt(t);
    await tap(t, find.text('Xóa'));
    expect(book.writes, 1);
    await tap(t, find.text('Mẫu buổi tập'));
    await prompt(t);
    expect(find.text('Xóa mẫu buổi tập?'), findsOneWidget);
    await tap(t, find.text('Xóa'));
    expect(book.writes, 2);
    expect(book.templates, isEmpty);
  });
  testWidgets('Cannot confirm linked template or revoked dialog', (t) async {
    final book = _PanelBook();
    await panel(t, book);
    await tap(t, find.text('Mẫu buổi tập'));
    await prompt(t);
    expect(find.textContaining('chương trình “Tuần nhẹ”'), findsOneWidget);
    expect(find.text('Xóa'), findsNothing);
    await tap(t, find.text('Đóng'));
    await tap(t, find.text('Chương trình'));
    await prompt(t);
    book.revoke();
    await t.pumpAndSettle();
    expect(find.text('Xóa'), findsNothing);
    expect(find.textContaining('Tuần nhẹ'), findsNothing);
    expect(book.writes, 0);
  });
}
