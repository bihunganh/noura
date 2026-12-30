import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/nutrition_diary/application/portion_reference.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';
import 'package:noura/features/nutrition_diary/presentation/food_source_details.dart';
import 'package:noura/features/nutrition_diary/presentation/meal_picker.dart';
import 'package:noura/features/nutrition_diary/presentation/portion_picker.dart';

const _capturePhase = String.fromEnvironment('NOURA_UI_1D_CAPTURE');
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
      final out = Directory('build/ui-1d')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

final _sampleUsdaSource = NutritionFoodSource(
  type: 'usda_fdc',
  reference: 'fdc:169757',
  version: 'SR Legacy, April 2018',
  preparation: 'cooked, unenriched, without salt',
  attribution: 'U.S. Department of Agriculture, FoodData Central',
);

final _sampleLabelSource = NutritionFoodSource(
  type: 'manufacturer_label',
  reference: 'VN-8934673123456',
  version: 'Nhãn bao bì 2026',
  preparation: 'uống liền, nguyên kem',
);

final _sampleRecipeSource = NutritionFoodSource(
  type: 'noura_recipe',
  reference: 'recipe:v1-oat-bowl',
  version: '2026.1',
  preparation: 'chế biến sẵn',
);

class _ShowcaseHost extends StatefulWidget {
  const _ShowcaseHost({
    this.showPho = false,
    this.initialMeal = 2,
    this.includeGramsField = false,
    this.onPhoCreate,
  });

  final bool showPho;
  final int initialMeal;
  final bool includeGramsField;
  final ValueChanged<PhoServing>? onPhoCreate;

  @override
  State<_ShowcaseHost> createState() => _ShowcaseHostState();
}

class _ShowcaseHostState extends State<_ShowcaseHost> {
  late int _meal = widget.initialMeal;
  PortionEstimate? _portion = PortionEstimate.from(PortionReference.rice, 100);
  final _grams = TextEditingController(text: '150');

  @override
  void dispose() {
    _grams.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!widget.showPho) ...[
                MealPicker(_meal, (v) => setState(() => _meal = v)),
                const SizedBox(height: 16),
                PortionPicker(
                  choices: const [
                    PortionReference.rice,
                    PortionReference.riceLight,
                  ],
                  selected: _portion,
                  onSelect: (v) => setState(() {
                    _portion = v;
                    _grams.text = v.grams.replaceAll('.', ',');
                  }),
                ),
                if (widget.includeGramsField) ...[
                  TextField(
                    key: const Key('test-grams-field'),
                    controller: _grams,
                    decoration: const InputDecoration(
                      labelText: 'Khối lượng ăn được',
                      suffixText: 'g',
                    ),
                    onChanged: (_) => setState(() => _portion = null),
                  ),
                  const SizedBox(height: 12),
                ],
                FoodSourceDetails(_sampleUsdaSource),
              ] else ...[
                PhoSampleCard(const (
                  kind: PhoSample.beef,
                  quarters: 4,
                ), onCreate: widget.onPhoCreate ?? (_) {}),
                const SizedBox(height: 12),
                FoodSourceDetails(_sampleLabelSource),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _pumpShowcase(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
  bool showPho = false,
  int initialMeal = 2,
  bool includeGramsField = false,
  ValueChanged<PhoServing>? onPhoCreate,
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

  await tester.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: NouraTheme.light,
      home: _ShowcaseHost(
        showPho: showPho,
        initialMeal: initialMeal,
        includeGramsField: includeGramsField,
        onPhoCreate: onPhoCreate,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('NOURA-UI-1D visual capture', () {
    for (final width in [320.0, 390.0, 480.0]) {
      testWidgets('captures meal, portion and source at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpShowcase(tester, size: Size(width, 844));
        await tester.ensureVisible(
          find.byKey(const Key('nutrition-source-details')),
        );
        await tester.tap(find.byKey(const Key('nutrition-source-details')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'controls_${width.toInt()}');
      });

      testWidgets('captures Pho sample card at ${width.toInt()} px', (
        tester,
      ) async {
        await _pumpShowcase(tester, size: Size(width, 844), showPho: true);
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'pho_${width.toInt()}');
      });
    }

    testWidgets('captures 150% text scale at 320 px', (tester) async {
      await _pumpShowcase(
        tester,
        size: const Size(320, 844),
        textScale: 1.5,
        initialMeal: 4,
      );
      await tester.ensureVisible(
        find.byKey(const Key('nutrition-source-details')),
      );
      await tester.tap(find.byKey(const Key('nutrition-source-details')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'controls_large_320');
    });

    testWidgets('captures reduced motion at 390 px', (tester) async {
      await _pumpShowcase(
        tester,
        size: const Size(390, 844),
        disableAnimations: true,
      );
      await tester.tap(find.byKey(const Key('portion-step-50')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'reduced_motion_390');
    });
  });

  group('NOURA-UI-1D MealPicker behavior, keyboard & a11y', () {
    testWidgets(
      'uses non-color-only selection, meets 48px targets and selects one snack',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _pumpShowcase(tester, initialMeal: 1);

          final breakfast = find.byKey(const Key('meal-choice-1'));
          final lunch = find.byKey(const Key('meal-choice-2'));
          expect(tester.getSize(breakfast).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(lunch).height, greaterThanOrEqualTo(48));
          expect(
            find.descendant(
              of: breakfast,
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: lunch,
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsNothing,
          );
          expect(
            tester.getSemantics(breakfast).flagsCollection.isSelected,
            ui.Tristate.isTrue,
          );

          await tester.tap(lunch);
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: lunch,
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );

          expect(find.text('+ Bữa phụ khác'), findsNothing);
          expect(find.byKey(const Key('meal-choice-4')), findsNothing);
          await tester.tap(find.text('Bữa phụ'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byKey(const Key('meal-choice-0')),
              matching: find.byIcon(Icons.check_rounded),
            ),
            findsOneWidget,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets('supports keyboard focus traversal and repeated taps', (
      tester,
    ) async {
      await _pumpShowcase(tester, initialMeal: 1);

      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();

      expect(
        find.descendant(
          of: find.byKey(const Key('meal-choice-2')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );

      for (var i = 0; i < 3; i++) {
        await tester.tap(find.byKey(const Key('meal-choice-3')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('meal-choice-3')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  });

  group('NOURA-UI-1D PortionPicker & PhoSampleCard craft, focus & a11y', () {
    testWidgets(
      'keeps portion options unclipped and stepper aligned horizontally at 320 px and 150% text',
      (tester) async {
        await _pumpShowcase(tester, size: const Size(320, 844), textScale: 1.5);

        expect(tester.takeException(), isNull);
        final riceTile = find.byKey(const Key('portion-rice'));
        final tileRect = tester.getRect(riceTile);
        expect(tileRect.right, lessThanOrEqualTo(320));
        expect(
          find.descendant(of: riceTile, matching: find.text('≈ 150 g')),
          findsOneWidget,
        );

        final minusRect = tester.getRect(
          find.byKey(const Key('portion-step--50')),
        );
        final plusRect = tester.getRect(
          find.byKey(const Key('portion-step-50')),
        );
        expect(minusRect.height, greaterThanOrEqualTo(48));
        expect(plusRect.height, greaterThanOrEqualTo(48));
        expect((minusRect.center.dy - plusRect.center.dy).abs(), lessThan(2));
        expect(plusRect.left, greaterThan(minusRect.right));
      },
    );

    testWidgets(
      'clamps repeated stepper taps, updates live grams, handles focus loss and reduced motion',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _pumpShowcase(
            tester,
            disableAnimations: true,
            includeGramsField: true,
          );

          await tester.tap(find.byKey(const Key('portion-step-50')));
          await tester.pump();
          expect(find.text('1,5 bát con ngang miệng'), findsOneWidget);
          expect(find.text('≈ 225 g'), findsOneWidget);

          for (var i = 0; i < 4; i++) {
            final button = tester.widget<IconButton>(
              find.byKey(const Key('portion-step--50')),
            );
            if (button.onPressed != null) {
              await tester.tap(find.byKey(const Key('portion-step--50')));
              await tester.pump();
            }
          }
          expect(find.text('0,5 bát con ngang miệng'), findsOneWidget);
          expect(find.text('≈ 75 g'), findsOneWidget);
          expect(
            tester
                .widget<IconButton>(find.byKey(const Key('portion-step--50')))
                .onPressed,
            isNull,
          );

          final gramsField = find.byKey(const Key('test-grams-field'));
          await tester.ensureVisible(gramsField);
          await tester.tap(gramsField);
          await tester.pump();
          await tester.enterText(gramsField, '185');
          await tester.pump();
          expect(find.byKey(const Key('portion-step-50')), findsNothing);

          FocusManager.instance.primaryFocus?.unfocus();
          await tester.pump();
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'PhoSampleCard switches recipe/size cleanly and distinguishes estimate from save',
      (tester) async {
        PhoServing? created;
        await _pumpShowcase(
          tester,
          showPho: true,
          onPhoCreate: (value) => created = value,
        );

        expect(find.text('≈ 291 kcal'), findsOneWidget);
        expect(find.text('Chưa lưu vào ngày'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pho-chicken')));
        await tester.pumpAndSettle();
        expect(find.text('≈ 343 kcal'), findsOneWidget);

        await tester.tap(find.byKey(const Key('pho-size-3')));
        await tester.pumpAndSettle();
        expect(find.text('≈ 257 kcal'), findsOneWidget);

        await tester.ensureVisible(find.byKey(const Key('pho-create')));
        await tester.tap(find.byKey(const Key('pho-create')));
        await tester.pumpAndSettle();
        expect(created, const (kind: PhoSample.chicken, quarters: 3));

        await tester.ensureVisible(find.text('Cách ước tính'));
        await tester.tap(find.text('Cách ước tính'));
        await tester.pumpAndSettle();
        expect(find.textContaining('500 món ăn thông dụng'), findsOneWidget);
      },
    );
  });

  group('NOURA-UI-1D FoodSourceDetails clarity & zero technical leakage', () {
    testWidgets(
      'hides technical keys when collapsed and expands structured provenance cleanly',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  FoodSourceDetails(_sampleUsdaSource),
                  FoodSourceDetails(_sampleRecipeSource),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Nguồn dinh dưỡng'), findsNWidgets(2));
        expect(find.textContaining('USDA FoodData Central'), findsNothing);
        expect(find.textContaining('Mã 169757'), findsNothing);
        expect(find.textContaining('usda_fdc'), findsNothing);
        expect(find.textContaining('noura_recipe'), findsNothing);

        final first = find.byKey(const Key('nutrition-source-details')).first;
        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(
          find.textContaining('USDA FoodData Central · Mã 169757'),
          findsOneWidget,
        );
        expect(find.textContaining('SR Legacy, April 2018'), findsOneWidget);
        expect(
          find.textContaining('cooked, unenriched, without salt'),
          findsOneWidget,
        );
        expect(find.textContaining('usda_fdc'), findsNothing);
        expect(find.textContaining('fdc:169757'), findsNothing);

        await tester.tap(find.text('Nguồn dinh dưỡng').first);
        await tester.pumpAndSettle();
        expect(find.textContaining('Mã 169757'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
