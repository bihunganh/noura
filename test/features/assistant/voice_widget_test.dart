import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/presentation/voice_food_input.dart';

void main() {
  const channel = MethodChannel('noura/m5/speech');
  const spoken =
      'thêm một trăm năm mươi gam cơm gạo trắng nấu chín vào bữa hai hôm nay';
  const other = 'thêm một trăm gam cơm gạo trắng nấu chín vào bữa hai hôm nay';
  Future<void> receive(WidgetTester t, Object value) async {
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'listen' ? value : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: VoiceFoodInput.checkOnly()),
        ),
      ),
    );
    await t.tap(find.text('Nói một món ăn'));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, String label) async {
    final f = find.text(label);
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'Never replace a quantity automatically, allow explicit alternate then digits',
    (t) async {
      await receive(t, [other, spoken, spoken]);
      String editor() =>
          t.widget<TextField>(find.byType(TextField)).controller!.text;
      expect(editor(), other);
      expect(find.text(spoken), findsOneWidget);
      expect(find.textContaining('Chưa ghi nhật ký'), findsNothing);
      await press(t, spoken);
      expect(editor(), spoken);
      await press(t, 'Dùng chữ số');
      expect(editor(), 'thêm 150 gam cơm gạo trắng nấu chín vào bữa 2 hôm nay');
      expect(find.text(spoken), findsOneWidget);
      expect(find.textContaining('Chưa ghi nhật ký'), findsNothing);
      await press(t, 'Phân tích câu đã sửa');
      expect(find.textContaining('150,0000 g'), findsOneWidget);
      expect(find.textContaining('Bữa trưa'), findsOneWidget);
      expect(find.text(other), findsNothing);
      expect(find.text('Xác nhận ghi nhật ký'), findsNothing);
    },
  );
  for (final entry in const {
    'mic_no_frames': 'chưa gửi âm thanh',
    'mic_silent': 'im lặng',
    'timeout': 'hết thời gian',
    'no_result': 'Đang nghe',
  }.entries) {
    testWidgets('Draft failure ${entry.key} never proposes a transcript', (
      tester,
    ) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'listenDraft');
        throw PlatformException(code: entry.key);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final outcome = await FoodSpeechCapture.listen(
        () => true,
        freeSpeech: true,
      );
      expect(outcome.choices, isEmpty);
      expect(outcome.hint, contains(entry.value));
    });
  }
  for (final mode in ['edit', 'clear', 'background']) {
    testWidgets('Remove alternatives on $mode', (t) async {
      await receive(t, [spoken, other]);
      if (mode == 'edit') {
        await t.enterText(find.byType(TextField), 'thêm [unk] cơm');
      } else if (mode == 'clear') {
        await press(t, 'Xóa lời nói');
      } else {
        for (final state in [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          t.binding.handleAppLifecycleStateChanged(state);
          await t.pump();
        }
      }
      await t.pumpAndSettle();
      expect(find.text(other), findsNothing);
      expect(find.text(spoken), findsNothing);
      expect(find.text('Dùng chữ số'), findsNothing);
    });
  }
  for (final bad in <List<Object>>[
    [spoken, 42],
    [spoken, ''],
    [spoken, other, spoken, other],
  ]) {
    testWidgets(
      'Invalid result fails closed ${bad.length} ${bad.last.runtimeType}',
      (t) async {
        await receive(t, bad);
        expect(
          t.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty,
        );
        expect(find.textContaining('Không nhận được lời nói'), findsOneWidget);
      },
    );
  }
  for (final mode in [
    'success',
    'cancel',
    'permission',
    'language',
    'no_result',
  ]) {
    testWidgets('Speech adapter mock $mode', (tester) async {
      final messenger = tester.binding.defaultBinaryMessenger;
      final response = Completer<String>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cancel') return null;
        if (mode == 'success' || mode == 'cancel') return response.future;
        throw PlatformException(code: mode);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: VoiceFoodInput.checkOnly()),
          ),
        ),
      );
      await tester.tap(find.text('Nói một món ăn'));
      await tester.pump();
      if (mode == 'cancel') {
        await tester.tap(find.text('Dừng và hủy'));
        await tester.pump();
      }
      const words = 'Thêm 150 gram cơm vào bữa 2 hôm nay';
      response.complete(words);
      await tester.pumpAndSettle();
      if (mode == 'success') {
        expect(find.text(words), findsOneWidget);
        await tester.enterText(
          find.byType(TextField),
          words.replaceAll('150', '125'),
        );
        await tester.tap(find.text('Phân tích câu đã sửa'));
        await tester.pump();
        expect(find.textContaining('125,0000 g'), findsOneWidget);
        await tester.tap(find.text('Xóa lời nói'));
        await tester.pump();
        expect(find.textContaining('125,0000 g'), findsNothing);
      } else {
        expect(find.text(words), findsNothing);
      }
      expect(find.text('Xác nhận ghi nhật ký'), findsNothing);
    });
  }
}
