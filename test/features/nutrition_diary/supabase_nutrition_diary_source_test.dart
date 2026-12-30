import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'package:noura/features/nutrition_diary/domain/detailed_nutrients.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'nutrition_diary_controller_test.dart' show diaryRow, day, owner;

// SDK contract tests use only a loopback server and synthetic local sessions.
// They do not contact Supabase or prove live RLS enforcement.
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseNutritionDiarySource source;
  late List<HttpRequest> requests;
  late FutureOr<void> Function(HttpRequest) respond;

  Future<void> session([String id = owner]) => client.auth.setInitialSession(
    jsonEncode({
      'access_token': 'synthetic-local-test-token',
      'token_type': 'bearer',
      'user': {'id': id},
    }),
  );

  Future<void> reply(
    HttpRequest request,
    List<Map<String, Object?>> rows, {
    String? range,
    int status = 200,
  }) async {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    if (range != null) {
      request.response.headers.set('content-range', range);
    }
    request.response.write(jsonEncode(rows));
    await request.response.close();
  }

  Future<NutritionDiaryPage> page({
    String user = owner,
    String date = day,
    int offset = 0,
    int limit = 100,
  }) =>
      source.readPage(ownerId: user, date: date, offset: offset, limit: limit);

  Future<void> rejected(Future<Object?> future) =>
      expectLater(future, throwsA(anything));

  setUp(() async {
    requests = [];
    respond = (request) => reply(request, [diaryRow()], range: '0-0/1');
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests.add(request);
      await respond(request);
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'synthetic-publishable-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await session();
    source = SupabaseNutritionDiarySource(client);
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  test('GET selects only saved fields as exact text for one owner/date', () async {
    final result = await page();
    expect(result.isComplete, isTrue);
    expect(result.rows.single['calories_snapshot'], '123.4');
    final request = requests.single;
    expect(request.method, 'GET');
    expect(request.uri.path, '/rest/v1/food_log_entries');
    expect(request.uri.queryParameters, {
      'select':
          'id,user_id,diary_date,meal_kind,meal_number,quantity_grams::text,'
          'food_name_snapshot,calories_snapshot::text,'
          'carbohydrate_snapshot::text,protein_snapshot::text,fat_snapshot::text,'
          'source_kind_snapshot,source_reference_snapshot,source_version_snapshot,version',
      'user_id': 'eq.$owner',
      'diary_date': 'eq.$day',
      'order': 'id.asc.nullslast',
      'offset': '0',
      'limit': '2000',
    });
    expect(request.headers.value('prefer'), contains('count=exact'));
    expect(
      request.headers.value('authorization'),
      'Bearer synthetic-local-test-token',
    );
    expect(() => result.rows.clear(), throwsUnsupportedError);
    expect(() => result.rows.single.clear(), throwsUnsupportedError);
  });

  test(
    'source metadata survives the diary reader without changing saved totals',
    () async {
      respond = (request) => reply(request, [
        {
          ...diaryRow(),
          'source_kind_snapshot': 'catalog',
          'source_reference_snapshot': 'fdc:173424',
          'source_version_snapshot': 'SR Legacy, April 2018',
          'quantity_grams': '25',
        },
        diaryRow(id: 'legacy'),
      ], range: '0-1/2');
      final session = NutritionDiarySession(owner);
      final reader = NutritionDiaryReader(
        source: source,
        currentSession: () => session,
      );
      final entries = await reader.readDay(session: session, date: day);
      final result = DetailedNutrients.forDay(entries);
      expect(result.foodCount, 2);
      expect(result.matchedCount, 1);
      expect(result.rows.singleWhere((n) => n.id == 1008).value, 246.8);
      final sodium = result.rows.singleWhere((n) => n.id == 1093);
      expect(sodium.value, 31);
      expect(sodium.partial, isTrue);
      expect(requests, hasLength(1));
    },
  );

  for (final count in [0, 100, 101, 2000]) {
    test('$count rows use one response across all logical pages', () async {
      respond = (request) => reply(request, [
        for (var i = 0; i < count; i++) diaryRow(id: 'entry-$i'),
      ], range: count == 0 ? '*/0' : '0-${count - 1}/$count');
      final auth = NutritionDiarySession(owner);
      final reader = NutritionDiaryReader(
        source: source,
        currentSession: () => auth,
      );
      final result = await reader.readDay(session: auth, date: day);
      expect(result.groups.values.expand((rows) => rows).length, count);
      expect(requests, hasLength(1));
    });
  }

  for (final range in <String?>[null, '0-0/*', '0-0/2', '0-0/2001', '0-0/-1']) {
    test(
      'rejects missing, unknown, truncated or excessive count $range',
      () async {
        respond = (request) => reply(request, [diaryRow()], range: range);
        await rejected(page());
        expect(requests, hasLength(1));
      },
    );
  }

  test('rejects extra rows even when count is smaller', () async {
    respond = (request) => reply(request, [diaryRow()], range: '*/0');
    await rejected(page());
  });

  test('fails closed when decimal text cast is not honored', () async {
    respond = (request) => reply(request, [
      {...diaryRow(), 'calories_snapshot': 123.4},
    ], range: '0-0/1');
    await rejected(page());
  });

  test(
    'reader rejects wrong owner/date, duplicate ids and bad decimals',
    () async {
      for (final rows in [
        [diaryRow(user: 'other')],
        [diaryRow(date: '2026-11-28')],
        [diaryRow(), diaryRow()],
        [
          {...diaryRow(), 'calories_snapshot': '1e2'},
        ],
      ]) {
        source = SupabaseNutritionDiarySource(client);
        respond = (request) =>
            reply(request, rows, range: '0-${rows.length - 1}/${rows.length}');
        final auth = NutritionDiarySession(owner);
        await rejected(
          NutritionDiaryReader(
            source: source,
            currentSession: () => auth,
          ).readDay(session: auth, date: day),
        );
      }
    },
  );

  test(
    'does not send requests for mismatched auth or invalid parameters',
    () async {
      await rejected(page(user: 'other'));
      await rejected(page(date: '2026-02-30'));
      await rejected(page(offset: -1));
      await rejected(page(offset: 1));
      await rejected(page(limit: 0));
      await rejected(page(limit: 101));
      expect(requests, isEmpty);
    },
  );

  test('rejects late response after A to B to A session transition', () async {
    final arrived = Completer<void>();
    final release = Completer<void>();
    respond = (request) async {
      arrived.complete();
      await release.future;
      await reply(request, [diaryRow()], range: '0-0/1');
    };
    final pending = rejected(page());
    await arrived.future;
    await session('other');
    await session();
    release.complete();
    await pending;
  });

  test('cached pages cannot cross date, owner or session', () async {
    await page();
    await rejected(page(date: '2026-11-28'));
    await rejected(page(user: 'other'));
    await rejected(page(offset: 2));
    await session('other');
    await rejected(page());
    expect(requests, hasLength(1));
  });

  test(
    'fresh sources fetch updated data instead of sharing a cached day',
    () async {
      await page();
      respond = (request) => reply(request, [], range: '*/0');
      source = SupabaseNutritionDiarySource(client);
      expect((await page()).rows, isEmpty);
      expect(requests, hasLength(2));
    },
  );

  test('backend permission error does not become an empty day', () async {
    respond = (request) => reply(request, [], status: 403);
    await rejected(page());
    expect(requests, hasLength(1));
  });
}
