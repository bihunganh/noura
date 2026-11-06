import 'dart:convert';
import 'dart:io';

import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

void main() {
  final schema =
      (jsonDecode(
                File(
                  '../../data/food_catalog/manifest.v1.schema.json',
                ).readAsStringSync(),
              )
              as Map)
          .cast<String, Object?>();
  final normalizer = PostgresFoodNormalizer.fromPinnedRules(
    File('vendor/postgresql/unaccent.rules').readAsStringSync(),
  );
  for (final field in ['identity_fit', 'portion_mode']) {
    test('v1 rejects proposed v2 $field rather than waiving its contract', () {
      final document =
          jsonDecode(
                File('test/fixtures/valid_manifest.v1.json').readAsStringSync(),
              )
              as Map;
      (document['items'] as List).first[field] = field == 'identity_fit'
          ? 'B'
          : 'grams_only';
      final report = FoodCatalogValidator(
        schema: schema,
        normalizer: normalizer,
        allowTestFixtures: true,
        validationDate: DateTime.utc(2026, 9, 4),
      ).validateJson(jsonEncode(document));
      expect(report.structurallyValid, isFalse);
      expect(report.releaseReady, isFalse);
    });
  }
}
