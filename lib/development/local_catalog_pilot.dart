import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../features/food_logging/domain/food_diary.dart';
import '../features/food_logging/presentation/food_diary_page.dart';
import 'development_catalog_reader.dart';
import 'local_catalog_pilot_data.dart';

/// Owner-approved local consumption only; not publication or import readiness.
final class LocalCatalogPilot implements CatalogReader {
  LocalCatalogPilot({String projection = localCatalogPilotData}) {
    if (!kDebugMode) {
      throw StateError('Local catalog pilot is debug-only.');
    }
    final records = (jsonDecode(projection) as List).cast<Map>();
    final expected = {
      for (var i = 1; i <= 40; i++)
        'starter-v1-c${i.toString().padLeft(2, '0')}',
    };
    final seen = <String>{};
    if (records.length != expected.length) {
      throw const FormatException('Wrong local pilot record count.');
    }
    for (final row in records) {
      if (!expected.contains(row['key']) ||
          !seen.add(row['key'] as String) ||
          row['catalog_version'] != catalogVersion ||
          row['item_version'] != '1' ||
          row['curator_note'] is! String ||
          (row['curator_note'] as String).isEmpty) {
        throw const FormatException('Wrong local pilot identity or version.');
      }
    }
    // Complete validation before publishing any reader or partial result list.
    final parsed = List<FoodBasis>.unmodifiable(
      records.map((row) => FoodBasis.fromJson(Map<String, dynamic>.from(row))),
    );
    foods = parsed;
    _notes = Map.unmodifiable({
      for (final row in records)
        row['key'] as String: row['curator_note'] as String,
    });
    _reader = DevelopmentCatalogReader(foods, searchProvenance: false);
  }

  static const contractVersion = 'local-catalog-pilot.v1';
  static const catalogVersion = '4d3c-reviewed-v1';
  late final List<FoodBasis> foods;
  late final Map<String, String> _notes;
  late final DevelopmentCatalogReader _reader;

  @override
  Future<List<FoodBasis>> search(String query) => _reader.search(query);

  String qualifier(FoodBasis food) => _notes[food.key]!;

  String describe(FoodBasis food) => const JsonEncoder.withIndent(
    '  ',
  ).convert(jsonDecode(food.provenanceJson));

  FoodCatalogPresentation get presentation => FoodCatalogPresentation(
    notice:
        '$contractVersion · $catalogVersion · 40 reviewed / unpublished items. '
        'Catalog: curation · RELEASE NOT_READY. Local debug only. '
        'Enter measured grams for the stated preparation. Per 100 g is a '
        'reference basis, not an approved serving. No raw/cooked conversion, '
        'yield or edible-trim calculation. Source qualifiers apply.',
    itemLabel: 'Reviewed · unpublished',
    emptyMessage: 'No pilot match. Try another name or preparation.',
    initialGrams: '',
    qualifier: qualifier,
    describe: describe,
  );
}
