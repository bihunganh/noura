import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/presentation/voice_food_input.dart';

void main() {
  for (final code in ['unsupported', 'language']) {
    testWidgets('Manual V-19 after $code without a second mic request', (
      tester,
    ) async {
      const channel = MethodChannel('noura/m5/speech');
      final messenger = tester.binding.defaultBinaryMessenger;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        throw PlatformException(code: code);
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
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Chưa xác minh được tiếng Việt'),
        findsOneWidget,
      );
      expect(find.text('Nói một món ăn'), findsOneWidget);
      await tester.enterText(
        find.byType(TextField),
        'Thêm 150 gram cơm gạo trắng nấu chín vào bữa 2 hôm nay',
      );
      await tester.tap(find.text('Phân tích câu đã sửa'));
      await tester.pumpAndSettle();
      expect(find.textContaining('150,0000 g'), findsOneWidget);
      expect(find.textContaining('Bữa trưa'), findsOneWidget);
      expect(find.textContaining('Chưa ghi nhật ký'), findsOneWidget);
      expect(find.text('Xác nhận ghi nhật ký'), findsNothing);
      expect(calls, ['listen']);
    });
  }
}
