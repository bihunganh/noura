import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const a = 'synthetic', start = '2026-11-29', end = '2026-12-07';
  late SupabaseClient client;
  late Future<http.Response> Function(http.Request) send;
  late int calls;
  late bool live;
  Future<void> bind(String owner) => client.auth.setInitialSession(
    jsonEncode({
      'access_token': 'fixture-$owner',
      'token_type': 'bearer',
      'user': {'id': owner},
    }),
  );
  Map<String, Object?> row(String date, {String user = a, String id = 'one'}) =>
      {
        'id': id,
        'user_id': user,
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
      };
  http.Response result(
    http.Request request,
    List<Map<String, Object?>> rows, {
    int? count,
  }) {
    return http.Response(
      jsonEncode(rows),
      200,
      request: request,
      headers: {
        'content-type': 'application/json',
        'content-range': rows.isEmpty
            ? '*/${count ?? 0}'
            : '0-${rows.length - 1}/${count ?? rows.length}',
      },
    );
  }

  Future<Map<String, SupabaseNutritionDiarySource>> load({
    String from = start,
    String to = end,
    Duration timeout = const Duration(seconds: 1),
  }) => SupabaseNutritionDiarySource(client).captureReviewWindow(
    owner: a,
    first: from,
    last: to,
    attemptTimeout: timeout,
    requireCurrent: () {
      if (!live) throw StateError('expired');
    },
  );
  setUp(() async {
    calls = 0;
    live = true;
    send = (r) async => result(r, [row(start), row(end, id: 'two')]);
    client = SupabaseClient(
      'https://example.invalid',
      'test-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((r) {
        calls++;
        expect(r.method, 'GET');
        expect(r.url.path, '/rest/v1/food_log_entries');
        expect(r.url.queryParameters['user_id'], 'eq.$a');
        expect(r.headers['prefer'], contains('count=exact'));
        return send(r);
      }),
    );
    await bind(a);
  });
  tearDown(() async {
    await client.dispose();
  });
  test(
    'R1 single bounded GET, exact days including seven missing, unchanged row precision',
    () async {
      send = (r) async {
        expect(r.url.queryParametersAll['diary_date'], [
          'gte.$start',
          'lte.$end',
        ]);
        return result(r, [row(start), row(end, id: 'two')]);
      };
      final days = await load();
      expect(days.length, 9);
      for (final d in days.entries) {
        final actual = await d.value.captureDay(a, d.key);
        final rows = d.key == start
            ? [row(start)]
            : d.key == end
            ? [row(end, id: 'two')]
            : <Map<String, Object?>>[];
        expect(actual.count, rows.length);
        expect(
          actual.revision,
          nutritionDayRevision(a, d.key, rows.length, rows),
        );
        final session = NutritionDiarySession(a);
        final read = await NutritionDiaryReader(
          source: d.value,
          currentSession: () => session,
        ).readDay(session: session, date: d.key);
        expect(read.groups.values.expand((x) => x).length, rows.length);
      }
      expect(calls, 1);
    },
  );
  test('31 accepted and 32 rejected before network', () async {
    send = (r) async => result(r, []);
    expect((await load(from: '2026-11-07')).length, 31);
    await expectLater(load(from: '2026-11-06'), throwsStateError);
    await expectLater(load(from: end, to: start), throwsStateError);
    expect(calls, 1);
  });
  for (final mode in ['network', 'timeout', '503', 'always']) {
    test('bounded read recovery $mode', () async {
      send = (r) async {
        if (mode == 'always' || calls == 1) {
          if (mode == '503') {
            return http.Response('unavailable', 503, request: r);
          }
          if (mode == 'timeout') return Completer<http.Response>().future;
          throw http.ClientException('offline');
        }
        return result(r, []);
      };
      final future = load(timeout: const Duration(milliseconds: 80));
      if (mode == 'always') {
        await expectLater(future, throwsA(isA<http.ClientException>()));
      } else {
        expect((await future).length, 9);
      }
      expect(calls, 2);
    });
  }
  for (final mode in [
    '401',
    '403',
    '429',
    'owner',
    'wrong day',
    'truncated',
    'decimal',
    'missing timestamp',
    'changed lease',
    'changed session',
    'ABA',
  ]) {
    test('reject $mode with no additional GET', () async {
      send = (r) async {
        final status = int.tryParse(mode);
        if (status != null) {
          return http.Response('rejected', status, request: r);
        }
        if (mode == 'changed lease') {
          live = false;
          throw http.ClientException('offline');
        }
        if (mode == 'changed session' || mode == 'ABA') {
          await bind('B');
          if (mode == 'ABA') await bind(a);
        }
        final item = row(
          mode == 'wrong day' ? '2026-11-28' : start,
          user: mode == 'owner' ? 'B' : a,
        );
        if (mode == 'decimal') item['quantity_grams'] = 123;
        if (mode == 'missing timestamp') item.remove('updated_at');
        return result(r, [item], count: mode == 'truncated' ? 2 : 1);
      };
      await expectLater(load(), throwsA(anything));
      expect(calls, 1);
    });
  }
  test(
    'server cap discards incomplete rows and partitions by whole days',
    () async {
      send = (r) async {
        if (calls == 1) {
          return result(
            r,
            List.generate(1000, (i) => row(start, id: 'partial$i')),
            count: 1001,
          );
        }
        if (calls == 2) {
          expect(r.url.queryParametersAll['diary_date'], [
            'gte.$start',
            'lte.2026-12-03',
          ]);
          return result(r, List.generate(510, (i) => row(start, id: 's$i')));
        }
        expect(r.url.queryParametersAll['diary_date'], [
          'gte.2026-12-04',
          'lte.$end',
        ]);
        return result(r, List.generate(491, (i) => row(end, id: 'e$i')));
      };
      final days = await load();
      expect((await days[start]!.captureDay(a, start)).count, 510);
      expect((await days[end]!.captureDay(a, end)).count, 491);
      expect(calls, 3);
    },
  );
  test('old windows expire even if A returns, new request is fresh', () async {
    final old = await load();
    final receipt = await old[start]!.captureDay(a, start);
    await bind('B');
    await bind(a);
    expect(receipt.current, throwsA(isA<NutritionDiaryReadFailure>()));
    await expectLater(
      old[end]!.captureDay(a, end),
      throwsA(isA<NutritionDiaryReadFailure>()),
    );
    send = (r) async => result(r, []);
    final next = await load();
    expect((await next[start]!.captureDay(a, start)).count, 0);
    expect(calls, 2);
  });
}
