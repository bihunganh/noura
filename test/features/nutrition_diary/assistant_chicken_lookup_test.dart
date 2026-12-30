import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';

import '../../helpers/auth_fakes.dart';
import 'nutrition_add_controller_test.dart' show AddGateway;
import 'portion_reference_test.dart' show fixtureFood;

void main() {
  test('8080 dictation pauses only join a standalone cooking method', () {
    List<DiaryFoodItem> parse(String text) => DiaryFoodSentence.parse(
      text,
      today: DateTime(2026, 12, 20),
      defaultDay: '2026-12-20',
      defaultMeal: 2,
    ).items;
    final two = parse('200g ức gà bỏ ra, nướng chín, 50,5g cơm.');
    expect(two.first.label, 'ức gà bỏ ra nướng chín');
    expect(two.first.grams!.decimal, '200.0000');
    expect(two.last.grams!.decimal, '50.5000');
    expect(two, hasLength(2));
    expect(parse('200g ức gà bỏ da, nướng chín và 10g rau'), hasLength(2));
    expect(parse('200g ức gà bỏ da, nướng chín 100g'), hasLength(2));
    expect(parse('200g ức gà bỏ da, nướng chín cá hồi'), hasLength(2));
    expect(parse('200g ức gà bỏ da, 100g cá nướng chín'), hasLength(2));
  });
  test('8084 V22 raw fish lookup is suggestion only', () {
    for (final text in [
      'cá hổi đại tây dương nuôi sống',
      'cá hồi Đại Tây Dương nuôi sống',
    ]) {
      expect(diaryFoodLookup(text), 'Cá hồi Đại Tây Dương nuôi, sống');
    }
    for (final t in [
      'cá hồi nuôi chín',
      'cá hổi sốt',
      'bức ức gà có da nướng chín',
      'ức gà tây bỏ da nướng chín',
      'cá hồi sống sốt bơ',
    ]) {
      expect(diaryFoodLookup(t), t);
    }
  });
  test('8085 preserve cooking distinctions when expanding rice search', () {
    expect(diaryFoodLookup('cơm gạo trắng nấu chín'), 'Cơm gạo trắng');
    expect(diaryFoodLookup('com trang nau chin'), 'Cơm gạo trắng');
    for (final other in [
      'com trang nau chin voi dau',
      'gao trang song',
      'com rang',
      'com ga',
      'cá hồi sốt bơ',
    ]) {
      expect(diaryFoodLookup(other), other);
    }
  });
  test('Exact draft-only oat recovery avoids ambiguous products', () {
    expect(diaryFoodAlias('yến mạch cán dẹp'), isNull);
    for (final value in [
      'yến mạch',
      'yến mạch cán dẹp với sữa',
      'yến mạch ăn liền',
      'yến mạch cán dẹp có đường',
      'yến mạch cán dẹt',
    ]) {
      expect(diaryFoodLookup(value), value);
    }
  });
  for (final phrase in [
    'Sáng nay ăn 50g yến mạch cán dẹp.',
    'Sang nay an 50g yen mach can dep',
  ]) {
    testWidgets(
      'V13 recovery suggests real catalog candidate only after choice: $phrase',
      (t) async {
        final oats = fixtureFood(18);
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'fixture'),
          onboardingComplete: true,
        );
        final gateway = AddGateway();
        gateway.respond = (query, offset) =>
            query == 'Yến mạch cán dẹt' ? [oats] : [];
        final scope = ProviderContainer(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            nutritionFoodGatewayProvider.overrideWithValue(gateway),
            nutritionDiaryClockProvider.overrideWithValue(
              () => DateTime(2026, 12, 20, 12),
            ),
          ],
        );
        addTearDown(() async {
          scope.dispose();
          await auth.dispose();
        });
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: scope,
            child: MaterialApp(
              theme: NouraTheme.light,
              home: const NutritionAddScreen(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        final editor = find.byKey(const Key('nutrition-draft-open'));
        final sentence = find.byKey(const Key('nutrition-draft-sentence'));
        final grams = find.byKey(const Key('nutrition-log-grams'));
        await tap(editor);
        await t.enterText(sentence, phrase);
        await t.pumpAndSettle();
        await tap(find.byKey(const Key('nutrition-draft-parse')));
        expect(
          find.textContaining('50 g · Bữa sáng · 20/12/2026'),
          findsOneWidget,
        );
        expect(gateway.searches, isEmpty);
        expect(gateway.writes, isEmpty);
        await tap(find.byKey(const Key('nutrition-draft-use')));
        expect(gateway.searches.single.query, 'Yến mạch cán dẹt');
        expect(grams, findsNothing);
        expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
        expect(gateway.writes, isEmpty);
        await tap(find.text(oats.name).last);
        expect(find.textContaining('Bữa sáng'), findsWidgets);
        expect(find.textContaining('20/12/2026'), findsWidgets);
        expect(t.widget<TextField>(grams).controller!.text, '50');
        expect(gateway.writes, isEmpty);
        await tap(find.byKey(const Key('nutrition-change-food')));
        await tap(editor);
        expect(t.widget<TextField>(sentence).controller!.text, phrase);
        expect(gateway.writes, isEmpty);
      },
    );
  }
  for (final phrase in [
    'Chưa nay thêm 200g ức gà bò ra nướng chín.',
    'Chưa nay ăn 200 g ức gà bỏ da nướng chín.',
    'Trưa nay thêm 200g bức ức gà bò ra, nướng chín.',
    'Trưa nay thêm 200g bức ức gà bỏ da nướng chín.',
    'Trưa nay thêm 200g ức gà bỏ ra, nướng chín.',
    'Trưa nay thêm 200g ức gà bỏ da, nướng chín.',
    'Trưa nay thêm 200g ức gà bỏ ra nướng chín.',
    'Trưa nay thêm hai trăm gam ức gà bỏ da nướng chín.',
  ]) {
    testWidgets(
      'V18 suggests real catalog candidate only after choice: $phrase',
      (t) async {
        final chicken = fixtureFood(2);
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'fixture'),
          onboardingComplete: true,
        );
        final gateway = AddGateway();
        gateway.respond = (query, offset) =>
            query == chicken.name || query == 'uc ga' ? [chicken] : [];
        final scope = ProviderContainer(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            nutritionFoodGatewayProvider.overrideWithValue(gateway),
            nutritionDiaryClockProvider.overrideWithValue(
              () => DateTime(2026, 12, 20, 12),
            ),
          ],
        );
        addTearDown(() async {
          scope.dispose();
          await auth.dispose();
        });
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: scope,
            child: MaterialApp(
              theme: NouraTheme.light,
              home: const NutritionAddScreen(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Future<void> tap(Finder f) async {
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        final editor = find.byKey(const Key('nutrition-draft-open'));
        final sentence = find.byKey(const Key('nutrition-draft-sentence'));
        final grams = find.byKey(const Key('nutrition-log-grams'));
        await tap(editor);
        await t.enterText(sentence, phrase);
        await t.pumpAndSettle();
        if (phrase.startsWith('Chưa nay')) {
          await tap(find.byKey(const Key('nutrition-draft-parse')));
          expect(find.byKey(const Key('nutrition-draft-use')), findsNothing);
          expect(gateway.searches, isEmpty);
          expect(gateway.writes, isEmpty);
          await tap(find.byKey(const Key('draft-correct-lunch')));
          expect(
            t.widget<TextField>(sentence).controller!.text,
            phrase.replaceFirst('Chưa', 'Trưa'),
          );
          expect(gateway.searches, isEmpty);
        }
        await tap(find.byKey(const Key('nutrition-draft-parse')));
        expect(
          find.textContaining('200 g · Bữa trưa · 20/12/2026'),
          findsOneWidget,
        );
        expect(gateway.searches, isEmpty);
        expect(gateway.writes, isEmpty);
        await tap(find.byKey(const Key('nutrition-draft-use')));
        expect(gateway.searches.single.query, chicken.name);
        expect(grams, findsNothing);
        expect(find.byKey(const Key('nutrition-log-confirm')), findsNothing);
        expect(gateway.writes, isEmpty);
        if (phrase.contains('bức')) {
          await t.enterText(
            find.byKey(const Key('nutrition-food-search')),
            'uc ga',
          );
          await t.pumpAndSettle();
          await tap(find.byKey(const Key('nutrition-search-submit')));
          expect(gateway.writes, isEmpty);
        }
        await tap(find.text(chicken.name).last);
        expect(find.textContaining('Bữa trưa'), findsWidgets);
        expect(find.textContaining('20/12/2026'), findsWidgets);
        expect(t.widget<TextField>(grams).controller!.text, '200');
        expect(gateway.writes, isEmpty);
        await tap(find.byKey(const Key('nutrition-change-food')));
        await tap(editor);
        expect(
          t.widget<TextField>(sentence).controller!.text,
          phrase.replaceFirst('Chưa nay', 'Trưa nay'),
        );
        expect(gateway.writes, isEmpty);
      },
    );
  }
  test(
    'V18 no manual alias or changes to unspecified or different preparations',
    () {
      expect(diaryFoodAlias('ức gà bỏ ra nướng chín'), isNull);
      for (final query in [
        'uc ga bo ra',
        'uc ga bo ra song',
        'uc ga bo ra nuong chin voi sot',
        'uc ga co da nuong chin',
      ]) {
        expect(diaryFoodLookup(query), query);
      }
    },
  );
}
