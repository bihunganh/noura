import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const date = '2026-12-01', owner = 'synthetic';
  late SupabaseClient client;
  int requests = 0;
  var count = 2;
  var rows = <Map<String, Object?>>[];
  Future<void> bind(String id) => client.auth.setInitialSession(
    jsonEncode({
      'access_token': 'synthetic-test-$id',
      'token_type': 'bearer',
      'user': {'id': id},
    }),
  );
  setUp(() async {
    requests = 0;
    count = 2;
    rows = [
      for (final id in ['a', 'b'])
        {
          'id': id,
          'user_id': owner,
          'diary_date': date,
          'meal_kind': 'meal',
          'meal_number': 1,
          'quantity_grams': '100.0000',
          'food_name_snapshot': 'Test',
          'calories_snapshot': '3.1250',
          'carbohydrate_snapshot': '1.0000',
          'protein_snapshot': '0.0000',
          'fat_snapshot': '0.0000',
          'updated_at': '2026-12-01T01:00:00+00:00',
        },
    ];
    client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((request) async {
        requests++;
        expect(request.method, 'GET');
        expect(request.url.path, '/rest/v1/food_log_entries');
        expect(request.url.queryParameters['user_id'], 'eq.$owner');
        expect(request.url.queryParameters['diary_date'], 'eq.$date');
        expect(request.url.queryParameters['select'], contains('updated_at'));
        expect(request.headers['prefer'], contains('count=exact'));
        return http.Response(
          jsonEncode(rows),
          200,
          request: request,
          headers: {
            'content-type': 'application/json',
            'content-range': rows.isEmpty
                ? '*/$count'
                : '0-${rows.length - 1}/$count',
          },
        );
      }),
    );
    await bind(owner);
  });
  tearDown(() async {
    await client.dispose();
  });
  test(
    'one exact response backs every page and expires with the original session',
    () async {
      final source = SupabaseNutritionDiarySource(client);
      final receipt = await source.captureDay(owner, date);
      expect(receipt.count, 2);
      expect(receipt.observed.isUtc, isTrue);
      expect(receipt.current(), isTrue);
      rows.clear();
      final session = NutritionDiarySession(owner);
      final result = await NutritionDiaryReader(
        source: source,
        currentSession: () => session,
      ).readDay(session: session, date: date);
      expect(result.groups.values.expand((g) => g).length, 2);
      expect(requests, 1);
      await bind('B');
      expect(receipt.current, throwsA(isA<NutritionDiaryReadFailure>()));
      expect(requests, 1);
    },
  );
  test('truncated response is never a usable receipt', () async {
    count = 3;
    await expectLater(
      SupabaseNutritionDiarySource(client).captureDay(owner, date),
      throwsA(isA<NutritionDiaryReadFailure>()),
    );
    expect(requests, 1);
  });
  test('a verified empty day is available with a zero count', () async {
    count = 0;
    rows.clear();
    final receipt = await SupabaseNutritionDiarySource(
      client,
    ).captureDay(owner, date);
    expect(receipt.count, 0);
    expect(receipt.revision, isNotEmpty);
    expect(requests, 1);
  });
}
