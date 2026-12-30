import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';

void main() {
  final today = DateTime(2026, 11, 29);
  DiaryFoodSentence parse(String text) => DiaryFoodSentence.parse(
    text,
    today: today,
    defaultMeal: 4,
    defaultDay: '2026-11-21',
  );

  test('Vietnamese metric units shift digits without binary rounding', () {
    for (final example in {
      'không phẩy hai kilogram khoai lang luộc bỏ vỏ': '200.0000',
      'một lạng rưỡi thịt bò': '150.0000',
      'cơm 2 lạng': '200.0000',
      'hai lạng rưỡi ức gà': '250.0000',
      'thịt gà 0,125 ký': '125.0000',
      '0.1234567kg gạo': '123.4567',
      'nửa ký thịt bò': '500.0000',
      'một ki lô chuối': '1000.0000',
      'gạo 0,000001 lạng': '0.0001',
      'cơm 5 kg': '5000.0000',
    }.entries) {
      expect(
        parse(example.key).items.single.grams!.decimal,
        example.value,
        reason: example.key,
      );
    }
    for (final invalid in [
      '0.00000001 kg cơm',
      '5,0000001kg gạo',
      '1.00001 g phở',
      '0 kg táo',
    ]) {
      expect(() => parse(invalid), throwsFormatException, reason: invalid);
    }
  });

  test(
    'natural query prefixes match catalog names without preselecting a preparation',
    () {
      final manifest =
          jsonDecode(
                File('data/food_catalog/manifest.v1.json').readAsStringSync(),
              )
              as Map<String, dynamic>;
      final names = [
        for (final item in manifest['items'] as List)
          item['display_name'] as String,
      ];
      final draft = parse(
        'Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà',
      );
      expect(
        names.where(
          (n) => n.startsWith(diaryFoodLookup(draft.items.first.query)),
        ),
        isNotEmpty,
      );
      expect(
        names
            .where((n) => n.startsWith(diaryFoodLookup(draft.items.last.query)))
            .length,
        greaterThanOrEqualTo(2),
      );
      expect(diaryFoodAlias('cơm trắng'), 'Cơm gạo trắng');
      expect(diaryFoodAlias('com trang'), 'Cơm gạo trắng');
      expect(diaryFoodAlias('Cơm gạo trắng'), isNull);
    },
  );

  test('a named meal is resolved immediately and can still be corrected', () {
    final basic = parse('Trưa nay ăn 150g cơm và 100g ức gà');
    expect(basic.meal, 2);
    expect(basic.items.map((r) => r.grams!.decimal), ['150.0000', '100.0000']);
    final draft = parse('Trưa nay mình ăn cơm trắng 150 gam với 100 gam ức gà');
    expect(draft.day, '2026-11-29');
    expect(draft.meal, 2);
    expect(draft.items.map((item) => item.label), ['cơm trắng', 'ức gà']);
    expect(draft.resolve(0, today: today).meal, 2);
    final first = draft.resolve(0, today: today, chosenMeal: 3);
    expect(first.query, 'com trang');
    expect(first.grams.decimal, '150.0000');
    expect(first.meal, 3);
    expect(
      draft.resolve(1, today: today, chosenMeal: 3).grams.decimal,
      '100.0000',
    );
  });

  test(
    'Vietnamese time, explicit meals and contextual defaults are distinct',
    () {
      for (final example in {
        'Sáng nay ăn 2 quả trứng': (1, '2026-11-29', 'trung'),
        'Tối qua ăn 200g khoai lang': (3, '2026-11-28', 'khoai lang'),
        'Sáng nay mình ăn 2 quả trứng': (1, '2026-11-29', 'trung'),
        'Trua nay toi an 150g com trang': (2, '2026-11-29', 'com trang'),
        'Tối qua mình ăn 200g khoai lang': (3, '2026-11-28', 'khoai lang'),
        'Toi qua minh an mot lang thit ga': (3, '2026-11-28', 'thit ga'),
        'Ăn vặt một quả chuối': (0, '2026-11-21', 'chuoi'),
        'Ăn xế chiều một lát bánh mì': (0, '2026-11-21', 'banh mi'),
        'Bua xe chieu nay 50g chuoi': (0, '2026-11-29', 'chuoi'),
        'Tôi vừa ăn 100g rau xào tỏi': (0, '2026-11-21', 'rau xao toi'),
        'Toi vua uong mot hop sua': (0, '2026-11-21', 'sua'),
      }.entries) {
        final DiaryFoodSentence draft;
        try {
          draft = parse(example.key);
        } on FormatException catch (e) {
          fail('${example.key} — ${e.message}');
        }
        expect(
          (draft.meal, draft.day, draft.items.single.query),
          example.value,
          reason: example.key,
        );
      }
      expect(parse('An vat 50g tao').resolve(0, today: today).meal, isNull);
      expect(
        () => parse('Ăn xế chiều'),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'asks for missing food',
            contains('Bữa phụ'),
          ),
        ),
      );
      for (var i = 1; i <= 8; i++) {
        expect(
          parse('Bữa $i ăn 100g cơm').resolve(0, today: today).meal,
          i <= 3 ? i : null,
        );
      }
    },
  );

  test(
    'Missing name asks for the food, explicit preparation expands only search',
    () {
      expect(() => parse('Hai quả.'), throwsFormatException);
      expect(
        diaryFoodLookup('ức gà bỏ da nướng chín'),
        'Ức gà bỏ da, không xương, nướng chín',
      );
    },
  );
  test('Spoken millilitres stay a volume', () {
    for (final unit in ['mililít', 'mi li lít', 'ml']) {
      final drink = parse(
        'hai trăm năm mươi $unit sữa đậu nành không đường.',
      ).items.single;
      expect(drink.portion, '250 ml');
      expect(drink.grams, isNull);
    }
  });
  test('common portions survive parsing without implying a weight', () {
    for (final example in {
      'một tô phở bò': ('1 tô', 'phở bò'),
      'một bát bún bò': ('1 bát', 'bún bò'),
      'một suất cơm tấm': ('1 suất', 'cơm tấm'),
      'một ổ bánh mì thịt': ('1 ổ', 'bánh mì thịt'),
      'mình vừa uống một hộp sữa': ('1 hộp', 'sữa'),
      'hai quả chuối': ('2 quả', 'chuối'),
      '1 hộp sữa chua': ('1 hộp', 'sữa chua'),
      'chuối 2 trái': ('2 trái', 'chuối'),
      '1,5 chén cơm': ('1,5 chén', 'cơm'),
      'sữa 250ml': ('250 ml', 'sữa'),
      'nửa ly nước cam': ('nửa ly', 'nước cam'),
      '0,5 lít sữa': ('0,5 lít', 'sữa'),
    }.entries) {
      final item = parse(example.key).items.single;
      expect((item.portion, item.label), example.value, reason: example.key);
      expect(item.grams, isNull, reason: example.key);
    }
    for (final unit in [
      'cái',
      'miếng',
      'lát',
      'đĩa',
      'ly',
      'cốc',
      'gói',
      'muỗng',
      'thìa',
    ]) {
      expect(
        parse('2 $unit bánh').items.single.portion,
        '2 $unit',
        reason: unit,
      );
    }
    final lunch = parse('Trưa ăn một chén cơm với hai quả trứng');
    expect(lunch.items.map((food) => food.portion), ['1 chén', '2 quả']);
    final both = parse('Sáng nay ăn hai quả trứng 120g').items.single;
    expect(both.portion, '2 quả');
    expect(both.grams!.decimal, '120.0000');
  });

  test('a mixed draft only resolves items with explicit mass', () {
    final lunch = parse(
      'Trưa nay mình ăn 150g cơm trắng, 100g ức gà, 2 quả trứng và rau luộc.',
    );
    expect(lunch.items.map((food) => food.label), [
      'cơm trắng',
      'ức gà',
      'trứng',
      'rau luộc',
    ]);
    expect(lunch.resolve(0, today: today).grams.decimal, '150.0000');
    expect(lunch.resolve(1, today: today).grams.decimal, '100.0000');
    expect(lunch.items[2].portion, '2 quả');
    expect(lunch.items[3].portion, isNull);
    for (final i in [2, 3]) {
      expect(() => lunch.resolve(i, today: today), throwsFormatException);
    }
    final edit = DiaryFoodItem.description('3 quả trứng luộc');
    expect(edit.portion, '3 quả');
    expect(
      lunch.resolve(2, today: today, edited: edit, grams: '123,5').query,
      'trung luoc',
    );
    for (final invalid in [
      '100g rau',
      'cơm và gà',
      'cơm bữa tối',
      'hôm qua cơm',
      '',
    ]) {
      expect(
        () => DiaryFoodItem.description(invalid),
        throwsFormatException,
        reason: invalid,
      );
    }
  });

  test(
    'counts, unspecified amounts and non-gram measures need clarification',
    () {
      for (final sentence in [
        'sáng nay ăn hai quả chuối',
        'hôm qua ăn phở',
        'mình ăn 2 bát cơm',
        'cơm 1 bát',
        '50 ml sữa',
        'trứng',
        '100 chuối',
      ]) {
        final draft = parse(sentence);
        expect(draft.items.single.grams, isNull, reason: sentence);
        expect(
          () => draft.resolve(0, today: today, chosenMeal: 1),
          throwsFormatException,
          reason: sentence,
        );
        expect(
          draft
              .resolve(0, today: today, grams: '151,25', chosenMeal: 1)
              .grams
              .decimal,
          '151.2500',
        );
      }
      expect(parse('sáng nay ăn hai quả chuối').items.single.label, 'chuối');
      expect(parse('hôm qua ăn phở').day, '2026-11-28');
      expect(parse('hôm qua ăn phở').items.single.query, 'pho');
    },
  );

  test('numbered snack drafts and multiple foods use a single snack', () {
    for (var n = 4; n <= 8; n++) {
      final draft = parse('Bữa $n: chuối 100g và cơm 75g');
      expect(draft.meal, 0);
      expect(draft.resolve(0, today: today).meal, isNull);
      expect(draft.resolve(1, today: today, chosenMeal: n).meal, isNull);
      expect(draft.resolve(1, today: today, chosenMeal: 3).meal, 3);
    }
    final eggs = parse('Bữa phụ 2 quả trứng');
    expect(eggs.meal, 0);
    expect(eggs.items.single.query, 'trung');
  });

  test('Vietnamese numeric words, exact dates, snack and selected day', () {
    final spoken = parse('Thêm một trăm gam cơm vào bữa trưa hôm qua');
    expect(spoken.day, '2026-11-28');
    expect(spoken.items.single.grams!.decimal, '100.0000');
    final selected = parse('125,5 g chuối chín').resolve(0, today: today);
    expect(selected.meal, isNull);
    expect(selected.day, '2026-11-21');
    expect(selected.query, 'chuoi chin');
    expect(selected.grams.decimal, '125.5000');
    final dated = parse(
      'Bữa phụ ngày 1/11/2026, mình ăn chuối 99g',
    ).resolve(0, today: today);
    expect(dated.meal, isNull);
    expect(dated.day, '2026-11-01');
    expect(dated.query, 'chuoi');
  });

  test(
    'commas in decimals are not list separators; separate lines and meals',
    () {
      final draft = parse('Bữa 2: cơm 100,25g, trứng 65g\n50 g đậu hũ');
      expect(draft.meal, 2);
      expect(draft.items.map((item) => item.grams!.decimal), [
        '100.2500',
        '65.0000',
        '50.0000',
      ]);
      final partial = parse('150g cơm và trứng');
      expect(partial.items.last.grams, isNull);
      expect(() => partial.resolve(1, today: today), throwsFormatException);
    },
  );

  test(
    'ambiguous quantities, meals, invalid dates and commands fail closed',
    () {
      for (final text in [
        '-1 g cơm',
        '0 gam cơm',
        '2,2.5 g cơm',
        '10g cơm 20g',
        '150 g cơm bữa 9',
        '200g thịt 30g trứng',
        'hôm nay 2 g cơm hôm qua',
        '100 g cơm bữa 1, bữa 2 100 g thịt',
        'ngày 30/11/2026 ăn 100 g cơm',
        'ngày 31/11/2026 ăn 100 g cơm',
        '100 g chuối ngày mai',
        'Mình chưa ăn sáng',
        'mình không ăn 100 g cơm',
        'xóa 200g đậu',
        '100 g [unk]',
        'Không uống 200 ml sữa',
        'Mai ăn 100g cơm',
        'Tối nay mình sẽ ăn 100g cơm',
        'Mình định uống 1 ly sữa',
        'Sáng nay mình ăn 100g cơm trưa ăn 100g thịt',
        'Tối qua ăn 100g cơm hôm nay',
        'Tôi ăn 100g cơm và tập ngực',
        'Uống 1 ly sữa được không?',
        'Chiều ăn 100g cơm',
        '0 quả trứng',
        'Mai 150 g cơm',
        'Ăn 100g cơm được không',
        'Mình chưa hề ăn 100g cơm',
        'Mình chuẩn bị ăn 100g cơm',
        '100g 150 cơm',
      ]) {
        expect(() => parse(text), throwsFormatException, reason: text);
      }
    },
  );
}
