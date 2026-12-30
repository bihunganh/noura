import 'dart:async';
import 'portion_reference_test.dart' show fixtureFood;
import 'package:noura/features/nutrition_diary/application/recipe_draft.dart';
import 'package:noura/features/nutrition_diary/domain/detailed_nutrients.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:noura/features/assistant/data/voice_transcription.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/assistant/presentation/natural_input.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';
import 'nutrition_add_controller_test.dart'
    show AddGateway, receiptId, testFood;

void main() {
  Future<AddGateway> pump(
    WidgetTester tester, {
    bool pushed = false,
    bool largeText = false,
    bool speechFixture = false,
    DateTime Function()? clock,
    NutritionFood? food,
    NutritionPendingStore? pendingStore,
    FakeAuthenticationGateway? authentication,
  }) async {
    final auth =
        authentication ??
        FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'widget-owner'),
          onboardingComplete: true,
        );
    final gateway = AddGateway();
    if (food != null) gateway.respond = (_, offset) => [food];
    final container = ProviderContainer(
      overrides: [
        if (speechFixture)
          draftSpeechSessionProvider.overrideWithValue(Object()),
        if (speechFixture)
          draftTranscriptionProvider.overrideWithValue(
            (bytes, {required workout, required abort}) async => (
              transcript: 'Tôi ăn hai quả trứng luộc.',
              model: 'whisper-large-v3',
            ),
          ),
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionFoodGatewayProvider.overrideWithValue(gateway),
        if (pendingStore != null)
          nutritionPendingStoreProvider.overrideWithValue(pendingStore),
        nutritionDiaryClockProvider.overrideWithValue(
          clock ?? () => DateTime(2026, 11, 29, 8),
        ),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await auth.dispose();
    });
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: NouraTheme.light,
          debugShowCheckedModeBanner: false,
          builder: largeText
              ? (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.8)),
                  child: child!,
                )
              : null,
          home: pushed ? const Scaffold() : const NutritionAddScreen(),
          initialRoute: pushed ? '/add' : '/',
          routes: {'/add': (_) => const NutritionAddScreen()},
        ),
      ),
    );
    await tester.pumpAndSettle();
    return gateway;
  }

  Future<void> findFood(WidgetTester tester) async {
    await tester.enterText(
      find.byKey(const Key('nutrition-food-search')),
      'com',
    );
    await tester.tap(find.byKey(const Key('nutrition-search-submit')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Món kiểm thử').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Món kiểm thử').first);
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    '8026 favorite and recent open detail directly, preserve filter and require confirmation',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      await tapKey(tester, 'food-toggle-favorite');
      await tapKey(tester, 'nutrition-change-food');
      await tester.enterText(
        find.byKey(const Key('nutrition-food-search')),
        '',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'food-favorites');
      final item = find.descendant(
        of: find.byKey(const Key('food-shelf-list')),
        matching: find.text('Món kiểm thử'),
      );
      final before = gateway.searches.length;
      final filter = find.byKey(const Key('food-shelf-filter'));
      await tester.enterText(filter, 'chuoi');
      await tester.pumpAndSettle();
      expect(item, findsNothing);
      expect(find.textContaining('Không có món nào khớp'), findsOneWidget);
      await tester.enterText(filter, 'MON KIEM');
      await tester.pumpAndSettle();
      expect(item, findsOneWidget);
      expect(gateway.searches, hasLength(before));
      await tester.ensureVisible(item);
      await tester.pumpAndSettle();
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(gateway.writes, isEmpty);
      expect(gateway.searches.last.query, 'Món kiểm thử');
      expect(find.byKey(const Key('nutrition-log-confirm')), findsOneWidget);
      expect(find.byKey(const Key('nutrition-food-search')), findsNothing);
      expect(find.text('Chọn món'), findsNothing);
      await tapKey(tester, 'nutrition-change-food');
      expect(find.text('MON KIEM'), findsOneWidget);
      expect(item, findsOneWidget);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '73',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-log-confirm');
      expect(find.text('MON KIEM'), findsOneWidget);
      expect(gateway.writes.single.command.grams.decimal, '73.0000');
      await tapKey(tester, 'food-recent');
      expect(item, findsOneWidget);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(gateway.searches.last.query, 'Món kiểm thử');
      expect(find.byKey(const Key('nutrition-save-success')), findsNothing);
      expect(find.byKey(const Key('food-shelf-list')), findsNothing);
      expect(gateway.writes, hasLength(1));
      expect(find.byKey(const Key('nutrition-log-confirm')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(item, findsOneWidget);
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '49',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes, hasLength(2));
      expect(gateway.writes.last.command.grams.decimal, '49.0000');
      expect(item, findsOneWidget);
    },
  );

  testWidgets(
    '8026 identical names never substitute another food and retry stays local',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      await tapKey(tester, 'food-toggle-favorite');
      await tapKey(tester, 'nutrition-change-food');
      await tapKey(tester, 'food-favorites');
      final other = testFood('20000000-0000-4000-8000-000000000099');
      Future<void> open() async {
        final item = find.descendant(
          of: find.byKey(const Key('food-shelf-list')),
          matching: find.text('Món kiểm thử'),
        );
        await tester.ensureVisible(item);
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      gateway.respond = (_, _) => [other];
      await open();
      expect(find.byKey(const Key('food-shelf-error')), findsOneWidget);
      expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
      gateway.respond = (_, _) => throw StateError('offline');
      await open();
      expect(find.textContaining('Chạm vào món để thử lại'), findsOneWidget);
      gateway.respond = (_, _) => [other, testFood()];
      await open();
      expect(find.byKey(const Key('nutrition-log-confirm')), findsOneWidget);
      expect(gateway.writes, isEmpty);
      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '80',
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes.single.command.foodId, testFood().id);
    },
  );

  testWidgets(
    '8026 late shelf lookup cannot replace another tab or catalog results',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      await tapKey(tester, 'food-toggle-favorite');
      await tapKey(tester, 'nutrition-change-food');
      await tapKey(tester, 'food-favorites');
      final late = Completer<List<NutritionFood>>();
      gateway.respond = (_, _) => late.future;
      final item = find.text('Món kiểm thử');
      await tester.ensureVisible(item);
      await tester.tap(item);
      await tester.pump();
      await tester.tap(find.byKey(const Key('food-recent')));
      await tester.pump();
      late.complete([testFood()]);
      await tester.pumpAndSettle();
      expect(find.textContaining('Các món bạn đã ghi'), findsOneWidget);
      await tapKey(tester, 'food-catalog');
      expect(find.text('com'), findsOneWidget);
      expect(item, findsOneWidget);
      expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
      expect(gateway.writes, isEmpty);
    },
  );

  Future<void> mobile(WidgetTester tester) async {
    await loadM6Fonts();
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets(
    '8074 assistant opens both tools and preserves unsubmitted text',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      final sentence = find.byKey(const Key('nutrition-draft-sentence'));
      for (final text in ['', 'hai quả trứng luộc']) {
        if (text.isNotEmpty) await tester.enterText(sentence, text);
        for (final tool in ['recipe', 'barcode']) {
          await tapKey(tester, '$tool-open');
          expect(sentence, findsNothing);
          if (tool == 'barcode') expect(find.text('Về Trợ lý'), findsOneWidget);
          if (text.isEmpty) {
            await tapKey(tester, '$tool-back');
          } else {
            await tester.binding.handlePopRoute();
            await tester.pumpAndSettle();
          }
          expect(tester.widget<TextField>(sentence).controller!.text, text);
          expect(gateway.writes, isEmpty);
        }
      }
    },
  );

  Future<void> draftText(WidgetTester tester, String sentence) async {
    await tester.enterText(
      find.byKey(const Key('nutrition-draft-sentence')),
      sentence,
    );
    await tester.pumpAndSettle();
    await tapKey(tester, 'nutrition-draft-parse');
  }

  for (final voice in [
    false,
    if (const bool.fromEnvironment('NOURA_M6_GROQ_VOICE')) true,
  ]) {
    testWidgets(
      '8066 two boiled eggs, editable one-confirmation preview, voice=$voice',
      (tester) async {
        await mobile(tester);
        final egg = fixtureFood(4);
        final gateway = await pump(tester, food: egg, speechFixture: voice);
        await tapKey(tester, 'nutrition-draft-open');
        if (voice) {
          const channel = MethodChannel('noura/m5/speech');
          final messenger = tester.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'captureDraftWav') return Uint8List(8044);
            return null;
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          await tapKey(tester, 'nutrition-draft-mic');
        } else {
          await draftText(tester, 'Hai quả trứng luộc');
        }
        expect(gateway.searches.single.query, egg.name);
        expect(find.byKey(const Key('quick-meal-preview')), findsOneWidget);
        expect(find.text('2 quả lớn ≈ 100 g'), findsOneWidget);
        expect(find.text('155 kcal'), findsOneWidget);
        expect(find.byKey(const Key('nutrition-food-search')), findsNothing);
        expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
        if (voice) await captureM6(tester, '8066-quick-meal');
        await tapKey(tester, 'quick-minus');
        expect(find.text('1 quả lớn ≈ 50 g'), findsOneWidget);
        await tapKey(tester, 'quick-plus');
        expect(gateway.writes, isEmpty);
        await tapKey(tester, 'nutrition-log-confirm');
        final command = gateway.writes.single.command;
        expect(command.grams.decimal, '100.0000');
        expect(command.foodId, egg.id);
        expect(command.mealNumber, 1);
        expect(command.portionId, isNull);
        expect(find.byKey(const Key('nutrition-save-success')), findsOneWidget);
      },
    );
  }
  testWidgets('8066 wrong preparation and duplicate matches require choice', (
    tester,
  ) async {
    final gateway = await pump(tester, food: fixtureFood(16));
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(tester, 'hai quả trứng luộc');
    expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
    await tapKey(tester, 'nutrition-draft-discard');
    gateway.respond = (_, offset) => [fixtureFood(4), fixtureFood(4)];
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(tester, '2 quả trứng luộc');
    expect(find.byKey(const Key('quick-meal-preview')), findsNothing);
    expect(gateway.writes, isEmpty);
  });
  testWidgets(
    '8066 correct sentence while lookup in flight, stale catalog ignored',
    (tester) async {
      final gateway = await pump(tester);
      final delayed = Completer<List<NutritionFood>>();
      gateway.respond = (_, offset) => delayed.future;
      await tapKey(tester, 'nutrition-draft-open');
      await tester.enterText(
        find.byKey(const Key('nutrition-draft-sentence')),
        'Hai quả trứng luộc',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nutrition-draft-parse')));
      await tester.pump();
      await tester.tap(find.text('Sửa câu'));
      await tester.pumpAndSettle();
      delayed.complete([fixtureFood(4)]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-meal-preview')), findsNothing);
      expect(find.text('Hai quả trứng luộc'), findsOneWidget);
      expect(gateway.writes, isEmpty);
    },
  );
  testWidgets(
    '8066 two exact foods preserve counts and require separate saves',
    (tester) async {
      final gateway = await pump(tester);
      final rice = fixtureFood(16), egg = fixtureFood(4);
      gateway.respond = (q, o) => [q == rice.name ? rice : egg];
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Trưa nay ăn hai quả trứng luộc và một chén cơm');
      expect(find.text('2 quả lớn ≈ 100 g'), findsOneWidget);
      await tapKey(tester, 'nutrition-log-confirm');
      await tapKey(tester, 'nutrition-draft-next-0');
      expect(gateway.writes, hasLength(1));
      expect(find.textContaining('≈ 150 g'), findsOneWidget);
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes.map((w) => w.command.grams.decimal), [
        '100.0000',
        '150.0000',
      ]);
      expect(gateway.writes.every((w) => w.command.mealNumber == 2), isTrue);
    },
  );
  testWidgets('8066 exact grams win, edit sentence, no write on cancellation', (
    tester,
  ) async {
    await mobile(tester);
    final gateway = await pump(tester, food: fixtureFood(4), largeText: true);
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(tester, '80 g trứng luộc');
    expect(find.text('80 g'), findsOneWidget);
    await tapKey(tester, 'quick-edit-sentence');
    await draftText(tester, 'một trứng luộc');
    expect(find.textContaining('≈ 50 g'), findsOneWidget);
    await tester.ensureVisible(find.text('Hủy bản nháp'));
    await tester.tap(find.text('Hủy bản nháp'));
    await tester.pumpAndSettle();
    expect(gateway.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'a late interpretation cannot overwrite typed text or start search',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      final entry = tester.widget<NaturalInput>(find.byType(NaturalInput));
      final field = find.byKey(const Key('nutrition-draft-sentence'));
      await tester.enterText(field, '50 g cơm');
      await tester.pump();
      entry.onInterpret('200 g chuối');
      await tester.pump();
      expect(find.byKey(const Key('nutrition-draft-preview')), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, '50 g cơm');
      await tester.enterText(field, '');
      await tester.pump();
      entry.onInterpret('200 g chuối');
      await tester.pump();
      expect(find.byKey(const Key('nutrition-draft-preview')), findsNothing);
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'local draft shows defaults, saves only after choice and confirmation',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, '125,5 g chuối sấy');
      expect(
        find.textContaining('125,5 g · Bữa sáng · 29/11/2026'),
        findsOneWidget,
      );
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'nutrition-draft-use');
      expect(gateway.searches.single.query, 'chuoi say');
      expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('nutrition-log-grams'));
      expect(tester.widget<TextField>(grams).controller!.text, '125,5');
      await tester.enterText(grams, '112,25');
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
            .controller!
            .text,
        '112,25',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('nutrition-log-meal')),
          matching: find.text('Bữa sáng'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('nutrition-log-date')),
          matching: find.text('29/11/2026'),
        ),
        findsOneWidget,
      );
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'nutrition-log-confirm');
      final command = gateway.writes.single.command;
      expect(command.assistant, isFalse);
      expect(command.grams.decimal, '112.2500');
      expect(command.date, '2026-11-29');
      expect(command.mealNumber, 1);
      expect(find.byKey(const Key('nutrition-save-success')), findsOneWidget);
    },
  );

  testWidgets(
    'the draft never assumes grams or sends malformed text to search',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      for (final input in [
        'chuối',
        '100 chuối',
        '50 ml dầu',
        '2,2.5 g cơm',
        '50 g cơm và trứng',
        '100 g chuối ngày mai',
        '100 g cơm bữa 9',
      ]) {
        await draftText(tester, input);
        expect(
          find.byKey(const Key('nutrition-draft-use')),
          findsNothing,
          reason: input,
        );
      }
      await draftText(tester, 'Thêm 50 g cơm vào bữa phụ hôm qua');
      expect(
        find.textContaining('50 g · Bữa phụ · 28/11/2026'),
        findsOneWidget,
      );
      await tester.enterText(
        find.byKey(const Key('nutrition-draft-sentence')),
        '75 g cơm',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'cancel keeps manual input, back preserves the unfinished sentence',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      final grams = find.byKey(const Key('nutrition-log-grams'));
      await tester.enterText(grams, '125,25');
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, '90 g chuối bữa 2');
      expect(
        find.textContaining('90 g · Bữa trưa · 29/11/2026'),
        findsOneWidget,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(grams).controller!.text, '125,25');
      await tapKey(tester, 'nutrition-draft-open');
      expect(
        tester
            .widget<TextField>(
              find.byKey(const Key('nutrition-draft-sentence')),
            )
            .controller!
            .text,
        '90 g chuối bữa 2',
      );
      await tapKey(tester, 'nutrition-draft-cancel');
      expect(tester.widget<TextField>(grams).controller!.text, '125,25');
      expect(gateway.searches, hasLength(1));
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'named meals resolve directly and a selected draft can still be canceled',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Thêm một trăm gam cơm vào bữa trưa hôm qua');
      expect(find.byKey(const Key('nutrition-draft-use')), findsOneWidget);
      expect(
        find.textContaining('100 g · Bữa trưa · 28/11/2026'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-draft-use');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
            .controller!
            .text,
        '100',
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('nutrition-log-meal')),
          matching: find.text('Bữa trưa'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const Key('nutrition-log-date')),
          matching: find.text('28/11/2026'),
        ),
        findsOneWidget,
      );
      await tapKey(tester, 'nutrition-draft-discard');
      expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets('account changes clear an unsubmitted food sentence', (
    tester,
  ) async {
    final auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: 'user-a'),
      onboardingComplete: true,
    );
    final gateway = await pump(tester, authentication: auth);
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(tester, '100 g cơm');
    auth.emit(const AuthUserSession(userId: 'user-b'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-draft-preview')), findsNothing);
    await tapKey(tester, 'nutrition-draft-open');
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('nutrition-draft-sentence')))
          .controller!
          .text,
      isEmpty,
    );
    expect(gateway.searches, isEmpty);
    expect(gateway.writes, isEmpty);
  });

  if (const bool.fromEnvironment('NOURA_LOCAL_TIMING')) {
    for (var run = 0; run <= 30; run++) {
      testWidgets('NF04 food $run', (tester) async {
        final gateway = await pump(tester);
        await findFood(tester);
        expect(
          find.textContaining('Món tự nhập • chưa kiểm chứng'),
          findsOneWidget,
        );
        expect(gateway.writes, isEmpty);
        await tester.ensureVisible(
          find.byKey(const Key('nutrition-log-grams')),
        );
        await tester.enterText(
          find.byKey(const Key('nutrition-log-grams')),
          '125.5',
        );
        await tester.pump();
        expect(find.textContaining('125,6 kcal'), findsOneWidget);
        await tester.ensureVisible(
          find.byKey(const Key('nutrition-log-confirm')),
        );

        final watch = Stopwatch()..start();
        await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
        await tester.pumpAndSettle();

        watch.stop();
        expect(gateway.writes, hasLength(1));
        expect(gateway.writes.single.command.grams.decimal, '125.5000');
        expect(find.byKey(const Key('nutrition-save-success')), findsOneWidget);

        debugPrint('NF04,food,$run,${watch.elapsedMicroseconds}');
      });
    }
  }
  testWidgets(
    'search/preview has no write; confirm saves once with exact grams',
    (tester) async {
      final gateway = await pump(tester);
      await findFood(tester);
      expect(
        find.textContaining('Món tự nhập • chưa kiểm chứng'),
        findsOneWidget,
      );
      expect(gateway.writes, isEmpty);
      await tester.ensureVisible(find.byKey(const Key('nutrition-log-grams')));
      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '125.5',
      );
      await tester.pump();
      expect(find.textContaining('125,6 kcal'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const Key('nutrition-log-confirm')),
      );
      await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
      await tester.pumpAndSettle();
      expect(gateway.writes, hasLength(1));
      expect(gateway.writes.single.command.grams.decimal, '125.5000');
      expect(find.byKey(const Key('nutrition-save-success')), findsOneWidget);
    },
  );
  testWidgets('Vietnamese grams resolve identically in preview and write', (
    tester,
  ) async {
    final gateway = await pump(tester);
    await findFood(tester);
    final field = find.byKey(const Key('nutrition-log-grams'));
    final button = find.byKey(const Key('nutrition-log-confirm'));
    await tester.ensureVisible(field);
    await tester.enterText(field, '12,5.5');
    await tester.pump();
    expect(tester.widget<FilledButton>(button).onPressed, isNull);
    await tester.enterText(field, '125,5');
    await tester.pump();
    expect(find.textContaining('125,6 kcal'), findsOneWidget);
    expect(gateway.writes, isEmpty);
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(gateway.writes.single.command.grams.decimal, '125.5000');
  });
  testWidgets('UX21 single snack saved as snack, no default quantity', (
    tester,
  ) async {
    final gateway = await pump(tester);
    await findFood(tester);
    final field = find.byKey(const Key('nutrition-log-grams'));
    expect(tester.widget<TextField>(field).controller!.text, isEmpty);
    await tester.enterText(field, '75');
    await tester.pumpAndSettle();
    final other = find.byTooltip('Chọn bữa ăn');
    await tester.ensureVisible(other);
    await tester.pumpAndSettle();
    await tester.tap(other);
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Bữa phụ'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
          .controller!
          .text,
      '75',
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('nutrition-log-meal')),
        matching: find.text('Bữa phụ'),
      ),
      findsOneWidget,
    );
    expect(gateway.writes, isEmpty);
    await tapKey(tester, 'nutrition-log-confirm');
    expect(gateway.writes.single.command.mealNumber, isNull);
    expect(gateway.writes.single.command.namedMeal, isTrue);
  });
  testWidgets('unknown save blocks editing; retry is same operation', (
    tester,
  ) async {
    final gateway = await pump(tester);
    await findFood(tester);
    await tester.enterText(
      find.byKey(const Key('nutrition-log-grams')),
      '151.5',
    );
    await tester.pump();
    gateway.write = (_) => throw TimeoutException('Synthetic');
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-confirm')));
    await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-log-grams')), findsNothing);
    expect(find.text('Chưa xác định kết quả lưu'), findsOneWidget);
    expect(find.byKey(const Key('nutrition-draft-open')), findsNothing);
    expect(find.textContaining('151,5 g'), findsOneWidget);
    gateway.write = (_) => const NutritionLogReceipt(receiptId, 1, true);
    await tester.tap(find.byKey(const Key('nutrition-retry-pending')));
    await tester.pumpAndSettle();
    expect(gateway.writes[0].command.key, gateway.writes[1].command.key);
  });
  for (final (slot, named, label) in <(int?, bool, String)>[
    (2, true, 'Bữa trưa'),
    (2, false, 'Bữa đã ghi · nhóm 2'),
    (null, true, 'Bữa phụ'),
  ]) {
    testWidgets(
      '8021 restored receipt preserves $label across remount and clears on account change',
      (tester) async {
        const owner = 'widget-owner';
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: owner),
          onboardingComplete: true,
        );
        final store = MemoryNutritionPendingStore();
        final egg = fixtureFood(4);
        final confirmed = NutritionLogCommand(
          key: nutritionUuid(),
          foodId: egg.id,
          kind: egg.kind,
          foodName: egg.name,
          date: '2026-11-28',
          grams: FoodAmount.grams('50'),
          mealNumber: slot,
          namedMeal: named,
        );
        await store.save(
          owner,
          NutritionLogCommand.fromJson(confirmed.toJson()),
        );
        final gateway = await pump(
          tester,
          authentication: auth,
          pendingStore: store,
          clock: () => DateTime(2026, 11, 29, 8),
        );
        expect(find.textContaining(label), findsOneWidget);
        expect(gateway.writes, isEmpty);
        final reply = Completer<NutritionLogReceipt>();
        gateway.write = (_) => reply.future;
        await tester.tap(find.byKey(const Key('nutrition-retry-pending')));
        await tester.pump();
        await tester.pump();
        expect(find.byKey(const Key('nutrition-save-success')), findsNothing);
        reply.complete(const NutritionLogReceipt(receiptId, 1, true));
        await tester.pumpAndSettle();
        expect(gateway.writes.single.command.toJson(), confirmed.toJson());
        expect(await store.load(owner), isNull);
        expect(find.text('Đã lưu vào $label.'), findsOneWidget);
        expect(find.text('Đã lưu vào Bữa sáng.'), findsNothing);
        final container = ProviderScope.containerOf(
          tester.element(find.byType(NutritionAddScreen)),
          listen: false,
        );
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: NutritionAddScreen(key: ValueKey('restored')),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Đã lưu vào $label.'), findsOneWidget);
        auth.emit(const AuthUserSession(userId: 'user-b'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nutrition-save-success')), findsNothing);
        expect(gateway.writes, hasLength(1));
      },
    );
  }

  testWidgets('approved catalog shows provenance and requires entered grams', (
    tester,
  ) async {
    final private = testFood();
    final catalog = NutritionFood(
      id: private.id,
      kind: 'catalog',
      name: private.name,
      estimated: false,
      per100g: private.per100g,
      source: NutritionFoodSource(
        type: 'usda_fdc',
        reference: 'fdc:169757',
        version: 'SR Legacy',
        preparation: 'cooked, no salt',
        attribution: 'U.S. Department of Agriculture, FoodData Central',
      ),
    );
    final gateway = await pump(tester, food: catalog);
    await findFood(tester);
    expect(find.textContaining('USDA FoodData Central'), findsNothing);
    await tapKey(tester, 'nutrition-source-details');
    expect(
      find.textContaining('USDA FoodData Central · Mã 169757'),
      findsOneWidget,
    );
    expect(find.textContaining('usda_fdc'), findsNothing);
    expect(find.textContaining('cooked, no salt'), findsOneWidget);
    expect(
      find.textContaining('U.S. Department of Agriculture'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
          .controller!
          .text,
      isEmpty,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('nutrition-log-confirm')))
          .onPressed,
      isNull,
    );
    expect(gateway.writes, isEmpty);
  });

  testWidgets('date picker clamps captured date after local clock moves', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 29);
    await pump(tester, clock: () => now);
    await findFood(tester);
    now = DateTime(2028, 11, 29);
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-date')));
    await tester.tap(find.byKey(const Key('nutrition-log-date')));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(find.text('29/11/2026'), findsOneWidget);
  });

  testWidgets('narrow enlarged UI stays usable and rejects invalid grams', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final gateway = await pump(tester, largeText: true);
    await findFood(tester);
    await tester.ensureVisible(find.byKey(const Key('nutrition-log-grams')));
    await tester.enterText(find.byKey(const Key('nutrition-log-grams')), '-1');
    await tester.pump();
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('nutrition-log-confirm')),
    );
    expect(button.onPressed, isNull);
    expect(gateway.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile manual search, portion preview and food change', (
    tester,
  ) async {
    await mobile(tester);
    final food = NutritionFood(
      id: testFood().id,
      kind: 'catalog',
      name: 'Ức gà bỏ da, không xương, nướng chín',
      estimated: false,
      per100g: FoodNutrition({
        'kcal': '165',
        'protein': '31',
        'carb': '0',
        'fat': '3.6',
      }),
      source: NutritionFoodSource(
        type: 'usda_fdc',
        reference: 'fdc:171477',
        version: 'SR Legacy, April 2018',
        preparation: 'cooked, roasted, boneless, skinless',
        attribution: 'U.S. Department of Agriculture, FoodData Central',
      ),
    );
    final gateway = await pump(tester, food: food);
    expect(find.byKey(const Key('nutrition-log-date')), findsOneWidget);
    await captureM6(tester, 'nutrition-start');
    await tester.tap(find.byKey(const Key('quick-Ức gà')));
    await tester.pumpAndSettle();
    expect(gateway.searches.single.query, 'Ức gà');
    await tester.tap(find.text(food.name));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('nutrition-log-grams')), '150');
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    expect(find.text('247,5 kcal'), findsOneWidget);
    expect(find.textContaining('cooked'), findsNothing);
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'nutrition-add-manual');
    await tapKey(tester, 'nutrition-change-food');
    expect(find.byKey(const Key('nutrition-log-grams')), findsNothing);
    expect(find.text(food.name), findsOneWidget);
    expect(gateway.writes, isEmpty);
  });

  testWidgets('mobile assistant preview precedes any search or write', (
    tester,
  ) async {
    await mobile(tester);
    final gateway = await pump(tester);
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(tester, 'Trưa nay mình ăn 120 g chuối sấy');
    expect(
      find.textContaining('120 g · Bữa trưa · 29/11/2026'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await captureM6(tester, 'nutrition-add-assistant');
    await tapKey(tester, 'nutrition-manual-open');
    expect(find.byKey(const Key('nutrition-food-search')), findsOneWidget);
    expect(gateway.searches, isEmpty);
    expect(gateway.writes, isEmpty);
  });

  testWidgets(
    'mobile natural entry shows optional mic and a multi-food preview without recording',
    (tester) async {
      await mobile(tester);
      final gateway = await pump(tester, speechFixture: true);
      await tapKey(tester, 'nutrition-draft-open');
      if (const bool.fromEnvironment('NOURA_M6_GROQ_VOICE')) {
        expect(find.byKey(const Key('nutrition-draft-mic')), findsOneWidget);
        await captureM6(tester, 'nutrition-mic');
      }
      await draftText(tester, 'Trưa nay ăn 150g cơm trắng và 100g ức gà');
      expect(find.textContaining('Tổng khối lượng 250 g'), findsOneWidget);
      expect(find.byKey(const Key('nutrition-draft-choice-1')), findsOneWidget);
      await captureM6(tester, 'nutrition-sentence');
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'manual rice search keeps exact names and falls back only on an empty page',
    (tester) async {
      final gateway = await pump(tester);
      final field = find.byKey(const Key('nutrition-food-search'));
      await tester.enterText(field, 'cơm trắng');
      await tapKey(tester, 'nutrition-search-submit');
      expect(gateway.searches.single.query, 'cơm trắng');
      expect(find.text('Món kiểm thử'), findsOneWidget);
      await tapKey(tester, 'nutrition-search-alternate');
      expect(gateway.searches.last.query, 'Cơm gạo trắng');
      gateway.respond = (query, offset) =>
          query == 'Cơm gạo trắng' ? [testFood()] : [];
      await tester.enterText(field, 'com trang');
      await tapKey(tester, 'nutrition-search-submit');
      expect(gateway.searches.skip(2).map((v) => v.query), [
        'com trang',
        'Cơm gạo trắng',
      ]);
      expect(find.text('Món kiểm thử'), findsOneWidget);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets('a canceled search cannot trigger a late alias fallback', (
    tester,
  ) async {
    final gateway = await pump(tester);
    final waiting = Completer<List<NutritionFood>>();
    gateway.respond = (_, offset) => waiting.future;
    final field = find.byKey(const Key('nutrition-food-search'));
    await tester.enterText(field, 'cơm trắng');
    await tester.tap(find.byKey(const Key('nutrition-search-submit')));
    await tester.pump();
    await tester.enterText(field, 'cơm');
    await tester.pump();
    await tester.enterText(field, 'cơm trắng');
    await tester.pump();
    waiting.complete([]);
    await tester.pumpAndSettle();
    expect(gateway.searches.single.query, 'cơm trắng');
    expect(tester.widget<TextField>(field).controller!.text, 'cơm trắng');
  });

  test(
    '8067 recipe micronutrients and serving math follow exact rounded quantities',
    () {
      final egg = fixtureFood(4), rice = fixtureFood(16);
      final recipe = SavedRecipe(nutritionUuid(), 'Cơm trứng', 2, [
        RecipeItem(egg, FoodAmount.grams('100')),
        RecipeItem(rice, FoodAmount.grams('300')),
      ]);
      final half = recipe.portion(1)!;
      expect(half.items.map((i) => i.mass.decimal), ['25.0000', '75.0000']);
      expect(recipe.portion(4)!.items.last.mass.decimal, '300.0000');
      expect(recipe.portion(0), isNull);
      expect(recipe.portion(5), isNull);
      final summed = DetailedNutrients.forRecipe([
        for (final item in half.items) (item.food, item.mass),
      ]);
      expect(summed.matchedCount, 2);
      expect(summed.rows.first.display, '136,25');
      expect(summed.rows.any((r) => r.id == 1079 && r.knownCount > 0), isTrue);
      final mixed = DetailedNutrients.forRecipe([
        (egg, FoodAmount.grams('50')),
        (testFood(), FoodAmount.grams('100')),
      ]);
      expect(mixed.rows.any((row) => row.partial), isTrue);
      expect(mixed.matchedCount, 1);
    },
  );

  for (final failure in ['rejected', 'unknown', 'changed']) {
    testWidgets('8067 recipe partial recovery $failure', (tester) async {
      final egg = fixtureFood(4), rice = fixtureFood(16);
      final recipe = SavedRecipe(nutritionUuid(), 'Bữa thử', 2, [
        RecipeItem(egg, FoodAmount.grams('100')),
        RecipeItem(rice, FoodAmount.grams('300')),
      ]);
      final db = MemoryNutritionPendingStore();
      await db.writeRecipe('widget-owner', recipe.id, recipe.encode());
      final gateway = await pump(tester, pendingStore: db);
      gateway.respond = (q, offset) => [
        q == egg.name
            ? egg
            : failure == 'changed'
            ? fixtureFood(16)
            : rice,
      ];
      gateway.write = (cmd) {
        if (gateway.writes.length == 2) {
          if (failure == 'rejected') throw const NutritionLogRejected();
          throw TimeoutException('simulated');
        }
        return const NutritionLogReceipt(receiptId, 1, false);
      };
      await tapKey(tester, 'recipe-open');
      await tapKey(tester, 'recipe-reuse-${recipe.id}');
      await tapKey(tester, 'recipe-confirm');
      if (failure == 'changed') {
        expect(gateway.writes, isEmpty);
        expect(await db.cursor('widget-owner'), isNull);
        return;
      }
      expect(gateway.writes, hasLength(2));
      expect((await db.cursor('widget-owner'))?.index, 1);
      if (failure == 'unknown') {
        expect(
          (await db.load('widget-owner'))?.key,
          gateway.writes.last.command.key,
        );
        expect(
          find.byKey(const Key('nutrition-retry-pending')),
          findsOneWidget,
        );
        return;
      }
      await tapKey(tester, 'recipe-back');
      await tapKey(tester, 'recipe-resume');
      await tapKey(tester, 'recipe-confirm');
      expect(gateway.writes.map((w) => w.command.foodId), [
        egg.id,
        rice.id,
        rice.id,
      ]);
      expect(await db.cursor('widget-owner'), isNull);
      expect(await db.load('widget-owner'), isNull);
    });
  }
  testWidgets(
    '8067 recipe long library private and scrollable with enlarged text',
    (tester) async {
      await mobile(tester);
      final db = MemoryNutritionPendingStore();
      final egg = fixtureFood(4);
      for (var i = 0; i <= 100; i++) {
        final r = SavedRecipe(nutritionUuid(), 'Món riêng $i', 1, [
          RecipeItem(egg, FoodAmount.grams('50')),
        ]);
        await db.writeRecipe(
          i == 100 ? 'another-owner' : 'widget-owner',
          r.id,
          r.encode(),
        );
      }
      final gateway = await pump(tester, pendingStore: db, largeText: true);
      await tapKey(tester, 'recipe-open');
      final list = find.byType(ListView);
      expect(list, findsOneWidget);
      expect(find.byType(ListTile).evaluate().length, lessThan(20));
      final scroll = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      await tester.scrollUntilVisible(
        find.text('Món riêng 99'),
        420,
        scrollable: scroll,
        maxScrolls: 110,
      );
      expect(find.text('Món riêng 100'), findsNothing);
      expect(gateway.writes, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    '8067 recipe library saves a template, one confirmation logs the selected portion',
    (tester) async {
      await mobile(tester);
      final rice = fixtureFood(16), egg = fixtureFood(4);
      final gateway = await pump(tester);
      gateway.respond = (q, o) => q.contains('Trứng') ? [egg] : [rice];
      await tapKey(tester, 'recipe-open');
      expect(find.byKey(const Key('recipe-search')), findsNothing);
      expect(find.text('Chưa có công thức nào'), findsOneWidget);
      await tapKey(tester, 'recipe-new');
      await tester.enterText(find.byKey(const Key('recipe-name')), 'Cơm trứng');
      await tapKey(tester, 'recipe-add');
      await tapKey(tester, 'recipe-quick-Cơm gạo trắng');
      await tester.ensureVisible(find.text(rice.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();
      await tapKey(tester, 'portion-rice');
      await tapKey(tester, 'recipe-apply');
      await tapKey(tester, 'recipe-edit-0');
      await tester.enterText(find.byKey(const Key('recipe-grams')), '300');
      await tester.pumpAndSettle();
      await tapKey(tester, 'recipe-apply');
      await tapKey(tester, 'recipe-add');
      await tapKey(tester, 'recipe-quick-Trứng');
      await tester.ensureVisible(find.text(egg.name));
      await tester.pumpAndSettle();
      await tester.tap(find.text(egg.name));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recipe-grams')), '100');
      await tester.pumpAndSettle();
      await tapKey(tester, 'recipe-apply');
      await tapKey(tester, 'recipe-more');
      expect(find.text('272,5 kcal'), findsOneWidget);
      expect(find.text('Cả công thức · 545,0 kcal'), findsOneWidget);
      await captureM6(tester, '8067-recipe-summary');
      await tapKey(tester, 'nutrition-details-toggle');
      expect(find.textContaining('Năng lượng'), findsWidgets);
      await tapKey(tester, 'nutrition-details-toggle');
      await tapKey(tester, 'recipe-save');
      expect(gateway.writes, isEmpty);
      expect(find.text('Công thức của tôi'), findsOneWidget);
      await tester.ensureVisible(find.text('Cơm trứng'));
      await tester.tap(find.text('Cơm trứng'));
      await tester.pumpAndSettle();
      await captureM6(tester, '8067-recipe-confirm');
      await tapKey(tester, 'recipe-portion-less');
      expect(find.text('0,5 phần ăn'), findsOneWidget);
      await tapKey(tester, 'recipe-portion-more');
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'recipe-confirm');
      expect(gateway.writes, hasLength(2));
      expect(gateway.writes.first.command.grams.decimal, '150.0000');
      expect(gateway.writes.last.command.grams.decimal, '50.0000');
      expect(find.text('Công thức của tôi'), findsOneWidget);
      expect(find.textContaining('Đã thêm vào'), findsOneWidget);
    },
  );

  testWidgets('8007 recipe mismatched selection cannot be saved', (
    tester,
  ) async {
    final rice = fixtureFood(16);
    final gateway = await pump(tester, food: rice);
    await tapKey(tester, 'recipe-open');
    await tapKey(tester, 'recipe-new');
    await tester.enterText(find.byKey(const Key('recipe-name')), 'Cơm mẫu');
    await tapKey(tester, 'recipe-add');
    await tapKey(tester, 'recipe-quick-Cơm gạo trắng');
    await tester.ensureVisible(find.text(rice.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text(rice.name));
    await tester.pumpAndSettle();
    await tapKey(tester, 'portion-rice');
    await tapKey(tester, 'recipe-apply');
    gateway.respond = (query, offset) => [fixtureFood(16)];
    await tapKey(tester, 'recipe-save');
    await tester.tap(find.text('Cơm mẫu'));
    await tester.pumpAndSettle();
    await tapKey(tester, 'recipe-confirm');
    expect(find.textContaining('Nguyên liệu đã thay đổi'), findsOneWidget);
    expect(gateway.writes, isEmpty);
    await tapKey(tester, 'recipe-modify');
    await tapKey(tester, 'recipe-remove-0');
    expect(find.byKey(const Key('recipe-add')), findsOneWidget);
  });

  testWidgets(
    '8006 speech transcript egg estimate is editable, explicit and only the chosen mass is sent',
    (tester) async {
      await mobile(tester);
      final egg = fixtureFood(4);
      final gateway = await pump(tester, food: egg);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Sáng nay ăn 2 quả trứng');
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
      expect(find.textContaining('2 quả lớn ≈ 100 g'), findsOneWidget);
      await captureM6(tester, 'egg-draft');
      await tapKey(tester, 'portion-use-0');
      expect(gateway.searches.single.query, egg.name);
      expect(find.text('155 kcal'), findsOneWidget);
      expect(gateway.writes, isEmpty);
      await tester.tap(find.text('Sửa khẩu phần'));
      await tester.pumpAndSettle();
      expect(find.text('155,0 kcal'), findsOneWidget);
      await captureM6(tester, 'egg-review');
      await tapKey(tester, 'portion-step--50');
      expect(find.textContaining('Ước tính · 75 g'), findsOneWidget);
      final grams = find.byKey(const Key('nutrition-log-grams'));
      await tester.enterText(grams, '78,5');
      await tester.pumpAndSettle();
      expect(find.text('Lưu lượng ước tính'), findsNothing);
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'nutrition-log-confirm');
      final command = gateway.writes.single.command;
      expect(command.grams.decimal, '78.5000');
      expect(command.mealNumber, 1);
      expect(command.portionId, isNull);
    },
  );
  testWidgets(
    '8006 estimates never transfer to an unrelated food or a private copy',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, '1 quả trứng');
      await tapKey(tester, 'portion-use-0');
      expect(find.byKey(const Key('quick-meal-preview')), findsNothing);
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
            .controller!
            .text,
        isEmpty,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('nutrition-log-confirm')),
            )
            .onPressed,
        isNull,
      );
      expect(gateway.writes, isEmpty);
    },
  );
  testWidgets('8006 manual bowl estimate with no weighing and no portion id', (
    tester,
  ) async {
    await mobile(tester);
    final rice = fixtureFood(16);
    final gateway = await pump(tester, food: rice);
    await tapKey(tester, 'quick-Cơm');
    await tester.tap(find.text(rice.name));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('nutrition-log-confirm')))
          .onPressed,
      isNull,
    );
    await tapKey(tester, 'portion-rice');
    expect(find.textContaining('Ước tính · 150 g'), findsOneWidget);
    await captureM6(tester, 'rice');
    await tapKey(tester, 'portion-riceLight');
    expect(find.textContaining('Ước tính · 100 g'), findsOneWidget);
    expect(gateway.writes, isEmpty);
    await tapKey(tester, 'nutrition-log-confirm');
    expect(gateway.writes.single.command.grams.decimal, '100.0000');
    expect(gateway.writes.single.command.portionId, isNull);
  });
  testWidgets(
    '8006 phở preview only, switch recipe and adjust size without a write',
    (tester) async {
      await mobile(tester);
      final gateway = await pump(tester);
      await tester.enterText(
        find.byKey(const Key('nutrition-food-search')),
        'Phở',
      );
      await tester.pumpAndSettle();
      expect(find.text('≈ 291 kcal'), findsOneWidget);
      await captureM6(tester, 'pho-manual');
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Sáng nay ăn 1 tô phở nhỏ');
      expect(find.text('≈ 218 kcal'), findsOneWidget);
      expect(find.textContaining('105 g bánh phở'), findsOneWidget);
      await tester.ensureVisible(find.text('Cách ước tính'));
      await tester.pumpAndSettle();
      await captureM6(tester, 'pho-small');
      await tester.tap(find.text('Cách ước tính'));
      await tester.pumpAndSettle();
      expect(find.textContaining('500 món ăn thông dụng'), findsOneWidget);
      await tapKey(tester, 'pho-size-4');
      await tapKey(tester, 'pho-rare');
      expect(find.text('≈ 276 kcal'), findsOneWidget);
      await tapKey(tester, 'pho-chicken');
      expect(find.text('≈ 343 kcal'), findsOneWidget);
      expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
    },
  );
  testWidgets('8006 large text and small screen keep oil portions editable', (
    tester,
  ) async {
    await mobile(tester);
    tester.view.physicalSize = const Size(320, 740);
    final oil = fixtureFood(39);
    final gateway = await pump(tester, food: oil, largeText: true);
    await tester.enterText(
      find.byKey(const Key('nutrition-food-search')),
      'dầu ô liu',
    );
    await tapKey(tester, 'nutrition-search-submit');
    await tester.ensureVisible(find.text(oil.name));
    await tester.pumpAndSettle();
    await tester.tap(find.text(oil.name));
    await tester.pumpAndSettle();
    await tapKey(tester, 'portion-oilSmall');
    await tapKey(tester, 'portion-step--50');
    expect(find.textContaining('Ước tính · 2,25 g'), findsOneWidget);
    expect(gateway.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    '8006 reviewing eggs first preserves the rice portion and separate consent',
    (tester) async {
      final rice = fixtureFood(16), egg = fixtureFood(4);
      final gateway = await pump(tester);
      gateway.respond = (query, offset) => [query == 'Trứng' ? egg : rice];
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Trưa nay ăn 1 chén cơm và 2 quả trứng');
      await tapKey(tester, 'portion-use-0');
      expect(
        find.textContaining('Ước tính 1/2 món đã chọn khẩu phần · 195,0 kcal'),
        findsOneWidget,
      );
      await tapKey(tester, 'portion-use-1');
      expect(
        find.textContaining('Ước tính 2/2 món đã chọn khẩu phần · 350,0 kcal'),
        findsOneWidget,
      );
      await tapKey(tester, 'nutrition-draft-choice-1');
      await tapKey(tester, 'nutrition-draft-use');
      await tester.tap(find.text(egg.name));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ước tính · 100 g'), findsOneWidget);
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes.single.command.grams.decimal, '100.0000');
      await tapKey(tester, 'nutrition-draft-next-0');
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();
      expect(find.textContaining('Ước tính · 150 g'), findsOneWidget);
      expect(gateway.writes, hasLength(1));
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes, hasLength(2));
      expect(gateway.writes.last.command.grams.decimal, '150.0000');
      expect(
        gateway.writes.every(
          (w) => w.command.mealNumber == 2 && w.command.portionId == null,
        ),
        isTrue,
      );
    },
  );

  testWidgets(
    'unknown fruit portion retains breakfast and requires explicit mass',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(tester, 'Sáng nay ăn hai quả mận');
      expect(find.textContaining('2 quả'), findsWidgets);
      await tapKey(tester, 'nutrition-draft-edit-0');
      final field = find.byKey(const Key('nutrition-draft-grams-0'));
      expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
      expect(find.textContaining('bữa số mấy'), findsNothing);
      await tester.pumpAndSettle();
      await tester.enterText(field, '150,2.3');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
      await tester.enterText(field, '150,25');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('150,25 g · Bữa sáng · 29/11/2026'),
        findsOneWidget,
      );
      expect(gateway.searches, isEmpty);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    'two foods require two choices and two separate manual confirmations',
    (tester) async {
      final gateway = await pump(tester);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(
        tester,
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      expect(find.textContaining('Bữa trưa'), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.textContaining('Tổng khối lượng 250 g'), findsOneWidget);
      await tapKey(tester, 'nutrition-draft-choice-1');
      expect(gateway.searches, isEmpty);
      await tapKey(tester, 'nutrition-draft-use');
      expect(gateway.searches.single.query, 'Ức gà');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(gateway.writes, isEmpty);
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes.single.command.grams.decimal, '100.0000');
      expect(gateway.searches, hasLength(1));
      await tapKey(tester, 'nutrition-draft-next-0');
      expect(gateway.searches.last.query, 'Cơm gạo trắng');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(gateway.writes, hasLength(1));
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes, hasLength(2));
      expect(gateway.writes.last.command.grams.decimal, '150.0000');
      expect(
        gateway.writes.every(
          (write) => !write.command.assistant && write.command.mealNumber == 2,
        ),
        isTrue,
      );
      expect(find.byKey(const Key('nutrition-draft-next-0')), findsNothing);
    },
  );

  testWidgets(
    '8076 Back keeps second choice and asks before dropping both foods',
    (tester) async {
      final gateway = await pump(tester, pushed: true);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(
        tester,
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      await tapKey(tester, 'nutrition-draft-choice-1');
      await tapKey(tester, 'nutrition-draft-use');
      expect(gateway.searches.single.query, 'Ức gà');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('nutrition-log-grams'));
      expect(grams, findsOneWidget);
      Future<void> back() async {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }

      await back();
      expect(find.byType(NutritionAddScreen), findsOneWidget);
      expect(grams, findsNothing);
      expect(find.text('Món kiểm thử'), findsOneWidget);
      await back();
      expect(find.text('Bỏ các món chưa lưu?'), findsOneWidget);
      await tapKey(tester, 'meal-draft-stay');
      expect(find.textContaining('Còn 1 món'), findsWidgets);
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(grams).controller!.text, '100');
      expect(gateway.searches.single.query, 'Ức gà');
      expect(gateway.writes, isEmpty);
      await back();
      await back();
      await tapKey(tester, 'meal-draft-leave');
      expect(find.byType(NutritionAddScreen), findsNothing);
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    '8076 Back keeps rice queued after chicken is explicitly logged',
    (tester) async {
      final gateway = await pump(tester, pushed: true);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(
        tester,
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      await tapKey(tester, 'nutrition-draft-choice-1');
      await tapKey(tester, 'nutrition-draft-use');
      expect(gateway.searches.single.query, 'Ức gà');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes.single.command.grams.decimal, '100.0000');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Bỏ các món chưa lưu?'), findsOneWidget);
      await tapKey(tester, 'meal-draft-stay');
      await tapKey(tester, 'nutrition-draft-next-0');
      expect(gateway.searches.last.query, 'Cơm gạo trắng');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('nutrition-log-grams'));
      expect(tester.widget<TextField>(grams).controller!.text, '150');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(grams, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapKey(tester, 'meal-draft-leave');
      expect(find.byType(NutritionAddScreen), findsNothing);
      expect(gateway.writes.single.command.grams.decimal, '100.0000');
    },
  );
  testWidgets(
    '8077 Back preserves edited grams on reselecting the same draft food',
    (tester) async {
      final gateway = await pump(tester, pushed: true);
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(
        tester,
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      await tapKey(tester, 'nutrition-draft-choice-1');
      await tapKey(tester, 'nutrition-draft-use');
      expect(gateway.searches.single.query, 'Ức gà');
      final result = find.text('Món kiểm thử');
      await tester.tap(result);
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('nutrition-log-grams'));
      String value() => tester.widget<TextField>(grams).controller!.text;
      expect(value(), '100');
      await tester.enterText(grams, '102');
      await tester.pumpAndSettle();
      expect(value(), '102');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(grams, findsNothing);
      expect(result, findsOneWidget);
      expect(gateway.writes, isEmpty);
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(gateway.searches.single.query, 'Ức gà');
      expect(gateway.writes, isEmpty);
      expect(value(), '102');
    },
  );

  testWidgets(
    '8077 Back does not transfer edited grams to another result with the same name',
    (tester) async {
      final gateway = await pump(tester, pushed: true);
      gateway.respond = (_, _) => [
        testFood(),
        testFood('30000000-0000-4000-8000-000000000005'),
      ];
      await tapKey(tester, 'nutrition-draft-open');
      await draftText(
        tester,
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      await tapKey(tester, 'nutrition-draft-choice-1');
      await tapKey(tester, 'nutrition-draft-use');
      final results = find.text('Món kiểm thử');
      expect(results, findsNWidgets(2));
      await tester.tap(results.first);
      await tester.pumpAndSettle();
      final grams = find.byKey(const Key('nutrition-log-grams'));
      await tester.enterText(grams, '102');
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(grams).controller!.text, '102');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.ensureVisible(results.last);
      await tester.pumpAndSettle();
      await tester.tap(results.last);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(grams).controller!.text, '100');
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets('8077 Back protects unparsed text when returning to search', (
    tester,
  ) async {
    final gateway = await pump(tester, pushed: true);
    await tapKey(tester, 'nutrition-draft-open');
    final sentence = find.byKey(const Key('nutrition-draft-sentence'));
    const text = 'Trưa nay mình ăn cơm với';
    await tester.enterText(sentence, text);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nutrition-food-search')), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Bỏ các món chưa lưu?'), findsOneWidget);
    await tapKey(tester, 'meal-draft-stay');
    await tapKey(tester, 'nutrition-draft-open');
    expect(tester.widget<TextField>(sentence).controller!.text, text);
    expect(gateway.searches, isEmpty);
    expect(gateway.writes, isEmpty);
  });
  testWidgets('two draft foods go to the same single snack', (tester) async {
    final gateway = await pump(tester);
    await tapKey(tester, 'nutrition-draft-open');
    await draftText(
      tester,
      'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
    );
    await tapKey(tester, 'nutrition-draft-meal');
    expect(find.byType(PopupMenuItem<int>), findsNWidgets(4));
    await tester.tap(find.byKey(const Key('nutrition-draft-meal-0')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'nutrition-draft-choice-1');
    await tapKey(tester, 'nutrition-draft-use');
    for (final index in [0, 1]) {
      if (index == 1) await tapKey(tester, 'nutrition-draft-next-0');
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(gateway.writes, hasLength(index));
      await tapKey(tester, 'nutrition-log-confirm');
      expect(gateway.writes, hasLength(index + 1));
      expect(gateway.writes.last.command.mealNumber, isNull);
    }
    expect(gateway.writes.map((w) => w.command.key).toSet(), hasLength(2));
  });

  testWidgets('8007 recipe saves and reopens a private ingredient', (
    tester,
  ) async {
    final gateway = await pump(tester);
    await tapKey(tester, 'recipe-open');
    await tapKey(tester, 'recipe-new');
    await tapKey(tester, 'recipe-add');
    await tester.enterText(find.byKey(const Key('recipe-search')), 'Món');
    await tapKey(tester, 'recipe-search-submit');
    final food = find.text('Món kiểm thử');
    await tester.ensureVisible(food);
    await tester.pumpAndSettle();
    await tester.tap(food);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recipe-grams')), '120');
    await tester.pumpAndSettle();
    await tapKey(tester, 'recipe-apply');
    await tester.enterText(find.byKey(const Key('recipe-name')), 'Cốc riêng');
    await tester.pumpAndSettle();
    await tapKey(tester, 'recipe-save');
    await tapKey(tester, 'recipe-back');
    await tapKey(tester, 'recipe-open');
    final saved = find.text('Cốc riêng');
    await tester.ensureVisible(saved);
    await tester.pumpAndSettle();
    await tester.tap(saved);
    await tester.pumpAndSettle();
    await tapKey(tester, 'recipe-modify');
    await tapKey(tester, 'recipe-more');
    await tapKey(tester, 'recipe-save');
    await tapKey(tester, 'recipe-back');
    await tapKey(tester, 'recipe-open');
    expect(saved, findsOneWidget);
    await tester.ensureVisible(saved);
    await tester.pumpAndSettle();
    await tester.tap(saved);
    await tester.pumpAndSettle();
    expect(find.text('1 phần ăn'), findsOneWidget);
    expect(gateway.writes, isEmpty);
    await tapKey(tester, 'recipe-confirm');
    expect(gateway.writes.single.command.kind, 'user');
    expect(gateway.writes.single.command.grams.decimal, '60.0000');
  });
}
