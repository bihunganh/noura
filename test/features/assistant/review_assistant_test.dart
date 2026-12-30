import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/review_assistant.dart';
import 'package:noura/features/assistant/domain/assistant_scope.dart';
import 'package:noura/features/assistant/domain/assistant_intent.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'package:noura/features/progress_review/application/review_controller.dart';
import 'package:noura/features/progress_review/application/review_session_phase_bridge.dart';
import '../progress_review/review_test_support.dart';

Future<ReviewAssistant> setupCase(int index) async {
  final s = mock(index),
      c = ReviewController(s),
      b = ReviewSessionPhaseBridge(c);
  addTearDown(() {
    b.dispose();
    c.dispose();
  });
  b.bindSession(
    ReviewHostSession(ownerId: s.selection.owner, isCurrent: () => true),
  );
  await b.select(s.selection);
  return ReviewAssistant(AssistantScope(c, b.capture(c.currentRequest!)));
}

void main() {
  testWidgets('Suggestions follow each writer and clear on capability change', (
    tester,
  ) async {
    final a = await setupCase(0);
    Future<void> show({bool weight = false, bool workout = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReviewAssistantPanel(
                scope: a.scope,
                openModule: (_) async => false,
                suggestWeight: weight,
                suggestWorkout: workout,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hỏi về giai đoạn này'));
      await tester.pumpAndSettle();
    }

    await show();
    expect(find.textContaining('Thêm hiệp chính'), findsNothing);
    expect(find.textContaining('Ghi cân nặng'), findsNothing);
    expect(find.text('Chỉ xem dữ liệu trong khoảng này.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Nội dung riêng');
    await show(weight: true);
    expect(find.text('Nội dung riêng'), findsNothing);
    expect(find.textContaining('Ghi cân nặng'), findsOneWidget);
    expect(find.textContaining('Thêm hiệp chính'), findsNothing);
    await show(workout: true);
    expect(find.textContaining('Thêm hiệp chính'), findsOneWidget);
    expect(find.textContaining('Ghi cân nặng'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  for (var i = 0; i < 6; i++) {
    test('M4 synthetic R0${i + 1} preserves facts and sources', () async {
      final assistant = await setupCase(i);
      final facts = assistant.facts(AssistantIntent.analyze);
      expect(facts, hasLength(3));
      for (final f in facts) {
        expect(f.domain.revision, isNotNull);
        expect(f.domain.loadedAt, isNotNull);
      }
      final text = assistant.answer('Nhận xét tiến trình');
      if (i == 1 || i == 5) {
        expect(text, contains('0/3'));
        expect(text, isNot(contains('Trung bình 0')));
      } else {
        expect(text, contains('2/3'));
        expect(text, contains('3000.00 kcal'));
        expect(text, contains('1500.00 kcal'));
      }
      if (i == 2 || i == 5) {
        expect(text, contains('Chưa ghi nhận buổi'));
      } else {
        expect(text, contains('100.00 kg·rep'));
        expect(text, contains('10.00 kg × 10'));
      }
      if (i == 3 || i == 5) {
        expect(text, contains('Chưa đủ dữ liệu so sánh cân nặng'));
      } else {
        expect(text, contains('-0.50 kg'));
      }
      expect(text, isNot(contains('phase-A')));
    });
  }
  test(
    'local scope blocks other owners, outside dates, invented diagnoses and superseded reads',
    () async {
      final a = await setupCase(0);
      expect(a.classify('Tổng protein của tôi'), AssistantIntent.nutrition);
      expect(a.classify('Các mốc ảnh'), AssistantIntent.photos);
      expect(
        a.classify('Cho xem nhật ký tài khoản khác'),
        AssistantIntent.refuse,
      );
      expect(a.classify('Tôi tăng cơ chưa?'), AssistantIntent.refuse);
      expect(a.classify('Hôm nay có bao nhiêu kcal'), AssistantIntent.clarify);
      expect(a.classify('PR trong 7 ngày qua'), AssistantIntent.clarify);
      final f = a.facts(AssistantIntent.nutrition).single;
      a.scope.controller.clear();
      expect(f.render, throwsStateError);
      expect(() => a.answer('Kcal'), throwsStateError);
    },
  );
  test('measurement endpoints do not weaken causal or owner refusal', () async {
    final a = await setupCase(0);
    for (final question in [
      'Số đo đầu và cuối',
      'so do dau va cuoi',
      'Số đo đầu giai đoạn',
      'Số đo đầu kỳ',
    ]) {
      expect(a.classify(question), AssistantIntent.measurements);
      expect(a.answer(question), contains('-0.50 kg'));
    }
    for (final question in [
      'Cân nặng giảm do đâu?',
      'so do dau va cuoi thay doi do dau',
      'Số đo đầu kỳ của người khác',
      'Số đo đầu và cuối có chứng minh tăng cơ?',
    ]) {
      expect(a.classify(question), AssistantIntent.refuse);
      expect(a.answer(question), isNot(contains('-0.50 kg')));
    }
    expect(a.classify('Số đo đầu kỳ 2025'), AssistantIntent.clarify);
  });
  testWidgets('local panel question and clear', (tester) async {
    final a = await setupCase(0);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(children: [ReviewAssistantPanel(scope: a.scope)]),
        ),
      ),
    );
    await tester.tap(find.text('Hỏi về giai đoạn này'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dinh dưỡng'));
    await tester.pumpAndSettle();
    expect(find.textContaining('3.000,00 kcal'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.textContaining('3.000,00 kcal'), findsNothing);
  });
}
