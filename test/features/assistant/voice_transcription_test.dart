import 'dart:async';
import 'dart:convert';
import 'dart:typed_data' show Endian;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/assistant/data/voice_transcription.dart';
import 'package:noura/features/assistant/presentation/natural_input.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../workout/supabase_workout_session_source_test.dart' show jwt;

const meal = 'Trưa nay ăn một bát cơm và hai quả trứng.';
const workoutText = 'Squat sáu mươi hai phẩy năm ký tám lần.';
const model = 'whisper-large-v3';
const transcript = {'version': 1, 'transcript': meal, 'model': model};

Uint8List _pcm({int size = 8044, bool silent = false}) {
  final view = ByteData(size);
  for (final (i, n) in [
    0x46464952,
    size - 8,
    0x45564157,
    0x20746d66,
    16,
    0x10001,
    16000,
    32000,
    0x100002,
    0x61746164,
    size - 44,
  ].indexed) {
    view.setUint32(i * 4, n, Endian.little);
  }
  if (!silent) view.setInt16(44, -512, Endian.little);
  return view.buffer.asUint8List();
}

void main() {
  test(
    'Trim only quiet edges and preserve internal pauses and quiet sounds',
    () {
      final input = _pcm(size: 96044, silent: true);
      final pcm = ByteData.sublistView(input);
      pcm.setInt16(32044, -9, Endian.little);
      pcm.setInt16(48044, 500, Endian.little);
      pcm.setInt16(64042, -12, Endian.little);
      final compact = prepareDraftWave(input.asUnmodifiableView());
      validateDraftWave(compact);
      expect(compact.length, 51244);
      expect(compact.sublist(44), input.sublist(22444, 73644));
      compact.fillRange(0, compact.length, 0);
      expect(pcm.getInt16(48044, Endian.little), 500);
    },
  );

  test(
    'Silent and malformed WAV rejected, short and continuous clips preserved',
    () {
      expect(
        () => prepareDraftWave(_pcm(silent: true)),
        throwsA(VoiceIssue.unclear),
      );
      expect(
        () => prepareDraftWave(_pcm()..[4] = 0),
        throwsA(VoiceIssue.unclear),
      );
      for (final input in [_pcm(), _pcm(size: 640044)..[640043] = 1]) {
        final copy = prepareDraftWave(input);
        expect(copy, equals(input));
        expect(identical(copy, input), isFalse);
      }
    },
  );

  test(
    'Voice accepts only short mono PCM WAV without extra metadata or silence',
    () {
      validateDraftWave(_pcm());
      validateDraftWave(_pcm(size: 640044));
      for (final wave in [
        _pcm(size: 8042),
        _pcm(size: 8045),
        _pcm(size: 640046),
        _pcm(silent: true),
        _pcm()..[24] = 0,
        _pcm()..[22] = 2,
        _pcm()..[40] = 0,
        _pcm()..[0] = 0,
      ]) {
        expect(() => validateDraftWave(wave), throwsA(VoiceIssue.unclear));
      }
    },
  );

  test(
    'Only an editable transcript with an exact known response schema is accepted',
    () {
      expect(readVoiceTranscript(transcript), (transcript: meal, model: model));
      expect(
        readVoiceTranscript({
          ...transcript,
          'model': 'whisper-large-v3-turbo',
        }).transcript,
        meal,
      );
      for (final value in [
        null,
        [transcript],
        {...transcript, 'model': 'other'},
        {...transcript, 'action': 'save'},
        {...transcript, 'version': 2},
        {...transcript, 'transcript': 'x' * 501},
        {...transcript, 'transcript': ' '},
        {...transcript, 'transcript': 'line\nbreak'},
      ]) {
        expect(() => readVoiceTranscript(value), throwsA(isA<VoiceIssue>()));
      }
    },
  );

  test(
    'Authenticated SDK mock • WAV only, one dispatch, no retry and no late-session delivery',
    () async {
      // In-memory http.MockClient, no socket or external provider.
      final requests = <http.Request>[];
      var current = true, revoke = false;
      int status = 200;
      final client = SupabaseClient(
        'https://voice.invalid',
        'sb_publishable_synthetic',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          requests.add(request);
          if (revoke) current = false;
          if (status == 0) throw http.ClientException('offline');
          return http.Response.bytes(
            utf8.encode(
              jsonEncode(status == 200 ? transcript : {'error': 'private'}),
            ),
            status,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      final abort = Completer<void>();
      final bytes = _pcm();
      await expectLater(
        edgeTranscription(client, () => true)(
          bytes,
          workout: false,
          abort: abort.future,
        ),
        throwsA(VoiceIssue.session),
      );
      expect(requests, isEmpty);
      const owner = '00000000-0000-0000-0000-000000000001';
      final token = jwt(
        owner,
        'session',
        DateTime.now().toUtc().add(const Duration(hours: 1)),
      );
      await client.auth.setInitialSession(
        jsonEncode({
          'access_token': token,
          'refresh_token': 'synthetic',
          'token_type': 'bearer',
          'user': {'id': owner},
        }),
      );
      final invoke = edgeTranscription(client, () => current);
      for (final workout in [false, true]) {
        final result = await invoke(
          bytes,
          workout: workout,
          abort: abort.future,
        );
        expect(result.transcript, meal);
        final req = requests.last;
        expect(
          req.url.toString(),
          'https://voice.invalid/functions/v1/noura-assistant',
        );
        expect(req.method, 'POST');
        expect(req.headers['Authorization'], 'Bearer $token');
        expect(
          req.headers['x-noura-voice'],
          workout ? 'workout-v1' : 'food-v1',
        );
        expect(req.headers['Content-Type'], 'audio/wav');
        expect(req.bodyBytes, bytes);
      }
      await expectLater(
        invoke(_pcm(silent: true), workout: false, abort: abort.future),
        throwsA(VoiceIssue.unclear),
      );
      expect(requests, hasLength(2));
      const errors = {
        0: VoiceIssue.offline,
        401: VoiceIssue.session,
        403: VoiceIssue.denied,
        422: VoiceIssue.unclear,
        429: VoiceIssue.quota,
        503: VoiceIssue.unavailable,
        408: VoiceIssue.timeout,
        504: VoiceIssue.timeout,
      };
      for (final pair in errors.entries) {
        status = pair.key;
        await expectLater(
          invoke(bytes, workout: false, abort: abort.future),
          throwsA(pair.value),
        );
      }
      status = 200;
      revoke = true;
      await expectLater(
        invoke(bytes, workout: true, abort: abort.future),
        throwsA(VoiceIssue.session),
      );
      await expectLater(
        invoke(bytes, workout: true, abort: abort.future),
        throwsA(VoiceIssue.session),
      );
      expect(requests, hasLength(3 + errors.length));
    },
  );

  const speech = bool.fromEnvironment('NOURA_M6_GROQ_VOICE');
  const channel = MethodChannel('noura/m5/speech');
  for (final action in [
    'food',
    'workout',
    'typed',
    'wav timeout',
    'cancel before send',
    'cancel request',
    'timeout',
    'denied',
    'quota',
    'stale',
    'pause',
    'no signal',
  ]) {
    testWidgets('One-tap voice with immutable channel reply • $action', (
      tester,
    ) async {
      final controller = TextEditingController();
      final actions = <String>[];
      final calls = <String>[];
      final wave = Completer<Uint8List>();
      final response = Completer<VoiceTranscript>();
      final retry = Completer<VoiceTranscript>();
      final messenger = tester.binding.defaultBinaryMessenger;
      final owner = ValueNotifier<Object>(Object());
      final workout = action == 'workout';
      final text = workout ? workoutText : meal;
      bool aborted = false;
      Uint8List? sent;
      var uploads = 0;
      // Profile engines may expose read-only channel memory. A mutable
      // setMockMethodCallHandler response masks cleanup failures on device.
      const codec = StandardMethodCodec();
      messenger.setMockMessageHandler(channel.name, (message) async {
        final call = codec.decodeMethodCall(message);
        calls.add(call.method);
        if (call.method == 'captureDraftWav') {
          if (action == 'no signal') {
            return codec.encodeErrorEnvelope(code: 'mic_silent');
          }
          return codec
              .encodeSuccessEnvelope(await wave.future)
              .asUnmodifiableView();
        }
        return codec.encodeSuccessEnvelope(null);
      });
      addTearDown(() {
        messenger.setMockMessageHandler(channel.name, null);
        controller.dispose();
        owner.dispose();
      });
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            draftSpeechSessionProvider.overrideWith((ref) {
              void update() => ref.invalidateSelf();
              owner.addListener(update);
              ref.onDispose(() => owner.removeListener(update));
              return owner.value;
            }),
            draftTranscriptionProvider.overrideWithValue((
              bytes, {
              required workout,
              required abort,
            }) async {
              uploads++;
              sent = bytes;
              expect(workout, action == 'workout');
              unawaited(
                abort.then((_) {
                  aborted = true;
                }),
              );
              return uploads == 1 ? response.future : retry.future;
            }),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: NaturalInput(
                  controller: controller,
                  workout: workout,
                  enabled: true,
                  onChanged: () {},
                  onInterpret: actions.add,
                ),
              ),
            ),
          ),
        ),
      );
      final mic = find.text('Ghi bằng giọng nói');
      if (!speech) {
        expect(mic, findsNothing);
        return;
      }
      expect(calls, isEmpty);
      expect(find.textContaining('đồng ý gửi âm thanh'), findsOneWidget);
      expect(uploads, 0);
      await tester.tap(mic);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.textContaining('Vosk'), findsNothing);
      expect(calls, ['captureDraftWav']);
      if (action == 'no signal') {
        expect(find.textContaining('im lặng'), findsOneWidget);
        expect(uploads, 0);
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
      if (action == 'wav timeout') {
        await tester.pump(const Duration(seconds: 37));
        expect(find.textContaining('Micro chưa trả'), findsOneWidget);
        expect(uploads, 0);
        wave.complete(_pcm());
        await tester.pump();
        expect(uploads, 0);
        expect(controller.text, isEmpty);
        return;
      }
      if (action == 'cancel before send') {
        await tester.tap(find.text('Hủy ghi âm'));
      } else {
        await tester.tap(find.text('Xong'));
      }
      wave.complete(_pcm());
      await tester.pump();
      if (action == 'cancel before send') {
        expect(calls, ['captureDraftWav', 'cancel']);
        expect(uploads, 0);
        return;
      }
      expect(calls, ['captureDraftWav', 'finishDraft']);
      expect(uploads, 1);
      expect(sent, equals(_pcm()));
      expect(find.text('Đang nhận dạng…'), findsOneWidget);
      if (action == 'cancel request') {
        await tester.tap(find.text('Hủy nhận dạng'));
        await tester.pump();
        expect(mic, findsOneWidget);
        expect(find.text('Đang nhận dạng…'), findsNothing);
        expect(tester.takeException(), isNull);
      }
      if (action == 'typed') {
        await tester.enterText(find.byType(TextField), 'tự nhập');
      }
      if (action == 'stale') owner.value = Object();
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
      if (action == 'timeout') {
        await tester.pump(const Duration(seconds: 7));
        expect(find.textContaining('Vẫn đang chờ dịch vụ'), findsOneWidget);
        expect(uploads, 1);
        await tester.pump(const Duration(seconds: 12));
      }
      await tester.pump();
      if (const {
        'cancel request',
        'typed',
        'stale',
        'timeout',
        'pause',
      }.contains(action)) {
        expect(aborted, isTrue);
        expect(sent!.every((v) => v == 0), isTrue);
      }
      if (action == 'cancel request') {
        // Immediately start again while the first server response is in flight.
        final previousBytes = sent!;
        await tester.tap(mic);
        await tester.pump();
        expect(uploads, 2);
        expect(sent, isNot(same(previousBytes)));
        response.complete((transcript: 'câu cũ', model: model));
        await tester.pump();
        expect(controller.text, isEmpty);
        expect(sent, equals(_pcm()));
        retry.complete((transcript: meal, model: model));
        await tester.pumpAndSettle();
        expect(controller.text, meal);
        expect(sent!.every((v) => v == 0), isTrue);
        expect(actions, isEmpty);
        expect(tester.takeException(), isNull);
        return;
      }
      if (action == 'denied' || action == 'quota') {
        response.completeError(
          action == 'denied' ? VoiceIssue.denied : VoiceIssue.quota,
        );
      } else {
        response.complete((transcript: text, model: model));
      }
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      expect(uploads, 1);
      expect(sent!.every((v) => v == 0), isTrue);
      if (action == 'food' || action == 'workout') {
        expect(controller.text, text);
        await tester.enterText(find.byType(TextField), '$text nhé');
        await tester.pump();
        expect(find.text('Câu nhận dạng ban đầu'), findsOneWidget);
        await tester.tap(find.text('Xem bản nháp'));
        await tester.pump();
        expect(actions, ['$text nhé']);
      } else {
        expect(controller.text, action == 'typed' ? 'tự nhập' : '');
        if (action == 'timeout') {
          expect(find.text(VoiceIssue.timeout.hint), findsOneWidget);
        }
        if (action == 'quota') {
          expect(find.text(VoiceIssue.quota.hint), findsOneWidget);
        }
        if (action == 'denied') {
          expect(find.text(VoiceIssue.denied.hint), findsOneWidget);
          expect(find.textContaining('trên máy'), findsNothing);
          expect(mic, findsOneWidget);
          expect(uploads, 1);
        }
      }
    });
  }
}
