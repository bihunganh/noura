import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/features/assistant/presentation/natural_input.dart';
import 'package:noura/features/workout/application/workout_catalog_option.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_sentence_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_session_editor_panel.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_row.dart';

import '../../helpers/m6_capture.dart';
import 'workout_library_8007_test.dart' show catalogFixture;
import 'workout_workspace_controller_test.dart' as harness;

const _field = Key('workout-draft-sentence');
const _interpret = Key('workout-draft-parse');
const _example =
    'Hôm nay mình tập đẩy ngực 3 hiệp mỗi hiệp 8 lần 60 ký rồi hít đất 2 hiệp mỗi hiệp 12 lần';
final _catalog = [
  WorkoutCatalogOption(
    exerciseId: 'bench',
    displayName: 'Đẩy ngực với thanh đòn',
    catalogVersion: 'v1',
    basisId: 'barbell',
    basisLabel: 'Thanh đòn',
    mode: WorkoutLoadMode.externalTotal,
    allowedSides: const {WorkoutSide.bilateral},
  ),
  WorkoutCatalogOption(
    exerciseId: 'pushup',
    displayName: 'Chống đẩy',
    catalogVersion: 'v1',
    basisId: 'floor',
    basisLabel: 'Tự trọng',
    mode: WorkoutLoadMode.repsOnly,
    allowedSides: const {WorkoutSide.bilateral},
  ),
];
const _enabled = bool.fromEnvironment('NOURA_M5_MODULE_TEXT');

Widget _screen(
  harness.Rig rig, {
  bool save = true,
  bool microphone = false,
  List<WorkoutCatalogOption>? catalog,
}) => ProviderScope(
  overrides: [
    if (microphone) draftSpeechSessionProvider.overrideWithValue(Object()),
  ],
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: NouraTheme.light,
    home: Scaffold(
      appBar: AppBar(title: const Text('Tập luyện')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: WorkoutSessionEditorPanel(
          controller: rig.workspace,
          catalog: catalog ?? _catalog,
          saveAvailable: save,
          chooseDate: (_) async => null,
        ),
      ),
    ),
  ),
);

Future<void> _fresh(harness.Rig rig, {bool first = true}) async {
  final workspace = rig.workspace;
  await workspace.bindAuth(
    harness.auth(first ? 'A' : 'B'),
    first ? harness.a : harness.b,
  );
  expect(
    await workspace.createSession(
      date: WorkoutDate.parse('2026-12-03'),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      title: 'Thân trên',
    ),
    isTrue,
  );
}

Future<void> _preview(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.byKey(_field));
  await tester.enterText(find.byKey(_field), text);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(_interpret));
  await tester.tap(find.byKey(_interpret));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Sentence entry is only available for an editable new workout with an active catalog',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await _fresh(rig);
      await tester.pumpWidget(_screen(rig, save: false));
      expect(find.byKey(_field), findsNothing);
      await tester.pumpWidget(_screen(rig, catalog: const []));
      expect(find.byKey(_field), findsNothing);
      await tester.pumpWidget(_screen(rig));
      expect(find.byKey(_field), _enabled ? findsOneWidget : findsNothing);
      expect(
        rig.workspace.addExercise(_catalog.first, WorkoutSide.bilateral),
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(_field), findsNothing);
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  if (!_enabled) return;

  testWidgets(
    '70 options: retain all groups after equipment clarification and stage once',
    (tester) async {
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await _fresh(rig);
      await tester.pumpWidget(_screen(rig, catalog: catalogFixture()));
      const example =
          'Hôm nay mình đẩy ngực 60 ký 3 hiệp mỗi hiệp 10 lần rồi chống đẩy 2 hiệp 12 lần';
      await _preview(tester, example);
      expect(find.text('Bạn muốn chọn bài nào?'), findsOneWidget);
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      final choice = tester
          .widget<TextButton>(
            find.byKey(
              const ValueKey((
                'workout-clarify',
                'noura-ex-bench-barbell-v1',
                'barbell-total-kg-v1',
              )),
            ),
          )
          .onPressed!;
      choice();
      choice();
      await tester.pumpAndSettle();
      expect(find.text('3 hiệp × 10 lần · 60,00 kg'), findsOneWidget);
      expect(find.text('2 hiệp × 12 lần'), findsOneWidget);
      expect(rig.workspace.state.editor.draft!.exercises, isEmpty);
      final apply = tester
          .widget<NouraPrimaryButton>(find.byKey(WorkoutSentencePanel.applyKey))
          .onPressed!;
      apply();
      apply();
      await tester.pumpAndSettle();
      final staged = rig.workspace.state.editor.draft!.exercises;
      expect(staged.length, 2);
      expect(staged.first.sets, hasLength(3));
      expect(staged.last.sets, hasLength(2));
      expect(staged.first.sets.first.loadText, '60.00');
      expect(staged.last.sets.last.loadText, isEmpty);
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'Chỉ xác nhận hiệp còn thiếu, cho sửa hoặc hủy trước khi đưa vào buổi tập',
    (tester) async {
      await loadM6Fonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await _fresh(rig);
      await tester.pumpWidget(_screen(rig));
      Future<void> tap(String label) async {
        final target = find.text(label);
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      for (final text in [
        'Ngày mai mình sẽ tập ngực',
        'Mình chưa hít đất 10 cái',
        'Mình hít đất 10 cái?',
        'Hôm nay mình tập ngực',
      ]) {
        await _preview(tester, text);
        expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      }
      const sentence = 'Mình hít đất 10 cái.';
      await _preview(tester, sentence);
      expect(
        find.text('Bạn muốn ghi 1 hiệp chống đẩy gồm 10 lần đúng không?'),
        findsOneWidget,
      );
      expect(rig.workspace.state.editor.draft!.exercises, isEmpty);
      await Scrollable.ensureVisible(
        tester.element(find.byType(WorkoutSentencePanel)),
        alignment: 0.08,
      );
      await tester.pumpAndSettle();
      await captureM6(tester, 'workout-confirm-reps');
      await tap('Chỉnh sửa');
      expect(
        tester.widget<TextField>(find.byKey(_field)).controller!.text,
        sentence,
      );
      expect(find.byKey(WorkoutSentencePanel.previewKey), findsNothing);
      await _preview(tester, 'Minh hit dat muoi cai');
      await tap('Hủy bản nháp');
      expect(
        tester.widget<TextField>(find.byKey(_field)).controller!.text,
        isEmpty,
      );
      expect(rig.workspace.state.editor.draft!.exercises, isEmpty);
      await _preview(tester, sentence);
      await tap('Đúng rồi');
      expect(
        rig.workspace.state.editor.draft!.exercises.single.sets.single.repsText,
        '10',
      );
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Clarify, edit, review, then stage once without sending a save', (
    tester,
  ) async {
    await loadM6Fonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final rig = harness.Rig(), workspace = rig.workspace;
    addTearDown(workspace.dispose);
    await _fresh(rig);
    await tester.pumpWidget(_screen(rig, microphone: true));
    await tester.pumpAndSettle();
    if (const bool.fromEnvironment('NOURA_M5_VOSK_FOOD')) {
      expect(find.byKey(const Key('workout-draft-mic')), findsOneWidget);
      await captureM6(tester, 'workout-dictation');
    }
    await _preview(tester, 'Đẩy ngực 3 hiệp 8 lần');
    expect(find.byKey(WorkoutSentencePanel.errorKey), findsOneWidget);
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
    await _preview(tester, 'Hôm nay mình chống đẩy 3 hiệp, mỗi hiệp 12 lần');
    expect(find.text('3 hiệp × 12 lần'), findsOneWidget);
    final obsolete = tester
        .widget<NouraPrimaryButton>(find.byKey(WorkoutSentencePanel.applyKey))
        .onPressed!;
    await tester.enterText(find.byKey(_field), _example);
    await tester.pumpAndSettle();
    expect(find.byKey(WorkoutSentencePanel.previewKey), findsNothing);
    obsolete();
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    await _preview(tester, _example);
    expect(find.text('3 hiệp × 8 lần · 60,00 kg'), findsOneWidget);
    expect(find.text('2 hiệp × 12 lần'), findsOneWidget);
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    expect(rig.gateway.writes, 0);
    await Scrollable.ensureVisible(
      tester.element(find.byType(WorkoutSentencePanel)),
      alignment: 0.08,
    );
    await tester.pumpAndSettle();
    await captureM6(tester, 'workout-sentence');
    final apply = tester
        .widget<NouraPrimaryButton>(find.byKey(WorkoutSentencePanel.applyKey))
        .onPressed!;
    apply();
    apply();
    await tester.pumpAndSettle();
    final draft = workspace.state.editor.draft!;
    expect(draft.exercises, hasLength(2));
    expect(draft.title, 'Thân trên');
    expect(draft.exercises.first.sets, hasLength(3));
    expect(draft.exercises.last.sets, hasLength(2));
    expect(find.byKey(_field), findsNothing);
    final first = draft.exercises.first.sets.first;
    await tester.enterText(
      find.byKey(WorkoutSetRow.repsFieldKey(first.id)),
      '9',
    );
    await tester.pumpAndSettle();
    expect(
      workspace.state.editor.draft!.exercises.first.sets.first.repsText,
      '9',
    );
    expect(workspace.state.editor.pending, isNull);
    expect(workspace.state.editor.preview, isNull);
    expect(workspace.state.editor.persisted, isNull);
    expect(rig.gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Today must match the selected workout date, including the owner calendar',
    (tester) async {
      final rig = harness.Rig(), workspace = rig.workspace;
      addTearDown(workspace.dispose);
      await _fresh(rig);
      expect(workspace.setDate(WorkoutDate.parse('2026-12-02')), isTrue);
      await tester.pumpWidget(_screen(rig));
      await _preview(tester, 'Hôm nay mình chống đẩy 30 lần');
      expect(find.byKey(WorkoutSentencePanel.errorKey), findsOneWidget);
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      expect(workspace.state.editor.draft!.exercises, isEmpty);
      await _preview(tester, 'Chống đẩy 30 lần');
      expect(find.text('Ngày tập • 02/12/2026'), findsOneWidget);
      expect(find.text('1 hiệp × 30 lần'), findsOneWidget);
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'V28 requires verified yesterday and sums a simultaneous pair only once',
    (tester) async {
      final rig = harness.Rig(), workspace = rig.workspace;
      addTearDown(workspace.dispose);
      await _fresh(rig);
      const phrase =
          'Hôm qua tập dumbbell bench press hai hiệp, mỗi hiệp mười lần, mỗi bên mười hai phẩy năm ký.';
      await tester.pumpWidget(_screen(rig, catalog: catalogFixture()));
      await _preview(tester, phrase);
      expect(find.textContaining('chọn đúng ngày tập hôm qua'), findsOneWidget);
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      expect(workspace.setDate(WorkoutDate.parse('2026-12-02')), isTrue);
      await tester.pumpAndSettle();
      await _preview(tester, 'Hôm qua tập hôm nay hít đất 12 lần');
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsNothing);
      await _preview(tester, phrase);
      expect(find.text('Ngày tập • 02/12/2026'), findsOneWidget);
      expect(find.byKey(WorkoutSentencePanel.applyKey), findsOneWidget);
      expect(find.textContaining('25'), findsWidgets);
      expect(workspace.state.editor.draft!.exercises, isEmpty);
      expect(rig.gateway.writes, 0);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('A stale apply cannot edit a new account or changed draft', (
    tester,
  ) async {
    final rig = harness.Rig(), workspace = rig.workspace;
    addTearDown(workspace.dispose);
    await _fresh(rig);
    await tester.pumpWidget(_screen(rig));
    await _preview(tester, _example);
    final old = tester
        .widget<NouraPrimaryButton>(find.byKey(WorkoutSentencePanel.applyKey))
        .onPressed!;
    expect(workspace.setTitle('Đã sửa'), isTrue);
    old();
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    await tester.pumpAndSettle();
    await _preview(tester, _example);
    final other = tester
        .widget<NouraPrimaryButton>(find.byKey(WorkoutSentencePanel.applyKey))
        .onPressed!;
    await _fresh(rig, first: false);
    other();
    await tester.pumpAndSettle();
    expect(find.text(_example), findsNothing);
    expect(workspace.state.editor.draft!.exercises, isEmpty);
    expect(rig.gateway.writes, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
