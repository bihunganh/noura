import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/application/workout_workspace_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/live_logic.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';

import 'features/workout/workout_workspace_controller_test.dart' as rig;

final bench = WorkoutCatalogOption(
  exerciseId: 'bench',
  displayName: 'Bench',
  catalogVersion: 'v1',
  basisId: 'bar',
  basisLabel: 'Thanh đòn',
  mode: WorkoutLoadMode.externalTotal,
  allowedSides: {WorkoutSide.bilateral},
);
final push = WorkoutCatalogOption(
  exerciseId: 'push',
  displayName: 'Push-up',
  catalogVersion: 'v1',
  basisId: 'floor',
  basisLabel: 'Sàn',
  mode: WorkoutLoadMode.repsOnly,
  allowedSides: {WorkoutSide.bilateral},
);
final day = WorkoutDate.parse('2026-12-03');
final now = DateTime.utc(2026, 12, 3);
WorkoutSession previous({
  String owner = 'A',
  String date = '2026-12-02',
  String basis = 'bar',
  String id = 'prev',
  WorkoutSide side = WorkoutSide.bilateral,
}) => WorkoutSession(
  id: id,
  ownerId: owner,
  date: WorkoutDate.parse(date),
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: now,
  status: WorkoutStatus.completed,
  exercises: [
    WorkoutExercise(
      entryId: 'entry1',
      exerciseId: 'bench',
      basisId: basis,
      side: side,
      mode: WorkoutLoadMode.externalTotal,
      displayName: 'Bench',
      sets: [
        WorkoutSet(
          id: 'warm',
          kind: WorkoutSetKind.warmup,
          performed: true,
          reps: 12,
          load: WorkoutLoad.parse('10'),
        ),
        WorkoutSet(
          id: 'skipped',
          kind: WorkoutSetKind.working,
          performed: false,
          reps: 11,
          load: WorkoutLoad.parse('40'),
        ),
        WorkoutSet(
          id: 'done',
          kind: WorkoutSetKind.working,
          performed: true,
          reps: 8,
          load: WorkoutLoad.parse('50.25'),
        ),
      ],
    ),
  ],
);

WorkoutSessionDraft sample({bool performed = false}) => WorkoutSessionDraft(
  id: 'new',
  date: day,
  timezoneIana: 'Asia/Ho_Chi_Minh',
  createdAt: now,
  exercises: [
    bench.createEntry(entryId: 'entry', side: WorkoutSide.bilateral).withSets([
      WorkoutSetInput(
        id: 'one',
        mode: bench.mode,
        kind: WorkoutSetKind.working,
        performed: performed,
        loadText: '20',
        repsText: '5',
      ),
    ]),
  ],
);

class _Book extends PlanBook {
  _Book() : super('A', catalog: [bench, push]);
  DateTime? alarm;
  int writes = 0;
  PlanTemplate? replacement;
  @override
  Future<void> saveTemplate(PlanTemplate template) async {
    replacement = template;
  }

  @override
  Future<void> restAlarm(DateTime? end) async {
    alarm = end;
  }

  @override
  Future<void> saveLive(String sessionId) async {
    writes++;
  }
}

void main() {
  test(
    'rest uses deadlines, survives sleep, freezes on pause and expires once',
    () {
      var time = now;
      final c = TrainingClock(now: () => time)
        ..resume()
        ..rest('one', 90);
      expect(c.deadline, now.add(const Duration(seconds: 90)));
      time = time.add(const Duration(seconds: 14));
      c.pause();
      time = time.add(const Duration(hours: 1));
      expect(c.remaining, 76);
      expect(c.deadline, isNull);
      c.resume();
      c.adjust(-15);
      expect(c.deadline, time.add(const Duration(seconds: 61)));
      time = time.add(const Duration(seconds: 70));
      expect(c.expire(), isTrue);
      expect(c.expire(), isFalse);
      expect(liveTime(c.seconds), '01:24');
      c.rest('two', 60);
      c.skip();
      expect(c.deadline, isNull);
      expect(liveTime(3601), '01:00:01');
    },
  );
  test(
    'previous performance rejects other accounts, future rows and incompatible bases or side',
    () {
      final draft = sample();
      final e = draft.exercises.single;
      final rejected = [
        previous(owner: 'B'),
        previous(date: '2026-12-04'),
        previous(basis: 'other'),
        previous(side: WorkoutSide.left),
        previous(id: 'new'),
      ];
      expect(
        livePrevious(sessions: rejected, owner: 'A', draft: draft, entry: e),
        isEmpty,
      );
      final rows = livePrevious(
        sessions: [...rejected, previous()],
        owner: 'A',
        draft: draft,
        entry: e,
      );
      expect(rows.map((r) => r.id), ['warm', 'done']);
      expect(liveAt(rows, e, 0)?.load?.hundredths, 5025);
    },
  );
  test(
    'substitution requires unperformed entry and creates fresh unperformed sets',
    () {
      var id = 0;
      WorkoutExerciseDraft replace(WorkoutSessionDraft d) => substituteMovement(
        d,
        d.exercises.single,
        push,
        WorkoutSide.bilateral,
        () => 'id-${++id}',
      ).exercises.single;
      expect(() => replace(sample(performed: true)), throwsFormatException);
      final fresh = replace(sample());
      expect(fresh.exerciseId, 'push');
      expect(fresh.sets.single.loadText, isEmpty);
      expect(fresh.sets.single.repsText, isEmpty);
      expect(fresh.sets.single.performed, isFalse);
      expect(fresh.sets.single.id, isNot('one'));
    },
  );

  const plan = PlanTemplate(
    id: 'template',
    name: 'PPL',
    moves: [
      PlanMove(
        exerciseId: 'bench',
        basisId: 'bar',
        side: WorkoutSide.bilateral,
        name: 'Bench',
        group: 'A',
        load: '30',
        note: 'Own note',
      ),
      PlanMove(
        exerciseId: 'push',
        basisId: 'floor',
        side: WorkoutSide.bilateral,
        name: 'Push-up',
        group: 'A',
      ),
    ],
  );
  Future<
    ({
      WorkoutWorkspaceController controller,
      _Book book,
      Future<void> Function(Finder) tap,
    })
  >
  open(WidgetTester tester, WorkoutSessionDraft draft) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 800);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var n = 0;
    final controller = WorkoutWorkspaceController(
      editor: WorkoutSessionController(
        gateway: rig.StaleGateway(),
        store: rig.Store(),
        newId: () => 'id-${++n}',
        todayForTimezone: (_) => day,
        clock: () => now,
      ),
      history: WorkoutHistoryController(gateway: rig.Reader()),
    );
    final book = _Book()
      ..ready = true
      ..currentTemplate = plan
      ..previous = [previous()];
    addTearDown(controller.dispose);
    addTearDown(book.dispose);
    await controller.bindAuth(rig.auth('A'), rig.a);
    expect(await controller.begin(draft), isTrue);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: NouraTheme.light,
          home: Scaffold(
            body: BookScope(
              book: book,
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: WorkoutSessionEditorPanel(
                  controller: controller,
                  catalog: book.catalog,
                  chooseDate: (_) async => null,
                ),
              ),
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
    }

    return (controller: controller, book: book, tap: tap);
  }

  testWidgets('superset defers rest until the last exercise in the round', (
    tester,
  ) async {
    final d = sample();
    final second = push
        .createEntry(entryId: 'entry2', side: WorkoutSide.bilateral)
        .withSets([
          WorkoutSetInput(
            id: 'two',
            mode: push.mode,
            kind: WorkoutSetKind.working,
            performed: false,
            repsText: '7',
          ),
        ]);
    final setup = await open(tester, d.withExercises([...d.exercises, second]));
    await setup.tap(find.byKey(WorkoutSetRow.performedToggleKey('one')));
    expect(setup.book.alarm, isNull);
    expect(find.textContaining('Tiếp theo Push-up'), findsOneWidget);
    await setup.tap(find.byKey(WorkoutSetRow.performedToggleKey('two')));
    expect(setup.book.alarm, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(setup.book.alarm, isNull);
  });
  testWidgets(
    'replacement asks to change the template and clears old targets',
    (tester) async {
      final setup = await open(tester, sample());
      await setup.tap(find.text('Thay bài'));
      await setup.tap(find.text('Push-up'));
      expect(setup.book.replacement, isNull);
      await setup.tap(find.text('Cập nhật cả mẫu PPL'));
      await setup.tap(find.text('Thay bài và cập nhật mẫu'));
      expect(setup.book.replacement?.moves.first.exerciseId, 'push');
      expect(setup.book.replacement?.moves.first.load, isEmpty);
      expect(setup.book.replacement?.moves.first.note, isEmpty);
      expect(
        setup.controller.state.editor.draft?.exercises.single.exerciseId,
        'push',
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('owner change closes movement settings with unsaved note', (
    tester,
  ) async {
    final setup = await open(tester, sample());
    await setup.tap(find.text('Nghỉ 90 s'));
    expect(find.text('Cài đặt bài tập'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), 'private');
    setup.book.revoke();
    await setup.controller.bindAuth(rig.auth('B'), rig.b);
    await tester.pumpAndSettle();
    expect(find.text('private'), findsNothing);
    expect(find.text('Cài đặt bài tập'), findsNothing);
    expect(setup.book.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'explicit previous copy, set tick, rest and advanced annotations in one editor',
    (tester) async {
      final (:book, :controller, :tap) = await open(tester, sample());
      expect(book.writes, 0);
      await tap(find.byKey(const ValueKey('live-copy-one')));
      final set = controller.state.editor.draft!.exercises.single.sets.single;
      expect(set.loadText, '50,25');
      expect(set.repsText, '8');
      expect(set.performed, isFalse);
      await tap(find.byKey(WorkoutSetRow.performedToggleKey('one')));
      expect(book.alarm, isNotNull);
      await tap(find.text('Tạm dừng'));
      expect(book.alarm, isNull);
      await tap(find.text('Tiếp tục'));
      expect(book.alarm, isNotNull);
      await tap(find.text('Nâng cao'));
      await tap(find.text('RIR · RPE · Chi tiết'));
      await tap(find.text('0'));
      await tap(find.text('8,5'));
      await tap(find.text('Drop Set · Hiệp giảm tạ'));
      await tap(find.text('Áp dụng'));
      final extras = book.metadata('new')['sets']['one'];
      expect(extras['rir'], 0);
      expect(extras['rpe'], 8.5);
      expect(extras['drop'], true);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(book.alarm, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
