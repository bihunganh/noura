import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/presentation/module_text_panel.dart';
import 'package:noura/features/assistant/presentation/natural_input.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/assistant/presentation/voice_food_input.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/measurement_sentence_panel.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_personal_form.dart';
import 'package:noura/features/workout/presentation/widgets/workout_set_assistant.dart';

import 'review_assistant_test.dart' show setupCase;

void main() {
  for (final kind in [
    'meal',
    'workout',
    'review',
    'voice',
    'weight',
    'measurement',
    'set',
    'exercise',
  ]) {
    testWidgets('Vietnamese IME preserves composition in $kind', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final child = switch (kind) {
        'review' => ReviewAssistantPanel(scope: (await setupCase(0)).scope),
        'voice' => const VoiceFoodInput.checkOnly(),
        'weight' => ModuleTextPanel.weight(onDraft: (_) => false),
        'measurement' => MeasurementSentencePanel(
          today: ProgressDate.parse('2026-12-25'),
          fill: (_) => null,
        ),
        'exercise' => WorkoutPersonalForm(
          enabled: true,
          create: (_) => fail('Unexpected create'),
          onCreated: (_) {},
          onCancel: () {},
        ),
        'set' => WorkoutSetAssistant(
          mode: WorkoutLoadMode.externalTotal,
          onDraft: (_) => false,
        ),
        _ => NaturalInput(
          controller: controller,
          workout: kind == 'workout',
          enabled: true,
          onChanged: () {},
          onInterpret: (_) => fail('Typing must not submit a draft'),
        ),
      };
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(body: SingleChildScrollView(child: child)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final toggle = switch (kind) {
        'review' => 'Hỏi về giai đoạn này',
        'weight' => 'Trợ lý · Ghi cân nặng',
        'measurement' => 'Gõ nhanh số đo',
        'set' => 'Trợ lý ghi hiệp',
        _ => null,
      };
      if (toggle != null) {
        await tester.tap(find.text(toggle));
        await tester.pumpAndSettle();
      }
      final field = find.byType(EditableText);
      await tester.showKeyboard(field);
      final config = tester.testTextInput.setClientArgs!;
      expect(
        config['enableSuggestions'],
        isTrue,
        reason: 'Android disables composition on some keyboards when false',
      );
      expect(config['hintLocales'], contains('vi-VN'));
      expect(config['autocorrect'], isFalse);
      expect(config['enableIMEPersonalizedLearning'], isFalse);
      expect(config['obscureText'], isFalse);
      // The IME, not Flutter, converts Telex. Replay its intermediate edits.
      for (final (text, start) in [
        ('u', 0),
        ('ư', 0),
        ('ưc', 0),
        ('ức', 0),
        ('ức ', -1),
        ('ức g', 3),
        ('ức ga', 3),
        ('ức gà', 3),
        ('ức gà', -1),
        ('Đẩy ngực • Bench Press 60 kg', -1),
      ]) {
        final value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
          composing: start < 0
              ? TextRange.empty
              : TextRange(start: start, end: text.length),
        );
        tester.testTextInput.updateEditingValue(value);
        await tester.pump();
        expect(tester.widget<EditableText>(field).controller.value, value);
        expect(tester.testTextInput.hasAnyClients, isTrue);
      }
    });
  }
}
