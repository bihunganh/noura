import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/application/workout_draft_editor.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';

import 'workout_workspace_controller_test.dart' as harness;
import 'workout_server_preview_test.dart' as protocol;

class _HistoricalGateway extends protocol.ConfirmedGateway {
  _HistoricalGateway() : super(() => DateTime.utc(2026, 12, 3));
  @override
  Future<WorkoutSavedSession> load(
    WorkoutIdentity identity,
    String sessionId,
  ) async {
    final d = harness.draft(id: sessionId);
    return WorkoutSavedSession(
      ownerId: identity.ownerId,
      version: 1,
      status: WorkoutStatus.completed,
      draft: WorkoutSessionDraft(
        id: d.id,
        date: WorkoutDate.parse('2020-01-01'),
        timezoneIana: d.timezoneIana,
        createdAt: DateTime.utc(2020, 1, 1),
        exercises: d.exercises,
      ),
    );
  }
}

WorkoutCatalogOption option({
  bool retired = false,
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
}) => WorkoutCatalogOption(
  exerciseId: 'fixture-ex',
  displayName: 'Synthetic exercise',
  catalogVersion: 'v1',
  basisId: 'basis',
  basisLabel: 'Synthetic basis',
  mode: mode,
  allowedSides: {WorkoutSide.left, WorkoutSide.right},
  retired: retired,
);
WorkoutSetInput row(
  String id, {
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
}) => WorkoutSetInput(
  id: id,
  mode: mode,
  kind: WorkoutSetKind.working,
  performed: false,
);
WorkoutExerciseDraft entry(
  String id, {
  String exercise = 'fixture-ex',
  int sets = 0,
}) => WorkoutExerciseDraft(
  entryId: id,
  exerciseId: exercise,
  displayName: 'Synthetic',
  basisId: 'basis',
  side: WorkoutSide.left,
  mode: WorkoutLoadMode.externalTotal,
  catalogVersion: 'v1',
  sets: [for (var i = 0; i < sets; i++) row('$id-set-$i')],
);
WorkoutSessionDraft buffer(List<WorkoutExerciseDraft> entries) =>
    harness.draft().withExercises(entries);

void main() {
  late WorkoutDraftEditor editor;
  var n = 0;
  setUp(() {
    n = 0;
    editor = WorkoutDraftEditor(newId: () => 'id-${++n}');
  });

  test('catalog entry preserves stable snapshots and checks active side', () {
    final d = buffer([]);
    final added = editor.addExercise(d, option(), WorkoutSide.left);
    expect(d.exercises, isEmpty);
    expect(added.exercises.single.catalogVersion, 'v1');
    expect(added.exercises.single.basisId, 'basis');
    expect(added.exercises.single.sets, isEmpty);
    expect(
      () => editor.addExercise(d, option(retired: true), WorkoutSide.left),
      throwsFormatException,
    );
    expect(
      () => editor.addExercise(d, option(), WorkoutSide.bilateral),
      throwsFormatException,
    );
  });
  test(
    'new row is blank and unperformed; raw edits preserve resource/mode',
    () {
      final d = editor.addSet(buffer([entry('e')]), 'e');
      final s = d.exercises.single.sets.single;
      expect(s.performed, isFalse);
      expect(s.kind, WorkoutSetKind.working);
      expect(s.loadText, isEmpty);
      expect(s.repsText, isEmpty);
      final changed = editor.updateSet(
        d,
        'e',
        s.id,
        loadText: ' 80,25 ',
        repsText: 'bad',
        kind: WorkoutSetKind.warmup,
        performed: true,
      );
      final next = changed.exercises.single.sets.single;
      expect(next.loadText, ' 80,25 ');
      expect(next.repsText, 'bad');
      expect(next.id, s.id);
      expect(next.mode, s.mode);
      expect(s.loadText, isEmpty);
      final fields = WorkoutEditorFields(changed, requireComplete: false);
      expect(fields.validations['e']![s.id]!.fieldErrors, contains('reps'));
    },
  );
  test(
    'duplicate copies invalid raw input without parsing and inserts immediately after source',
    () {
      final d = editor.updateSet(
        buffer([entry('e', sets: 2)]),
        'e',
        'e-set-0',
        loadText: 'bad',
        repsText: '8,5',
        performed: true,
      );
      final changed = editor.duplicateSet(d, 'e', 'e-set-0');
      final rows = changed.exercises.single.sets;
      expect(rows.map((s) => s.id), ['e-set-0', 'id-1', 'e-set-1']);
      expect(rows[1].loadText, 'bad');
      expect(rows[1].repsText, '8,5');
      expect(rows[1].performed, isTrue);
      expect(d.exercises.single.sets.length, 2);
    },
  );
  test(
    'remove row and remove nonempty entry require explicit buffered-set discard',
    () {
      final d = buffer([entry('e', sets: 2)]);
      expect(() => editor.removeExercise(d, 'e'), throwsFormatException);
      expect(d.exercises.single.sets.length, 2);
      expect(
        editor.removeExercise(d, 'e', discardSets: true).exercises,
        isEmpty,
      );
      final removed = editor.removeSet(d, 'e', 'e-set-0');
      expect(removed.exercises.single.sets.single.id, 'e-set-1');
      expect(
        editor.removeExercise(buffer([entry('empty')]), 'empty').exercises,
        isEmpty,
      );
    },
  );
  test('entry cap is 50 and existing input remains untouched on rejection', () {
    final d = buffer([for (var i = 0; i < 49; i++) entry('e-$i')]);
    final full = editor.addExercise(d, option(), WorkoutSide.right);
    expect(full.exercises.length, 50);
    expect(
      () => editor.addExercise(full, option(), WorkoutSide.left),
      throwsFormatException,
    );
    expect(d.exercises.length, 49);
  });
  test(
    '100-set cap uses stable exercise across repeated entries and sides',
    () {
      final d = buffer([entry('a', sets: 99), entry('b')]);
      final full = editor.addSet(d, 'b');
      expect(full.exercises.last.sets.length, 1);
      expect(() => editor.addSet(full, 'a'), throwsFormatException);
      expect(
        () =>
            editor.duplicateSet(full, 'b', full.exercises.last.sets.single.id),
        throwsFormatException,
      );
      expect(
        WorkoutEditorFields(full, requireComplete: false).canAddSets.values,
        everyElement(isFalse),
      );
    },
  );
  test(
    '500-set cap counts all exercises independently of per-exercise cap',
    () {
      final d = buffer([
        for (var i = 0; i < 5; i++)
          entry('e-$i', exercise: 'ex-$i', sets: i == 4 ? 99 : 100),
        entry('target', exercise: 'different'),
      ]);
      final full = editor.addSet(d, 'target');
      expect(() => editor.addSet(full, 'target'), throwsFormatException);
      expect(WorkoutDraftEditor.canAddSet(d, d.exercises.last), isTrue);
    },
  );
  test('invalid/colliding generated IDs fail without mutation', () {
    final d = buffer([entry('e', sets: 1)]);
    for (final id in ['', ' e', 'e-set-0']) {
      final bad = WorkoutDraftEditor(newId: () => id);
      expect(() => bad.addSet(d, 'e'), throwsFormatException);
    }
    expect(
      () => WorkoutDraftEditor(
        newId: () => 'e',
      ).addExercise(d, option(), WorkoutSide.left),
      throwsFormatException,
    );
    expect(d.exercises.single.sets.length, 1);
  });
  test('missing/ambiguous identities never target a different row', () {
    final d = buffer([entry('e', sets: 1)]);
    expect(() => editor.addSet(d, 'missing'), throwsFormatException);
    expect(() => editor.removeSet(d, 'e', 'missing'), throwsFormatException);
    expect(
      () => editor.updateSet(d, 'e', 'missing', repsText: '9'),
      throwsFormatException,
    );
    expect(
      () => editor.addSet(buffer([entry('same'), entry('same')]), 'same'),
      throwsFormatException,
    );
  });
  test(
    'field snapshot is immutable and duplicate identities omit ambiguous validation',
    () {
      final d = buffer([entry('a'), entry('b')]);
      final same = row('same');
      final bad = d.withExercises([
        d.exercises.first.withSets([same]),
        d.exercises.last.withSets([same]),
      ]);
      final fields = WorkoutEditorFields(bad, requireComplete: true);
      expect(fields.validations['a'], isEmpty);
      expect(fields.validations['b'], isEmpty);
      expect(() => fields.validations.clear(), throwsUnsupportedError);
      expect(() => fields.validations['a']!.clear(), throwsUnsupportedError);
    },
  );
  test('reps-only mode never infers weight and invalid load is surfaced', () {
    var d = editor.addExercise(
      buffer([]),
      option(mode: WorkoutLoadMode.repsOnly),
      WorkoutSide.left,
    );
    final e = d.exercises.single.entryId;
    d = editor.addSet(d, e);
    final id = d.exercises.single.sets.single.id;
    d = editor.updateSet(d, e, id, loadText: '60', repsText: '12');
    final fields = WorkoutEditorFields(d, requireComplete: true);
    expect(fields.validations[e]![id]!.fieldErrors, contains('load'));
    expect(d.exercises.single.mode, WorkoutLoadMode.repsOnly);
  });
  test(
    'workspace creates from supplied date/zone/UTC clock and never writes on edit',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      expect(
        await r.workspace.createSession(
          date: WorkoutDate.parse('2026-12-03'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
        ),
        isTrue,
      );
      expect(r.workspace.state.editor.draft!.exercises, isEmpty);
      expect(r.workspace.state.editor.draft!.createdAt.isUtc, isTrue);
      expect(r.workspace.addExercise(option(), WorkoutSide.left), isTrue);
      final e = r.workspace.state.editor.draft!.exercises.single.entryId;
      expect(r.workspace.addSet(e), isTrue);
      expect(
        r
            .workspace
            .state
            .editorFields!
            .validations[e]!
            .values
            .single
            .fieldErrors,
        isEmpty,
      );
      expect(r.gateway.writes, 0);
    },
  );
  test(
    'complete intent reveals missing fields; valid edits invalidate preview and update cached fields',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      await r.workspace.begin(buffer([entry('e')]));
      r.workspace.addSet('e');
      final id =
          r.workspace.state.editor.draft!.exercises.single.sets.single.id;
      expect(
        await r.workspace.prepareSave(target: WorkoutStatus.completed),
        isNull,
      );
      expect(
        r.workspace.state.editorFields!.validations['e']![id]!.fieldErrors,
        contains('reps'),
      );
      expect(
        r.workspace.updateSet(
          'e',
          id,
          loadText: '80',
          repsText: '8',
          performed: true,
        ),
        isTrue,
      );
      final preview = await r.workspace.prepareSave(
        target: WorkoutStatus.completed,
      );
      expect(preview, isNotNull);
      expect(r.workspace.setTitle('New title'), isTrue);
      expect(await r.workspace.confirm(preview!), isFalse);
      expect(r.gateway.writes, 0);
      expect(
        r.workspace.state.editorFields!.validations['e']![id]!.fieldErrors,
        isEmpty,
      );
    },
  );
  test(
    'date edits keep zone/audit and enforce inclusive write window',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      await r.workspace.begin(harness.draft());
      final old = r.workspace.state.editor.draft!;
      expect(r.workspace.setDate(WorkoutDate.parse('2026-12-04')), isFalse);
      expect(r.workspace.setDate(WorkoutDate.parse('2025-12-03')), isTrue);
      expect(r.workspace.state.editor.draft!.timezoneIana, old.timezoneIana);
      expect(r.workspace.state.editor.draft!.createdAt, old.createdAt);
      expect(r.workspace.setDate(WorkoutDate.parse('2025-12-02')), isFalse);
      expect(
        await r.workspace.createSession(
          date: WorkoutDate.parse('2020-01-01'),
          timezoneIana: 'Asia/Ho_Chi_Minh',
          discardUnsaved: true,
        ),
        isFalse,
      );
    },
  );

  test('loaded historical date remains editable without being moved', () async {
    final r = harness.Rig(gateway: _HistoricalGateway());
    addTearDown(r.workspace.dispose);
    await r.workspace.bindAuth(harness.auth('A'), harness.a);
    await r.workspace.openSession('session');
    expect(r.workspace.setDate(WorkoutDate.parse('2020-01-01')), isTrue);
    expect(r.workspace.setTitle('Historical title'), isTrue);
    expect(r.workspace.setDate(WorkoutDate.parse('2020-01-02')), isFalse);
    expect(
      (await r.workspace.prepareSave(target: WorkoutStatus.completed)),
      isNotNull,
    );
    expect(r.gateway.writes, 0);
  });

  test(
    'oversized title remains visible as raw input but cannot reach server preview',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      await r.workspace.begin(harness.draft());
      expect(r.workspace.setTitle('x' * 161), isTrue);
      expect(r.workspace.state.editor.draft!.title.length, 161);
      expect(
        await r.workspace.prepareSave(target: WorkoutStatus.draft),
        isNull,
      );
      expect(r.workspace.state.editor.validation!.errors, contains('title'));
      expect(r.gateway.previews, 0);
    },
  );
  test(
    'pending blocks every new editor command without changing buffered data',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      r.gateway.loseResponse = true;
      await r.workspace.confirm(await r.prepare());
      final pending = r.workspace.state.editor.pending!;
      expect(r.workspace.addExercise(option(), WorkoutSide.left), isFalse);
      expect(r.workspace.addSet('entry'), isFalse);
      expect(r.workspace.removeSet('entry', 's'), isFalse);
      expect(r.workspace.updateSet('entry', 's', loadText: '10'), isFalse);
      expect(r.workspace.setTitle('No'), isFalse);
      expect(r.workspace.discardEditorChanges(), isFalse);
      expect(
        r.workspace.state.editor.pending!.command.canonicalJson,
        pending.command.canonicalJson,
      );
    },
  );
  test(
    'field maps and action messages clear on identity transition and discard',
    () async {
      final r = harness.Rig();
      addTearDown(r.workspace.dispose);
      await r.workspace.bindAuth(harness.auth('A'), harness.a);
      await r.workspace.begin(harness.draft());
      expect(r.workspace.removeSet('entry', 'missing'), isFalse);
      expect(r.workspace.state.actionMessage, isNotNull);
      expect(r.workspace.updateSet('entry', 's', repsText: '9'), isTrue);
      expect(r.workspace.state.actionMessage, isNull);
      final binding = r.workspace.bindAuth(harness.auth('B'), harness.b);
      expect(r.workspace.state.editorFields, isNull);
      expect(r.workspace.state.actionMessage, isNull);
      await binding;
      await r.workspace.begin(harness.draft());
      expect(r.workspace.discardEditorChanges(), isTrue);
      expect(r.workspace.state.editorFields, isNull);
    },
  );
}
