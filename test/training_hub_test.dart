import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/planner/hub.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/calendar.dart';
import 'package:noura/features/workout/planner/history.dart';
import 'features/workout/workout_workspace_controller_test.dart' as harness;
import 'features/workout/workout_workspace_view_test.dart' as host;

class _Plans extends PlanBook {
  _Plans() : super('A', clock: DateTime(2026, 12, 2)) {
    ready = true;
    templates = const [
      PlanTemplate(
        id: 'push',
        name: 'Push A',
        moves: [
          PlanMove(
            exerciseId: 'bench',
            basisId: 'total',
            side: WorkoutSide.bilateral,
            name: 'Bench Press',
            sets: 4,
            low: 6,
            high: 8,
            load: '60',
          ),
        ],
      ),
    ];
    calendar =
        (CalendarDraft({})..add(today, null, {
              'templateId': 'push',
              'title': 'Push A',
              'group': 'program',
              'minute': 1080,
              'reminder': 30,
            }))
            .value;
  }
  @override
  Future<void> saveLive(String sessionId) async {}
}

WorkoutSession _row(int n) {
  final date = DateTime.utc(2026, 12, 2).subtract(Duration(days: n));
  return WorkoutSession(
    id: 'id$n',
    ownerId: 'A',
    title: 'Buổi $n',
    date: WorkoutDate.parse(calendarKey(date)),
    timezoneIana: 'Asia/Ho_Chi_Minh',
    createdAt: date,
    status: WorkoutStatus.completed,
    exercises: [
      WorkoutExercise(
        entryId: 'entry$n',
        exerciseId: 'bench',
        displayName: 'Đẩy ngực',
        basisId: 'total',
        side: WorkoutSide.bilateral,
        mode: WorkoutLoadMode.externalTotal,
        sets: [
          WorkoutSet(
            id: 'set$n',
            kind: WorkoutSetKind.working,
            performed: true,
            reps: 8,
            load: WorkoutLoad.parse('60'),
          ),
        ],
      ),
    ],
  );
}

void main() {
  for (final theme in [NouraTheme.light, NouraTheme.dark]) {
    testWidgets('Active planner tab contrast in ${theme.brightness}', (
      t,
    ) async {
      final book = _Plans();
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      addTearDown(book.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await t.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: TrainingHub(
                book: book,
                controller: rig.workspace,
                start: (a, b, c) {},
                browse: () {},
                initial: 0,
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final today = find.byKey(const Key('training-today'));
      final tile = t.widget<Container>(today);
      final fill = (tile.decoration! as BoxDecoration).color!;
      final labels = t.widgetList<Text>(
        find.descendant(of: today, matching: find.byType(Text)),
      );
      expect(labels, hasLength(2));
      for (final label in labels) {
        final ink = label.style!.color!;
        expect(
          (fill.computeLuminance() + .05) / (ink.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          t
              .widget<Icon>(
                find.descendant(of: today, matching: find.byType(Icon)),
              )
              .color,
          ink,
        );
      }
      for (final i in [1, 2, 3, 0]) {
        final key = Key('training-tab-$i');
        await host.tap(t, key);
        final style = t.widget<TextButton>(find.byKey(key)).style!;
        final fg = style.foregroundColor!.resolve({})!;
        final bg = style.backgroundColor!.resolve({})!;
        expect(fg, theme.colorScheme.onPrimary);
        expect(bg, theme.colorScheme.primary);
        final a = fg.computeLuminance() + .05;
        final b = bg.computeLuminance() + .05;
        expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
      }
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  test(
    '5000 workouts use only bounded month windows, newest first and no duplicates',
    () async {
      final all = List.generate(5000, _row);
      int calls = 0;
      final rows = await readMonths(
        (start, end) async {
          calls++;
          expect(start.month, end.month);
          expect(start.year, end.year);
          final window = all
              .where(
                (v) =>
                    !v.date.calendar.isBefore(start) &&
                    !v.date.calendar.isAfter(end),
              )
              .toList();
          expect(window.length, lessThanOrEqualTo(31));
          return window;
        },
        all.last.date.calendar,
        all.first.date.calendar,
        () => true,
      );
      expect(rows, orderedEquals(all));
      expect(calls, greaterThan(160));
    },
  );
  testWidgets(
    'planner on 320px: week, program, history, start planned session as unperformed sets',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 720);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      final book = _Plans();
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      addTearDown(book.dispose);
      rig.reader.rows.addAll(List.generate(29, _row));
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await t.pumpWidget(BookScope(book: book, child: host.view(rig)));
      await t.pumpAndSettle();
      for (final i in [1, 2, 3, 0]) {
        await host.tap(t, Key('training-tab-$i'));
        expect(t.takeException(), isNull);
      }
      final btn = find.text('Bắt đầu tập');
      await t.ensureVisible(btn);
      await t.tap(btn);
      await t.pumpAndSettle();
      final draft = rig.workspace.state.editor.draft!;
      expect(draft.title, 'Push A');
      expect(draft.exercises.single.sets, hasLength(4));
      expect(
        draft.exercises.single.sets.every(
          (s) => !s.performed && s.loadText == '60' && s.repsText == '8',
        ),
        isTrue,
      );
      expect(book.metadata(draft.id)['slot'], isNotNull);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'history groups 501 sessions and pages only 20, year mode lists months',
    (t) async {
      final book = _Plans();
      addTearDown(book.dispose);
      final rows = List.generate(501, (i) {
        final s = _row(i);
        return WorkoutSession(
          id: s.id,
          ownerId: s.ownerId,
          title: s.title,
          date: WorkoutDate.parse('2026-12-02'),
          timezoneIana: s.timezoneIana,
          createdAt: s.createdAt,
          status: s.status,
          exercises: s.exercises,
        );
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TrainingHistory(
                book: book,
                read: (a, b) async =>
                    a.month == 12 && a.year == 2026 ? rows : [],
                onOpen: (_) {},
                onRepeat: (_) {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Trang 1/26'), findsOneWidget);
      expect(find.text('02/12/2026 · 20 buổi'), findsOneWidget);
      expect(find.text('Buổi 0'), findsNothing);
      final group = find.text('02/12/2026 · 20 buổi');
      await t.ensureVisible(group);
      await t.pumpAndSettle();
      await t.tap(group);
      await t.pumpAndSettle();
      expect(find.text('Buổi 0'), findsOneWidget);
      expect(find.text('Buổi 20'), findsNothing);
      expect(t.takeException(), isNull);
      await t.ensureVisible(find.text('Năm'));
      await t.pumpAndSettle();
      await t.tap(find.text('Năm'));
      await t.pumpAndSettle();
      expect(find.text('501 buổi đã ghi chi tiết'), findsOneWidget);
      expect(find.text('501 buổi ›'), findsOneWidget);
      expect(find.text('Buổi 0'), findsNothing);
    },
  );
}
