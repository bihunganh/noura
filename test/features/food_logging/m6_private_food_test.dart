import 'dart:io';
import 'package:noura/core/widgets/noura_wrap_text.dart';
import 'dart:ui' as ui;
import 'package:noura/features/food_logging/domain/retail_photos.g.dart';
import 'package:noura/features/food_logging/presentation/retail_photo.dart';
import 'package:noura/features/food_logging/domain/food_diary.dart';
import 'package:noura/features/food_logging/domain/retail_catalog.dart';
import 'package:noura/features/nutrition_diary/domain/nutrition_food.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/food_logging/data/private_food_gateway.dart';
import 'package:noura/features/food_logging/data/sqlite_shortcut_book.dart';
import 'package:noura/features/food_logging/domain/private_food.dart';
import 'package:noura/features/food_logging/domain/barcode_shortcut.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_add_controller.dart';
import 'package:noura/features/nutrition_diary/presentation/nutrition_add_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';
import '../nutrition_diary/nutrition_add_controller_test.dart'
    show AddGateway, foodId, testFood;

class _Port implements PrivateFoodPort {
  @override
  Future<List<OwnedFood>> listOwned(String owner) async => [];
  final writes = <PrivateFood>[];
  bool fail = false;
  @override
  Future<PrivateFood> read(String owner, NutritionFoodSelection food) async {
    final v = writes.single;
    return PrivateFood(
      name: v.name,
      brand: v.brand,
      label: v.label,
      grams: v.grams,
      values: v.values,
      code: v.code,
      byServing: v.byServing,
      id: food.id,
      version: 2,
    );
  }

  @override
  Future<String> save(String owner, PrivateFood value) async {
    writes.add(value);
    if (fail) throw StateError('unknown');
    return foodId;
  }
}

class _Shortcuts implements ShortcutBook {
  final names = <String, String>{};
  @override
  Future<void> forget(String key) async {
    names.remove(key);
  }

  @override
  Future<String?> read(String key) async => names[key];
  @override
  Future<void> save(String key, String keyword) async {
    names[key] = keyword;
  }
}

void main() {
  const code = '6291041500213';
  sqfliteFfiInit();
  final raw = File(retailAsset).readAsStringSync();
  final catalog = parseRetailCatalog(raw);
  test(
    '8072 all bundled product photos decode and match distinct codes',
    () async {
      expect(
        retailPhotos.keys.toSet(),
        catalog.values.map((p) => p.code).toSet(),
      );
      expect(retailPhotos.values.map((p) => p.asset).toSet(), hasLength(100));
      expect(RetailPhoto.forName('Choco Pie'), isNull);
      // Public checkout ships only the credited Open Food Facts set.
      // Internal packages must contain all 100 images, never a partial set.
      final files = Directory('assets/retail')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.webp'))
          .map((f) => f.uri.pathSegments.last)
          .toSet();
      final publicPhotos = retailPhotos.entries
          .where(
            (e) =>
                Uri.parse(e.value.source.split('\n').first).host ==
                'world.openfoodfacts.org',
          )
          .map((e) => '${e.key}.webp')
          .toSet();
      expect(publicPhotos, hasLength(33));
      final full = files.length == 100;
      expect(
        files,
        full ? retailPhotos.keys.map((k) => '$k.webp').toSet() : publicPhotos,
      );
      for (final p in catalog.values) {
        final art = retailPhotos[p.code]!;
        expect(art.name, p.name);
        expect(RetailPhoto.forName(p.name), p.code);
        expect(art.credit, isNotEmpty);
        expect(art.source, startsWith('https://'));
        expect(art.asset, 'assets/retail/${p.code}.webp');
        if (!full && !publicPhotos.contains('${p.code}.webp')) continue;
        final data = await rootBundle.load(art.asset);
        final codec = await ui.instantiateImageCodec(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        );
        final frame = await codec.getNextFrame();
        expect(frame.image.width, inInclusiveRange(80, 512));
        expect(frame.image.height, inInclusiveRange(80, 512));
        frame.image.dispose();
        codec.dispose();
      }
    },
  );
  test('8071 all 100 EANs and nutrients, duplicates and bad check digits', () {
    expect(catalog.length, 100);
    for (final p in catalog.values) {
      expect(catalog[canonicalGtin('0${p.code}')], same(p));
      final wrong =
          p.code.substring(0, 12) +
          ((int.parse(p.code[12]) + 1) % 10).toString();
      expect(canonicalGtin(wrong), isNull);
      final values = p.values.values;
      double number(String k) => double.parse(values[k]!.decimal);
      final energy = number('kcal');
      expect(energy, inInclusiveRange(1, 900));
      expect(
        (4 * (number('carb') + number('protein')) + 9 * number('fat') - energy)
            .abs(),
        lessThanOrEqualTo(energy * .06),
      );
      expect(p.parameters('A')['p_aliases'], [p.code]);
      expect(p.byServing, isFalse);
    }
    final first = catalog.values.first;
    expect(first.code, '8936036023633');
    expect(
      first.values.forGrams(FoodAmount.grams('33')).values['kcal']!.display(2),
      '139.92',
    );
    expect(
      () => parseRetailCatalog(
        raw.replaceFirst(catalog.values.elementAt(1).code, first.code),
      ),
      throwsFormatException,
    );
    expect(
      () => parseRetailCatalog(raw.replaceFirst(first.code, '8936036023630')),
      throwsFormatException,
    );
  });
  for (final flow in [
    'manual',
    'assistant',
    'camera',
    'existing',
    'list',
    'unknown',
    'ambiguous',
    'error',
    'all',
  ]) {
    testWidgets('8071 retail product $flow', (t) async {
      await loadM6Fonts();
      final small = flow == 'manual';
      t.view.physicalSize = Size(small ? 320 : 390, 810);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      if (small) {
        t.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      }
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'A'),
        onboardingComplete: true,
      );
      addTearDown(auth.dispose);
      final port = _Port()..fail = flow == 'error';
      final product = catalog.values.first;
      final gateway = AddGateway();
      final saved = NutritionFood(
        id: foodId,
        kind: 'user',
        name: product.name,
        estimated: false,
        per100g: product.values,
        portionId: '10000000-0000-4000-8000-000000000009',
        portionLabel: product.label,
        portionGrams: FoodAmount.grams(product.grams),
      );
      if (flow == 'existing') port.writes.add(product);
      gateway.respond = (q, _) => flow == 'ambiguous'
          ? [saved, testFood('10000000-0000-4000-8000-000000000005')]
          : port.writes.isEmpty
          ? []
          : [saved];
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            authenticationGatewayProvider.overrideWithValue(auth),
            privateFoodPortProvider.overrideWithValue(port),
            nutritionFoodGatewayProvider.overrideWithValue(gateway),
            shortcutBookProvider.overrideWithValue(_Shortcuts()),
            retailCatalogProvider.overrideWith((ref) async => catalog),
          ],
          child: MaterialApp(
            theme: flow == 'camera' ? NouraTheme.dark : NouraTheme.light,
            debugShowCheckedModeBanner: false,
            home: NutritionAddScreen(
              entry: flow == 'assistant'
                  ? FoodEntry.assistant
                  : FoodEntry.barcode,
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder field(String key) => find.byKey(Key(key));
      Future<void> tap(String key) async {
        final f = field(key);
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Finder named(String name) =>
          find.byWidgetPredicate((w) => w is NouraWrapText && w.text == name);
      if (flow == 'assistant') {
        await t.enterText(field('nutrition-draft-sentence'), 'cơm gà');
        await tap('barcode-open');
        expect(find.text('Về Trợ lý'), findsOneWidget);
      }
      if (flow == 'camera' || flow == 'all') {
        const channel = MethodChannel('noura/barcode');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
        var i = 0;
        messenger.setMockMethodCallHandler(
          channel,
          (call) async => catalog.values.elementAt(i++).code,
        );
        for (final p in catalog.values) {
          await tap('barcode-scan');
          expect(named(p.name), findsOneWidget);
          expect(field('retail-photo-${p.code}'), findsOneWidget);
          expect(
            find.text('Ảnh minh họa'),
            RetailPhoto.exact(p.code) ? findsNothing : findsOneWidget,
          );
          expect(gateway.writes, isEmpty);
          expect(port.writes, isEmpty);
          if (flow == 'camera') break;
        }
        if (flow == 'all') return;
        expect(find.text('139,9 kcal'), findsOneWidget);
        await captureM6(t, '8072-code');
        await tap('retail-photo-${product.code}');
        expect(find.text('Nguồn ảnh'), findsOneWidget);
        expect(find.textContaining('CC BY-SA'), findsOneWidget);
        await t.tap(find.text('Đóng'));
        await t.pumpAndSettle();
      } else if (flow == 'list') {
        await tap('retail-list');
        expect(field('retail-photo-${product.code}'), findsOneWidget);
        if (const bool.fromEnvironment('NOURA_CAPTURE')) {
          final images = t
              .widgetList<Image>(
                find.descendant(
                  of: find.byType(RetailPhoto),
                  matching: find.byType(Image),
                ),
              )
              .toList();
          final ctx = t.element(find.byType(RetailPhoto).first);
          await t.runAsync(
            () => Future.wait(
              images.map((i) => precacheImage(i.image, ctx)),
            ).timeout(const Duration(seconds: 12)),
          );
          await t.pumpAndSettle();
          final tiles = t.widgetList<RawImage>(
            find.descendant(
              of: find.byType(RetailPhoto),
              matching: find.byType(RawImage),
            ),
          );
          expect(tiles.length, greaterThan(4));
          expect(tiles.every((img) => img.image != null), isTrue);
        }
        await captureM6(t, '8072-list');
        await t.enterText(field('retail-filter'), 'choco pie');
        await t.pumpAndSettle();
        await t.tap(named(product.name));
        await t.pumpAndSettle();
      } else {
        await t.enterText(
          field('barcode-digits'),
          flow == 'unknown' ? code : '0${product.code}',
        );
        await tap('barcode-lookup');
      }
      if (flow == 'unknown') {
        expect(field('retail-use'), findsNothing);
        expect(field('barcode-create'), findsOneWidget);
        return;
      }
      expect(named(product.name), findsOneWidget);
      if (small) await captureM6(t, '8072-code-narrow');
      await tap('retail-use');
      expect(gateway.writes, isEmpty);
      if (flow == 'error') {
        expect(find.textContaining('Chưa xác nhận được món'), findsOneWidget);
        return;
      }
      if (flow == 'ambiguous') {
        expect(port.writes, isEmpty);
        expect(field('nutrition-log-confirm'), findsNothing);
        return;
      }
      expect(port.writes, hasLength(1));
      expect(port.writes.single.code, product.code);
      expect(field('nutrition-log-confirm'), findsOneWidget);
      expect(find.text('139,9 kcal'), findsOneWidget);
      await tap('nutrition-log-confirm');
      expect(gateway.writes.single.command.grams.decimal, '33.0000');
      expect(gateway.writes.single.command.foodId, foodId);
    });
  }

  test(
    'product code checksum, owner scoped persistence, forget and no QR',
    () async {
      expect(canonicalGtin(code), '06291041500213');
      for (final bad in [
        '00000000',
        '1234',
        'https://example.org',
        '6291041500212',
      ]) {
        expect(canonicalGtin(bad), isNull);
      }
      final temp = await Directory.systemTemp.createTemp('m6-alias');
      addTearDown(() => temp.delete(recursive: true));
      SqliteShortcutBook open() =>
          SqliteShortcutBook(databaseFactoryFfi, file: '${temp.path}/a.db');
      final a = shortcutKey('A', code), b = shortcutKey('B', code);
      await open().save(a, 'Dầu ô liu');
      expect(await open().read(b), isNull);
      expect(await open().read(a), 'Dầu ô liu');
      await open().forget(a);
      expect(await open().read(a), isNull);
    },
  );
  for (final uncertain in [false, true]) {
    testWidgets(
      'H04 back after private edit invalidates old preview, uncertain=$uncertain',
      (t) async {
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'A'),
          onboardingComplete: true,
        );
        addTearDown(auth.dispose);
        final food = testFood();
        final port = _Port()..fail = uncertain;
        port.writes.add(
          PrivateFood(
            name: food.name,
            brand: '',
            label: '1 phần',
            grams: '100',
            values: food.per100g,
          ),
        );
        final gateway = AddGateway()
          ..respond = (query, _) => query == 'Đổi tên' ? [] : [food];
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              authenticationGatewayProvider.overrideWithValue(auth),
              privateFoodPortProvider.overrideWithValue(port),
              nutritionFoodGatewayProvider.overrideWithValue(gateway),
            ],
            child: MaterialApp(
              theme: NouraTheme.light,
              home: const NutritionAddScreen(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Finder field(String name) => find.byKey(Key(name));
        Future<void> tap(Finder finder) async {
          await t.pumpAndSettle();
          await t.ensureVisible(finder);
          await t.pumpAndSettle();
          await t.tap(finder);
          await t.pumpAndSettle();
        }

        await t.enterText(field('nutrition-food-search'), food.name);
        await tap(field('nutrition-search-submit'));
        await tap(find.text(food.name).last);
        await t.enterText(field('nutrition-log-grams'), '100');
        await t.pumpAndSettle();
        expect(
          t.widget<FilledButton>(field('nutrition-log-confirm')).onPressed,
          isNotNull,
        );
        await tap(field('private-edit'));
        await t.enterText(field('private-name'), 'Đổi tên');
        await t.enterText(field('private-kcal'), '135');
        await tap(field('private-review'));
        await tap(field('private-save'));
        expect(field('private-find'), findsOneWidget);
        if (uncertain) {
          expect(find.textContaining('Chưa xác nhận'), findsOneWidget);
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        } else {
          await tap(find.text('Quay lại tìm món'));
        }
        expect(field('nutrition-log-confirm'), findsNothing);
        expect(field('nutrition-log-grams'), findsNothing);
        expect(gateway.searches.map((s) => s.query), [food.name, 'Đổi tên']);
        expect(port.writes, hasLength(2));
        expect(port.writes.last.id, food.id);
        expect(gateway.writes, isEmpty);
      },
    );
  }
  for (final scenario in ['create', 'failure', 'pho', 'camera']) {
    final fail = scenario == 'failure';
    testWidgets(
      'M6 8007 explicit private save, no auto log and isolated shortcut, $scenario',
      (t) async {
        await loadM6Fonts();
        t.view.physicalSize = const Size(360, 780);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final auth = FakeAuthenticationGateway(
          session: const AuthUserSession(userId: 'A'),
          onboardingComplete: true,
        );
        addTearDown(auth.dispose);
        final store = _Shortcuts(),
            port = _Port()..fail = fail,
            gateway = AddGateway();
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              authenticationGatewayProvider.overrideWithValue(auth),
              privateFoodPortProvider.overrideWithValue(port),
              nutritionFoodGatewayProvider.overrideWithValue(gateway),
              shortcutBookProvider.overrideWithValue(store),
              retailCatalogProvider.overrideWith((ref) async => catalog),
            ],
            child: MaterialApp(
              theme: NouraTheme.light,
              debugShowCheckedModeBanner: false,
              home: const NutritionAddScreen(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Finder field(String name) => find.byKey(Key(name));
        Future<void> tap(String key) async {
          final f = field(key);
          await t.pumpAndSettle();
          await t.ensureVisible(f);
          await t.pumpAndSettle();
          await t.tap(f);
          await t.pumpAndSettle();
        }

        if (scenario == 'camera') {
          const channel = MethodChannel('noura/barcode');
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
          var calls = 0;
          messenger.setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'scan');
            if (++calls == 1) throw PlatformException(code: 'denied');
            if (calls == 2) return null;
            return code;
          });
          await tap('barcode-open');
          await tap('barcode-scan');
          expect(
            find.textContaining('Chưa có quyền dùng camera'),
            findsOneWidget,
          );
          await t.enterText(field('barcode-digits'), '123');
          await tap('barcode-scan');
          expect(
            t.widget<TextField>(field('barcode-digits')).controller!.text,
            '123',
          );
          await tap('barcode-scan');
          expect(
            t.widget<TextField>(field('barcode-digits')).controller!.text,
            code,
          );
          expect(field('barcode-create'), findsOneWidget);
          await tap('barcode-search-own');
          expect(gateway.searches.single.query, code);
          expect(gateway.writes, isEmpty);
          expect(port.writes, isEmpty);
          return;
        }
        if (scenario == 'pho') {
          await t.enterText(field('nutrition-food-search'), 'Phở');
          await t.pumpAndSettle();
          await tap('pho-size-3');
          await tap('pho-create');
          expect(
            t.widget<TextField>(field('private-grams')).controller!.text,
            '436',
          );
          await tap('private-review');
          expect(find.textContaining('tô nhỏ (ước tính)'), findsOneWidget);
          expect(find.textContaining('218'), findsOneWidget);
          await captureM6(t, 'pho-private');
          expect(port.writes, isEmpty);
          await tap('private-save');
          expect(port.writes.single.label, '1 tô nhỏ');
          expect(gateway.writes, isEmpty);
          await tap('private-find');
          expect(gateway.searches.single.query, contains('ước tính'));
          return;
        }
        if (!fail) {
          await captureM6(t, 'personal-start');
          await tap('barcode-open');
          await t.enterText(field('barcode-digits'), code);
          await tap('barcode-lookup');
          await captureM6(t, 'personal-code');
          expect(gateway.searches, isEmpty);
          await tap('barcode-create');
        } else {
          await tap('food-owned');
          await tap('private-create');
        }
        for (final e in {
          'name': 'Món thử riêng',
          'grams': '125',
          'kcal': '120',
          'protein': '4,5',
          'carb': '15',
          'fat': '4',
        }.entries) {
          await t.enterText(field('private-${e.key}'), e.value);
        }
        await tap('private-review');
        expect(port.writes, isEmpty);
        expect(gateway.writes, isEmpty);
        if (!fail) await captureM6(t, 'personal-preview');
        await tap('private-save');
        expect(gateway.writes, isEmpty);
        expect(gateway.searches, isEmpty);
        final v = port.writes.single;
        expect(v.parameters('A')['p_declared_protein'], '4.5000');
        expect(
          v.parameters('A')['p_idempotency_key'],
          v.parameters('A')['p_idempotency_key'],
        );
        expect(
          v.parameters('A')['p_idempotency_key'],
          isNot(v.parameters('B')['p_idempotency_key']),
        );
        if (fail) {
          expect(find.textContaining('Chưa xác nhận'), findsOneWidget);
          expect(field('private-save'), findsNothing);
          return;
        }
        expect(v.parameters('A')['p_aliases'], [code]);
        await tap('private-find');
        expect(gateway.searches.single.query, 'Món thử riêng');
        await t.tap(find.text('Món kiểm thử'));
        await t.pumpAndSettle();
        await tap('private-edit');
        await t.enterText(field('private-name'), 'Đổi tên');
        await tap('private-review');
        await tap('private-save');
        expect(port.writes.last.parameters('A')['p_expected_version'], 2);
        expect(port.writes.last.parameters('A')['p_user_food_id'], foodId);
        expect(gateway.writes, isEmpty);
        auth.emit(null);
        await t.pumpAndSettle();
        expect(find.text('Đổi tên'), findsNothing);
      },
    );
  }
}
