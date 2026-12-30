import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/food_logging/data/private_food_gateway.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_food_gateway.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'nutrition_add_controller_test.dart' show foodId, receiptId;

Map<String, Object?> foodRow() => {
  'food_id': foodId,
  'source_kind': 'user',
  'display_name': 'Cơm thử nghiệm',
  'nutrition_estimated': false,
  'calories_per_100g': '100.1234',
  'carbohydrate_per_100g': '20.0000',
  'protein_per_100g': '3.0000',
  'fat_per_100g': '1.0000',
  'default_portion_id': null,
  'default_portion_label': null,
  'default_portion_grams': null,
  'default_portion_estimated': false,
};

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseNutritionFoodGateway gateway;
  late FutureOr<void> Function(HttpRequest) respond;
  late List<
    ({
      String path,
      Map<String, dynamic> body,
      String? auth,
      Map<String, String> query,
    })
  >
  requests;

  Future<void> session(String owner, String token) =>
      client.auth.setInitialSession(
        jsonEncode({
          'access_token': token,
          'token_type': 'bearer',
          'user': {'id': owner},
        }),
      );
  Future<void> reply(HttpRequest req, Object body, {int status = 200}) async {
    req.response.statusCode = status;
    req.response.headers.contentType = ContentType.json;
    req.response.write(jsonEncode(body));
    await req.response.close();
  }

  NutritionLogCommand command() => NutritionLogCommand(
    key: '30000000-0000-4000-8000-000000000001',
    foodId: foodId,
    kind: 'user',
    date: '2026-11-29',
    grams: FoodAmount.grams('123.4567'),
    mealNumber: null,
  );
  Future<NutritionLogReceipt> log() =>
      gateway.log(ownerId: 'owner-a', command: command());
  Future<List<NutritionFood>> search() =>
      gateway.search(ownerId: 'owner-a', query: 'cơm', offset: 0);

  setUp(() async {
    requests = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    respond = (req) => reply(
      req,
      req.uri.path.endsWith('/search_foods')
          ? [foodRow()]
          : [
              {
                'resource_id': receiptId,
                'result_version': 1,
                'replayed': false,
              },
            ],
    );
    server.listen((req) async {
      final bodyText = await utf8.decoder.bind(req).join();
      final body = bodyText.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(bodyText) as Map<String, dynamic>;
      requests.add((
        path: req.uri.path,
        body: body,
        auth: req.headers.value('authorization'),
        query: req.uri.queryParameters,
      ));
      await respond(req);
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await session('owner-a', 'synthetic-token-a');
    gateway = SupabaseNutritionFoodGateway(client);
  });
  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  Map<String, Object?> ownRow(int index) => {
    'user_id': 'owner-a',
    'id': '30000000-0000-4000-8000-${index.toString().padLeft(12, '0')}',
    'display_name': index == 100 ? 'Bánh mì' : 'Trứng $index',
    'brand': null,
    'calories_per_100g': '125.5000',
  };
  test(
    'owned foods uses ascending cursor across 101 foods before alphabetical display',
    () async {
      respond = (req) => reply(
        req,
        requests.length == 1 ? List.generate(100, ownRow) : [ownRow(100)],
      );
      final foods = await PrivateFoodGateway(client).listOwned('owner-a');
      expect(foods, hasLength(101));
      expect(foods.first.name, 'Bánh mì');
      expect(foods.first.kcal.decimal, '125.5000');
      expect(requests, hasLength(2));
      for (final req in requests) {
        expect(req.path, '/rest/v1/user_foods');
        expect(req.query['order'], startsWith('id.asc'));
        expect(req.query['limit'], '100');
        expect(req.query['user_id'], 'eq.owner-a');
        expect(req.query['archived_at'], 'is.null');
      }
      expect(requests.first.query['id'], isNull);
      expect(requests.last.query['id'], 'gt.${ownRow(99)['id']}');
    },
  );
  test('owned foods rejects other owners and repeated rows', () async {
    for (final row in [
      {...ownRow(1), 'user_id': 'owner-b'},
      ownRow(0),
    ]) {
      respond = (req) => reply(req, [ownRow(0), row]);
      await expectLater(
        PrivateFoodGateway(client).listOwned('owner-a'),
        throwsStateError,
      );
    }
  });

  test(
    'search uses parameterized RPC, decimal casts, bounded lookahead and pinned auth',
    () async {
      final food = (await search()).single;
      expect(food.per100g.toJson()['kcal'], '100.1234');
      expect(requests.single.path, '/rest/v1/rpc/search_foods');
      expect(requests.single.body, {
        'p_query': 'cơm',
        'p_limit': 21,
        'p_offset': 0,
      });
      expect(requests.single.auth, 'Bearer synthetic-token-a');
      expect(
        requests.single.query['select'],
        contains('calories_per_100g::text'),
      );
    },
  );
  test(
    'log transmits only trusted identifiers/context and exact grams, no nutrient/owner override',
    () async {
      final receipt = await log();
      expect(receipt.id, receiptId);
      expect(requests.single.body, {
        'p_catalog_food_id': null,
        'p_catalog_food_portion_id': null,
        'p_user_food_id': foodId,
        'p_user_food_portion_id': null,
        'p_quantity_grams': '123.4567',
        'p_diary_date': '2026-11-29',
        'p_meal_kind': 'snack',
        'p_meal_number': null,
        'p_consumed_time': null,
        'p_idempotency_key': '30000000-0000-4000-8000-000000000001',
      });
    },
  );
  test(
    'auth switch after dispatch retains caller token and rejects late receipt',
    () async {
      respond = (req) async {
        expect(requests.single.auth, 'Bearer synthetic-token-a');
        await session('owner-b', 'synthetic-token-b');
        await reply(req, [
          {'resource_id': receiptId, 'result_version': 1, 'replayed': false},
        ]);
      };
      await expectLater(log(), throwsStateError);
    },
  );
  test(
    'catalog provenance is batched with pinned caller; hidden source fails closed',
    () async {
      respond = (req) => req.uri.path.endsWith('/search_foods')
          ? reply(req, [
              {...foodRow(), 'source_kind': 'catalog'},
            ])
          : reply(req, [
              {
                'id': foodId,
                'source_type': 'usda_fdc',
                'source_reference': 'fdc:169757',
                'source_version': 'SR Legacy',
                'preparation_state': 'cooked, no salt',
                'attribution_text':
                    'U.S. Department of Agriculture, FoodData Central',
              },
            ]);
      final food = (await search()).single;
      expect(food.source!.reference, 'fdc:169757');
      expect(requests, hasLength(2));
      expect(requests.last.path, '/rest/v1/catalog_foods');
      expect(requests.last.auth, 'Bearer synthetic-token-a');
      expect(requests.last.query['id'], 'in.("$foodId")');
      respond = (req) => req.uri.path.endsWith('/search_foods')
          ? reply(req, [
              {...foodRow(), 'source_kind': 'catalog'},
            ])
          : reply(req, []);
      await expectLater(search(), throwsStateError);
    },
  );

  test(
    'catalog/private UUID collision does not attach catalog provenance to private food',
    () async {
      respond = (req) => req.uri.path.endsWith('/search_foods')
          ? reply(req, [
              {...foodRow(), 'source_kind': 'catalog'},
              {...foodRow(), 'display_name': 'TEST_ONLY private food'},
            ])
          : reply(req, [
              {
                'id': foodId,
                'source_type': 'usda_fdc',
                'source_reference': 'fdc:169757',
                'source_version': 'SR Legacy',
                'preparation_state': 'cooked, no salt',
                'attribution_text':
                    'U.S. Department of Agriculture, FoodData Central',
              },
            ]);
      final foods = await search();
      expect(foods, hasLength(2));
      expect(
        foods.singleWhere((food) => food.kind == 'catalog').source,
        isNotNull,
      );
      expect(foods.singleWhere((food) => food.kind == 'user').source, isNull);
      final publicFood = foods.singleWhere((food) => food.kind == 'catalog');
      expect(
        () => NutritionFood(
          id: publicFood.id,
          kind: 'user',
          name: 'TEST_ONLY',
          estimated: false,
          per100g: publicFood.per100g,
          source: publicFood.source,
        ),
        throwsFormatException,
      );
    },
  );

  test('mismatched owner and invalid search do not dispatch', () async {
    await expectLater(
      gateway.log(ownerId: 'owner-b', command: command()),
      throwsStateError,
    );
    await expectLater(
      gateway.search(ownerId: 'owner-a', query: 'x', offset: 501),
      throwsFormatException,
    );
    expect(requests, isEmpty);
  });
  test(
    'known RPC rejection differs from ambiguous transport/receipt',
    () async {
      respond = (req) => reply(req, {
        'code': 'P0002',
        'message': 'Synthetic unavailable',
      }, status: 404);
      await expectLater(log(), throwsA(isA<NutritionLogRejected>()));
      respond = (req) => reply(req, []);
      await expectLater(log(), throwsStateError);
    },
  );
  test(
    'mutation 503 is not automatically retried and stays ambiguous',
    () async {
      respond = (req) => reply(req, {
        'code': '503',
        'message': 'Synthetic transport',
      }, status: 503);
      await expectLater(log(), throwsA(isA<PostgrestException>()));
      expect(requests, hasLength(1));
    },
  );
  test('malformed/duplicate search never becomes trusted foods', () async {
    for (final rows in [
      [foodRow(), foodRow()],
      [
        {...foodRow(), 'source_kind': 'untrusted'},
      ],
      [
        {...foodRow(), 'calories_per_100g': 100.1234},
      ],
      [
        {...foodRow(), 'fat_per_100g': '101'},
      ],
      [
        {...foodRow(), 'default_portion_label': 'Missing ID'},
      ],
    ]) {
      respond = (req) => reply(req, rows);
      await expectLater(search(), throwsA(anything));
    }
  });
}
