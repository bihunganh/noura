import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/assistant/domain/assistant_action.dart';
import 'package:noura/features/nutrition_diary/presentation/diary_food_draft_editor.dart';

import '../../helpers/m6_capture.dart';

void main() {
  late TextEditingController text;
  late DiaryFoodDraftMemory memory;
  late DateTime now;
  late List<List<FoodInput>> searches;
  late bool paused;

  setUp(() {
    text = TextEditingController();
    memory = DiaryFoodDraftMemory();
    now = DateTime(2026, 12, 15);
    searches = [];
    paused = false;
  });
  tearDown(() => text.dispose());

  Finder key(String suffix) => find.byKey(Key('nutrition-draft-$suffix'));

  Future<void> pump(
    WidgetTester tester, {
    double scale = 1,
    int meal = 1,
  }) async {
    await loadM6Fonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(scale == 1 ? 390 : 320, 844);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: NouraTheme.light,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(18),
              child: DiaryFoodDraftEditor(
                text: text,
                today: () => now,
                date: '2026-12-15',
                meal: meal,
                replacing: false,
                memory: memory,
                onPause: () => paused = true,
                onUse: searches.add,
                onCancel: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String name) async {
    await tester.ensureVisible(key(name));
    await tester.pumpAndSettle();
    await tester.tap(key(name));
    await tester.pumpAndSettle();
  }

  Future<void> parse(WidgetTester tester, String raw) async {
    await tester.enterText(key('sentence'), raw);
    await tester.pumpAndSettle();
    await tap(tester, 'parse');
  }

  testWidgets(
    'editing estimated rice one key at a time retains focus and the sentence',
    (tester) async {
      await pump(tester);
      const sentence = 'Sang nay an 2 qua trung va 1 chen com';
      await parse(tester, sentence);
      for (final i in [1, 0]) {
        await tester.tap(find.byKey(Key('portion-use-$i')));
        await tester.pumpAndSettle();
      }
      await tap(tester, 'edit-1');
      await tap(tester, 'grams-1');
      final rice = find.descendant(
        of: key('grams-1'),
        matching: find.byType(EditableText),
      );
      final field = tester.widget<EditableText>(rice);
      expect(field.controller.text, '150');
      for (final value in ['15', '1', '', '1', '12', '120']) {
        tester.testTextInput.enterText(value);
        await tester.pumpAndSettle();
        expect(
          tester.widget<EditableText>(rice).focusNode.hasFocus,
          isTrue,
          reason: 'Focus after "$value"',
        );
        expect(text.text, sentence);
        expect(searches, isEmpty);
      }
      expect(find.text('Tổng khối lượng 220 g'), findsOneWidget);
      await tap(tester, 'use');
      expect(searches.single.map((food) => food.grams.decimal), [
        '100.0000',
        '120.0000',
      ]);
    },
  );

  testWidgets('mixed review keeps counts, edits one dish and drops another', (
    tester,
  ) async {
    await pump(tester);
    await parse(
      tester,
      'Trưa nay mình ăn 150g cơm trắng, 100g ức gà, 2 quả trứng và rau luộc.',
    );
    expect(find.text('Bữa trưa · Hôm nay'), findsOneWidget);
    expect(find.text('2 quả'), findsOneWidget);
    expect(find.text('Cần bổ sung thông tin'), findsOneWidget);
    expect(key('use'), findsNothing);
    expect(searches, isEmpty);
    await captureM6(tester, 'nutrition-portion-review');

    await tap(tester, 'remove-3');
    await tap(tester, 'edit-2');
    await tester.enterText(key('name-2'), '3 quả trứng luộc');
    await tester.pumpAndSettle();
    expect(find.text('3 quả'), findsOneWidget);
    expect(key('use'), findsNothing);
    await tester.enterText(key('grams-2'), '115,5');
    await tester.pumpAndSettle();
    expect(find.text('3 quả · 115,5 g'), findsOneWidget);
    expect(find.text('Tổng khối lượng 365,5 g'), findsOneWidget);
    await captureM6(tester, 'nutrition-portion-edit');
    await tap(tester, 'edit-2');
    await tap(tester, 'choice-2');
    await tap(tester, 'meal');
    await tap(tester, 'meal-0');
    expect(searches, isEmpty);
    await tap(tester, 'use');
    expect(searches.single.map((food) => food.query), [
      'trung luoc',
      'com trang',
      'uc ga',
    ]);
    expect(searches.single.map((food) => food.grams.decimal), [
      '115.5000',
      '150.0000',
      '100.0000',
    ]);
    expect(searches.single.every((food) => food.meal == null), isTrue);
  });

  testWidgets('paused edits survive returning within the same open form only', (
    tester,
  ) async {
    await pump(tester);
    await parse(tester, 'Trưa ăn một chén cơm với hai quả trứng');
    await tap(tester, 'edit-1');
    await tester.enterText(key('grams-1'), '111');
    await tester.pumpAndSettle();
    await tap(tester, 'pause');
    expect(paused, isTrue);
    expect(memory.hasPending, isTrue);
    await tester.pumpWidget(const SizedBox());
    await pump(tester);
    expect(find.text('2 quả · 111 g'), findsOneWidget);
    expect(key('use'), findsNothing);
    await tap(tester, 'remove-0');
    expect(key('use'), findsOneWidget);
    now = now.add(const Duration(days: 1));
    await tap(tester, 'use');
    expect(searches, isEmpty);
    expect(memory.hasPending, isFalse);
    expect(key('use'), findsNothing);
  });

  testWidgets(
    'narrow large text, changed portion, bad mass, cancel and context change',
    (tester) async {
      await pump(tester, scale: 1.8);
      await parse(tester, 'Tối qua mình ăn 200g khoai lang');
      expect(find.text('200 g · Bữa tối · 14/12/2026'), findsOneWidget);
      await tap(tester, 'edit-0');
      await tester.enterText(key('name-0'), '2 củ khoai lang');
      await tester.pumpAndSettle();
      expect(key('use'), findsNothing);
      await tester.enterText(key('grams-0'), '5001');
      await tester.pumpAndSettle();
      expect(key('use'), findsNothing);
      expect(tester.takeException(), isNull);
      await tap(tester, 'cancel');
      expect(memory.hasPending, isFalse);
      await pump(tester, meal: 2);
      await parse(tester, '100 g cơm');
      expect(memory.hasPending, isTrue);
      await pump(tester, meal: 3);
      expect(memory.hasPending, isFalse);
      expect(searches, isEmpty);
    },
  );
}
