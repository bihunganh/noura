import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/application/diary_food_sentence.dart';
import 'synthetic_preview.dart';

void main() {
  final data = Uint8List(8044)..[0] = 82;
  final digest = sha256.convert(data).toString();
  final item = <String, dynamic>{
    'spoken_name': 'trứng',
    'quantity': 2,
    'unit': 'quả',
    'sets': null,
    'reps': null,
    'weight_kg': null,
    'load_mode': null,
  };
  final answer = <String, dynamic>{
    'version': 1,
    'transcript': 'Trưa nay ăn hai quả trứng.',
    'intent': 'log_food',
    'items': [item],
    'meal': 'lunch',
    'date_reference': 'today',
    'needs_clarification': [],
  };
  var calls = 0;
  var active = true;
  late Uint8List buffer;
  Future<Preview> run({
    Object? json,
    int code = 200,
    bool consent = true,
    String? expected,
    bool expire = false,
    bool offline = false,
  }) => previewSample(
    synthetic: data,
    approvedDigest: expected ?? digest,
    consent: consent,
    current: () => active,
    workout: false,
    send: (bytes) async {
      calls++;
      buffer = bytes;
      expect(bytes, data);
      if (expire) active = false;
      if (offline) throw Exception();
      return (status: code, body: json ?? answer);
    },
  );
  setUp(() {
    active = true;
    calls = 0;
  });
  test(
    'Explicit consent, current session and digest before any post',
    () async {
      expect((await run(consent: false)).text, isNull);
      expect((await run(expected: 'bad')).text, isNull);
      active = false;
      expect((await run()).text, isNull);
      expect(calls, 0);
    },
  );
  test(
    'One audio POST, editable text through real local parser, no write',
    () async {
      final result = await run();
      expect(result.hint, isNull);
      expect(buffer.every((x) => x == 0), isTrue);
      expect(data.first, 82);
      final edited = DiaryFoodSentence.parse(
        result.text!.replaceFirst('hai', 'ba'),
        today: DateTime(2026, 12, 18),
        defaultDay: '2026-12-17',
        defaultMeal: 3,
      );
      expect(
        (edited.day, edited.meal, edited.items.single.portion),
        ('2026-12-18', 2, '3 quả'),
      );
      expect(calls, 1);
    },
  );
  test(
    'No late account data, executable fields, wrong intent or hidden IDs',
    () async {
      for (final changed in [
        {'intent': 'log_workout'},
        {'execute': true},
        {
          'items': [
            {...item, 'id': 9},
          ],
        },
        {'version': 2},
        {'items': []},
        {
          'needs_clarification': ['execute'],
        },
      ]) {
        expect((await run(json: {...answer, ...changed})).text, isNull);
      }
      expect((await run(expire: true)).text, isNull);
    },
  );
  test('Missing fields remain editable', () async {
    final r = await run(
      json: {
        ...answer,
        'transcript': 'Trứng',
        'items': [
          {...item, 'quantity': null, 'unit': null},
        ],
        'needs_clarification': ['quantity', 'unit'],
      },
    );
    expect(r.text, 'Trứng');
    expect(r.hint, contains('Bổ sung'));
  });
  test('Quota, network, unclear, session, outage have no auto-retry', () async {
    for (final code in [401, 403, 422, 429, 503, 502]) {
      final r = await run(code: code);
      expect(r.text, isNull);
      expect(r.hint, isNotEmpty);
      if (code == 429) expect(r.hint, contains('hết lượt'));
    }
    expect((await run(offline: true)).hint, contains('kết nối'));
    expect(calls, 7);
  });
}
