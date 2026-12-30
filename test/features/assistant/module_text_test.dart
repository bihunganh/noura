import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/module_text.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/assistant/presentation/module_text_panel.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';

void main() {
  const external = WorkoutLoadMode.externalTotal,
      reps = WorkoutLoadMode.repsOnly;
  test('kg, repetitions and explicit mode', () {
    final v = parseSetSentence(
      'Thêm một hiệp chính 60,5 kg × 8 lần.',
      external,
    );
    expect(v.reps, 8);
    expect(v.load!.decimal, '60.50');
    expect(parseSetSentence('Ghi working set 12 reps', reps).load, isNull);
  });
  for (final text in [
    'Thêm hiệp chính 60 kg 8 lần?',
    'Thêm hiệp chính 8 lần',
    'Thêm 2 hiệp chính 60 kg 8 lần',
    'Thêm hiệp chính 60 kg 8 lần của B',
    'Thêm hiệp khởi động 60 kg 8 lần',
  ]) {
    test(
      'reject $text',
      () =>
          expect(() => parseSetSentence(text, external), throwsFormatException),
    );
  }
  test(
    'do not drop load on reps-only',
    () => expect(
      () => parseSetSentence('Thêm hiệp chính 60 kg 8 lần', reps),
      throwsFormatException,
    ),
  );
  for (final text in [
    'Ghi 70 kg ngày 12/12/2026?',
    'Ghi 70 kg',
    'Ghi 70 kg ngày 29/2/2026',
    'Ghi 70 lb ngày 12/12/2026',
    'Ghi 70 kg ngày 1/1/2026 và 72 kg',
  ]) {
    test(
      'reject $text',
      () => expect(() => parseWeightSentence(text), throwsFormatException),
    );
  }
  testWidgets('explicit date stages only one local weight', (t) async {
    final drafts = <WeightInput>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ModuleTextPanel.weight(
                onDraft: (v) {
                  drafts.add(v);
                  return true;
                },
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.byType(ExpansionTile));
    await t.pumpAndSettle();
    await t.enterText(
      find.byType(TextField),
      'Ghi cân nặng 70,5 kg ngày 1/2/2026',
    );
    expect(drafts, isEmpty);
    await t.tap(find.text('Tạo bản nháp'));
    await t.pumpAndSettle();
    expect(drafts.single.day.value, '2026-02-01');
    expect(drafts.single.weight.decimal, '70.50');
    await t.tap(find.text('Tạo bản nháp'));
    await t.pumpAndSettle();
    expect(drafts, hasLength(1));
  });
  testWidgets('explicit exercise choice, no implicit first match', (t) async {
    final entries = [
      for (final side in [WorkoutSide.left, WorkoutSide.right])
        WorkoutExerciseDraft(
          entryId: side.name,
          exerciseId: 'a',
          displayName: 'Tập',
          basisId: 'b',
          side: side,
          mode: reps,
          sets: [],
        ),
    ];
    WorkoutExerciseDraft? target;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ModuleTextPanel.set(
                entries: entries,
                onDraft: (e, v) {
                  target = e;
                  return true;
                },
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.byType(ExpansionTile));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(find.byType(TextField)).enabled, false);
    await t.tap(find.text('Bên phải'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Thêm hiệp chính 12 lần');
    await t.ensureVisible(find.text('Tạo bản nháp'));
    await t.tap(find.text('Tạo bản nháp'));
    await t.pumpAndSettle();
    expect(target, same(entries.last));
  });
}
