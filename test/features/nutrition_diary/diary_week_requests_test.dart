import 'package:flutter/foundation.dart' show debugPrint;
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/diary_week.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../helpers/auth_fakes.dart';
import 'nutrition_diary_controller_test.dart'
    show diaryRow, day, owner, flushDiary;

void main() {
  late FakeAuthenticationGateway auth;
  late SupabaseClient sdk;
  late ProviderContainer box;
  late List<Uri> calls;
  late DateTime today;
  late Future<void> Function() onWeek;
  late String rowOwner;
  late bool truncated;
  setUp(() async {
    today = DateTime.utc(2026, 11, 29);
    rowOwner = owner;
    truncated = false;
    onWeek = () async {};
    calls = [];
    auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: owner),
      onboardingComplete: true,
    );
    sdk = SupabaseClient(
      'https://qa.invalid',
      'synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
      httpClient: MockClient((req) async {
        final uri = req.url;
        calls.add(uri);
        final filter = uri.queryParametersAll['diary_date']!;
        final single = filter.singleWhere(
          (v) => v.startsWith('eq.'),
          orElse: () => '',
        );
        final selected = single == 'eq.$day';
        if (!selected) await onWeek();
        final date = single.isEmpty ? '2026-11-23' : single.substring(3);
        final rows = [
          if (selected || date == '2026-11-23')
            {
              ...diaryRow(date: date, user: selected ? owner : rowOwner),
              'updated_at': '2026-11-29T00:00:00Z',
            },
        ];
        return http.Response.bytes(
          utf8.encode(jsonEncode(rows)),
          200,
          request: req,
          headers: {
            'content-type': 'application/json',
            'content-range': rows.isEmpty
                ? '*/0'
                : (!selected && truncated ? '0-0/2' : '0-0/1'),
          },
        );
      }),
    );
    await sdk.auth.setInitialSession(
      jsonEncode({
        'access_token': 'synthetic',
        'token_type': 'bearer',
        'user': {'id': owner},
      }),
    );
    box = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionDiaryClockProvider.overrideWithValue(() => today),
        nutritionDiarySourceProvider.overrideWithValue(
          () => SupabaseNutritionDiarySource(sdk),
        ),
      ],
    );
    box.listen(nutritionDiaryControllerProvider, (_, _) {});
    await flushDiary();
    expect(
      box.read(nutritionDiaryControllerProvider).phase,
      NutritionDiaryPhase.ready,
    );
    expect(calls, hasLength(1));
  });
  tearDown(() async {
    box.dispose();
    await auth.dispose();
    await sdk.dispose();
  });
  test(
    'Sunday reuses today and fetches six earlier dates in one GET',
    () async {
      final result = await box.read(diaryWeekProvider.future);
      expect(result, hasLength(7));
      expect(result.map((d) => d.count), [1, 0, 0, 0, 0, 0, 1]);
      expect(result.first.kcal!.decimal, '123.4000');
      expect(result.last.kcal!.decimal, '123.4000');
      debugPrint('QA Sunday: today 1 GET, extra week GETs ${calls.length - 1}');
      expect(calls, hasLength(2));
      expect(calls.last.queryParameters['user_id'], 'eq.$owner');
      expect(
        calls.last.queryParametersAll['diary_date'],
        containsAll(['gte.2026-11-23', 'lte.2026-11-28']),
      );
    },
  );
  test('Monday fetches no later dates', () async {
    today = DateTime.utc(2026, 11, 23);
    await box
        .read(nutritionDiaryControllerProvider.notifier)
        .selectDate('2026-11-23');
    calls.clear();
    final result = await box.read(diaryWeekProvider.future);
    expect(result.skip(1).every((e) => e.kcal == null), isTrue);
    expect(calls, isEmpty);
  });
  test('rejects unrelated owner and publishes no partial totals', () async {
    rowOwner = 'synthetic-b';
    await expectLater(box.read(diaryWeekProvider.future), throwsA(anything));
  });
  test('rejects incomplete HTTP page', () async {
    truncated = true;
    await expectLater(box.read(diaryWeekProvider.future), throwsA(anything));
  });

  test(
    'past Wednesday is excluded from the range and future days are skipped',
    () async {
      today = DateTime.utc(2026, 11, 27);
      await box
          .read(nutritionDiaryControllerProvider.notifier)
          .selectDate('2026-11-25');
      calls.clear();
      final result = await box.read(diaryWeekProvider.future);
      expect(calls, hasLength(1));
      expect(
        calls.single.queryParametersAll['diary_date'],
        containsAll(['gte.2026-11-23', 'lte.2026-11-27', 'neq.2026-11-25']),
      );
      expect(result.first.count, 1);
      expect(result[2].count, 0);
      expect(result[5].kcal, isNull);
      expect(result[6].kcal, isNull);
    },
  );

  for (final user in [owner, 'synthetic-b']) {
    test(
      'superseded SDK session rejects pending response even for $user',
      () async {
        onWeek = () => sdk.auth.setInitialSession(
          jsonEncode({
            'access_token': 'new-synthetic',
            'token_type': 'bearer',
            'user': {'id': user},
          }),
        );
        await expectLater(
          box.read(diaryWeekProvider.future),
          throwsA(anything),
        );
        expect(calls, hasLength(2));
      },
    );
  }
}
