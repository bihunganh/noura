import 'dart:async';
import 'package:flutter/foundation.dart' show debugPrint;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';

import '../../helpers/auth_fakes.dart';

const day = '2026-11-29';
const owner = 'synthetic-a';

Map<String, Object?> diaryRow({
  String id = 'entry',
  String user = owner,
  String date = day,
  String name = 'Cơm kiểm thử',
}) => {
  'id': id,
  'user_id': user,
  'diary_date': date,
  'meal_kind': 'meal',
  'meal_number': 1,
  'quantity_grams': '100',
  'food_name_snapshot': name,
  'calories_snapshot': '123.4',
  'carbohydrate_snapshot': '12.3',
  'protein_snapshot': '4.5',
  'fat_snapshot': '6.7',
};

typedef Query = ({String user, String date, int offset, int limit});

class ControlledDiarySource implements NutritionDiaryPageSource {
  ControlledDiarySource(this.respond);

  final FutureOr<NutritionDiaryPage> Function(Query query) respond;
  final queries = <Query>[];

  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    final query = (user: ownerId, date: date, offset: offset, limit: limit);
    queries.add(query);
    return respond(query);
  }
}

Future<void> flushDiary() async {
  for (var i = 0; i < 4; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late FakeAuthenticationGateway auth;
  late ProviderContainer container;

  ProviderContainer create({
    DateTime Function()? clock,
    NutritionDiaryPageSource? source,
    NutritionDiarySourceFactory? sourceFactory,
    Duration timeout = const Duration(seconds: 15),
  }) {
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionDiaryClockProvider.overrideWithValue(
          clock ?? () => DateTime(2026, 11, 29),
        ),
        nutritionDiarySourceProvider.overrideWithValue(
          sourceFactory ?? (source == null ? null : () => source),
        ),
        nutritionDiaryTimeoutProvider.overrideWithValue(timeout),
      ],
    );
    container.listen(nutritionDiaryControllerProvider, (_, next) {});
    return container;
  }

  NutritionDiaryViewState view() =>
      container.read(nutritionDiaryControllerProvider);

  setUp(() {
    auth = FakeAuthenticationGateway(
      session: const AuthUserSession(userId: owner),
      onboardingComplete: true,
    );
  });
  tearDown(() async {
    container.dispose();
    await auth.dispose();
  });

  test(
    'without a startup source remains unavailable, never fake empty nutrition',
    () async {
      create();
      await flushDiary();
      expect(view().phase, NutritionDiaryPhase.unavailable);
      expect(view().day, isNull);
    },
  );

  test(
    'rolls over today once, keeps history and respects a manually selected date',
    () async {
      var now = DateTime(2026, 11, 29, 23, 59);
      final source = ControlledDiarySource(
        (query) => NutritionDiaryPage(
          rows: query.date == '2026-11-29'
              ? [diaryRow(date: query.date, name: 'Bữa tối')]
              : [],
          isComplete: true,
        ),
      );
      create(clock: () => now, source: source);
      await flushDiary();
      final controller = container.read(
        nutritionDiaryControllerProvider.notifier,
      );
      final loads = source.queries.length;
      now = DateTime(2026, 11, 30);
      await controller.checkDayBoundary();
      await controller.checkDayBoundary();
      expect(view().date, '2026-11-30');
      expect(source.queries.length, loads + 1);
      expect(view().day!.groups.values.expand((x) => x), isEmpty);
      await controller.selectDate('2026-11-29');
      now = DateTime(2026, 12, 1);
      await controller.checkDayBoundary();
      expect(view().date, '2026-11-29');
      expect(view().day!.groups.values.expand((x) => x), hasLength(1));
    },
  );

  test('immediate date selection supersedes queued initial load', () async {
    final source = ControlledDiarySource(
      (q) =>
          NutritionDiaryPage(rows: [diaryRow(date: q.date)], isComplete: true),
    );
    container = ProviderContainer(
      overrides: [
        authenticationGatewayProvider.overrideWithValue(auth),
        nutritionDiaryClockProvider.overrideWithValue(
          () => DateTime.utc(2026, 11, 29),
        ),
        nutritionDiarySourceProvider.overrideWithValue(() => source),
      ],
    );
    container.read(authControllerProvider);
    await flushDiary();
    await container
        .read(nutritionDiaryControllerProvider.notifier)
        .selectDate('2026-11-28');
    await flushDiary();
    debugPrint('QA initial select: diary reads ${source.queries.length}');
    expect(source.queries.map((query) => query.date), ['2026-11-28']);
    expect(view().phase, NutritionDiaryPhase.ready);
  });
  test('creates an isolated source for refresh and date changes', () async {
    var loads = 0;
    create(
      sourceFactory: () {
        loads++;
        return ControlledDiarySource(
          (query) => NutritionDiaryPage(
            rows: [diaryRow(date: query.date, name: 'Load $loads')],
            isComplete: true,
          ),
        );
      },
    );
    await flushDiary();
    final firstLoads = loads;
    await container.read(nutritionDiaryControllerProvider.notifier).reload();
    expect(loads, firstLoads + 1);
    await container
        .read(nutritionDiaryControllerProvider.notifier)
        .selectDate('2026-11-28');
    expect(loads, firstLoads + 2);
    expect(view().date, '2026-11-28');
    expect(view().phase, NutritionDiaryPhase.ready);
  });

  test('source construction failure is a recoverable failed state', () async {
    create(sourceFactory: () => throw StateError('Synthetic failure'));
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.failed);
    expect(view().day, isNull);
  });

  test('loads snapshots for the authenticated owner and date', () async {
    final source = ControlledDiarySource(
      (query) => NutritionDiaryPage(rows: [diaryRow()], isComplete: true),
    );
    create(source: source);
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.ready);
    expect(view().day!.totals.toJson()['kcal'], '123.4000');
    expect(source.queries.single, (
      user: owner,
      date: day,
      offset: 0,
      limit: NutritionDiaryReader.pageSize,
    ));
  });

  test('a failed load is distinct from a genuine empty retry', () async {
    var fail = true;
    final source = ControlledDiarySource((query) {
      if (fail) throw StateError('private backend credential text');
      return const NutritionDiaryPage(rows: [], isComplete: true);
    });
    create(source: source);
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.failed);
    expect(view().day, isNull);
    fail = false;
    await container.read(nutritionDiaryControllerProvider.notifier).reload();
    expect(view().phase, NutritionDiaryPhase.ready);
    expect(view().day!.totals.toJson().values, everyElement('0.0000'));
  });

  test('date selection hides old data and ignores a late old page', () async {
    final old = Completer<NutritionDiaryPage>();
    const historical = '1904-02-29';
    final source = ControlledDiarySource((query) {
      if (query.date == day) return old.future;
      return NutritionDiaryPage(
        rows: [diaryRow(date: historical, name: 'Mục lịch sử')],
        isComplete: true,
      );
    });
    create(source: source);
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.loading);
    await container
        .read(nutritionDiaryControllerProvider.notifier)
        .selectDate(historical);
    old.complete(NutritionDiaryPage(rows: [diaryRow()], isComplete: false));
    await flushDiary();
    expect(view().date, historical);
    expect(view().day!.date, historical);
    expect(source.queries, hasLength(2));
  });

  test('refresh removes previously visible data during loading', () async {
    final pending = Completer<NutritionDiaryPage>();
    var calls = 0;
    final source = ControlledDiarySource((query) {
      if (++calls > 1) return pending.future;
      return NutritionDiaryPage(rows: [diaryRow()], isComplete: true);
    });
    create(source: source);
    await flushDiary();
    final refresh = container
        .read(nutritionDiaryControllerProvider.notifier)
        .reload();
    expect(view().phase, NutritionDiaryPhase.loading);
    expect(view().day, isNull);
    pending.complete(const NutritionDiaryPage(rows: [], isComplete: true));
    await refresh;
    expect(view().phase, NutritionDiaryPhase.ready);
  });

  test(
    'raw auth switch clears data before delayed B profile resolves',
    () async {
      final source = ControlledDiarySource(
        (query) => NutritionDiaryPage(
          rows: [diaryRow(user: query.user)],
          isComplete: true,
        ),
      );
      create(source: source);
      await flushDiary();
      final profile = auth.delayNextOnboardingLookup();
      auth.emit(const AuthUserSession(userId: 'synthetic-b'));
      await flushDiary();
      expect(view().phase, NutritionDiaryPhase.locked);
      expect(view().day, isNull);
      expect(source.queries, hasLength(1));
      profile.complete(true);
      await flushDiary();
      expect(view().day!.groups.values.first.single.ownerId, 'synthetic-b');
      expect(source.queries, hasLength(2));
    },
  );

  test('A to B to A discards the first A generation response', () async {
    final oldA = Completer<NutritionDiaryPage>();
    var aCalls = 0;
    final source = ControlledDiarySource((query) {
      if (query.user == owner && ++aCalls == 1) return oldA.future;
      return NutritionDiaryPage(
        rows: [diaryRow(user: query.user, name: 'Phiên mới')],
        isComplete: true,
      );
    });
    create(source: source);
    await flushDiary();
    auth.emit(const AuthUserSession(userId: 'synthetic-b'));
    await flushDiary();
    auth.emit(const AuthUserSession(userId: owner));
    await flushDiary();
    oldA.complete(
      NutritionDiaryPage(rows: [diaryRow(name: 'Phiên cũ')], isComplete: true),
    );
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.ready);
    expect(view().day!.groups.values.first.single.foodName, 'Phiên mới');
  });

  test('sign-out and auth error clear a previously loaded day', () async {
    final source = ControlledDiarySource(
      (_) => NutritionDiaryPage(rows: [diaryRow()], isComplete: true),
    );
    create(source: source);
    await flushDiary();
    auth.emitError(StateError('private auth failure'));
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.locked);
    expect(view().day, isNull);
    auth.emit(null);
    await flushDiary();
    expect(view().phase, NutritionDiaryPhase.locked);
    expect(source.queries, hasLength(1));
  });

  test('timeout fails safely and prevents late pagination', () async {
    final late = Completer<NutritionDiaryPage>();
    final source = ControlledDiarySource((_) => late.future);
    create(source: source, timeout: const Duration(milliseconds: 2));
    await flushDiary();
    await Future<void>.delayed(const Duration(milliseconds: 15));
    expect(view().phase, NutritionDiaryPhase.failed);
    expect(view().day, isNull);
    late.complete(NutritionDiaryPage(rows: [diaryRow()], isComplete: false));
    await flushDiary();
    expect(source.queries, hasLength(1));
    expect(view().phase, NutritionDiaryPhase.failed);
  });

  test(
    'disposal discards a late result without updating disposed state',
    () async {
      final late = Completer<NutritionDiaryPage>();
      final source = ControlledDiarySource((_) => late.future);
      create(source: source);
      await flushDiary();
      container.dispose();
      late.complete(NutritionDiaryPage(rows: [diaryRow()], isComplete: true));
      await flushDiary();
      expect(source.queries, hasLength(1));
    },
  );

  test(
    'wrong owner data becomes a failure without publishing any row',
    () async {
      create(
        source: ControlledDiarySource(
          (_) => NutritionDiaryPage(
            rows: [diaryRow(user: 'another-owner')],
            isComplete: true,
          ),
        ),
      );
      await flushDiary();
      expect(view().phase, NutritionDiaryPhase.failed);
      expect(view().day, isNull);
    },
  );

  test('invalid date does not replace the current successful day', () async {
    final source = ControlledDiarySource(
      (_) => NutritionDiaryPage(rows: [diaryRow()], isComplete: true),
    );
    create(source: source);
    await flushDiary();
    final previous = view();
    await expectLater(
      container
          .read(nutritionDiaryControllerProvider.notifier)
          .selectDate('2026-02-30'),
      throwsFormatException,
    );
    expect(view(), same(previous));
    expect(source.queries, hasLength(1));
  });
}
