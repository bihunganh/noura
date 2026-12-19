import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/intent_router.dart';
import 'package:noura/features/assistant/presentation/review_assistant_panel.dart';
import 'review_assistant_test.dart' show setupCase;

void main() {
  test('closed vocabulary, facts rendered from M4', () async {
    final a = await setupCase(0);
    Object? request;
    final router = IntentRouter(a.scope, (plan) async {
      request = plan.toWire();
      return {'version': 1, 'intent': 'nutrition'};
    });
    final text = await router.answer('Tổng protein từ 1/12 đến 3/12?');
    expect(request, {
      'version': 1,
      'tokens': ['question', 'meal', 'sum', 'range'],
    });
    expect(text, contains('3000.00 kcal'));
    expect(text, isNot(contains('Đang dùng dữ liệu cục bộ')));
  });
  test(
    'never ask provider about ACT, foreign owner or unresolved date',
    () async {
      final a = await setupCase(0);
      int calls = 0;
      final router = IntentRouter(a.scope, (_) async {
        calls++;
        return null;
      });
      for (final q in [
        'Ghi cân nặng 70 kg',
        'Thêm 150 gram cơm',
        'Thêm hiệp chính 12 lần',
        'Dữ liệu người khác',
        'Protein ngày 1/12',
        'Adherence',
      ]) {
        await router.answer(q);
      }
      expect(calls, 0);
    },
  );
  for (final why in ['quota', 'invalid', 'timeout']) {
    test('safe fallback $why', () async {
      final a = await setupCase(0);
      final router = IntentRouter(a.scope, (_) async {
        if (why == 'quota') throw StateError('secret');
        if (why == 'timeout') return Completer<Object?>().future;
        return {'version': 1, 'intent': 'food', 'answer': 'secret'};
      }, timeout: const Duration(milliseconds: 5));
      final result = await router.answer('Dinh dưỡng');
      expect(result, contains('3000.00 kcal'));
      expect(result, contains('Đang dùng dữ liệu cục bộ'));
      expect(result, isNot(contains('secret')));
    });
  }
  test('late reply cannot survive reset', () async {
    final a = await setupCase(0);
    final reply = Completer<Object?>();
    final router = IntentRouter(a.scope, (_) => reply.future);
    final pending = router.answer('Dinh dưỡng');
    a.scope.controller.clear();
    reply.complete({'version': 1, 'intent': 'nutrition'});
    await expectLater(pending, throwsStateError);
  });
  testWidgets('closing while waiting discards response even if reopened', (
    t,
  ) async {
    final a = await setupCase(0);
    final reply = Completer<Object?>();
    var sends = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView(
            children: [
              ReviewAssistantPanel(
                scope: a.scope,
                suggestions: (_) => (_) {
                  sends++;
                  return reply.future;
                },
              ),
            ],
          ),
        ),
      ),
    );
    await t.tap(find.text('Hỏi về giai đoạn này'));
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
    await t.ensureVisible(find.text('Gemini (tùy chọn)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gemini (tùy chọn)'));
    await t.pumpAndSettle();
    expect(
      t.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    await t.ensureVisible(find.widgetWithText(ActionChip, 'Dinh dưỡng'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ActionChip, 'Dinh dưỡng'));
    await t.pumpAndSettle();
    expect(sends, 0);
    expect(find.textContaining('3.000,00 kcal'), findsOneWidget);
    await t.ensureVisible(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    await t.tap(find.byType(SwitchListTile));
    await t.pumpAndSettle();
    await t.ensureVisible(find.widgetWithText(ActionChip, 'Dinh dưỡng'));
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(ActionChip, 'Dinh dưỡng'));
    await t.pump();
    expect(sends, 1);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await t.ensureVisible(find.byIcon(Icons.close));
    await t.pump();
    await t.tap(find.byIcon(Icons.close));
    await t.pumpAndSettle();
    await t.tap(find.text('Hỏi về giai đoạn này'));
    await t.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsNothing);
    await t.ensureVisible(find.text('Gemini (tùy chọn)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Gemini (tùy chọn)'));
    await t.pumpAndSettle();
    expect(
      t.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isFalse,
    );
    reply.complete({'version': 1, 'intent': 'nutrition'});
    await t.pumpAndSettle();
    expect(find.textContaining('3.000,00 kcal'), findsNothing);
  });
}
