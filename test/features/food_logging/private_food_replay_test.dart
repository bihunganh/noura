import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/food_logging/data/private_food_gateway.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/domain/private_food.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  for (final scenario in [
    'first',
    'unchanged',
    'edited',
    'archived',
    'different session',
    'new session same owner',
    'wrong owner',
    'missing replay flag',
  ]) {
    test('private food receipt - $scenario', () async {
      const owner = '00000000-0000-4000-a000-000000000001';
      const id = '00000000-0000-4000-a000-000000000002';
      const other = '00000000-0000-4000-a000-000000000003';
      final item = PrivateFood(
        name: 'Món thử riêng',
        brand: '',
        label: '',
        grams: '100',
        byServing: false,
        values: FoodNutrition({
          'kcal': '185',
          'carb': '25',
          'protein': '10',
          'fat': '5',
        }),
      );
      int writes = 0, reads = 0;
      late final SupabaseClient client;
      Future<void> bind(String user) => client.auth.setInitialSession(
        jsonEncode({
          'access_token': 'synthetic',
          'token_type': 'bearer',
          'user': {'id': user},
        }),
      );
      http.Response reply(http.Request request, Object data) => http.Response(
        jsonEncode(data),
        200,
        request: request,
        headers: {'content-type': 'application/json'},
      );
      client = SupabaseClient(
        'https://example.invalid',
        'synthetic',
        httpClient: MockClient((request) async {
          if (request.method == 'POST') {
            expect(request.url.path, endsWith('/rpc/save_user_food'));
            final body = jsonDecode(request.body) as Map;
            expect(
              body['p_idempotency_key'],
              item.parameters(owner)['p_idempotency_key'],
            );
            writes++;
            return reply(request, {
              'resource_id': id,
              'result_version': 1,
              if (scenario != 'missing replay flag')
                'replayed': scenario != 'first',
            });
          }
          expect(request.method, 'GET');
          expect(request.url.path, endsWith('/user_foods'));
          reads++;
          final query = request.url.queryParameters;
          expect(query['user_id'], 'eq.$owner');
          expect(query['id'], 'eq.$id');
          if (scenario == 'different session') await bind(other);
          if (scenario == 'new session same owner') await bind(owner);
          expect(query['archived_at'], 'is.null');
          return reply(request, [
            if (scenario != 'archived')
              {
                'id': id,
                'user_id': scenario == 'wrong owner' ? other : owner,
                'version': scenario == 'edited' ? 2 : 1,
              },
          ]);
        }),
      );
      addTearDown(client.dispose);
      await bind(owner);
      final result = PrivateFoodGateway(client).save(owner, item);
      if (scenario == 'first' || scenario == 'unchanged') {
        expect(await result, id);
      } else {
        await expectLater(result, throwsStateError);
      }
      expect(writes, 1);
      expect(
        reads,
        scenario == 'first' || scenario == 'missing replay flag' ? 0 : 1,
      );
    });
  }
}
