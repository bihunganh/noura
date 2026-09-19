import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:noura_food_catalog/food_catalog.dart';

void main() {
  const schemaPath =
      '../../data/food_catalog/research/starter_v1/nutrient_curation.v1.schema.json';
  const selectionPath =
      '../../data/food_catalog/research/starter_v1/source_selection.batch_01.json';
  const validPath = 'test/fixtures/valid_nutrient_curation.v1.json';
  const invalidPath = 'test/fixtures/invalid_nutrient_curation.v1.json';
  final schema = (jsonDecode(File(schemaPath).readAsStringSync()) as Map)
      .cast<String, Object?>();
  final valid = File(validPath).readAsStringSync();
  final selection = File(selectionPath).readAsStringSync();

  Map<String, dynamic> document() => jsonDecode(valid) as Map<String, dynamic>;
  Map<String, dynamic> selectionDocument() =>
      jsonDecode(selection) as Map<String, dynamic>;
  Map<String, dynamic> entry(Map<String, dynamic> root, int index) =>
      (root['entries'] as List)[index] as Map<String, dynamic>;
  List<dynamic> rows(Map<String, dynamic> item) => item['nutrients'] as List;
  Map<String, dynamic> row(Map<String, dynamic> item, int id) => rows(item)
      .cast<Map<String, dynamic>>()
      .firstWhere((item) => item['nutrient_id'] == id);

  NutrientCurationReport check(
    Map<String, dynamic> root, {
    Map<String, dynamic>? source,
  }) => NutrientCurationValidator(schema: schema, allowTestFixtures: true)
      .validateJson(
        jsonEncode(root),
        sourceSelectionSource: jsonEncode(source ?? selectionDocument()),
        sourceSelectionPath: selectionPath,
      );

  NutrientCurationReport checkRaw(String raw) =>
      NutrientCurationValidator(
        schema: schema,
        allowTestFixtures: true,
      ).validateJson(
        raw,
        sourceSelectionSource: selection,
        sourceSelectionPath: selectionPath,
      );

  Set<String> errors(NutrientCurationReport report) => report.diagnostics
      .where((d) => d.severity == NutrientCurationSeverity.error)
      .map((d) => d.code)
      .toSet();
  Set<String> warnings(NutrientCurationReport report) => report.diagnostics
      .where((d) => d.severity == NutrientCurationSeverity.warning)
      .map((d) => d.code)
      .toSet();

  void expectError(
    String expected,
    void Function(Map<String, dynamic>, Map<String, dynamic>) change,
  ) {
    final root = document();
    final source = selectionDocument();
    change(root, source);
    expect(errors(check(root, source: source)), contains(expected));
  }

  void setEnergyInventory(Map<String, dynamic> source, List<int> ids) {
    final selected = (source['selections'] as List)[0] as Map<String, dynamic>;
    final required =
        selected['required_nutrient_presence'] as Map<String, dynamic>;
    final energy = required['energy'] as Map<String, dynamic>;
    energy['identifiers'] = ids.map((id) {
      final names = {
        1008: ['208', 'Energy'],
        2047: ['957', 'Energy (Atwater General Factors)'],
        2048: ['958', 'Energy (Atwater Specific Factors)'],
      };
      return {'id': '$id', 'number': names[id]![0], 'name': names[id]![1]};
    }).toList();
  }

  void makeSole(
    Map<String, dynamic> root,
    Map<String, dynamic> source,
    int id,
  ) {
    final item = entry(root, 0);
    rows(item).removeWhere(
      (candidate) =>
          (candidate as Map<String, dynamic>)['role'] == 'energy' &&
          candidate['nutrient_id'] != id,
    );
    final chosen = row(item, id);
    chosen['selected'] = true;
    final decision = item['energy_decision'] as Map<String, dynamic>;
    decision['selected_id'] = id;
    decision['exposed_ids'] = [id];
    decision['policy_rule'] = 'sole_$id';
    (item['canonical_values'] as Map<String, dynamic>)['energy'] =
        chosen['canonical_amount'];
    setEnergyInventory(source, [id]);
  }

  test(
    'valid fixture covers 1008, dual 2048, both zero classes and absent metadata',
    () {
      final report = checkRaw(valid);
      expect(report.isValid, isTrue);
      expect(
        warnings(report),
        containsAll({
          'energy.dual_difference_retained',
          'metadata.optional_absent',
          'zero.published_cause_unknown',
        }),
      );
    },
  );

  test('closed Draft 2020-12 schema and policy version are pinned', () {
    expect(schema[r'$schema'], 'https://json-schema.org/draft/2020-12/schema');
    expect(schema['additionalProperties'], false);
    expect(schema[r'$id'], 'urn:noura:food-catalog:nutrient-curation:v1');
    expect(NutrientCurationValidator.policyVersion, '4D3a.v1');
  });

  for (final location in ['root', 'archive', 'entry', 'row', 'metadata']) {
    test('unknown property blocks at $location', () {
      expectError('schema.unknown_property', (root, _) {
        switch (location) {
          case 'root':
            root['unknown'] = true;
          case 'archive':
            (root['archives'] as List).first['unknown'] = true;
          case 'entry':
            entry(root, 0)['unknown'] = true;
          case 'row':
            row(entry(root, 0), 1003)['unknown'] = true;
          case 'metadata':
            row(entry(root, 0), 1003)['derivation']['unknown'] = true;
        }
      });
    });
  }

  test('sole 2047 is valid when the source inventory agrees', () {
    final root = document();
    final source = selectionDocument();
    makeSole(root, source, 2047);
    expect(check(root, source: source).isValid, isTrue);
  });

  test('sole 2048 is valid when the source inventory agrees', () {
    final root = document();
    final source = selectionDocument();
    makeSole(root, source, 2048);
    expect(check(root, source: source).isValid, isTrue);
  });

  test('historical Foundation sole 1008 is valid', () {
    final root = document();
    final source = selectionDocument();
    final item = entry(root, 0);
    final energy = row(entry(root, 1), 1008);
    final copy = jsonDecode(jsonEncode(energy)) as Map<String, dynamic>;
    copy['source_fdc_id'] = item['selected_fdc_id'];
    copy['food_nutrient_id'] = 900010;
    rows(
      item,
    ).removeWhere((r) => (r as Map<String, dynamic>)['role'] == 'energy');
    rows(item).add(copy);
    (item['canonical_values'] as Map<String, dynamic>)['energy'] = 150;
    (item['energy_decision'] as Map<String, dynamic>)
      ..['selected_id'] = 1008
      ..['exposed_ids'] = [1008]
      ..['policy_rule'] = 'sole_1008';
    setEnergyInventory(source, [1008]);
    expect(check(root, source: source).isValid, isTrue);
  });

  test('dual selecting 2047 instead of 2048 blocks', () {
    expectError('energy.selected_id_incorrect', (root, _) {
      final item = entry(root, 0);
      row(item, 2047)['selected'] = true;
      row(item, 2048)['selected'] = false;
      (item['energy_decision'] as Map<String, dynamic>)['selected_id'] = 2047;
    });
  });

  test('omitting the dual alternative blocks', () {
    expectError('energy.alternative_missing', (root, _) {
      rows(
        entry(root, 0),
      ).removeWhere((r) => (r as Map<String, dynamic>)['nutrient_id'] == 2047);
    });
  });

  test('mixing 1008 and newer energy blocks', () {
    expectError('energy.legacy_mixed', (root, _) {
      final item = entry(root, 0);
      rows(
        item,
      ).removeWhere((r) => (r as Map<String, dynamic>)['nutrient_id'] == 2047);
      final mixed =
          jsonDecode(jsonEncode(row(entry(root, 1), 1008)))
              as Map<String, dynamic>;
      mixed['source_fdc_id'] = item['selected_fdc_id'];
      mixed['selected'] = false;
      rows(item).add(mixed);
    });
  });

  test('no eligible energy blocks', () {
    expectError('energy.combination_invalid', (root, _) {
      rows(
        entry(root, 1),
      ).removeWhere((r) => (r as Map<String, dynamic>)['role'] == 'energy');
    });
  });

  test('exposed energy IDs must match the retained rows', () {
    expectError('energy.exposed_mismatch', (root, _) {
      (entry(root, 0)['energy_decision']
          as Map<String, dynamic>)['exposed_ids'] = [
        2048,
      ];
    });
  });

  test('manual energy review remains blocking', () {
    expectError('energy.manual_review_pending', (root, _) {
      (entry(root, 0)['energy_decision']
              as Map<String, dynamic>)['manual_review_required'] =
          true;
    });
  });

  test('duplicate energy ID blocks', () {
    expectError('nutrient.duplicate_id', (root, _) {
      rows(
        entry(root, 0),
      ).add(jsonDecode(jsonEncode(row(entry(root, 0), 2048))));
    });
  });

  test('duplicate macro ID blocks', () {
    expectError('nutrient.duplicate_id', (root, _) {
      rows(
        entry(root, 1),
      ).add(jsonDecode(jsonEncode(row(entry(root, 1), 1003))));
    });
  });

  test('missing required nutrient blocks', () {
    expectError('nutrient.required_missing', (root, _) {
      rows(
        entry(root, 1),
      ).removeWhere((r) => (r as Map<String, dynamic>)['nutrient_id'] == 1004);
    });
  });

  test('missing amount is not converted to zero', () {
    expectError('nutrient.amount_missing', (root, _) {
      row(entry(root, 1), 1005).remove('amount_lexeme');
    });
  });

  for (final field in [
    'nutrient_id',
    'nutrient_number',
    'nutrient_name',
    'unit',
  ]) {
    test('wrong $field blocks', () {
      final expected = {
        'nutrient_id': 'nutrient.id_invalid',
        'nutrient_number': 'nutrient.number_invalid',
        'nutrient_name': 'nutrient.name_invalid',
        'unit': 'nutrient.unit_invalid',
      }[field]!;
      expectError(expected, (root, _) {
        row(entry(root, 0), 1003)[field] = switch (field) {
          'nutrient_id' => 1004,
          'nutrient_number' => '999',
          'nutrient_name' => 'Wrong',
          _ => 'kcal',
        };
      });
    });
  }

  test('macro-derived canonical energy blocks', () {
    expectError('energy.macro_derived', (root, _) {
      (entry(root, 0)['canonical_values'] as Map<String, dynamic>)['energy'] =
          98;
    });
  });

  test('cross-record evidence blocks', () {
    expectError('nutrient.cross_record', (root, _) {
      row(entry(root, 0), 1003)['source_fdc_id'] = '171477';
    });
  });

  test('source-selection candidate and FDC mismatch block', () {
    expectError('source_selection.candidate_mismatch', (root, _) {
      entry(root, 0)['source_selection_candidate_number'] = 2;
    });
    expectError('source_selection.fdc_mismatch', (root, _) {
      entry(root, 0)['selected_fdc_id'] = '171077';
    });
  });

  test('a rejected source alternative cannot be promoted as selected', () {
    expectError('source_selection.rejected_alternative', (root, _) {
      entry(root, 0)['selected_fdc_id'] = '171077';
    });
  });

  test('duplicate candidate and selected FDC ID block', () {
    expectError('entry.duplicate_candidate', (root, _) {
      entry(root, 1)['candidate_number'] = 1;
    });
    expectError('entry.duplicate_fdc_id', (root, _) {
      entry(root, 1)['selected_fdc_id'] = '2646170';
    });
  });

  test('source description, date, and dataset mismatch block', () {
    expectError('source_selection.description_mismatch', (root, _) {
      entry(root, 0)['exact_usda_description'] = 'Changed';
    });
    expectError('source_selection.publication_date_mismatch', (root, _) {
      entry(root, 0)['food_publication_date'] = '2026-09-19';
    });
    expectError('source_selection.dataset_mismatch', (root, _) {
      entry(root, 0)['dataset'] = 'SR Legacy';
    });
  });

  for (final field in ['filename', 'bytes', 'sha256']) {
    test('unpinned archive $field blocks', () {
      expectError('archive.identity_unpinned', (root, _) {
        (root['archives'] as List).first[field] = switch (field) {
          'bytes' => 1,
          'sha256' => '0' * 64,
          _ => 'other.zip',
        };
      });
    });
  }

  test('archive must agree with the explicit source-selection ledger', () {
    expectError('archive.source_selection_mismatch', (root, source) {
      (source['datasets'] as List).first['archive_bytes'] = 1;
    });
  });

  test('exact decimal equality is numeric, preserving source lexeme', () {
    final root = document();
    row(entry(root, 0), 1003)['amount_lexeme'] = '20.0000';
    expect(check(root).isValid, isTrue);
    row(entry(root, 0), 1003)['amount_lexeme'] = '20.1';
    expect(errors(check(root)), contains('decimal.source_canonical_mismatch'));
  });

  test('exponent notation blocks even when decoded number is equal', () {
    final raw = valid.replaceFirst(
      '"canonical_amount": 20',
      '"canonical_amount": 2e1',
    );
    expect(errors(checkRaw(raw)), contains('decimal.exponent_forbidden'));
  });

  test('negative zero blocks', () {
    final raw = valid.replaceFirst(
      '"canonical_amount": 20',
      '"canonical_amount": -0',
    );
    expect(errors(checkRaw(raw)), contains('decimal.negative_zero'));
  });

  test('negative source amount blocks', () {
    expectError('decimal.negative_amount', (root, _) {
      row(entry(root, 0), 1003)['amount_lexeme'] = '-1';
    });
  });

  test('excess fractional scale and silent rounding block', () {
    expectError('decimal.scale_exceeded', (root, _) {
      final protein = row(entry(root, 0), 1003);
      protein['amount_lexeme'] = '20.12345';
      protein['canonical_amount'] = 20.1235;
    });
    expectError('decimal.source_canonical_mismatch', (root, _) {
      final protein = row(entry(root, 0), 1003);
      protein['amount_lexeme'] = '20.12345';
      protein['canonical_amount'] = 20.1235;
    });
  });

  test('nonzero cannot be marked as a zero class', () {
    expectError('zero.nonzero_misclassified', (root, _) {
      row(entry(root, 0), 1003)['zero_classification'] = 'assumed_zero';
    });
  });

  test('assumed zero requires explicit USDA code evidence', () {
    expectError('zero.assumed_unsupported', (root, _) {
      final carbohydrate = row(entry(root, 1), 1005);
      carbohydrate['derivation'] = {'presence': 'absent_from_pinned_record'};
      carbohydrate['nutrient_source'] = {
        'presence': 'absent_from_pinned_record',
      };
    });
  });

  test('published zero with unknown cause is accepted with a warning', () {
    final report = check(document());
    expect(report.isValid, isTrue);
    expect(warnings(report), contains('zero.published_cause_unknown'));
  });

  test('missing optional derivation metadata warns without fabrication', () {
    final report = check(document());
    expect(report.isValid, isTrue);
    expect(warnings(report), contains('metadata.optional_absent'));
  });

  test('direct transcription keeps nutrition_estimated false', () {
    expect(entry(document(), 0)['nutrition_estimated'], false);
    expectError('nutrition.estimated_invalid', (root, _) {
      entry(root, 0)['nutrition_estimated'] = true;
    });
  });

  test('unsupported transformation blocks', () {
    expectError('transformation.unsupported', (root, _) {
      entry(root, 0)['transformation_mode'] = 'per_serving_conversion';
    });
  });

  test('macro warning never changes selected energy ID', () {
    final root = document();
    final item = entry(root, 0);
    row(item, 2048)['amount_lexeme'] = '10';
    row(item, 2048)['canonical_amount'] = 10;
    (item['canonical_values'] as Map<String, dynamic>)['energy'] = 10;
    final report = check(root);
    expect(report.isValid, isTrue);
    expect(warnings(report), contains('nutrition.macro_energy_plausibility'));
    expect((item['energy_decision'] as Map)['selected_id'], 2048);
  });

  test('diagnostics are deterministically ordered', () {
    final root = document();
    entry(root, 0)['nutrition_estimated'] = true;
    row(entry(root, 1), 1003)['unit'] = 'kcal';
    final a = check(root).diagnostics;
    final b = check(root).diagnostics;
    expect(
      a.map((d) => '${d.severity}:${d.code}:${d.path}').toList(),
      b.map((d) => '${d.severity}:${d.code}:${d.path}').toList(),
    );
    expect(a.every((d) => d.path.startsWith('/')), isTrue);
  });

  test('unknown submitted property text is never echoed', () {
    final root = document();
    root['SENSITIVE_TEST_VALUE'] = 'not a real credential';
    final report = check(root);
    expect(errors(report), contains('schema.unknown_property'));
    expect(
      report.diagnostics.map((d) => d.path).join('\n'),
      isNot(contains('SENSITIVE_TEST_VALUE')),
    );
  });

  test('production mode rejects fixture marker', () {
    final report = NutrientCurationValidator(schema: schema).validateJson(
      valid,
      sourceSelectionSource: selection,
      sourceSelectionPath: selectionPath,
    );
    expect(errors(report), contains('fixture.production_forbidden'));
  });

  test('invalid fixture is rejected', () {
    final report = checkRaw(File(invalidPath).readAsStringSync());
    expect(report.isValid, isFalse);
    expect(
      errors(report),
      containsAll({'archive.identity_unpinned', 'schema.unknown_property'}),
    );
  });

  test('CLI reads local files without rewriting inputs or manifest', () async {
    final ledgerBefore = File(validPath).readAsBytesSync();
    final sourceBefore = File(selectionPath).readAsBytesSync();
    final manifest = File('../../data/food_catalog/manifest.v1.json');
    final manifestBefore = manifest.readAsBytesSync();
    final result = await Process.run(Platform.resolvedExecutable, [
      '--suppress-analytics',
      'run',
      'bin/validate_nutrient_curation.dart',
      '--schema',
      schemaPath,
      '--ledger',
      validPath,
      '--source-selection',
      selectionPath,
      '--allow-test-fixtures',
    ]);
    expect(result.exitCode, 0);
    expect(result.stdout.toString(), contains('CURATION VALID'));
    expect(File(validPath).readAsBytesSync(), ledgerBefore);
    expect(File(selectionPath).readAsBytesSync(), sourceBefore);
    expect(manifest.readAsBytesSync(), manifestBefore);
  });

  test('fixture and diagnostics do not contain sensitive data', () {
    final source = valid + File(invalidPath).readAsStringSync();
    expect(source, isNot(contains('config/dev.json')));
    expect(source, isNot(contains('sb_secret_')));
    expect(source, isNot(contains('service_role')));
    expect(source, isNot(contains('password')));
    final report = checkRaw(valid);
    final output = report.diagnostics
        .map((d) => '${d.code} ${d.path}')
        .join('\n');
    expect(output, isNot(contains('Chicken')));
    expect(output, isNot(contains('fdc.nal.usda.gov')));
  });
}
