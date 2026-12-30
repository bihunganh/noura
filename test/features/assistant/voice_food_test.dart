import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/assistant/application/voice_food.dart';

void main() {
  for (final item in {
    'một': 1,
    'mười': 10,
    'mười lăm': 15,
    'hai mươi mốt': 21,
    'năm mươi': 50,
    'một trăm': 100,
    'một trăm lẻ năm': 105,
    'một trăm linh sáu': 106,
    'một trăm năm mươi': 150,
    'hai trăm ba mươi lăm': 235,
    'chín trăm chín mươi chín': 999,
  }.entries) {
    test('Spoken exact quantity ${item.value}', () {
      final r = FoodTranscript.parse(
        'Thêm ${item.key} gam cơm gạo trắng nấu chín vào bữa hai hôm nay.',
        DateTime(2026, 12, 13),
      );
      expect(r.input?.meal, 2);
      expect(r.input?.grams.decimal, '${item.value}.0000');
      expect(r.input?.query, 'com gao trang nau chin');
    });
  }
  for (final phrase in [
    'một trăm năm',
    'một năm mươi',
    'một rưỡi',
    'năm gam cơm và hai',
    'một bát',
    'một [unk]',
    'hai trăm ba',
    'không',
    'một ngàn năm',
  ]) {
    test('Spoken ambiguous $phrase rejected', () {
      expect(
        FoodTranscript.parse(
          'Thêm $phrase gam cơm vào bữa hai hôm nay',
          DateTime(2026, 12, 13),
        ).input,
        isNull,
      );
    });
  }
  test('Resolve named meals while keeping invalid slots blocked', () {
    final today = DateTime(2026, 12, 13);
    expect(
      FoodTranscript.parse(
        'Thêm một trăm gam cơm vào bữa trưa hôm nay',
        today,
      ).input?.meal,
      2,
    );
    expect(
      FoodTranscript.parse(
        'Thêm một trăm gam cơm vào bữa chín hôm nay',
        today,
      ).input,
      isNull,
    );
    expect(
      FoodTranscript.parse(
        'Thêm 100 gam [unk] vào bữa hai hôm nay',
        today,
      ).input,
      isNull,
    );
    expect(
      FoodTranscript.parse(
        'Thêm 100 gam cơm vào bữa số tám hôm qua',
        today,
      ).input?.day,
      '2026-12-12',
    );
  });
  final voice =
      (jsonDecode(File('docs/m5/M5_BENCHMARK_V01.json').readAsStringSync())
              as List)
          .where((c) => c['id'].startsWith('V-'))
          .take(16)
          .toList();
  for (var i = 0; i < voice.length; i++) {
    test('Transcript only ${voice[i]["id"]} (not STT or server)', () {
      final parsed = FoodTranscript.parse(
        voice[i]['input'],
        DateTime(2026, 12, 1),
      );
      // M6 UX04-06 explicitly supersede the meal-number question in V-01.
      if ({0, 1, 2, 3, 4, 5, 6, 8}.contains(i)) {
        expect(parsed.input, isNotNull);
        expect(parsed.input!.day, i == 6 ? '2026-11-30' : '2026-12-01');
        expect(
          parsed.input!.meal,
          {0: 2, 1: 2, 2: 1, 3: 3, 4: 1, 5: null, 6: 2, 8: 2}[i],
        );
        expect(
          parsed.input!.grams.decimal,
          [
            '150.0000',
            '150.0000',
            '100.0000',
            '200.0000',
            '50.0000',
            '120.0000',
            '10.0000',
            '',
            '150.0000',
          ][i],
        );
      } else {
        expect(parsed.input, isNull);
      }
    });
  }
  for (final q in [
    '-1 g cơm',
    '1.12345 g cơm',
    '0 g cơm',
    '20 ml dầu',
    '200 g cơm và thịt',
    '5001 g gà',
  ]) {
    test(
      'No automatic conversion for $q',
      () => expect(
        FoodTranscript.parse(
          'Thêm $q vào bữa 1 hôm nay',
          DateTime(2026, 12, 1),
        ).input,
        isNull,
      ),
    );
  }
}
