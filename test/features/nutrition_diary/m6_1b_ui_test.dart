import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/app/noura_app.dart';
import 'package:noura/features/onboarding/domain/fiber_target.dart';
import 'package:noura/app/router/app_router.dart';
import 'package:noura/core/widgets/catalog_art.dart';
import 'package:noura/features/nutrition_diary/presentation/energy_liquid.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/daily_goal_provider.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_diary_read.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1b_meal_section.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';

import '../../helpers/auth_fakes.dart';

const _capturePhase = String.fromEnvironment('NOURA_UI_1B_CAPTURE');
bool _fontsLoaded = false;

Future<void> _loadLocalFonts() async {
  if (_capturePhase.isEmpty || _fontsLoaded) return;
  await TestWidgetsFlutterBinding.instance.runAsync(() async {
    final fontFiles = [
      for (final name in ['segoeui', 'seguisb', 'segoeuib'])
        File('C:/Windows/Fonts/$name.ttf'),
    ].where((file) => file.existsSync()).toList();
    if (fontFiles.isNotEmpty) {
      final bytes = [
        for (final file in fontFiles)
          file.readAsBytesSync().buffer.asByteData(),
      ];
      for (final alias in ['Roboto', 'Ahem', 'Segoe UI']) {
        final loader = FontLoader(alias);
        for (final data in bytes) {
          loader.addFont(Future.value(data));
        }
        await loader.load();
      }
    }
    final iconCandidates = [
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      ),
    ];
    for (final iconFile in iconCandidates) {
      if (iconFile.existsSync()) {
        final loader = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(iconFile.readAsBytesSync().buffer.asByteData()),
          );
        await loader.load();
        break;
      }
    }
    _fontsLoaded = true;
  });
}

Future<void> _saveShot(WidgetTester tester, String suffix) async {
  if (_capturePhase.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final area =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  await tester.runAsync(() async {
    final image = await layer.toImage(area, pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = Directory('build/ui-1b')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

class _SyntheticSource implements NutritionDiaryPageSource {
  _SyntheticSource(this.respond);
  final FutureOr<NutritionDiaryPage> Function(String date) respond;
  int calls = 0;

  @override
  Future<NutritionDiaryPage> readPage({
    required String ownerId,
    required String date,
    required int offset,
    required int limit,
  }) async {
    calls++;
    return respond(date);
  }
}

List<Map<String, Object?>> _sampleLoggedRows(String date) => [
  {
    'id': 'm1-rice',
    'user_id': 'synth-user',
    'diary_date': date,
    'meal_kind': 'meal',
    'meal_number': 1,
    'quantity_grams': '150',
    'food_name_snapshot':
        'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
    'calories_snapshot': '195',
    'carbohydrate_snapshot': '42.3',
    'protein_snapshot': '4.035',
    'fat_snapshot': '0.42',
  },
  {
    'id': 'm1-egg',
    'user_id': 'synth-user',
    'diary_date': date,
    'meal_kind': 'meal',
    'meal_number': 1,
    'quantity_grams': '100',
    'food_name_snapshot': 'Trứng gà nguyên quả, luộc chín',
    'calories_snapshot': '155',
    'carbohydrate_snapshot': '1.12',
    'protein_snapshot': '12.6',
    'fat_snapshot': '10.6',
  },
  {
    'id': 'm2-chicken',
    'user_id': 'synth-user',
    'diary_date': date,
    'meal_kind': 'meal',
    'meal_number': 2,
    'quantity_grams': '200',
    'food_name_snapshot': 'Ức gà bỏ da, không xương, nướng chín',
    'calories_snapshot': '330',
    'carbohydrate_snapshot': '0',
    'protein_snapshot': '62',
    'fat_snapshot': '7.2',
  },
  {
    'id': 'snack-banana',
    'user_id': 'synth-user',
    'diary_date': date,
    'meal_kind': 'snack',
    'meal_number': null,
    'quantity_grams': '118',
    'food_name_snapshot': 'Chuối chín hoặc hơi chín, tươi',
    'calories_snapshot': '105.02',
    'carbohydrate_snapshot': '26.904',
    'protein_snapshot': '1.2862',
    'fat_snapshot': '0.3894',
  },
];

List<Map<String, Object?>> _sampleOverTargetRows(String date) => [
  ..._sampleLoggedRows(date),
  {
    'id': 'm3-pho',
    'user_id': 'synth-user',
    'diary_date': date,
    'meal_kind': 'meal',
    'meal_number': 3,
    'quantity_grams': '650',
    'food_name_snapshot': 'Phở bò chín · tô lớn (ước tính)',
    'calories_snapshot': '1455.5',
    'carbohydrate_snapshot': '185.2',
    'protein_snapshot': '68.4',
    'fat_snapshot': '46.3',
  },
];

Future<({ProviderContainer container, _SyntheticSource source})> _pumpApp(
  WidgetTester tester, {
  required Size size,
  required List<Map<String, Object?>> Function(String date) rowsForDate,
  DailyGoalReader? goal,
  DailyGoalWriter? writer,
  String initialLocation = '/today',
  bool markNamedMeals = true,
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  await _loadLocalFonts();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (disableAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);

  final auth = FakeAuthenticationGateway(
    session: const AuthUserSession(userId: 'synth-user'),
    onboardingComplete: true,
  )..nickname = 'Minh';
  final store = MemoryNutritionPendingStore();
  if (markNamedMeals) {
    for (final (id, slot) in [
      ('m1-rice', 1),
      ('m1-egg', 1),
      ('m2-chicken', 2),
      ('m3-pho', 3),
    ]) {
      await store.markNamed(mealDigest('synth-user', id, '2026-12-15', slot));
    }
  }
  final source = _SyntheticSource(
    (date) => NutritionDiaryPage(rows: rowsForDate(date), isComplete: true),
  );
  final container = ProviderContainer(
    overrides: [
      authenticationGatewayProvider.overrideWithValue(auth),
      nutritionPendingStoreProvider.overrideWithValue(store),
      dailyGoalReaderProvider.overrideWithValue(goal),
      dailyGoalWriterProvider.overrideWithValue(
        writer ?? (owner, date, kcal, revision) async {},
      ),
      nutritionDiarySourceProvider.overrideWithValue(() => source),
      nutritionDiaryClockProvider.overrideWithValue(
        () => DateTime(2026, 12, 15, 19, 30),
      ),
    ],
  );
  final router = createAppRouter(
    initialLocation: initialLocation,
    readAuth: () => const AuthViewState(
      session: AuthSessionState(
        status: AuthStatus.signedInComplete,
        userId: 'synth-user',
      ),
    ),
  );
  addTearDown(() async {
    router.dispose();
    container.dispose();
    await auth.dispose();
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: NouraApp(router: router),
    ),
  );
  await tester.pumpAndSettle();
  return (container: container, source: source);
}

DailyGoalReader _sampleGoal({
  int calories = 1850,
  int protein = 125,
  String recorded = "2026-12-14T04:00:00Z",
}) =>
    (owner, date) async => DailyGoal.fromRow(owner, {
      'user_id': owner,
      'effective_on': date,
      'recorded_at': recorded,
      'daily_calories': calories,
      'protein_grams': protein,
      'fat_grams': 60,
      'carbohydrate_grams': 200,
      'suggested': 1850,
      'maintenance': 2200,
      'min_kcal': 1700,
      'max_kcal': 2500,
    });

void main() {
  for (final lateFirst in [true, false]) {
    testWidgets(
      'goal revision protects timed-out write, lateFirst=$lateFirst',
      (tester) async {
        var stored = 1850;
        var version = DateTime.utc(2026, 12, 14, 4, 0, 0, 0, 123);
        final pending = Completer<void>();
        final sent = <int>[];
        var rejected = 0;
        await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: (_) => [],
          goal: (owner, date) => _sampleGoal(
            calories: stored,
            recorded: version.toIso8601String(),
          )(owner, date),
          writer: (owner, date, kcal, expected) async {
            sent.add(kcal);
            if (sent.length == 1) await pending.future;
            if (expected != version) {
              rejected++;
              throw GoalRevisionConflict();
            }
            stored = kcal;
            version = version.add(const Duration(microseconds: 1));
          },
        );
        await tester.tap(find.byKey(const Key('edit-daily-calories')));
        await tester.pumpAndSettle();
        final save = find.byKey(const Key('save-calories'));
        final field = find.byKey(const Key('calorie-input'));
        await tester.enterText(field, '2000');
        await tester.pump();
        await tester.tap(save);
        await tester.pump(const Duration(seconds: 13));
        await tester.pumpAndSettle();
        expect(find.textContaining('Chưa xác nhận'), findsOneWidget);
        if (lateFirst) {
          await tester.enterText(field, '1900');
          await tester.pump();
          await tester.tap(save);
          await tester.pumpAndSettle();
          expect(stored, 1900);
        }
        pending.complete();
        await tester.pumpAndSettle();
        expect(sent, lateFirst ? [2000, 1900] : [2000]);
        expect(stored, lateFirst ? 1900 : 2000);
        expect(rejected, lateFirst ? 1 : 0);
        if (!lateFirst) {
          expect(find.textContaining('Mục tiêu đã thay đổi'), findsOneWidget);
          expect(save, findsNothing);
        }
      },
    );
  }
  testWidgets('another device changed the goal while editing', (tester) async {
    await _pumpApp(
      tester,
      size: const Size(390, 844),
      rowsForDate: (_) => [],
      goal: _sampleGoal(),
      writer: (_, _, _, _) async => throw GoalRevisionConflict(),
    );
    await tester.tap(find.byKey(const Key('edit-daily-calories')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('save-calories')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mục tiêu đã thay đổi'), findsOneWidget);
    expect(find.byKey(const Key('save-calories')), findsNothing);
  });

  testWidgets('water level animates to the intake fraction and caps at full', (
    tester,
  ) async {
    Future<void> draw(double? value, {bool reduced = false}) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: LiquidEnergyGauge(
              ratio: value,
              size: 150,
              child: const SizedBox.shrink(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    TweenAnimationBuilder<double> gauge() =>
        tester.widget<TweenAnimationBuilder<double>>(
          find.byType(TweenAnimationBuilder<double>),
        );
    await draw(null);
    expect(gauge().tween.end, 0);
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(),
        child: Center(
          child: LiquidEnergyGauge(
            ratio: .42,
            size: 150,
            child: SizedBox.shrink(),
          ),
        ),
      ),
    );
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 240));
    expect(tester.binding.transientCallbackCount, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.binding.transientCallbackCount, 0);
    expect(gauge().tween.end, .42);
    expect(gauge().duration, greaterThan(Duration.zero));
    await draw(1.24, reduced: true);
    expect(gauge().tween.end, 1);
    expect(gauge().duration, Duration.zero);
    expect(tester.binding.transientCallbackCount, 0);
  });
  test(
    'immediate goals respect Vietnam day boundaries and preserve legacy dates',
    () {
      final row = <String, dynamic>{
        'user_id': 'a',
        'effective_on': '2026-12-17',
        'recorded_at': '2026-12-16T17:00:00Z',
        'daily_calories': 2000,
        'protein_grams': 100,
        'immediate': true,
      };
      expect(DailyGoal.fromRow('a', row).date, '2026-12-17');
      expect(() => DailyGoal.fromRow('b', row), throwsFormatException);
      row['immediate'] = false;
      expect(() => DailyGoal.fromRow('a', row), throwsFormatException);
      row['effective_on'] = '2026-12-18';
      expect(DailyGoal.fromRow('a', row).date, '2026-12-18');
      expect(fiberTargetGrams(2000), 28);
      expect(fiberTargetGrams(2330), 33);
    },
  );
  testWidgets(
    'edits intake and deficit, protects limits, restores suggestion and refreshes',
    (tester) async {
      var saved = 1850;
      final values = <int>[];
      await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: (_) => [],
        goal: (owner, date) => _sampleGoal(calories: saved)(owner, date),
        writer: (owner, date, kcal, revision) async {
          expect(owner, 'synth-user');
          expect(revision, DateTime.utc(2026, 12, 14, 4));
          expect(date, '2026-12-15');
          values.add(kcal);
          saved = kcal;
        },
      );
      final edit = find.byKey(const Key('edit-daily-calories'));
      final save = find.byKey(const Key('save-calories'));
      final field = find.byKey(const Key('calorie-input'));
      expect(find.text('0 / 26 g'), findsOneWidget);
      for (final id in ['carb', 'protein', 'fat', 'fiber']) {
        expect(find.byKey(Key('progress-$id')), findsOneWidget);
      }
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thâm hụt'));
      await tester.pumpAndSettle();
      await tester.enterText(field, '501');
      await tester.pump();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(field, '200');
      await tester.pump();
      expect(find.text('Chất xơ 28 g'), findsOneWidget);
      expect(values, isEmpty);
      final submit = tester.widget<FilledButton>(save).onPressed!;
      submit();
      submit();
      await tester.pumpAndSettle();
      expect(values, [2000]);
      expect(find.text('0 / 28 g'), findsOneWidget);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('suggested-calories')));
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(values, [2000, 1850]);
    },
  );

  testWidgets(
    'large text goal editor keeps input available after failed save',
    (tester) async {
      await _pumpApp(
        tester,
        size: const Size(320, 710),
        textScale: 1.8,
        rowsForDate: (_) => [],
        goal: _sampleGoal(),
        writer: (_, _, _, _) async => throw StateError('network'),
      );
      final edit = find.byKey(const Key('edit-daily-calories'));
      await tester.ensureVisible(edit);
      await tester.pumpAndSettle();
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final save = find.byKey(const Key('save-calories'));
      await tester.enterText(find.byKey(const Key('calorie-input')), '1900');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(find.textContaining('Chưa xác nhận'), findsOneWidget);
      expect(find.text('1900'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('small overage shows the same warning as the numeric delta', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      size: const Size(390, 844),
      goal: _sampleGoal(),
      rowsForDate: (date) => [
        {..._sampleLoggedRows(date).first, 'calories_snapshot': '1850.1'},
      ],
    );
    expect(
      find.byKey(const Key('nutrition-over-target-badge')),
      findsOneWidget,
    );
    expect(find.text('Vượt mục tiêu'), findsOneWidget);
    expect(find.text('0,1 kcal'), findsOneWidget);
    expect(find.text('>100%'), findsOneWidget);
    expect(
      tester.widget<LiquidEnergyGauge>(find.byType(LiquidEnergyGauge)).level,
      EnergyLevel.over,
    );
  });
  testWidgets('meal labels and subtotals wrap at 320 with 180% text', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      size: const Size(320, 740),
      goal: _sampleGoal(),
      rowsForDate: _sampleLoggedRows,
      initialLocation: '/diary',
      textScale: 1.8,
    );
    expect(tester.takeException(), isNull);
    final sections = find.byType(M61bMealSection);
    expect(sections, findsWidgets);
    for (final meal in tester.widgetList<M61bMealSection>(sections)) {
      final label = tester.getRect(find.text(meal.title));
      final badge = tester.getRect(
        find.byKey(Key('meal-subtotal-${meal.title}')),
      );
      expect(badge.right, lessThanOrEqualTo(320));
      expect(badge.overlaps(label), isFalse);
      expect(label.width, greaterThan(0));
    }
  });

  testWidgets('diary at 320 with large text and reduced motion', (
    tester,
  ) async {
    await _pumpApp(
      tester,
      size: const Size(320, 740),
      goal: _sampleGoal(),
      rowsForDate: _sampleLoggedRows,
      initialLocation: '/diary',
      textScale: 1.5,
      disableAnimations: true,
    );
    expect(tester.takeException(), isNull);
    await _saveShot(tester, 'diary_large_text_320');
  });
  testWidgets('expanded details follow the meal entry when reordered', (
    tester,
  ) async {
    final entries = _sampleLoggedRows(
      '2026-12-15',
    ).take(2).map(NutritionDiarySnapshot.fromRow).toList();
    Future<void> showRows(List<NutritionDiarySnapshot> items) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: M61bMealSection(
                title: 'Bữa sáng',
                icon: Icons.sunny,
                entries: items,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showRows(entries);
    await tester.tap(find.byKey(const Key('diary-entry-m1-rice')));
    await tester.pumpAndSettle();
    await showRows(entries.reversed.toList());
    expect(
      find.byKey(const Key('diary-entry-original-m1-rice')),
      findsOneWidget,
    );
  });
  testWidgets('two rapid food taps open only one page', (tester) async {
    await _pumpApp(
      tester,
      size: const Size(390, 844),
      rowsForDate: _sampleLoggedRows,
    );
    final add = find.byKey(const Key('today-add'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(add, findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(add, findsOneWidget);
  });
  group('M6-1B meal math and exact short food name rules', () {
    test(
      'sums meal kcal with exact fixed-point decimals, not rounded values',
      () {
        final a = NutritionDiarySnapshot.fromRow({
          'id': 'a',
          'user_id': 'u',
          'diary_date': '2026-12-15',
          'meal_kind': 'meal',
          'meal_number': 1,
          'quantity_grams': '50',
          'food_name_snapshot': 'Món A',
          'calories_snapshot': '0.14',
          'carbohydrate_snapshot': '0.14',
          'protein_snapshot': '0.14',
          'fat_snapshot': '0.14',
        });
        final b = NutritionDiarySnapshot.fromRow({
          'id': 'b',
          'user_id': 'u',
          'diary_date': '2026-12-15',
          'meal_kind': 'meal',
          'meal_number': 1,
          'quantity_grams': '50',
          'food_name_snapshot': 'Món B',
          'calories_snapshot': '0.14',
          'carbohydrate_snapshot': '0.14',
          'protein_snapshot': '0.14',
          'fat_snapshot': '0.14',
        });
        // Individual display(1) would be 0.1 + 0.1 = 0.2,
        // but exact fixed-point sum is 0.28 -> display(1) = '0.3'.
        final sum = m61bSumMealNutrition([a, b]);
        expect(sum.values['kcal']!.decimal, '0.2800');
        expect(sum.values['kcal']!.display(1), '0.3');
      },
    );

    test(
      'shortens only exact known catalog strings and keeps prep state clear',
      () {
        final rice = m61bResolveFoodDisplayName(
          'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
        );
        expect(rice.displayName, 'Cơm gạo trắng nấu chín');
        expect(
          rice.originalName,
          'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
        );

        final rawChicken = m61bResolveFoodDisplayName(
          'Ức gà bỏ da, không xương, sống',
        );
        final grilledChicken = m61bResolveFoodDisplayName(
          'Ức gà bỏ da, không xương, nướng chín',
        );
        expect(
          rawChicken.displayName,
          isNot(equals(grilledChicken.displayName)),
        );
        expect(rawChicken.displayName, contains('sống'));
        expect(grilledChicken.displayName, contains('nướng chín'));

        final unknown = m61bResolveFoodDisplayName(
          'Phở bò chín · tô lớn (ước tính)',
        );
        expect(unknown.displayName, 'Phở bò chín · tô lớn (ước tính)');
        expect(unknown.originalName, isNull);
      },
    );
  });

  group('M6-1B Today & Diary visual hierarchy, ring, and accessibility', () {
    testWidgets(
      'shows a liquid gauge, aligned nutrient pairs at 390px and Tổng kết giai đoạn',
      (tester) async {
        await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: _sampleLoggedRows,
          goal: _sampleGoal(),
          initialLocation: '/today',
        );

        expect(find.byType(LiquidEnergyGauge), findsOneWidget);
        expect(find.byKey(const Key('nutrition-energy-ring')), findsOneWidget);
        expect(find.text('785,0 kcal'), findsOneWidget);
        expect(find.text('42%'), findsOneWidget);
        expect(find.text('Tổng kết giai đoạn'), findsOneWidget);
        expect(find.text('Tổng kết tiến trình'), findsNothing);

        // The two pairs should align within each row, including partial fiber data.
        final proteinY = tester
            .getTopLeft(find.byKey(const Key('nutrition-total-protein')))
            .dy;
        final carbY = tester
            .getTopLeft(find.byKey(const Key('nutrition-total-carb')))
            .dy;
        final fatY = tester
            .getTopLeft(find.byKey(const Key('nutrition-total-fat')))
            .dy;
        expect((proteinY - carbY).abs(), lessThanOrEqualTo(0.5));
        final fiberY = tester
            .getTopLeft(find.byKey(const Key('nutrition-total-fiber')))
            .dy;
        expect((fatY - fiberY).abs(), lessThanOrEqualTo(0.5));
        expect(fatY, greaterThan(carbY));
        expect(find.text('1.065 kcal'), findsOneWidget);
        expect(find.text('1.850 kcal'), findsOneWidget);
      },
    );

    testWidgets(
      'omits progress ring and percentage when no daily goal is active and shows beginner starter banner on empty day',
      (tester) async {
        await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: (_) => const [],
          goal: (_, _) async => null,
          initialLocation: '/today',
        );

        expect(
          tester
              .widget<LiquidEnergyGauge>(find.byType(LiquidEnergyGauge))
              .ratio,
          isNull,
        );
        expect(find.byKey(const Key('nutrition-energy-ring')), findsNothing);
        expect(find.textContaining('%'), findsNothing);
        expect(find.byKey(const Key('today-beginner-banner')), findsOneWidget);
        expect(find.byKey(const Key('today-add')), findsOneWidget);
        expect(find.byKey(const Key('today-workout')), findsOneWidget);
      },
    );

    testWidgets(
      'handles over-target state (>100%) cleanly without FlutterError or clipped digits',
      (tester) async {
        await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: _sampleOverTargetRows,
          goal: _sampleGoal(),
          initialLocation: '/today',
        );

        expect(tester.takeException(), isNull);
        expect(find.byType(LiquidEnergyGauge), findsOneWidget);
        expect(
          find.byKey(const Key('nutrition-over-target-badge')),
          findsOneWidget,
        );
        expect(find.text('121%'), findsOneWidget);
        expect(find.text('2.240,5 kcal'), findsOneWidget);
        expect(find.text('Vượt mục tiêu'), findsOneWidget);
        expect(find.text('390,5 kcal'), findsOneWidget);
        expect(
          tester
              .widget<LinearProgressIndicator>(
                find.byKey(const Key('nutrition-energy-ring')),
              )
              .value,
          1,
        );
      },
    );

    testWidgets(
      'Diary displays meal subtotals, local FoodIllustration, and expandable original USDA name + macros',
      (tester) async {
        await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: _sampleLoggedRows,
          goal: _sampleGoal(),
          initialLocation: '/diary',
        );

        expect(find.byType(FoodIllustration), findsWidgets);
        // Bữa sáng = 195 + 155 = 350,0 kcal
        expect(find.byKey(const Key('meal-subtotal-Bữa sáng')), findsOneWidget);
        expect(find.text('350,0 kcal'), findsOneWidget);
        // Short clean headline shown by default
        expect(find.text('Cơm gạo trắng nấu chín'), findsOneWidget);

        // Tap entry to view original full USDA name and macro breakdown
        await tester.tap(find.byKey(const Key('diary-entry-m1-rice')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const Key('diary-entry-original-m1-rice')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Tên gốc: Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
          ),
          findsOneWidget,
        );
        expect(find.text('Đạm 4,0 g'), findsOneWidget);
      },
    );

    testWidgets(
      'week calendar ignores redundant tap on active day and bottom Add opens once without duplicating events',
      (tester) async {
        final env = await _pumpApp(
          tester,
          size: const Size(390, 844),
          rowsForDate: _sampleLoggedRows,
          goal: _sampleGoal(),
          initialLocation: '/today',
        );

        final initialCalls = env.source.calls;
        // Tapping currently selected day (15/12/2026) must not trigger reload.
        await tester.tap(find.text('15'));
        await tester.pumpAndSettle();
        expect(env.source.calls, initialCalls);

        // The central Add opens the sheet once. Search pushes the food route.
        await tester.tap(
          find.byKey(const ValueKey('add-navigation-destination')),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('quick-add-sheet')), findsOneWidget);
        await tester.tap(find.byKey(const Key('quick-add-search')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nutrition-add-page')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  testWidgets(
    'week is opt-in, reuses selected day, skips future days and opens a date',
    (tester) async {
      final env = await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: _sampleLoggedRows,
        initialLocation: '/today',
      );
      final initial = env.source.calls;
      await tester.tap(find.byKey(const Key('energy-week')));
      await tester.pumpAndSettle();
      expect(env.source.calls, initial + 1);
      expect(find.text('1.570,0 kcal'), findsOneWidget);
      expect(find.text('Đã ghi món trong 2/7 ngày'), findsOneWidget);
      await tester.tap(find.byKey(const Key('energy-day-2026-12-16')));
      await tester.pumpAndSettle();
      expect(env.source.calls, initial + 1);
      await tester.tap(find.byKey(const Key('energy-day-2026-12-14')));
      await tester.pumpAndSettle();
      expect(find.text('14/12/2026'), findsOneWidget);
      expect(find.byType(LiquidEnergyGauge), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('week failure never presents partial totals as a full week', (
    tester,
  ) async {
    var offline = true;
    await _pumpApp(
      tester,
      size: const Size(390, 844),
      rowsForDate: (date) {
        if (offline && date == '2026-12-14') throw StateError('offline');
        return _sampleLoggedRows(date);
      },
      initialLocation: '/today',
    );
    await tester.tap(find.byKey(const Key('energy-week')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('energy-week-total')), findsNothing);
    expect(find.text('Chưa tải được cả tuần.'), findsOneWidget);
    offline = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('1.570,0 kcal'), findsOneWidget);
  });
  for (final width in [320.0, 354.0, 355.0, 360.0, 412.0]) {
    testWidgets('large day and week labels wrap at $width', (tester) async {
      await _pumpApp(
        tester,
        size: Size(width, 844),
        textScale: width == 320 ? 1.8 : 1.2,
        rowsForDate: _sampleOverTargetRows,
        goal: _sampleGoal(),
        initialLocation: '/today',
        disableAnimations: true,
      );
      expect(tester.takeException(), isNull);
      final toggle = find.byKey(const Key('energy-week'));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('energy-week-total')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  group('NOURA-UI-1B visual capture', () {
    testWidgets('long kcal stays at the vessel center on 320 px', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: const Size(320, 740),
        goal: _sampleGoal(),
        rowsForDate: (date) => [
          {..._sampleLoggedRows(date).first, 'calories_snapshot': '10000.5'},
        ],
      );
      final gauge = find.byType(LiquidEnergyGauge);
      final digits = find.byKey(const Key('nutrition-total-kcal'));
      final center = tester.getCenter(gauge);
      expect((tester.getCenter(digits) - center).distance, lessThan(.1));
      expect(
        tester.getBottomLeft(find.text('Đã nạp')).dy,
        lessThan(tester.getTopLeft(digits).dy),
      );
      expect(
        tester.getTopLeft(digits).dx,
        greaterThan(tester.getTopLeft(gauge).dx + 8),
      );
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'long_320');
    });
    for (final dark in [false, true]) {
      for (final level in EnergyLevel.values) {
        testWidgets('calorie level ${level.name} dark $dark', (tester) async {
          tester.platformDispatcher.platformBrightnessTestValue = dark
              ? Brightness.dark
              : Brightness.light;
          addTearDown(
            tester.platformDispatcher.clearPlatformBrightnessTestValue,
          );
          final kcal = switch (level) {
            EnergyLevel.filling => '1849.9',
            EnergyLevel.met => '1850',
            EnergyLevel.over => '1900',
          };
          await _pumpApp(
            tester,
            size: const Size(390, 844),
            goal: _sampleGoal(),
            rowsForDate: (date) => [
              {..._sampleLoggedRows(date).first, 'calories_snapshot': kcal},
            ],
          );
          expect(
            tester
                .widget<LiquidEnergyGauge>(find.byType(LiquidEnergyGauge))
                .level,
            level,
          );
          expect(
            find.text(switch (level) {
              EnergyLevel.filling => '<100%',
              EnergyLevel.met => '100%',
              EnergyLevel.over => '103%',
            }),
            findsOneWidget,
          );
          expect(
            find.text(switch (level) {
              EnergyLevel.filling => 'Còn lại',
              EnergyLevel.met => 'Đã đạt',
              EnergyLevel.over => 'Vượt mục tiêu',
            }),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          expect(
            (tester.getCenter(find.byKey(const Key('nutrition-total-kcal'))) -
                    tester.getCenter(find.byType(LiquidEnergyGauge)))
                .distance,
            lessThan(.1),
          );
          await _saveShot(tester, '${level.name}_${dark ? "dark" : "light"}');
        });
      }
    }
    testWidgets('dark day and week, actual typography', (tester) async {
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: _sampleLoggedRows,
        goal: _sampleGoal(),
        initialLocation: '/today',
      );
      await _saveShot(tester, 'today_dark');
      await tester.tap(find.byKey(const Key('energy-week')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('energy-week-total')), findsOneWidget);
      await _saveShot(tester, 'today_week');
    });
    for (final width in [320.0, 390.0, 480.0]) {
      testWidgets('captures Today logged state at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpApp(
          tester,
          size: Size(width, 844),
          rowsForDate: _sampleLoggedRows,
          goal: _sampleGoal(),
          initialLocation: '/today',
        );
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'today_${width.toInt()}');
      });

      testWidgets('captures Diary logged state at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpApp(
          tester,
          size: Size(width, 844),
          rowsForDate: _sampleLoggedRows,
          goal: _sampleGoal(),
          initialLocation: '/diary',
        );
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'diary_${width.toInt()}');
      });
    }

    testWidgets('captures Today empty beginner state at 390 px', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: (_) => const [],
        goal: (_, _) async => null,
        initialLocation: '/today',
      );
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'today_empty_390');
    });

    testWidgets('captures Today over-target state at 390 px', (tester) async {
      await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: _sampleOverTargetRows,
        goal: _sampleGoal(),
        initialLocation: '/today',
      );
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'today_over_target_390');
    });

    testWidgets('captures Today large-text narrow 320 px state', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: const Size(320, 740),
        rowsForDate: _sampleLoggedRows,
        goal: _sampleGoal(),
        initialLocation: '/today',
        textScale: 1.5,
      );
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'today_large_text_320');
    });

    testWidgets('captures reduced-motion Today & Diary state at 390 px', (
      tester,
    ) async {
      await _pumpApp(
        tester,
        size: const Size(390, 844),
        rowsForDate: _sampleLoggedRows,
        goal: _sampleGoal(),
        initialLocation: '/today',
        disableAnimations: true,
      );
      await tester.tap(find.text('Nhật ký'));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'reduced_motion_diary_390');
    });
  });
}
