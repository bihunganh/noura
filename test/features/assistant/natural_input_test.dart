import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/draft_intent.dart';
import 'package:noura/features/assistant/data/voice_transcription.dart';
import 'package:noura/features/assistant/presentation/natural_input.dart';
import '../../helpers/m6_capture.dart';

void main() {
  const voice = bool.fromEnvironment('NOURA_M6_GROQ_VOICE');
  const channel = MethodChannel('noura/m5/speech');
  for (final entry in {
    'Tối qua mình ăn cơm với trứng': DraftIntent.food,
    'Bữa phụ mình ăn chuối chín': DraftIntent.food,
    'đẩy ngực với thanh đòn 55 kg': DraftIntent.workout,
    'Tôi tập chống đẩy 4 hiệp': DraftIntent.workout,
    'lập kế hoạch tập luyện tuần tới': DraftIntent.other,
    'hôm nay': DraftIntent.uncertain,
  }.entries) {
    test(
      'intent ${entry.key}',
      () => expect(DraftIntentModel.instance.predict(entry.key), entry.value),
    );
  }
  for (final text in [
    'Mình chưa ăn cơm',
    'Ngày mai sẽ tập',
    'Đừng ghi 100 g chuối',
    'Nên tập bao nhiêu hiệp?',
    'Xóa giúp mình',
    'Mình không tập ngực',
  ]) {
    test('No draft on $text', () {
      for (final workout in [false, true]) {
        expect(draftClarification(text, workout: workout), isNotNull);
      }
    });
  }
  for (final workout in [true, false]) {
    for (final action in [
      'closed',
      'listen',
      'no service',
      'pause',
      'stale',
      'cancel',
      'typed',
      'dispose',
      'permission',
      'no result',
      'finish',
    ]) {
      testWidgets('Natural entry · workout $workout · $action', (tester) async {
        final session = ValueNotifier<Object?>(
          action == 'closed' ? null : Object(),
        );
        final text = workout
            ? 'Mình chống đẩy ba hiệp mỗi hiệp mười lần'
            : 'Trưa nay ăn một trăm gam cơm trắng';
        final editor = TextEditingController();
        final previews = <String>[];
        final calls = <String>[];
        final response = Completer<Object?>();
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'captureDraftWav') {
            if (action == 'permission') {
              throw PlatformException(code: 'permission');
            }
            return response.future;
          }
          return null;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(channel, null);
          editor.dispose();
          session.dispose();
        });
        await loadM6Fonts();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 720);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              if (action != 'no service')
                draftTranscriptionProvider.overrideWithValue(
                  (bytes, {required workout, required abort}) async =>
                      (transcript: text, model: 'whisper-large-v3'),
                ),
              draftSpeechSessionProvider.overrideWith((ref) {
                void refresh() => ref.invalidateSelf();
                session.addListener(refresh);
                ref.onDispose(() => session.removeListener(refresh));
                return session.value;
              }),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: NaturalInput(
                    controller: editor,
                    workout: workout,
                    enabled: true,
                    onChanged: () {},
                    onInterpret: previews.add,
                  ),
                ),
              ),
            ),
          ),
        );
        final mic = find.text('Ghi bằng giọng nói');
        final parse = find.text('Xem bản nháp');
        expect(calls, isEmpty);
        if (action == 'listen') {
          final handle = tester.ensureSemantics();
          try {
            await tester.pump();
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
          } finally {
            handle.dispose();
          }
        }
        if (!voice || action == 'closed' || action == 'no service') {
          expect(mic, findsNothing);
          await tester.enterText(find.byType(TextField), text);
          await tester.pump();
          await tester.tap(parse);
          await tester.pump();
          expect(previews, [text]);
          expect(calls, isEmpty);
          return;
        }
        await tester.tap(mic);
        await tester.pump();
        expect(calls, ['captureDraftWav']);
        if (action == 'permission') {
          expect(find.textContaining('Chưa có quyền mic'), findsOneWidget);
          expect(editor.text, isEmpty);
          return;
        }
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('draftReady'),
          ),
          (_) {},
        );
        await tester.pump();
        expect(find.textContaining('Đang nghe'), findsOneWidget);
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('draftLevel', .42),
          ),
          (_) {},
        );
        await tester.pump();
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('voice-real-level')),
              )
              .value,
          .42,
        );
        if (action == 'finish') await tester.tap(find.text('Xong'));
        if (action == 'cancel') await tester.tap(find.text('Hủy ghi âm'));
        if (action == 'stale') session.value = Object();
        if (action == 'typed') {
          await tester.enterText(find.byType(TextField), 'vừa gõ');
        }
        if (action == 'pause') {
          for (final phase in [
            AppLifecycleState.inactive,
            AppLifecycleState.hidden,
            AppLifecycleState.paused,
            AppLifecycleState.hidden,
            AppLifecycleState.inactive,
            AppLifecycleState.resumed,
          ]) {
            tester.binding.handleAppLifecycleStateChanged(phase);
          }
        }
        if (action == 'dispose') await tester.pumpWidget(const SizedBox());
        await tester.pump();
        response.complete(action == 'no result' ? null : Uint8List(8044));
        await tester.pumpAndSettle();
        expect(previews, isEmpty);
        if (action == 'listen' || action == 'finish') {
          expect(editor.text, text);
          expect(calls, [
            'captureDraftWav',
            if (action == 'finish') 'finishDraft',
          ]);
          await tester.enterText(find.byType(TextField), '$text nhé');
          await tester.pump();
          await tester.tap(parse);
          await tester.pumpAndSettle();
          expect(previews, ['$text nhé']);
        } else {
          expect(editor.text, action == 'typed' ? 'vừa gõ' : '');
          if (action != 'no result') {
            expect(calls, ['captureDraftWav', 'cancel']);
          }
        }
        expect(tester.takeException(), isNull);
      });
    }
  }
}
