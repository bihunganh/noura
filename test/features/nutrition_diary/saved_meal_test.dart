import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/data/saved_meal_writer.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1b_meal_section.dart';
import 'package:supabase_flutter/supabase_flutter.dart'
    show SupabaseClient, AuthClientOptions;
import '../../helpers/auth_fakes.dart';
import 'nutrition_diary_controller_test.dart'
    show ControlledDiarySource, diaryRow, owner;

const id = '11111111-1111-4111-8111-111111111111';
const chicken = '11111111-1111-4111-8111-111111111112';
Map<String, Object?> row() => {
  ...diaryRow(id: id),
  'version': 7,
  'meal_number': 5,
};

class _Meals extends ControlledDiarySource
    implements SavedMealSource, SavedMealWriter {
  _Meals(List<Map<String, Object?>> rows)
    : super(
        (query) => NutritionDiaryPage(
          rows: query.date == '2026-11-29' ? rows.toList() : [],
          isComplete: true,
        ),
      );
  final changes = <MealEdit?>[];
  final done = Completer<void>();
  @override
  SavedMealWriter get mealWriter => this;
  @override
  Future<void> change(
    NutritionDiarySnapshot entry,
    MealEdit? edit,
    bool Function() current,
  ) async {
    expect(current(), isTrue);
    changes.add(edit);
    await done.future;
  }
}

void main() {
  for (final (delete, intervening) in [
    (false, 'none'),
    (true, 'none'),
    (false, 'same day refresh'),
    (true, 'same day refresh'),
    (true, 'different day'),
    (true, 'logout'),
    (true, 'timeout'),
  ]) {
    testWidgets(
      'expanded saved meal, cancel then double confirm delete=$delete, $intervening',
      (t) async {
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: owner),
          onboardingComplete: true,
        );
        final rows = [row()];
        final meals = _Meals(rows);
        final scope = ProviderContainer(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            nutritionDiaryClockProvider.overrideWithValue(
              () => DateTime(2026, 11, 29),
            ),
            nutritionDiarySourceProvider.overrideWithValue(() => meals),
          ],
        );
        addTearDown(() async {
          scope.dispose();
          await auth.dispose();
        });
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(320, 740);
        addTearDown(t.view.reset);
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: scope,
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Consumer(
                    builder: (context, ref, _) {
                      final day = ref
                          .watch(nutritionDiaryControllerProvider)
                          .day;
                      if (day == null) return const SizedBox();
                      return M61bMealSection(
                        title: 'Bữa phụ',
                        icon: Icons.restaurant,
                        entries: day.groups[NutritionDiaryMeal.meal5]!,
                      );
                    },
                  ),
                ),
              ),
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

        await tap(find.byKey(const Key('diary-entry-$id')));
        final action = find.text(delete ? 'Xóa' : 'Sửa');
        await tap(action);
        await tap(find.text('Hủy'));
        expect(meals.changes, isEmpty);
        await tap(action);
        final confirm = find.byKey(const Key('diary-change-confirm'));
        if (!delete) {
          final field = find.byKey(const Key('diary-edit-grams'));
          await t.enterText(field, '0');
          await tap(confirm);
          expect(meals.changes, isEmpty);
          await t.enterText(field, '107,25');
          await t.pumpAndSettle();
        }
        await t.ensureVisible(confirm);
        await t.pumpAndSettle();
        await t.tap(confirm);
        await t.tap(confirm);
        await t.pump();
        expect(meals.changes, hasLength(1));
        if (delete) {
          expect(meals.changes.single, isNull);
        } else {
          expect(meals.changes.single!.meal, 5);
          expect(meals.changes.single!.grams.decimal, '107.2500');
        }
        final controller = scope.read(
          nutritionDiaryControllerProvider.notifier,
        );
        if (intervening == 'same day refresh') {
          // Another row has already committed and reloaded this same day.
          await controller.reload();
        } else if (intervening == 'different day') {
          await controller.selectDate('2026-11-28');
        } else if (intervening == 'logout') {
          auth.emit(null);
        } else if (intervening == 'timeout') {
          await t.pump(const Duration(seconds: 21));
        }
        await t.pumpAndSettle();
        final before = meals.queries.length;
        if (delete) {
          rows.clear();
        } else {
          rows.single['version'] = 8;
          rows.single['quantity_grams'] = '107.2500';
        }
        meals.done.complete();
        await t.pumpAndSettle();
        expect(meals.changes, hasLength(1));
        if (intervening == 'different day' || intervening == 'logout') {
          expect(meals.queries.length, before);
        } else {
          expect(meals.queries.length, greaterThan(before));
          final updated = scope.read(nutritionDiaryControllerProvider).day!;
          final entries = updated.groups[NutritionDiaryMeal.meal5]!;
          if (delete) {
            expect(entries, isEmpty);
          } else {
            expect(entries.single.version, 8);
          }
        }
      },
    );
  }

  for (final scenario in [
    'edit',
    'delete',
    'session',
    'source',
    'owner',
    'receipt',
    'view refreshed after send',
  ]) {
    test('saved meal RPC $scenario', () async {
      final entry = NutritionDiarySnapshot.fromRow(row());
      var current = true;
      final posts = <Map<String, dynamic>>[];
      const nutrition = {
        'calories_per_100g': 123.4,
        'carbohydrate_per_100g': 12.3,
        'protein_per_100g': 4.5,
        'fat_per_100g': 6.7,
      };
      final client = SupabaseClient(
        'https://unit.invalid',
        'fixture',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
        httpClient: MockClient((request) async {
          final path = request.url.pathSegments.last;
          http.Response response(Object value) => http.Response.bytes(
            utf8.encode(jsonEncode(value)),
            200,
            request: request,
            headers: {'content-type': 'application/json'},
          );
          if (path == 'food_log_entries') {
            expect(request.url.queryParameters['version'], 'eq.7');
            expect(request.url.queryParameters['user_id'], 'eq.$owner');
            if (scenario == 'session') current = false;
            return response({
              ...row(),
              'catalog_food_id': chicken,
              'consumed_time': '08:30:00',
              'source_kind_snapshot': 'catalog',
              'source_reference_snapshot': 'fdc:1',
              'source_version_snapshot': 'v1',
              'nutrition_estimated_snapshot': false,
              for (final n in nutrition.entries) '${n.key}_snapshot': n.value,
            });
          }
          if (path == 'catalog_foods') {
            return response({
              ...nutrition,
              'display_name': entry.foodName,
              'source_reference': 'fdc:1',
              'source_version': scenario == 'source' ? 'v2' : 'v1',
              'nutrition_estimated': false,
            });
          }
          expect(request.method, 'POST');
          expect(
            path,
            scenario == 'delete'
                ? 'delete_food_log_entry'
                : 'noura_update_food_log_entry_v2',
          );
          posts.add(jsonDecode(request.body) as Map<String, dynamic>);
          if (scenario == 'view refreshed after send') current = false;
          return response([
            {
              'resource_id': scenario == 'receipt' ? chicken : id,
              'replayed': false,
              'result_version': scenario == 'delete' ? null : 8,
            },
          ]);
        }),
      );
      addTearDown(client.dispose);
      await client.auth.setInitialSession(
        jsonEncode({
          'access_token': 'synthetic',
          'token_type': 'bearer',
          'user': {'id': scenario == 'owner' ? 'other' : owner},
        }),
      );
      final call = SupabaseMealWriter(client).change(
        entry,
        scenario == 'delete'
            ? null
            : (grams: FoodAmount.grams('125'), meal: null),
        () => current,
      );
      if (['owner', 'source', 'session', 'receipt'].contains(scenario)) {
        await expectLater(
          call,
          throwsA(
            scenario == 'source' ? isA<MealSourceChanged>() : isA<StateError>(),
          ),
        );
        expect(posts.length, scenario == 'receipt' ? 1 : 0);
        return;
      }
      await call;
      final payload = posts.single;
      expect(payload['p_food_log_entry_id'], id);
      expect(payload['p_expected_version'], 7);
      expect(payload['p_idempotency_key'], isNotEmpty);
      if (scenario == 'edit') {
        expect(payload['p_catalog_food_id'], chicken);
        expect(payload['p_meal_kind'], 'snack');
        expect(payload['p_meal_number'], isNull);
        expect(payload['p_consumed_time'], '08:30:00');
        expect(payload['p_diary_date'], entry.date);
        expect(payload['p_quantity_grams'], '125.0000');
      }
    });
  }
}
