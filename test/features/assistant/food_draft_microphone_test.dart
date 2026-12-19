import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/presentation/food_action_panel.dart';
import 'package:noura/features/assistant/presentation/food_draft_microphone.dart';

void main() {
  const speech = bool.fromEnvironment('NOURA_M5_VOSK_FOOD');
  const channel = MethodChannel('noura/m5/speech');
  for (final mode in ['closed', 'cancel', 'late', 'edit', 'accept']) {
    testWidgets('Food draft microphone · $mode', (tester) async {
      final result = Completer<String>();
      final transcript = <String>[];
      final calls = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'listen' ? result.future : null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final pilot = ValueNotifier<bool>(mode != 'closed');
      final enabled = ValueNotifier<bool>(true);
      addTearDown(pilot.dispose);
      addTearDown(enabled.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            foodProofFactoryProvider.overrideWith((ref) {
              void refresh() => ref.invalidateSelf();
              pilot.addListener(refresh);
              ref.onDispose(() => pilot.removeListener(refresh));
              if (!pilot.value) return null;
              return (_) => throw StateError('Never open an ACT or a review');
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder(
                valueListenable: enabled,
                builder: (context, value, _) => FoodDraftMicrophone(
                  enabled: value,
                  onTranscript: transcript.add,
                ),
              ),
            ),
          ),
        ),
      );
      final mic = find.text('Nói một món ăn');
      if (!speech || !pilot.value) {
        expect(mic, findsNothing);
        expect(calls, isEmpty);
        return;
      }
      expect(calls, isEmpty);
      await tester.tap(mic);
      await tester.pump();
      expect(calls, ['listen']);
      if (mode == 'late') pilot.value = false;
      if (mode == 'cancel') await tester.tap(find.text('Dừng và hủy'));
      if (mode == 'edit') enabled.value = false;
      await tester.pump();
      result.complete('100 g chuối chín');
      await tester.pumpAndSettle();
      if (mode == 'accept') {
        expect(transcript, ['100 g chuối chín']);
        expect(calls, ['listen']);
      } else {
        expect(transcript, isEmpty);
        expect(calls, ['listen', 'cancel']);
      }
      expect(tester.takeException(), isNull);
    });
  }
}
