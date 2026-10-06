import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:test/test.dart';

import 'package:noura_food_catalog/food_catalog.dart';

void main() {
  const fixturePath = 'test/fixtures/valid_manifest.v1.json';
  const productionPath = '../../data/food_catalog/manifest.v1.json';
  const schemaPath = '../../data/food_catalog/manifest.v1.schema.json';

  final schema = (jsonDecode(File(schemaPath).readAsStringSync()) as Map)
      .cast<String, Object?>();
  final normalizer = PostgresFoodNormalizer.fromPinnedRules(
    File('vendor/postgresql/unaccent.rules').readAsStringSync(),
  );

  Map<String, Object?> fixture() =>
      (jsonDecode(File(fixturePath).readAsStringSync()) as Map)
          .cast<String, Object?>();

  Map<String, Object?> clone(Map<String, Object?> value) =>
      (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();

  List<Map<String, Object?>> items(Map<String, Object?> document) =>
      (document['items']! as List)
          .map((item) => (item as Map).cast<String, Object?>())
          .toList();

  CatalogValidationReport validate(Map<String, Object?> document) =>
      FoodCatalogValidator(
        schema: schema,
        normalizer: normalizer,
        allowTestFixtures: true,
        validationDate: DateTime.utc(2026, 9, 4),
      ).validateJson(jsonEncode(document));

  Set<String> errorCodes(CatalogValidationReport report) => report.diagnostics
      .where(
        (diagnostic) => diagnostic.severity == CatalogDiagnosticSeverity.error,
      )
      .map((diagnostic) => diagnostic.code)
      .toSet();

  void refreshDigest(Map<String, Object?> item) {
    final nutrition = (item['nutrition'] as Map).cast<String, Object?>();
    final values = <String, ExactDecimal>{
      'calories': ExactDecimal.parse(nutrition['calories_per_100g'].toString()),
      'carbohydrate': ExactDecimal.parse(
        nutrition['carbohydrate_per_100g'].toString(),
      ),
      'protein': ExactDecimal.parse(nutrition['protein_per_100g'].toString()),
      'fat': ExactDecimal.parse(nutrition['fat_per_100g'].toString()),
    };
    item['nutrition_digest'] = canonicalNutritionDigest(
      item['catalog_key']! as String,
      item['item_version']! as String,
      values,
    );
  }

  test('valid test fixture passes schema and semantic validation', () {
    final report = validate(fixture());

    expect(report.structurallyValid, isTrue);
    expect(report.errorCount, 0);
    expect(report.coverage, {
      'fitness_basic': 1,
      'vietnamese': 1,
      'western': 0,
    });
  });

  test('public manifest API cannot accept an independent lexeme map', () {
    final source = File(fixturePath).readAsStringSync().replaceFirst(
      '"fat_per_100g": 1.7778',
      '"fat_per_100g": 1.23456',
    );
    expect(source, contains('"fat_per_100g": 1.23456'));
    final parsed = jsonDecode(source);
    final spoofedLexemes = scanJsonNumberLexemes(source, parsed);
    spoofedLexemes[r'$.items[0].nutrition.fat_per_100g'] = '1.2345';
    final dynamic validator = FoodCatalogValidator(
      schema: schema,
      normalizer: normalizer,
      allowTestFixtures: true,
      validationDate: DateTime.utc(2026, 9, 4),
    );
    expect(
      () => validator.validateDocument(parsed, numericLexemes: spoofedLexemes),
      throwsNoSuchMethodError,
    );
  });

  test('manifest exact numbers come from the submitted JSON tokens', () {
    final source = File(fixturePath).readAsStringSync();
    final validator = FoodCatalogValidator(
      schema: schema,
      normalizer: normalizer,
      allowTestFixtures: true,
      validationDate: DateTime.utc(2026, 9, 4),
    );
    for (final (token, expected) in const [
      ('1.23456', 'number.scale_exceeded'),
      ('1.2345e0', 'number.exponent_forbidden'),
      ('-0.0000', 'number.negative_zero'),
    ]) {
      final submitted = source.replaceFirst(
        '"fat_per_100g": 1.7778',
        '"fat_per_100g": $token',
      );
      expect(submitted, isNot(source));
      expect(
        errorCodes(validator.validateJson(submitted)),
        contains(expected),
        reason: 'submitted token: $token',
      );
    }
  });

  test('versioned JSON schema is strict and matches validator version', () {
    final schema = (jsonDecode(File(schemaPath).readAsStringSync()) as Map)
        .cast<String, Object?>();

    expect(schema[r'$id'], 'urn:noura:food-catalog:manifest:v1');
    expect(schema['additionalProperties'], isFalse);
    final version =
        ((schema['properties'] as Map)['schema_version'] as Map)['const'];
    expect(version, FoodCatalogValidator.schemaVersion);
  });

  test('vendored PostgreSQL artifacts match immutable provenance hashes', () {
    final rules = File('vendor/postgresql/unaccent.rules').readAsBytesSync();
    final copyright = File(
      'vendor/postgresql/POSTGRESQL_COPYRIGHT',
    ).readAsBytesSync();

    expect(
      sha256.convert(rules).toString(),
      'faebd37d87480043c2898422b3c9e63d32ad6d026cc6898b6be9f9421f522463',
    );
    expect(
      sha256.convert(copyright).toString(),
      '3d6af92ff8a4c2cdf69afb1cf44edea727922f5cd0cf8b5f72b11cdecac8fdfd',
    );
  });

  test('schema storage bounds remain mechanically aligned with 4B1', () {
    final definitions = (schema[r'$defs']! as Map).cast<String, Object?>();
    final itemProperties = ((definitions['item']! as Map)['properties']! as Map)
        .cast<String, Object?>();
    final nutritionProperties =
        ((definitions['nutrition']! as Map)['properties']! as Map)
            .cast<String, Object?>();
    final aliasProperties =
        ((definitions['alias']! as Map)['properties']! as Map)
            .cast<String, Object?>();
    final portionProperties =
        ((definitions['portion']! as Map)['properties']! as Map)
            .cast<String, Object?>();

    int maximumLength(Map<String, Object?> properties, String name) =>
        ((properties[name]! as Map)['maxLength']! as num).toInt();
    num numericBound(
      Map<String, Object?> properties,
      String name,
      String bound,
    ) => (properties[name]! as Map)[bound]! as num;

    expect(maximumLength(itemProperties, 'catalog_key'), 96);
    expect(maximumLength(itemProperties, 'display_name'), 160);
    expect(maximumLength(aliasProperties, 'text'), 160);
    expect(maximumLength(portionProperties, 'label'), 80);
    expect(
      numericBound(nutritionProperties, 'calories_per_100g', 'maximum'),
      2000,
    );
    for (final nutrient in const [
      'carbohydrate_per_100g',
      'protein_per_100g',
      'fat_per_100g',
    ]) {
      expect(numericBound(nutritionProperties, nutrient, 'maximum'), 100);
      expect(numericBound(nutritionProperties, nutrient, 'multipleOf'), 0.0001);
    }
    expect(numericBound(portionProperties, 'grams', 'minimum'), 0.0001);
    expect(numericBound(portionProperties, 'grams', 'maximum'), 5000);

    final migration = File(
      '../../supabase/migrations/'
      '20260822000200_create_food_logging_schema.sql',
    ).readAsStringSync();
    for (final fragment in const [
      'char_length(catalog_key) between 1 and 96',
      'char_length(display_name) between 1 and 160',
      'char_length(normalized_display_name) between 1 and 320',
      'char_length(alias_text) between 1 and 160',
      'char_length(normalized_alias) between 1 and 320',
      'char_length(label) between 1 and 80',
      'char_length(normalized_label) between 1 and 160',
      'calories_per_100g between 0 and 2000',
      'carbohydrate_per_100g between 0 and 100',
      'protein_per_100g between 0 and 100',
      'fat_per_100g between 0 and 100',
      'gram_weight > 0 and gram_weight <= 5000',
    ]) {
      expect(migration, contains(fragment));
    }
  });

  test(
    'populated production manifest is valid curation but not import-ready',
    () {
      final report = FoodCatalogValidator(
        schema: schema,
        normalizer: normalizer,
        validationDate: DateTime.utc(2026, 10, 6),
      ).validateJson(File(productionPath).readAsStringSync());

      expect(report.structurallyValid, isTrue);
      expect(report.releaseReady, isFalse);
      expect(report.catalogStatus, 'curation');
      expect(report.coverage, {
        'fitness_basic': 23,
        'vietnamese': 10,
        'western': 7,
      });
      expect(
        report.diagnostics.map((diagnostic) => diagnostic.code),
        everyElement('coverage.below_soft_target'),
      );
      expect(report.diagnostics, hasLength(3));
    },
  );

  test('production validation rejects TEST_ONLY fixtures', () {
    final report = FoodCatalogValidator(
      schema: schema,
      normalizer: normalizer,
      validationDate: DateTime.utc(2026, 9, 4),
    ).validateJson(File(fixturePath).readAsStringSync());

    expect(errorCodes(report), contains('fixture.production_forbidden'));
    expect(errorCodes(report), contains('fixture.production_marker_forbidden'));
  });

  test('duplicate catalog key is rejected', () {
    final document = fixture();
    final records = items(document);
    records[1]['catalog_key'] = records[0]['catalog_key'];

    expect(
      errorCodes(validate(document)),
      contains('identity.duplicate_catalog_key'),
    );
  });

  test('schema version, required fields, and field types fail closed', () {
    final document = fixture();
    document
      ..['schema_version'] = 2
      ..['catalog_version'] = 1;
    items(document)[0].remove('preparation_state');

    expect(
      errorCodes(validate(document)),
      containsAll({
        'value.unexpected',
        'type.string_required',
        'field.required',
      }),
    );
  });

  test('unsupported source is rejected', () {
    final document = fixture();
    final source = (items(document)[0]['source'] as Map)
        .cast<String, Object?>();
    source['type'] = 'unknown';

    expect(errorCodes(validate(document)), contains('value.unsupported'));
  });

  test('missing provenance and license fields are rejected', () {
    final document = fixture();
    final source = (items(document)[0]['source'] as Map)
        .cast<String, Object?>();
    source
      ..remove('reference')
      ..remove('license_note');

    final report = validate(document);
    expect(
      report.diagnostics
          .where((diagnostic) => diagnostic.code == 'field.required')
          .map((diagnostic) => diagnostic.path),
      containsAll({
        r'$.items[0].source.reference',
        r'$.items[0].source.license_note',
      }),
    );
  });

  test('source retrieval attribution and license rules are enforced', () {
    final document = fixture();
    final source = (items(document)[0]['source'] as Map)
        .cast<String, Object?>();
    source
      ..['retrieved_on'] = null
      ..['attribution'] = null
      ..['license_classification'] = 'internal_recipe';

    expect(
      errorCodes(validate(document)),
      containsAll({
        'date.required',
        'source.attribution_required',
        'source.license_mismatch',
      }),
    );
  });

  test('non-finite and string nutrition values are rejected', () {
    final source = File(fixturePath).readAsStringSync();
    for (final (token, expected) in const [
      ('NaN', 'number.non_finite'),
      ('Infinity', 'number.non_finite'),
      ('-Infinity', 'number.non_finite'),
      ('"NaN"', 'type.number_required'),
      ('"360"', 'type.number_required'),
    ]) {
      final invalid = source.replaceFirst(
        '"calories_per_100g": 360',
        '"calories_per_100g": $token',
      );
      expect(invalid, isNot(source));
      expect(
        errorCodes(
          FoodCatalogValidator(
            schema: schema,
            normalizer: normalizer,
            allowTestFixtures: true,
            validationDate: DateTime.utc(2026, 9, 4),
          ).validateJson(invalid),
        ),
        contains(expected),
        reason: 'invalid value: $token',
      );
    }
  });

  test('negative and out-of-range nutrition is rejected', () {
    final document = fixture();
    final nutrition = (items(document)[0]['nutrition'] as Map)
        .cast<String, Object?>();
    nutrition
      ..['calories_per_100g'] = -1
      ..['protein_per_100g'] = 101;

    final report = validate(document);
    expect(
      report.diagnostics.where(
        (diagnostic) => diagnostic.code == 'number.out_of_range',
      ),
      hasLength(2),
    );
  });

  test('duplicate aliases after Vietnamese normalization are rejected', () {
    final document = fixture();
    final aliases = items(document)[0]['aliases'] as List;
    aliases
      ..clear()
      ..addAll([
        {'text': 'phở', 'locale': 'vi', 'type': 'common'},
        {'text': 'pho', 'locale': 'vi', 'type': 'unaccented'},
      ]);

    expect(
      errorCodes(validate(document)),
      contains('alias.duplicate_normalized'),
    );
  });

  test('canonical versus alias collision across items is rejected', () {
    final document = fixture();
    final records = items(document);
    records[1]['aliases'] = [
      {'text': records[0]['display_name'], 'locale': 'vi', 'type': 'common'},
    ];

    expect(
      errorCodes(validate(document)),
      contains('identity.normalized_collision'),
    );
  });

  test('Vietnamese accent and d-stroke normalization is deterministic', () {
    expect(normalizer.normalize('  PHỞ  BÒ  ').value, 'pho bo');
    expect(normalizer.normalize('Phơ\u031b̉').value, 'pho');
    expect(normalizer.normalize('ĐẬU ĐỎ').value, 'dau do');
  });

  test('invalid portion grams are rejected', () {
    final document = fixture();
    final portion = ((items(document)[0]['portions'] as List).first as Map)
        .cast<String, Object?>();
    portion['grams'] = 0;

    expect(errorCodes(validate(document)), contains('number.out_of_range'));
  });

  test(
    'database numeric bounds accept endpoints and reject adjacent values',
    () {
      final endpoints = fixture();
      final nutrition = (items(endpoints)[0]['nutrition'] as Map)
          .cast<String, Object?>();
      nutrition
        ..['calories_per_100g'] = 2000
        ..['carbohydrate_per_100g'] = 100
        ..['protein_per_100g'] = 100
        ..['fat_per_100g'] = 100;
      final raw = (nutrition['raw_source_values'] as Map)
          .cast<String, Object?>();
      raw
        ..['calories'] = 2000
        ..['carbohydrate'] = 100
        ..['protein'] = 100
        ..['fat'] = 100;
      final portion = ((items(endpoints)[0]['portions'] as List).first as Map)
          .cast<String, Object?>();
      portion['grams'] = 0.0001;
      refreshDigest(items(endpoints)[0]);
      expect(
        errorCodes(validate(endpoints)),
        isNot(contains('number.out_of_range')),
      );

      final above = clone(endpoints);
      final aboveNutrition = (items(above)[0]['nutrition'] as Map)
          .cast<String, Object?>();
      aboveNutrition['calories_per_100g'] = 2000.0001;
      ((items(above)[0]['portions'] as List).first as Map)['grams'] = 5000.0001;
      expect(errorCodes(validate(above)), contains('number.out_of_range'));
    },
  );

  test('portion labels source pairs and active defaults are consistent', () {
    final document = fixture();
    final portions = items(document)[0]['portions'] as List;
    final first = (portions.first as Map).cast<String, Object?>();
    first
      ..['active'] = false
      ..['source_reference'] = 'TEST_ONLY_PORTION_SOURCE';
    final duplicate = clone(first)..['sort_order'] = 1;
    portions.add(duplicate);

    expect(
      errorCodes(validate(document)),
      containsAll({
        'portion.inactive_default',
        'portion.source_pair_incomplete',
        'portion.duplicate_normalized_label',
        'portion.default_cardinality',
      }),
    );
  });

  test('zero and multiple default portions are rejected', () {
    final zeroDocument = fixture();
    final zeroPortion =
        ((items(zeroDocument)[0]['portions'] as List).first as Map)
            .cast<String, Object?>();
    zeroPortion['default'] = false;
    expect(
      errorCodes(validate(zeroDocument)),
      contains('portion.default_cardinality'),
    );

    final multipleDocument = fixture();
    final record = items(multipleDocument)[0];
    final portions = record['portions'] as List;
    final second = clone((portions.first as Map).cast<String, Object?>());
    second
      ..['label'] = '1 cup'
      ..['sort_order'] = 1;
    portions.add(second);
    expect(
      errorCodes(validate(multipleDocument)),
      contains('portion.default_cardinality'),
    );
  });

  test('mixed dish missing recipe version and rationale is rejected', () {
    final document = fixture();
    final recipe = (items(document)[1]['recipe'] as Map)
        .cast<String, Object?>();
    recipe
      ..remove('version')
      ..['rationale'] = '';

    final report = validate(document);
    expect(
      errorCodes(report),
      containsAll({'field.required', 'string.nonempty_trimmed'}),
    );
  });

  test('recipe cycles are rejected', () {
    final document = fixture();
    final records = items(document);
    records[0]
      ..['source'] = clone(
        (records[1]['source'] as Map).cast<String, Object?>(),
      )
      ..['nutrition'] = clone(
        (records[1]['nutrition'] as Map).cast<String, Object?>(),
      )
      ..['mixed_dish'] = true
      ..['recipe'] = {
        'id': 'recipe:test-only-rice-bowl',
        'version': 'TEST_ONLY_RECIPE_V1',
        'rationale': 'TEST_ONLY cycle fixture.',
        'calculation_method': 'mass_weighted_no_retention',
        'final_yield_grams': 10,
        'ingredients': [
          {
            'catalog_key': records[1]['catalog_key'],
            'item_version': records[1]['item_version'],
            'nutrition_digest': records[1]['nutrition_digest'],
            'grams': 10,
          },
        ],
      };

    expect(errorCodes(validate(document)), contains('recipe.cycle'));
  });

  test('unknown recipe ingredients are rejected', () {
    final document = fixture();
    final recipe = (items(document)[1]['recipe'] as Map)
        .cast<String, Object?>();
    final ingredient = ((recipe['ingredients'] as List).first as Map)
        .cast<String, Object?>();
    ingredient['catalog_key'] = 'test-only-missing';

    expect(
      errorCodes(validate(document)),
      contains('recipe.unknown_ingredient'),
    );
  });

  test('recipe source identity version and estimated flags are consistent', () {
    final document = fixture();
    final record = items(document)[1];
    final recipe = (record['recipe'] as Map).cast<String, Object?>();
    final nutrition = (record['nutrition'] as Map).cast<String, Object?>();
    final portion = ((record['portions'] as List).first as Map)
        .cast<String, Object?>();
    recipe
      ..['id'] = 'TEST_ONLY_WRONG_RECIPE'
      ..['version'] = 'TEST_ONLY_WRONG_VERSION';
    nutrition['nutrition_estimated'] = false;
    portion['estimated'] = false;

    expect(
      errorCodes(validate(document)),
      containsAll({
        'recipe.source_id_mismatch',
        'recipe.source_version_mismatch',
        'nutrition.mixed_dish_must_be_estimated',
        'portion.mixed_dish_default_must_be_estimated',
      }),
    );
  });

  test('invalid review status timestamp combination is rejected', () {
    final document = fixture();
    final review = (items(document)[0]['review'] as Map)
        .cast<String, Object?>();
    review
      ..['status'] = 'published'
      ..['published_at'] = null;

    expect(
      errorCodes(validate(document)),
      contains('review.inconsistent_lifecycle'),
    );
  });

  test('unsupported review status and malformed timestamps are rejected', () {
    final document = fixture();
    final review = (items(document)[0]['review'] as Map)
        .cast<String, Object?>();
    review
      ..['status'] = 'approved'
      ..['reviewed_at'] = '2026-09-01';

    expect(
      errorCodes(validate(document)),
      containsAll({'value.unsupported', 'timestamp.invalid'}),
    );
  });

  test('raw source conversion is checked without intermediate rounding', () {
    final document = fixture();
    final nutrition = (items(document)[0]['nutrition'] as Map)
        .cast<String, Object?>();
    nutrition['raw_source_values'] = {
      'basis': 'per_serving',
      'calories': 180,
      'carbohydrate': 39.5,
      'protein': 3.5,
      'fat': 0.8889,
      'serving_grams': 50,
    };
    expect(validate(document).structurallyValid, isTrue);

    nutrition['calories_per_100g'] = 359.99;
    expect(
      errorCodes(validate(document)),
      contains('nutrition.raw_conversion_mismatch'),
    );
  });

  test('unknown fields and sensitive values fail closed', () {
    final document = fixture();
    document['unexpected'] = true;
    final source = (items(document)[0]['source'] as Map)
        .cast<String, Object?>();
    source['evidence_reference'] =
        'person${String.fromCharCode(64)}example.com';

    expect(
      errorCodes(validate(document)),
      containsAll({'field.unknown', 'sensitive.email'}),
    );
  });

  test('credential JWT UUID and project-host patterns are rejected', () {
    final document = fixture();
    final source = (items(document)[0]['source'] as Map)
        .cast<String, Object?>();
    source['api_${'key'}'] = 'forbidden';
    source['evidence_reference'] = [
      'eyJfixture',
      'payload',
      'signature',
    ].join('.');
    expect(
      errorCodes(validate(document)),
      containsAll({
        'field.unknown',
        'sensitive.forbidden_field',
        'sensitive.jwt',
      }),
    );

    source
      ..remove('api_${'key'}')
      ..['runtime_user_id'] = [
        '12345678',
        '1234',
        '4123',
        '8123',
        '123456789012',
      ].join('-');
    expect(errorCodes(validate(document)), contains('sensitive.uuid'));

    source
      ..remove('runtime_user_id')
      ..['evidence_reference'] = ['https://example', '.supabase.co'].join();
    expect(errorCodes(validate(document)), contains('sensitive.supabase_host'));
  });

  test('diagnostics and coverage are deterministic and ordered', () {
    final document = fixture();
    document['unexpected'] = true;
    final first = validate(document);
    final second = validate(clone(document));

    String render(CatalogValidationReport report) => jsonEncode({
      'diagnostics': [
        for (final diagnostic in report.diagnostics)
          {
            'severity': diagnostic.severity.name,
            'code': diagnostic.code,
            'path': diagnostic.path,
          },
      ],
      'coverage': report.coverage,
    });

    expect(render(first), render(second));
    final sorted = [...first.diagnostics]..sort();
    expect(first.diagnostics, orderedEquals(sorted));
    expect(
      first.coverage.keys,
      orderedEquals([...first.coverage.keys]..sort()),
    );
  });

  group('hardening contract', () {
    test(
      'actual Draft 2020-12 engine follows refs and strict objects while Dart asserts formats',
      () {
        final missingRefField = fixture();
        items(missingRefField)[0].remove('item_version');
        expect(
          errorCodes(validate(missingRefField)),
          contains('schema.invalid'),
        );

        final invalidFormat = fixture();
        (items(invalidFormat)[0]['source'] as Map)['retrieved_on'] =
            '2026-99-99';
        expect(errorCodes(validate(invalidFormat)), contains('date.invalid'));

        final unknown = fixture();
        (items(unknown)[0]['nutrition'] as Map)['unexpected'] = true;
        expect(errorCodes(validate(unknown)), contains('schema.invalid'));
      },
    );

    test('schema keyword typos fail closed before instance validation', () {
      final badSchema = clone(schema)..['minLenght'] = 1;
      final report = FoodCatalogValidator(
        schema: badSchema,
        normalizer: normalizer,
        allowTestFixtures: true,
        validationDate: DateTime.utc(2026, 9, 4),
      ).validateJson(File(fixturePath).readAsStringSync());
      expect(errorCodes(report), contains('schema.keyword_unsupported'));
    });

    test('unknown properties fail at every nested object boundary', () {
      final mutations = <void Function(Map<String, Object?>)>[
        (d) => d['unexpected'] = true,
        (d) => (d['soft_targets'] as Map)['unexpected'] = true,
        (d) => items(d)[0]['unexpected'] = true,
        (d) => (items(d)[0]['source'] as Map)['unexpected'] = true,
        (d) =>
            ((items(d)[0]['source'] as Map)['evidence'] as Map)['unexpected'] =
                true,
        (d) =>
            ((items(d)[0]['source'] as Map)['license_review']
                    as Map)['unexpected'] =
                true,
        (d) => (items(d)[0]['nutrition'] as Map)['unexpected'] = true,
        (d) =>
            ((items(d)[0]['nutrition'] as Map)['raw_source_values']
                    as Map)['unexpected'] =
                true,
        (d) => ((items(d)[0]['aliases'] as List).first as Map)['unexpected'] =
            true,
        (d) => ((items(d)[0]['portions'] as List).first as Map)['unexpected'] =
            true,
        (d) => (items(d)[1]['recipe'] as Map)['unexpected'] = true,
        (d) =>
            (((items(d)[1]['recipe'] as Map)['ingredients'] as List).first
                    as Map)['unexpected'] =
                true,
        (d) => (items(d)[0]['review'] as Map)['unexpected'] = true,
      ];
      for (final mutate in mutations) {
        final document = fixture();
        mutate(document);
        expect(errorCodes(validate(document)), contains('schema.invalid'));
      }
    });

    test('pinned PostgreSQL normalization corpus is deterministic', () {
      final cases = <String, String>{
        'PHỞ BÒ': 'pho bo',
        'PHO\u031B̉ BÒ': 'pho bo',
        'ĐẬU ĐỎ': 'dau do',
        'đậu đỏ': 'dau do',
        'façade': 'facade',
        'jalapeño': 'jalapeno',
        'Ångström': 'angstrom',
        'Æsir ﬄ': 'aesir ffl',
        'a  b': 'a b',
        'a,b!': 'a,b!',
      };
      for (final entry in cases.entries) {
        final first = normalizer.normalize(entry.key);
        final second = normalizer.normalize(entry.key);
        expect(first.value, entry.value);
        expect(first.releaseSafe, isTrue);
        expect(second.value, first.value);
      }
    });

    test('all Vietnamese marks normalize to the pinned ASCII identity', () {
      const accented =
          'àáạảãâầấậẩẫăằắặẳẵ èéẹẻẽêềếệểễ ìíịỉĩ òóọỏõôồốộổỗơờớợởỡ ùúụủũưừứựửữ ỳýỵỷỹ';
      const expected =
          'aaaaaaaaaaaaaaaaa eeeeeeeeeee iiiii ooooooooooooooooo uuuuuuuuuuu yyyyy';
      expect(normalizer.normalize(accented).value, expected);
    });

    test(
      'control and unproven whitespace fail while unmapped Unicode blocks release',
      () {
        final control = fixture();
        items(control)[0]['display_name'] = 'line\tbreak';
        expect(
          errorCodes(validate(control)),
          contains('identity.control_character'),
        );

        final whitespace = fixture();
        items(whitespace)[0]['display_name'] = 'non\u00a0breaking';
        expect(
          errorCodes(validate(whitespace)),
          contains('identity.unproven_whitespace'),
        );

        final unicode = fixture()..['catalog_status'] = 'approved';
        items(unicode)[0]['display_name'] = '米';
        final report = validate(unicode);
        expect(
          report.diagnostics.map((diagnostic) => diagnostic.code),
          contains('identity.unproven_unicode'),
        );
        expect(report.releaseReady, isFalse);
      },
    );

    test('database raw and normalized text limits are enforced', () {
      final exact = fixture();
      items(exact)[0]['display_name'] = List.filled(160, 'a').join();
      expect(errorCodes(validate(exact)), isNot(contains('string.too_long')));

      final tooLong = fixture();
      items(tooLong)[0]['display_name'] = List.filled(161, 'a').join();
      expect(errorCodes(validate(tooLong)), contains('string.too_long'));

      final expanded = fixture();
      items(expanded)[0]['display_name'] = List.filled(110, 'ﬄ').join();
      expect(
        errorCodes(validate(expanded)),
        contains('identity.normalized_too_long'),
      );
    });

    test(
      'exact decimals reject exponent, fifth fractional digit, and negative zero',
      () {
        final source = File(fixturePath).readAsStringSync();
        final exponent = source.replaceFirst(
          '"fat_per_100g": 1.7778',
          '"fat_per_100g": 1.7778e0',
        );
        final fifth = source.replaceFirst(
          '"fat_per_100g": 1.7778',
          '"fat_per_100g": 1.77781',
        );
        final negativeZero = source.replaceFirst(
          '"fat_per_100g": 1.7778',
          '"fat_per_100g": -0.0000',
        );
        final validator = FoodCatalogValidator(
          schema: schema,
          normalizer: normalizer,
          allowTestFixtures: true,
          validationDate: DateTime.utc(2026, 9, 4),
        );
        expect(
          errorCodes(validator.validateJson(exponent)),
          contains('number.exponent_forbidden'),
        );
        expect(
          errorCodes(validator.validateJson(fifth)),
          contains('number.scale_exceeded'),
        );
        expect(
          errorCodes(validator.validateJson(negativeZero)),
          contains('number.negative_zero'),
        );
      },
    );

    test(
      'exact rational division uses PostgreSQL half-away-from-zero rounding',
      () {
        expect(
          ExactDecimal.parse(
            '0.00005',
          ).divideToScale(ExactDecimal.fromInt(1), resultScale: 4).toString(),
          '0.0001',
        );
        expect(
          ExactDecimal.parse(
            '1',
          ).divideToScale(ExactDecimal.parse('3'), resultScale: 4).toString(),
          '0.3333',
        );
      },
    );

    test('exact decimal retains large and binary-sensitive plain lexemes', () {
      expect(
        ExactDecimal.parse('999999999999999999999999999999.1000').toString(),
        '999999999999999999999999999999.1000',
      );
      expect(
        (ExactDecimal.parse('0.1') + ExactDecimal.parse('0.2')).toString(),
        '0.3',
      );
      expect(ExactDecimal.parse('0.0000').fractionalDigits, 4);

      final source = File(fixturePath).readAsStringSync();
      final oversized = source.replaceFirst(
        '"fat_per_100g": 1.7778',
        '"fat_per_100g": ${List.filled(81, '9').join()}',
      );
      final validator = FoodCatalogValidator(
        schema: schema,
        normalizer: normalizer,
        allowTestFixtures: true,
        validationDate: DateTime.utc(2026, 9, 4),
      );
      expect(
        errorCodes(validator.validateJson(oversized)),
        contains('number.precision_overflow'),
      );
    });

    test('source evidence chronology and future dates fail closed', () {
      final document = fixture();
      final source = (items(document)[0]['source'] as Map)
          .cast<String, Object?>();
      source
        ..['publication_date'] = '2026-09-03'
        ..['retrieved_on'] = '2026-09-02';
      expect(
        errorCodes(validate(document)),
        contains('source.invalid_chronology'),
      );
      source['retrieved_on'] = '2026-09-05';
      expect(
        errorCodes(validate(document)),
        contains('source.future_retrieval'),
      );

      source['retrieved_on'] = '2026-09-04';
      (source['license_review'] as Map)['reviewed_at'] = '2026-09-05T00:00:00Z';
      (items(document)[0]['review'] as Map)['reviewed_at'] =
          '2026-09-05T00:00:00Z';
      expect(
        errorCodes(validate(document)),
        containsAll({
          'source.future_license_review',
          'review.future_timestamp',
        }),
      );
    });

    test(
      'manufacturer evidence uses a structured product and license decision',
      () {
        final accepted = fixture();
        final source = (items(accepted)[0]['source'] as Map)
            .cast<String, Object?>();
        source
          ..['type'] = 'manufacturer_label'
          ..['reference'] = 'manufacturer:test-only-product'
          ..['dataset_type'] = null
          ..['manufacturer_product_reference'] = 'TEST_ONLY_PRODUCT_V1'
          ..['license_classification'] = 'manufacturer_provided'
          ..['attribution'] = null;
        (source['license_review'] as Map)['decision'] =
            'manufacturer_facts_approved';
        expect(validate(accepted).structurallyValid, isTrue);

        final incomplete = clone(accepted);
        final incompleteSource = (items(incomplete)[0]['source'] as Map)
            .cast<String, Object?>();
        incompleteSource['manufacturer_product_reference'] = null;
        (incompleteSource['license_review'] as Map)['decision'] =
            'public_domain_approved';
        expect(
          errorCodes(validate(incomplete)),
          containsAll({
            'source.manufacturer_product_required',
            'source.license_review_mismatch',
          }),
        );
      },
    );

    test(
      'estimated portions require rationale and explicit provenance is complete',
      () {
        final document = fixture();
        final portion = ((items(document)[1]['portions'] as List).first as Map)
            .cast<String, Object?>();
        portion['rationale'] = null;
        expect(
          errorCodes(validate(document)),
          contains('portion.estimated_rationale_required'),
        );
        portion
          ..['rationale'] = 'TEST_ONLY rationale.'
          ..['source_inheritance'] = 'explicit';
        expect(
          errorCodes(validate(document)),
          contains('portion.explicit_source_required'),
        );
      },
    );

    test('recipe yield and ingredient version/digest are binding', () {
      final yieldMismatch = fixture();
      (items(yieldMismatch)[1]['recipe'] as Map)['final_yield_grams'] = 200;
      expect(
        errorCodes(validate(yieldMismatch)),
        contains('recipe.nutrition_mismatch'),
      );

      final versionMismatch = fixture();
      final ingredient =
          (((items(versionMismatch)[1]['recipe'] as Map)['ingredients'] as List)
                  .first
              as Map);
      ingredient['item_version'] = 'TEST_ONLY_WRONG';
      ingredient['nutrition_digest'] = List.filled(64, 'c').join();
      expect(
        errorCodes(validate(versionMismatch)),
        containsAll({
          'recipe.ingredient_version_mismatch',
          'recipe.ingredient_digest_mismatch',
        }),
      );
    });

    test('direct self-reference is rejected', () {
      final document = fixture();
      final bowl = items(document)[1];
      final ingredient =
          (((bowl['recipe'] as Map)['ingredients'] as List).first as Map);
      ingredient
        ..['catalog_key'] = bowl['catalog_key']
        ..['item_version'] = bowl['item_version']
        ..['nutrition_digest'] = bowl['nutrition_digest'];
      expect(errorCodes(validate(document)), contains('recipe.cycle'));
    });

    test(
      'three-node transitive recipe cycle is rejected deterministically',
      () {
        final document = fixture();
        final template = items(document)[1];
        final cycleItems = <Map<String, Object?>>[];
        for (var index = 0; index < 3; index += 1) {
          final item = clone(template);
          final suffix = String.fromCharCode(97 + index);
          item
            ..['catalog_key'] = 'test-only-cycle-$suffix'
            ..['display_name'] = 'TEST_ONLY cycle $suffix'
            ..['aliases'] = [
              {
                'text': 'TEST_ONLY alternate $suffix',
                'locale': 'en',
                'type': 'alternate',
              },
            ];
          final recipe = (item['recipe'] as Map).cast<String, Object?>();
          recipe['id'] = 'recipe:test-only-cycle-$suffix';
          final source = (item['source'] as Map).cast<String, Object?>();
          source['reference'] = 'recipe:test-only-cycle-$suffix';
          refreshDigest(item);
          cycleItems.add(item);
        }
        for (var index = 0; index < cycleItems.length; index += 1) {
          final target = cycleItems[(index + 1) % cycleItems.length];
          final recipe = (cycleItems[index]['recipe'] as Map)
              .cast<String, Object?>();
          final ingredient = ((recipe['ingredients'] as List).single as Map)
              .cast<String, Object?>();
          ingredient
            ..['catalog_key'] = target['catalog_key']
            ..['item_version'] = target['item_version']
            ..['nutrition_digest'] = target['nutrition_digest'];
        }
        document['items'] = cycleItems;

        final first = validate(document).diagnostics;
        final second = validate(document).diagnostics;
        expect(first.map((entry) => entry.code), contains('recipe.cycle'));
        expect(
          first.map((entry) => '${entry.code}|${entry.path}'),
          second.map((entry) => '${entry.code}|${entry.path}'),
        );
      },
    );

    test('approved and import-ready lifecycle gates are distinct', () {
      final approvedDraft = fixture()..['catalog_status'] = 'approved';
      (items(approvedDraft)[0]['review'] as Map)
        ..['status'] = 'draft'
        ..['reviewed_at'] = null
        ..['reviewer_role'] = null;
      expect(
        errorCodes(validate(approvedDraft)),
        contains('catalog.approved_requires_reviewed'),
      );

      final importReviewed = fixture()..['catalog_status'] = 'import_ready';
      expect(
        errorCodes(validate(importReviewed)),
        contains('catalog.import_ready_requires_published'),
      );
    });

    test('release warning requires an exact audited waiver', () {
      Map<String, Object?> warningDocument() {
        final document = fixture()..['catalog_status'] = 'approved';
        final first = items(document)[0];
        final nutrition = (first['nutrition'] as Map).cast<String, Object?>();
        nutrition['calories_per_100g'] = 1000;
        (nutrition['raw_source_values'] as Map)['calories'] = 1000;
        refreshDigest(first);
        document['items'] = [first];
        return document;
      }

      final unresolved = validate(warningDocument());
      expect(unresolved.structurallyValid, isTrue);
      expect(unresolved.releaseReady, isFalse);

      final waived = warningDocument();
      waived['waivers'] = [
        {
          'diagnostic_code': 'nutrition.macro_energy_plausibility',
          'diagnostic_path': r'$.items[0].nutrition',
          'rationale': 'TEST_ONLY reviewed source-label deviation.',
          'reviewer_role': 'catalog_reviewer',
          'reviewed_at': '2026-09-01T00:00:00Z',
          'catalog_version': waived['catalog_version'],
        },
      ];
      expect(validate(waived).releaseReady, isTrue);

      final futureWaiver = warningDocument();
      futureWaiver['waivers'] = [
        {
          'diagnostic_code': 'nutrition.macro_energy_plausibility',
          'diagnostic_path': r'$.items[0].nutrition',
          'rationale': 'TEST_ONLY future waiver.',
          'reviewer_role': 'catalog_reviewer',
          'reviewed_at': '2026-09-05T00:00:00Z',
          'catalog_version': futureWaiver['catalog_version'],
        },
      ];
      expect(
        errorCodes(validate(futureWaiver)),
        contains('waiver.future_review'),
      );

      final stale = warningDocument();
      stale['waivers'] = [
        {
          'diagnostic_code': 'nutrition.macro_energy_plausibility',
          'diagnostic_path': r'$.items[1].nutrition',
          'rationale': 'TEST_ONLY stale waiver.',
          'reviewer_role': 'catalog_reviewer',
          'reviewed_at': '2026-09-01T00:00:00Z',
          'catalog_version': 'wrong-version',
        },
      ];
      expect(
        errorCodes(validate(stale)),
        containsAll({'waiver.target_missing', 'waiver.version_mismatch'}),
      );

      final nonWaivable = warningDocument();
      nonWaivable['waivers'] = [
        {
          'diagnostic_code': 'source.license_mismatch',
          'diagnostic_path': r'$.items[0].source.license_classification',
          'rationale': 'TEST_ONLY forbidden waiver attempt.',
          'reviewer_role': 'catalog_reviewer',
          'reviewed_at': '2026-09-01T00:00:00Z',
          'catalog_version': nonWaivable['catalog_version'],
        },
      ];
      expect(
        errorCodes(validate(nonWaivable)),
        contains('waiver.code_not_waivable'),
      );
    });

    test('security scanner checks URL parameters and marker variants', () {
      final urlDocument = fixture();
      ((items(urlDocument)[0]['source'] as Map)['evidence'] as Map)['locator'] =
          'https://example.invalid/evidence?api_key=hidden';
      expect(
        errorCodes(validate(urlDocument)),
        contains('sensitive.url_parameter'),
      );

      final marker = fixture();
      marker.remove('fixture_id');
      marker['catalog_version'] = 'prefix-TeSt\u200b_Only-suffix';
      final production = FoodCatalogValidator(
        schema: schema,
        normalizer: normalizer,
        validationDate: DateTime.utc(2026, 9, 4),
      ).validateJson(jsonEncode(marker));
      expect(
        errorCodes(production),
        contains('fixture.production_marker_forbidden'),
      );

      final disguisedField = fixture();
      final disguisedSource = (items(disguisedField)[0]['source'] as Map)
          .cast<String, Object?>();
      disguisedSource['аpi-k\u200bey'] = 'TEST_ONLY forbidden field value';
      expect(
        errorCodes(validate(disguisedField)),
        contains('sensitive.forbidden_field'),
      );
    });

    test('diagnostics never echo submitted identifiers or values', () {
      final document = fixture();
      const submitted = 'DO_NOT_ECHO_THIS_VALUE';
      final recipe = (items(document)[1]['recipe'] as Map)
          .cast<String, Object?>();
      final ingredient = ((recipe['ingredients'] as List).first as Map)
          .cast<String, Object?>();
      ingredient['catalog_key'] = submitted;
      final report = validate(document);
      final rendered = report.diagnostics
          .map((diagnostic) => '${diagnostic.code}|${diagnostic.path}')
          .join('\n');
      expect(rendered, isNot(contains(submitted)));
    });
  });
}
