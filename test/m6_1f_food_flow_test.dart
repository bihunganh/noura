import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/data/private_food_gateway.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/domain/private_food.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1f_food_detail.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';

import 'features/nutrition_diary/nutrition_add_controller_test.dart'
    show AddGateway, foodId;
import 'helpers/auth_fakes.dart';

class _FakePrivatePort implements PrivateFoodPort {
  @override
  Future<List<OwnedFood>> listOwned(String owner) async => [
    (
      id: foodId,
      name: 'Món kiểm thử',
      brand: 'Sữa Việt',
      kcal: FoodAmount.parse('100.1'),
    ),
  ];
  @override
  Future<PrivateFood> read(String owner, NutritionFoodSelection food) async {
    throw UnimplementedError();
  }

  @override
  Future<String> save(String owner, PrivateFood value) async => foodId;
}

NutritionFood _syntheticRice() => NutritionFood(
  id: '11111111-1111-4111-8111-111111111116',
  kind: 'catalog',
  name: 'Cơm gạo trắng hạt dài, không tăng cường vi chất, nấu chín, không muối',
  estimated: false,
  per100g: FoodNutrition({
    'kcal': '130',
    'protein': '2.69',
    'carb': '28.2',
    'fat': '0.28',
  }),
  source: NutritionFoodSource(
    type: 'usda_fdc',
    reference: 'fdc:169757',
    version: 'SR Legacy, April 2018',
    preparation: 'cooked, unenriched, without salt',
    attribution: 'U.S. Department of Agriculture, FoodData Central',
  ),
);

NutritionFood _syntheticEgg() => NutritionFood(
  id: '11111111-1111-4111-8111-111111111104',
  kind: 'catalog',
  name: 'Trứng gà nguyên quả, luộc chín',
  estimated: false,
  per100g: FoodNutrition({
    'kcal': '155',
    'protein': '12.58',
    'carb': '1.12',
    'fat': '10.61',
  }),
  source: NutritionFoodSource(
    type: 'usda_fdc',
    reference: 'fdc:173424',
    version: 'SR Legacy, April 2018',
    preparation: 'cooked, hard-boiled',
    attribution: 'U.S. Department of Agriculture, FoodData Central',
  ),
);

NutritionFood _syntheticZeroFood() => NutritionFood(
  id: '11111111-1111-4111-8111-111111111199',
  kind: 'catalog',
  name: 'Nước lọc tinh khiết',
  estimated: false,
  per100g: FoodNutrition({
    'kcal': '0',
    'protein': '0',
    'carb': '0',
    'fat': '0',
  }),
  source: NutritionFoodSource(
    type: 'usda_fdc',
    reference: 'fdc:173647',
    version: 'SR Legacy, April 2018',
    preparation: 'plain',
    attribution: 'U.S. Department of Agriculture, FoodData Central',
  ),
);

const _capturePhase = String.fromEnvironment('NOURA_UI_1F_CAPTURE');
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
      final out = Directory('build/ui-1f')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<AddGateway> _pumpAddScreen(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
  NutritionFood? food,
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
    session: const AuthUserSession(userId: 'synth-1f-user'),
    onboardingComplete: true,
  );
  final gateway = AddGateway();
  if (food != null) gateway.respond = (_, _) => [food];
  final container = ProviderContainer(
    overrides: [
      authenticationGatewayProvider.overrideWithValue(auth),
      nutritionFoodGatewayProvider.overrideWithValue(gateway),
      privateFoodPortProvider.overrideWithValue(_FakePrivatePort()),
      nutritionDiaryClockProvider.overrideWithValue(
        () => DateTime(2026, 12, 16, 8, 30),
      ),
    ],
  );
  addTearDown(() async {
    container.dispose();
    await auth.dispose();
  });

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: NouraTheme.light,
        home: const NutritionAddScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return gateway;
}

void main() {
  group('NOURA-UI-1F visual capture', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('captures initial Add Food screen at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpAddScreen(tester, size: Size(width, 844));
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'add_start_${width.toInt()}');
      });

      testWidgets(
        'captures selected food with live kcal preview at ${width.toInt()} px',
        (tester) async {
          final rice = _syntheticRice();
          await _pumpAddScreen(tester, size: Size(width, 844), food: rice);
          await tester.tap(find.byKey(const Key('quick-Cơm')));
          await tester.pumpAndSettle();
          await tester.tap(find.text(rice.name));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byKey(const Key('portion-rice')));
          await tester.tap(find.byKey(const Key('portion-rice')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _saveShot(tester, 'food_detail_${width.toInt()}');
        },
      );
    }

    testWidgets('captures natural search Phở at 390 px', (tester) async {
      await _pumpAddScreen(tester, size: const Size(390, 844));
      await tester.enterText(
        find.byKey(const Key('nutrition-food-search')),
        'Phở',
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'pho_search_390');
    });

    testWidgets('captures large text 150% at 320 px', (tester) async {
      final egg = _syntheticEgg();
      await _pumpAddScreen(
        tester,
        size: const Size(320, 844),
        textScale: 1.5,
        food: egg,
      );
      await tester.tap(find.byKey(const Key('quick-Trứng')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(egg.name));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('portion-egg')));
      await tester.tap(find.byKey(const Key('portion-egg')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'food_detail_large_320');
    });

    testWidgets('captures reduced motion live update at 390 px', (
      tester,
    ) async {
      final rice = _syntheticRice();
      await _pumpAddScreen(
        tester,
        size: const Size(390, 844),
        disableAnimations: true,
        food: rice,
      );
      await tester.tap(find.byKey(const Key('quick-Cơm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('portion-rice')));
      await tester.tap(find.byKey(const Key('portion-rice')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('portion-step-50')));
      await tester.tap(find.byKey(const Key('portion-step-50')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'reduced_motion_390');
    });
  });

  test('ring segments use energy and preserve the smallest segment', () {
    final parts = macroFractions(28.6, 2.4, 0.2);
    expect(parts.last, closeTo(1.8 / 125.8, 1e-9));
    expect(macroPercentages(parts), [91, 8, 1]);
    expect(macroPercentages(macroFractions(0, 0, 0)), [0, 0, 0]);
    expect(macroPercentages(macroFractions(1, 1, 1)).last, 53);
  });
  testWidgets(
    '8024 initial colored ring, live ruler, full nutrients, no implicit save',
    (tester) async {
      final rice = _syntheticRice();
      final gateway = await _pumpAddScreen(tester, food: rice);
      await tester.tap(find.byKey(const Key('quick-Cơm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();
      final ring = tester.widget<M61fMacroRing>(find.byType(M61fMacroRing));
      expect([ring.carb, ring.protein, ring.fat], [28.2, 2.69, 0.28]);
      expect(find.text('89%'), findsOneWidget);
      final toggle = find.byKey(const Key('nutrition-details-toggle'));
      expect(find.text('Chất xơ'), findsNothing);
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Chất xơ'), findsOneWidget);
      expect(find.text('0,4 g'), findsOneWidget);
      final mineral = find.text('Khoáng chất');
      await tester.ensureVisible(mineral);
      await tester.tap(mineral);
      await tester.pumpAndSettle();
      expect(find.text('Kali'), findsOneWidget);
      expect(find.text('35 mg'), findsOneWidget);
      final slider = find.byKey(const Key('gram-ruler'));
      await tester.ensureVisible(slider);
      await tester.timedDrag(
        slider,
        const Offset(-98, 0),
        const Duration(milliseconds: 900),
      );
      await tester.pumpAndSettle();
      final field = find.byKey(const Key('nutrition-log-grams'));
      final mass = int.parse(tester.widget<TextField>(field).controller!.text);
      expect(mass, greaterThan(100));
      expect(tester.testTextInput.isVisible, isFalse);
      expect(find.text('0,4 g'), findsNothing);
      expect(gateway.writes, isEmpty);
      await tester.ensureVisible(find.byTooltip('Tăng 1 g'));
      await tester.tap(find.byTooltip('Tăng 1 g'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(field).controller!.text,
        (mass + 1).toString(),
      );
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Kali'), findsNothing);
      expect(gateway.writes, isEmpty);
    },
  );
  testWidgets(
    '8024 tap 150 g tick after drag, wait, save exact displayed grams as snack',
    (tester) async {
      final rice = NutritionFood(
        id: '11111111-1111-4111-8111-111111111116',
        kind: 'catalog',
        name: 'Cơm gạo trắng hạt vừa, nấu chín, không tăng cường vi chất',
        estimated: false,
        per100g: FoodNutrition({
          'kcal': '130',
          'protein': '2.38',
          'carb': '28.59',
          'fat': '0.21',
        }),
        source: NutritionFoodSource(
          type: 'usda_fdc',
          reference: 'fdc:168930',
          version: 'SR Legacy, April 2018',
          preparation: 'cooked, unenriched',
          attribution: 'USDA',
        ),
      );
      final gateway = await _pumpAddScreen(
        tester,
        food: rice,
        size: const Size(360, 800),
      );
      await tester.tap(find.byKey(const Key('nutrition-log-meal')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Bữa phụ'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('quick-Cơm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();
      final ruler = find.byKey(const Key('gram-ruler'));
      await tester.ensureVisible(ruler);
      await tester.timedDrag(
        ruler,
        const Offset(-230, 0),
        const Duration(milliseconds: 650),
      );
      await tester.pumpAndSettle();
      final scrollable = find.descendant(
        of: ruler,
        matching: find.byType(Scrollable),
      );
      final scroll = tester.state<ScrollableState>(scrollable);
      final delta = 149 * 7 - scroll.position.pixels;
      expect(delta.abs(), lessThan(tester.getSize(ruler).width / 2));
      await tester.tapAt(tester.getCenter(ruler) + Offset(delta, 0));
      await tester.pumpAndSettle();
      expect(find.text('195,0 kcal'), findsOneWidget);
      await tester.pump(const Duration(seconds: 10));
      final confirm = find.byKey(const Key('nutrition-log-confirm'));
      await tester.ensureVisible(confirm);
      await tester.pumpAndSettle();
      expect(find.text('Thêm vào Bữa phụ'), findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(gateway.writes.single.command.grams.decimal, '150.0000');
      expect(gateway.writes.single.command.mealNumber, isNull);
    },
  );
  for (final scale in [1.0, 1.5, 1.8]) {
    testWidgets('8025 two ordered rows at 320dp, text scale $scale', (
      tester,
    ) async {
      final gateway = await _pumpAddScreen(
        tester,
        size: const Size(320, 844),
        textScale: scale,
      );
      Rect row(List<String> keys) {
        final boxes = [
          for (final key in keys) tester.getRect(find.byKey(Key(key))),
        ];
        for (final (index, box) in boxes.indexed) {
          expect(box.height, greaterThanOrEqualTo(48));
          expect(box.width, greaterThanOrEqualTo(48));
          expect(box.top, closeTo(boxes.first.top, 0.1));
          expect(
            box.left,
            greaterThanOrEqualTo(
              index == 0 ? 0.0 : boxes[index - 1].right - 0.01,
            ),
          );
          expect(box.right, lessThanOrEqualTo(320));
        }
        return boxes.first;
      }

      final top = row([
        'nutrition-manual-open',
        'nutrition-draft-open',
        'recipe-open',
        'barcode-open',
      ]);
      final tabs = row([
        'food-catalog',
        'food-recent',
        'food-favorites',
        'food-owned',
      ]);
      final field = tester.getRect(
        find.byKey(const Key('nutrition-food-search')),
      );
      expect(top.bottom, lessThan(field.top));
      expect(tabs.top, greaterThan(field.bottom));
      for (final label in [
        'Tìm món',
        'Trợ lý',
        'Công thức',
        'Quét mã',
        'Thực phẩm',
        'Gần đây',
        'Yêu thích',
        'Của tôi',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      expect(find.byType(ExpansionTile), findsNothing);
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'nav_320_$scale');
      expect(gateway.writes, isEmpty);
    });
  }

  testWidgets(
    '8025 search is scoped to a tab and returns to the same food results',
    (tester) async {
      final gateway = await _pumpAddScreen(tester, food: _syntheticRice());
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      await tap('quick-Cơm');
      final rice = find.text(_syntheticRice().name);
      expect(rice, findsOneWidget);
      await tap('food-recent');
      expect(rice, findsNothing);
      expect(find.textContaining('Các món bạn đã ghi'), findsOneWidget);
      expect(find.byKey(const Key('quick-Cơm')), findsNothing);
      await tester.enterText(
        find.byKey(const Key('food-shelf-filter')),
        'chuoi',
      );
      await tester.pumpAndSettle();
      await tap('food-favorites');
      expect(find.textContaining('Nhấn trái tim'), findsOneWidget);
      expect(find.text('chuoi'), findsNothing);
      await tap('food-catalog');
      expect(rice, findsOneWidget);
      expect(gateway.searches.single.query, 'Cơm');
      expect(gateway.writes, isEmpty);
      await tap('food-recent');
      await tap('food-owned');
      await tap('private-create');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('private-name')))
            .controller!
            .text,
        isEmpty,
      );
      expect(gateway.writes, isEmpty);
    },
  );

  testWidgets(
    '8027 My foods lists unlogged food before Create and opens detail directly',
    (tester) async {
      final gateway = await _pumpAddScreen(tester);
      Future<void> tap(String key) async {
        final f = find.byKey(Key(key));
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.byKey(const Key('private-create')), findsNothing);
      await tap('food-owned');
      expect(find.byKey(const Key('private-name')), findsNothing);
      expect(find.byKey(const Key('private-create')), findsOneWidget);
      expect(find.text('Món kiểm thử'), findsOneWidget);
      final filter = find.byKey(const Key('food-shelf-filter'));
      await tester.enterText(filter, 'khong khop');
      await tester.pumpAndSettle();
      expect(find.text('Món kiểm thử'), findsNothing);
      await tester.enterText(filter, 'sua viet');
      await tester.pumpAndSettle();
      expect(gateway.searches, isEmpty);
      await tester.tap(find.text('Món kiểm thử'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nutrition-log-confirm')), findsOneWidget);
      await tap('nutrition-change-food');
      expect(find.text('sua viet'), findsOneWidget);
      expect(gateway.writes, isEmpty);
      await tap('private-create');
      await tap('mass-preset-150');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('private-grams')))
            .controller!
            .text,
        '150',
      );
      await tap('private-kcal-more');
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('private-kcal')))
            .controller!
            .text,
        '10',
      );
      expect(gateway.writes, isEmpty);
    },
  );

  group('NOURA-UI-1F behavior and accessibility', () {
    testWidgets(
      'removes standalone quick-pho while keeping natural Phở search flow',
      (tester) async {
        final gateway = await _pumpAddScreen(tester);

        expect(find.byKey(const Key('quick-pho')), findsNothing);
        expect(find.text('Thử món phở'), findsNothing);
        expect(find.byKey(const Key('nutrition-log-meal')), findsOneWidget);
        expect(find.byKey(const Key('nutrition-log-date')), findsOneWidget);
        expect(find.byKey(const Key('food-owned')), findsOneWidget);
        expect(find.byKey(const Key('recipe-open')), findsOneWidget);
        expect(find.byKey(const Key('barcode-open')), findsOneWidget);

        await tester.enterText(
          find.byKey(const Key('nutrition-food-search')),
          'Phở',
        );
        await tester.pumpAndSettle();

        expect(find.text('≈ 291 kcal'), findsOneWidget);
        expect(find.byType(M61fMacroRing), findsOneWidget);
        expect(find.text('Chưa lưu vào ngày'), findsOneWidget);
        expect(find.byKey(const Key('pho-create')), findsOneWidget);
        expect(find.byKey(const Key('pho-size-3')), findsOneWidget);
        expect(gateway.writes, isEmpty);
        expect(gateway.searches, isEmpty);
      },
    );

    testWidgets(
      'updates kcal live on portion/gram changes, never overwrites input, and requires explicit save',
      (tester) async {
        final rice = _syntheticRice();
        final gateway = await _pumpAddScreen(tester, food: rice);

        await tester.tap(find.byKey(const Key('quick-Cơm')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(rice.name));
        await tester.pumpAndSettle();

        // Grams starts empty and confirm button stays disabled until amount is chosen.
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
              .controller!
              .text,
          isEmpty,
        );
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('nutrition-log-confirm')),
              )
              .onPressed,
          isNull,
        );
        expect(find.byType(M61fMacroRing), findsOneWidget);

        // Pick portion -> live kcal updates (150 g * 1.3 = 195,0 kcal) and CTA reflects meal.
        await tester.ensureVisible(find.byKey(const Key('portion-rice')));
        await tester.tap(find.byKey(const Key('portion-rice')));
        await tester.pumpAndSettle();
        expect(find.text('195,0 kcal'), findsOneWidget);
        expect(find.textContaining('Ước tính · 150 g'), findsOneWidget);
        expect(find.text('Lưu ước tính · Bữa sáng'), findsOneWidget);
        expect(find.textContaining('Đã duyệt'), findsNothing);
        expect(find.text(rice.name), findsOneWidget);
        // Full save CTA fits inside 390x844 viewport without scrolling.
        final confirmRect = tester.getRect(
          find.byKey(const Key('nutrition-log-confirm')),
        );
        expect(confirmRect.bottom, lessThanOrEqualTo(844));
        expect(gateway.writes, isEmpty);

        // Step +0.5 chén -> 225 g -> 292,5 kcal live without saving.
        await tester.ensureVisible(find.byKey(const Key('portion-step-50')));
        await tester.tap(find.byKey(const Key('portion-step-50')));
        await tester.pumpAndSettle();
        expect(find.text('292,5 kcal'), findsOneWidget);
        expect(gateway.writes, isEmpty);

        // Manual gram edit overrides estimate label and is never overwritten.
        await tester.ensureVisible(
          find.byKey(const Key('nutrition-log-grams')),
        );
        await tester.enterText(
          find.byKey(const Key('nutrition-log-grams')),
          '200',
        );
        await tester.pumpAndSettle();
        expect(find.text('260,0 kcal'), findsOneWidget);
        expect(find.text('Thêm vào Bữa sáng'), findsOneWidget);
        expect(find.text('Lưu lượng ước tính'), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('nutrition-log-grams')))
              .controller!
              .text,
          '200',
        );
        expect(gateway.writes, isEmpty);

        // Explicit confirm writes once.
        await tester.ensureVisible(
          find.byKey(const Key('nutrition-log-confirm')),
        );
        await tester.tap(find.byKey(const Key('nutrition-log-confirm')));
        await tester.pumpAndSettle();
        expect(gateway.writes, hasLength(1));
        expect(gateway.writes.single.command.grams.decimal, '200.0000');
      },
    );

    testWidgets(
      'hides technical source details and portion basis behind info buttons by default',
      (tester) async {
        final rice = _syntheticRice();
        await _pumpAddScreen(tester, food: rice);

        await tester.tap(find.byKey(const Key('quick-Cơm')));
        await tester.pumpAndSettle();
        await tester.tap(find.text(rice.name));
        await tester.pumpAndSettle();

        // Source details tucked behind ⓘ button by default.
        expect(find.textContaining('USDA FoodData Central'), findsNothing);
        expect(find.textContaining('usda_fdc'), findsNothing);
        expect(find.textContaining('fdc:'), findsNothing);

        await tester.ensureVisible(
          find.byKey(const Key('nutrition-source-details')),
        );
        await tester.tap(find.byKey(const Key('nutrition-source-details')));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('USDA FoodData Central · Mã 169757'),
          findsOneWidget,
        );
        expect(find.textContaining('usda_fdc'), findsNothing);
        expect(find.textContaining('fdc:'), findsNothing);

        // Portion basis tucked behind ⓘ button by default.
        expect(find.byKey(const Key('portion-basis-info')), findsOneWidget);
        expect(find.textContaining('Viện Dinh dưỡng'), findsNothing);

        await tester.ensureVisible(find.byKey(const Key('portion-basis-info')));
        await tester.tap(find.byKey(const Key('portion-basis-info')));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Viện Dinh dưỡng · Cơm tẻ đã nấu'),
          findsOneWidget,
        );
      },
    );

    testWidgets('handles zero-kcal/zero-macro foods safely without NaN', (
      tester,
    ) async {
      final water = _syntheticZeroFood();
      await _pumpAddScreen(tester, food: water);

      await tester.enterText(
        find.byKey(const Key('nutrition-food-search')),
        'Nước lọc',
      );
      await tester.tap(find.byKey(const Key('nutrition-search-submit')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(water.name));
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('nutrition-log-grams')),
        '250',
      );
      await tester.pumpAndSettle();
      expect(find.text('0,0 kcal'), findsOneWidget);
      expect(find.byType(M61fMacroRing), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('meets 48dp targets, 320px 150% text scale, and reduced motion', (
      tester,
    ) async {
      final rice = _syntheticRice();
      await _pumpAddScreen(
        tester,
        size: const Size(320, 844),
        textScale: 1.5,
        disableAnimations: true,
        food: rice,
      );

      for (final key in [
        'nutrition-log-meal',
        'nutrition-log-date',
        'food-owned',
        'recipe-open',
        'barcode-open',
      ]) {
        final size = tester.getSize(find.byKey(Key(key)));
        expect(
          size.height,
          greaterThanOrEqualTo(48),
          reason: '$key should meet 48dp min touch height',
        );
      }

      await tester.tap(find.byKey(const Key('quick-Cơm')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rice.name));
      await tester.pumpAndSettle();

      final infoSize = tester.getSize(
        find.byKey(const Key('nutrition-source-details')),
      );
      expect(infoSize.width, greaterThanOrEqualTo(48));
      expect(infoSize.height, greaterThanOrEqualTo(48));

      await tester.ensureVisible(find.byKey(const Key('portion-rice')));
      await tester.tap(find.byKey(const Key('portion-rice')));
      // Reduced motion updates synchronously on next frame without waiting for spring.
      await tester.pump();
      expect(find.text('195,0 kcal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
