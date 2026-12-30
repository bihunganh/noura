import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_guide_data.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/planner/book.dart';
import 'package:noura/features/workout/planner/templates.dart';
import 'package:noura/features/workout/planner/templates_rules.dart';

List<WorkoutCatalogOption> _catalog() => [
  for (final g in workoutGuides.values)
    WorkoutCatalogOption(
      exerciseId: g.id,
      displayName: g.name,
      catalogVersion: g.version,
      basisId: g.basis,
      basisLabel: g.loadLabel,
      mode: g.repsOnly
          ? WorkoutLoadMode.repsOnly
          : WorkoutLoadMode.externalTotal,
      allowedSides: g.separate
          ? {WorkoutSide.left, WorkoutSide.right}
          : {WorkoutSide.bilateral},
    ),
];

class _Book extends PlanBook {
  _Book() : super('owner', catalog: _catalog()) {
    ready = true;
  }
  int index = 0;
  int writes = 0;
  bool stillValid = true;
  @override
  bool get active => stillValid;
  @override
  void revoke() {
    stillValid = false;
    notifyListeners();
  }

  @override
  String newId() => 'id-${++index}';
  @override
  Future<void> savePreset(List<PlanTemplate> ts, PlanProgram p) async {
    templates = [...templates, ...ts];
    programs = [...programs, p];
    writes++;
    notifyListeners();
  }

  @override
  Future<void> saveTemplate(PlanTemplate t) async {
    templates = [...templates.where((e) => e.id != t.id), t];
    writes++;
    notifyListeners();
  }
}

Future<void> _pump(
  WidgetTester tester,
  _Book book, {
  ValueChanged<PlanTemplate>? start,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(320, 680);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      theme: NouraTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(14),
          child: TemplatesPanel(
            book: book,
            onScheduleTemplate: (_) {},
            onScheduleProgram: (_) {},
            onLibrary: () {},
            onStart: start ?? (_) {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  test(
    'all five starters resolve to matching catalog rows and only reference their own templates',
    () {
      final b = _Book();
      for (final s in TemplateSplit.values) {
        final result = prepareSplit(s, b.catalog, b.newId);
        expect(result.missing, 0, reason: s.name);
        expect(result.program.days, hasLength(7));
        expect(
          result.program.days.whereType<String>().toSet(),
          result.templates.map((t) => t.id).toSet(),
        );
        for (final t in result.templates) {
          expect(validateTemplate(t, b.catalog), isNull);
          expect(t.moves.every((m) => m.load.isEmpty), isTrue);
        }
      }
      final arnold = prepareSplit(TemplateSplit.arnold, b.catalog, b.newId);
      expect(arnold.program.days[0], arnold.program.days[3]);
      expect(arnold.templates, hasLength(3));
      expect(b.writes, 0);
    },
  );

  test(
    'missing catalog, illegal side, reps-only load, incomplete superset, excessive volume are guarded',
    () {
      final b = _Book();
      final result = prepareSplit(TemplateSplit.ppl, [], b.newId);
      expect(result.missing, greaterThan(0));
      expect(validateTemplate(result.templates.first, b.catalog), isNotNull);
      final option = b.catalog.firstWhere(
        (o) =>
            o.mode == WorkoutLoadMode.repsOnly &&
            o.allowedSides.contains(WorkoutSide.bilateral),
      );
      expect(
        () => planMoveFor(option, WorkoutSide.left),
        throwsFormatException,
      );
      PlanMove exercise({String load = '', String group = '', int sets = 3}) =>
          PlanMove(
            exerciseId: option.exerciseId,
            basisId: option.basisId,
            side: WorkoutSide.bilateral,
            name: option.displayName,
            load: load,
            group: group,
            sets: sets,
          );
      String? validate(List<PlanMove> moves) => validateTemplate(
        PlanTemplate(id: 'x', name: 'Tập', moves: moves),
        b.catalog,
      );
      expect(validate([exercise(load: '2')]), isNotNull);
      expect(validate([exercise(group: 'A')]), isNotNull);
      expect(validate([exercise(group: 'A'), exercise(group: 'A')]), isNull);
      expect(validate(List.filled(6, exercise(sets: 20))), isNotNull);
    },
  );

  testWidgets(
    'PPL preview is editable without writing and saves three templates atomically',
    (tester) async {
      final b = _Book();
      await _pump(tester, b);
      await _tap(tester, find.byKey(const Key('plan-add')));
      await _tap(tester, find.byKey(const Key('plan-split-ppl')));
      expect(b.writes, 0);
      expect(find.text('Push'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('plan-day-1')));
      await _tap(tester, find.text('Push').last);
      expect(b.writes, 0);
      await tester.dragUntilVisible(
        find.byKey(const Key('plan-save-program')),
        find.byType(ListView).first,
        const Offset(0, -240),
      );
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const Key('plan-save-program')));
      expect(b.writes, 1);
      expect(b.templates, hasLength(3));
      final days = b.programs.single.days;
      expect(days[0], days[1]);
      expect(days.whereType<String>(), hasLength(4));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'create one template with catalog selection, save and start from the list',
    (tester) async {
      final b = _Book();
      PlanTemplate? started;
      await _pump(tester, b, start: (t) => started = t);
      await _tap(tester, find.text('Mẫu buổi tập'));
      await _tap(tester, find.byKey(const Key('plan-add')));
      await tester.enterText(
        find.byKey(const Key('plan-template-name')),
        'Push A',
      );
      await _tap(tester, find.byKey(const Key('plan-choose-moves')));
      await _tap(tester, find.byType(CheckboxListTile).first);
      await _tap(tester, find.byKey(const Key('plan-add-moves')));
      expect(b.writes, 0);
      await _tap(tester, find.byKey(const Key('plan-save-template')));
      expect(b.writes, 1);
      expect(
        b.templates.single.moves.single.exerciseId,
        b.catalog.first.exerciseId,
      );
      await _tap(tester, find.text('Bắt đầu tập'));
      expect(started?.name, 'Push A');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('session revocation hides the editor draft without saving', (
    tester,
  ) async {
    final b = _Book();
    await _pump(tester, b);
    await _tap(tester, find.text('Mẫu buổi tập'));
    await _tap(tester, find.byKey(const Key('plan-add')));
    await tester.enterText(
      find.byKey(const Key('plan-template-name')),
      'Private',
    );
    b.revoke();
    await tester.pumpAndSettle();
    expect(find.text('Private'), findsNothing);
    expect(find.text('Phiên đã kết thúc.'), findsOneWidget);
    expect(b.writes, 0);
  });
}
