import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress_review/presentation/review_records.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'review_app_host_test.dart' show AppFixture;

class _Journal extends Fake implements RemovalJournal {
  RemovalRef? pending;

  @override
  Future<RemovalRef?> read(String owner) async => pending;

  @override
  Future<void> keep(String owner, RemovalRef r) async {
    expect(pending, isNull);
    pending = r;
  }

  @override
  Future<bool> retire(String owner, RemovalRef r) async {
    expect(r.key, pending!.key);
    pending = null;
    return true;
  }
}

class _Diary extends NutritionDiaryController {
  int reloads = 0;
  @override
  NutritionDiaryViewState build() => const NutritionDiaryViewState(
    date: '2026-12-06',
    phase: NutritionDiaryPhase.ready,
  );
  @override
  Future<void> reload() async {
    reloads++;
  }
}

void main() {
  for (final scenario in ['back', 'other session', 'bad receipt']) {
    testWidgets('review removal while leaving route - $scenario', (
      tester,
    ) async {
      final fixture = AppFixture(0)..includeCalendar = true;
      addTearDown(fixture.host.dispose);
      await fixture.host.select(fixture.source.selection);
      final request = fixture.host.controller.currentRequest!;
      final item = fixture.host.controller.exportRows(request).meals.first;
      final journal = _Journal();
      final diary = _Diary();
      final hold = Completer<void>();
      final calls = <String>[];
      late final SupabaseClient client;
      await tester.runAsync(() async {
        client = SupabaseClient(
          'https://example.invalid',
          'synthetic',
          httpClient: MockClient((query) async {
            final body = jsonDecode(query.body) as Map;
            final mode = body['p_mode'] as String;
            calls.add(mode);
            final preview = mode == 'preview';
            if (!preview) await hold.future;
            return http.Response(
              jsonEncode({
                'kind': 'food',
                'key': body['p_key'],
                'session': !preview && scenario == 'bad receipt'
                    ? nutritionUuid()
                    : item.id,
                'version': 1,
                'status': preview ? 'preview' : 'removed',
                'date': item.date,
                'title': item.foodName,
                'grams': 1,
                'meal': 1,
                'expires': DateTime.now()
                    .toUtc()
                    .add(const Duration(minutes: 1))
                    .toIso8601String(),
                'proof': nutritionUuid(),
                'at': DateTime.now().toUtc().toIso8601String(),
                'replayed': false,
              }),
              200,
              request: query,
              headers: {'content-type': 'application/json'},
            );
          }),
        );
      });
      addTearDown(client.dispose);
      Future<void> bind(String owner) => client.auth.setInitialSession(
        jsonEncode({
          'access_token': 'synthetic',
          'token_type': 'bearer',
          'user': {'id': owner},
        }),
      );
      await bind(fixture.owner);
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          assistantWeightOwnerProvider.overrideWithValue(fixture.owner),
          removalJournalProvider.overrideWithValue(() async => journal),
          nutritionDiaryControllerProvider.overrideWith(() => diary),
        ],
      );
      addTearDown(container.dispose);
      container.read(nutritionDiaryControllerProvider);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(navigatorKey: nav, home: const Scaffold()),
        ),
      );
      unawaited(
        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              body: SingleChildScrollView(
                child: ReviewRecords(host: fixture.host, request: request),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quản lý bản ghi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xem trước khi xóa').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận xóa'));
      await tester.pump();
      expect(calls, ['preview', 'confirm']);
      expect(journal.pending, isNotNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ReviewRecords), findsNothing);
      fixture.host.revoke();
      if (scenario == 'other session') await bind(nutritionUuid());
      hold.complete();
      await tester.pumpAndSettle();
      expect(diary.reloads, scenario == 'back' ? 1 : 0);
      expect(journal.pending, scenario == 'back' ? isNull : isNotNull);
      expect(calls, ['preview', 'confirm']);
      expect(find.byType(SnackBar), findsNothing);
    });
  }
}
