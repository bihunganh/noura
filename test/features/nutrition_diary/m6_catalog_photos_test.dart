import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/nutrition_diary/domain/catalog_thumbnails.dart';
import 'package:noura/features/nutrition_diary/presentation/food_photo.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('250 FDC keys resolve to decodable local photos with credits', () async {
    final refs = <String>{};
    for (final batch in [1, 2, 3]) {
      final doc =
          jsonDecode(
                File(
                  'data/food_catalog/m6/batch_0$batch.json',
                ).readAsStringSync(),
              )
              as Map;
      for (final row in [
        ...?doc['retained'] as List?,
        ...doc['additions'] as List,
      ]) {
        refs.add(row['source_reference'] as String);
        expect(catalogThumbnails[row['display_name']], row['source_reference']);
      }
    }
    final photos =
        jsonDecode(
              await rootBundle.loadString('data/food_catalog/m6/photos.json'),
            )
            as Map;
    expect(refs.length, 250);
    expect(catalogThumbnails.length, 250);
    expect(photos.keys.toSet(), refs);
    for (final ref in refs) {
      final photo = photos[ref] as Map;
      final path = photo['asset'] as String;
      expect(path, startsWith('assets/foods/${ref.replaceFirst(':', '_')}.'));
      for (final key in [
        'title',
        'author',
        'license',
        'licenseUrl',
        'source',
      ]) {
        expect((photo[key] as String).trim(), isNotEmpty, reason: '$ref $key');
      }
      for (final key in ['licenseUrl', 'source']) {
        final uri = Uri.parse(photo[key]);
        expect(uri.scheme, 'https');
        expect(uri.host, isNotEmpty);
      }
      final data = await rootBundle.load(path);
      final codec = await ui.instantiateImageCodec(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        targetWidth: 80,
      );
      final frame = await codec.getNextFrame();
      expect(frame.image.height, greaterThan(0), reason: ref);
      frame.image.dispose();
      codec.dispose();
    }
  });
  testWidgets(
    'credits open without a network call, unrelated private names cannot pick an image',
    (tester) async {
      await tester.runAsync(() async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: FoodPhoto('Trứng', 'fdc:173424')),
          ),
        );
        await rootBundle.loadString('data/food_catalog/m6/photos.json');
        await tester.pump();
      });
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('food-photo-fdc:173424')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Nguồn ảnh'));
      await tester.pumpAndSettle();
      expect(find.text('Nguồn ảnh'), findsOneWidget);
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        contains('creativecommons.org'),
      );
      await tester.tap(find.text('Đóng'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: FoodPhoto('Trứng', null))),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('Nguồn ảnh'), findsNothing);
    },
  );
}
