import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/data/private_food_gateway.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/domain/private_food.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/auth_fakes.dart';
import '../nutrition_diary/nutrition_add_controller_test.dart'
    show AddGateway, foodId, testFood;

const _owner = '00000000-0000-4000-a000-000000000001';
PrivateFood _item() => PrivateFood(
  name: 'Món kiểm thử',
  brand: 'Vị cam',
  grams: '100',
  label: '',
  byServing: false,
  values: FoodNutrition({
    'kcal': '100.1',
    'protein': '10',
    'carb': '20',
    'fat': '1',
  }),
  id: foodId,
  version: 3,
);

class _Port implements PrivateFoodArchivePort {
  bool archived = false;
  int removals = 0;
  final gate = Completer<void>();
  @override
  Future<List<OwnedFood>> listOwned(String owner) async => [
    if (!archived)
      (
        id: foodId,
        name: _item().name,
        brand: 'Vị cam',
        kcal: FoodAmount.parse('100.1'),
      ),
  ];
  @override
  Future<PrivateFood> read(String owner, NutritionFoodSelection food) async {
    expect(owner, _owner);
    expect(food.id, foodId);
    return _item();
  }

  @override
  Future<String> save(String owner, PrivateFood value) =>
      throw UnimplementedError();
  @override
  Future<void> archive(String owner, PrivateFood snapshot) async {
    removals++;
    expect(owner, _owner);
    expect(snapshot.id, foodId);
    expect(snapshot.version, 3);
    await gate.future;
    archived = true;
  }
}

void main() {
  for (final scenario in [
    'success',
    'wrong record',
    'version conflict',
    'changed session',
  ]) {
    test('archive RPC - $scenario', () async {
      var calls = 0;
      late final SupabaseClient client;
      Future<void> bind() => client.auth.setInitialSession(
        jsonEncode({
          'access_token': 'synthetic',
          'token_type': 'bearer',
          'user': {'id': _owner},
        }),
      );
      client = SupabaseClient(
        'https://example.invalid',
        'synthetic',
        httpClient: MockClient((r) async {
          calls++;
          expect(r.method, 'POST');
          expect(r.url.path, endsWith('/rpc/archive_user_food'));
          final params = jsonDecode(r.body) as Map;
          expect(params['p_expected_version'], 3);
          expect(params['p_user_food_id'], foodId);
          expect(params['p_idempotency_key'], isNotEmpty);
          if (scenario == 'changed session') await bind();
          return http.Response(
            jsonEncode({
              'resource_id': scenario == 'wrong record' ? _owner : foodId,
              'result_version': scenario == 'version conflict' ? 5 : 4,
              'replayed': false,
            }),
            200,
            request: r,
            headers: {'content-type': 'application/json'},
          );
        }),
      );
      addTearDown(client.dispose);
      await bind();
      final request = PrivateFoodGateway(client).archive(_owner, _item());
      if (scenario == 'success') {
        await request;
      } else {
        await expectLater(request, throwsStateError);
      }
      expect(calls, 1);
    });
  }

  for (final scenario in [
    'edit and cancel',
    'session change',
    'confirmation',
    'failed request',
    'detail',
  ]) {
    testWidgets('my foods archive - $scenario', (t) async {
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: _owner),
        onboardingComplete: true,
      );
      final gateway = AddGateway();
      final port = _Port();
      final store = MemoryNutritionPendingStore();
      await store.favorite(_owner, testFood(), true);
      final scope = ProviderContainer(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          nutritionFoodGatewayProvider.overrideWithValue(gateway),
          nutritionPendingStoreProvider.overrideWithValue(store),
          privateFoodPortProvider.overrideWithValue(port),
          nutritionDiaryClockProvider.overrideWithValue(
            () => DateTime(2026, 12, 16, 8, 30),
          ),
        ],
      );
      addTearDown(() async {
        scope.dispose();
        await auth.dispose();
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.view.resetPhysicalSize);
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: scope,
          child: MaterialApp(
            theme: NouraTheme.light,
            home: const NutritionAddScreen(entry: FoodEntry.owned),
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

      Finder key(String name) => find.byKey(Key(name));
      if (scenario == 'edit and cancel') {
        await tap(key('owned-actions-$foodId'));
        await tap(find.text('Sửa món'));
        expect(
          t.widget<TextField>(key('private-name')).controller!.text,
          _item().name,
        );
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }
      if (scenario == 'detail') {
        await tap(find.text(_item().name));
        expect(key('private-edit'), findsOneWidget);
        await tap(key('private-archive'));
      } else {
        await tap(key('owned-actions-$foodId'));
        await tap(find.text('Xóa món'));
      }
      expect(find.text('Các bữa đã ghi vẫn giữ nguyên.'), findsOneWidget);
      expect(port.removals, 0);
      if (scenario == 'session change') {
        auth.emit(null);
        await t.pumpAndSettle();
        expect(key('private-archive-confirm'), findsNothing);
        expect(port.removals, 0);
      } else if (scenario == 'edit and cancel') {
        await tap(key('private-archive-cancel'));
        expect(port.removals, 0);
        expect(find.text(_item().name), findsOneWidget);
      } else {
        final confirm = key('private-archive-confirm');
        await t.tap(confirm);
        await t.tap(confirm);
        await t.pump();
        expect(port.removals, 1);
        await t.binding.handlePopRoute();
        await t.pump();
        expect(confirm, findsOneWidget);
        if (scenario == 'failed request') {
          port.gate.completeError(StateError('conflict'));
        } else {
          port.gate.complete();
        }
        await t.pumpAndSettle();
        expect(port.removals, 1);
        expect(
          find.text(_item().name),
          scenario == 'failed request' ? findsOneWidget : findsNothing,
        );
        if (scenario == 'confirmation') {
          await tap(key('food-favorites'));
          expect(find.text(_item().name), findsNothing);
        }
      }
      expect(gateway.writes, isEmpty);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
