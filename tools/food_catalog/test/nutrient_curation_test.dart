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
  String proteinAmountJson(String sourceLexeme, String canonicalLexeme) => valid
      .replaceFirst('"protein": 20,', '"protein": $canonicalLexeme,')
      .replaceFirst(
        '"amount_lexeme": "20", "canonical_amount": 20,',
        '"amount_lexeme": "$sourceLexeme", "canonical_amount": $canonicalLexeme,',
      );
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

  test('energy policy-rule diagnostic points to the policy rule', () {
    final root = document();
    (entry(root, 0)['energy_decision'] as Map<String, dynamic>)['policy_rule'] =
        'sole_2048';
    final report = check(root);
    expect(
      report.diagnostics,
      contains(
        predicate<NutrientCurationDiagnostic>(
          (d) =>
              d.code == 'energy.selected_id_incorrect' &&
              d.path == '/entries/0/energy_decision/policy_rule',
        ),
      ),
    );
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

  for (final keep2048 in [false, true]) {
    test(
      keep2048 ? '1008 plus 2047 plus 2048 blocks' : '1008 plus 2047 blocks',
      () {
        final root = document();
        final item = entry(root, 0);
        final legacy =
            jsonDecode(jsonEncode(row(entry(root, 1), 1008)))
                as Map<String, dynamic>;
        legacy['source_fdc_id'] = item['selected_fdc_id'];
        legacy['food_nutrient_id'] = 900010;
        legacy['selected'] = false;
        if (!keep2048) {
          rows(item).removeWhere(
            (r) => (r as Map<String, dynamic>)['nutrient_id'] == 2048,
          );
        }
        rows(item).add(legacy);
        expect(errors(check(root)), contains('energy.legacy_mixed'));
      },
    );
  }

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

  test('missing nutrient reports the array parent, not a fictitious index', () {
    final root = document();
    rows(
      entry(root, 1),
    ).removeWhere((r) => (r as Map<String, dynamic>)['nutrient_id'] == 1004);
    expect(
      check(root).diagnostics,
      contains(
        predicate<NutrientCurationDiagnostic>(
          (d) =>
              d.code == 'nutrient.required_missing' &&
              d.path == '/entries/1/nutrients',
        ),
      ),
    );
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

  test('row-specific diagnostics retain numeric array indexes', () {
    final root = document();
    row(entry(root, 0), 1003)['unit'] = 'kcal';
    expect(
      check(root).diagnostics,
      contains(
        predicate<NutrientCurationDiagnostic>(
          (d) =>
              d.code == 'nutrient.unit_invalid' &&
              d.path == '/entries/0/nutrients/0/unit',
        ),
      ),
    );
  });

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

  test('selection-candidate mismatch points to its actual field', () {
    final root = document();
    entry(root, 0)['source_selection_candidate_number'] = 2;
    expect(
      check(root).diagnostics,
      contains(
        predicate<NutrientCurationDiagnostic>(
          (d) =>
              d.code == 'source_selection.candidate_mismatch' &&
              d.path == '/entries/0/source_selection_candidate_number',
        ),
      ),
    );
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

  test('0.1 and 0.10 source lexemes are exactly equivalent', () {
    final oneDigit = proteinAmountJson('0.1', '0.1');
    final twoDigits = proteinAmountJson('0.10', '0.1');
    expect(oneDigit, contains('"amount_lexeme": "0.1"'));
    expect(twoDigits, contains('"amount_lexeme": "0.10"'));
    expect(checkRaw(oneDigit).isValid, isTrue);
    expect(checkRaw(twoDigits).isValid, isTrue);
  });

  test('four fractional places pass, while five fail without rounding', () {
    expect(checkRaw(proteinAmountJson('0.1234', '0.1234')).isValid, isTrue);
    expect(
      errors(checkRaw(proteinAmountJson('0.12345', '0.12345'))),
      contains('decimal.scale_exceeded'),
    );
  });

  for (final lexeme in ['+20', 'NaN', 'Infinity']) {
    test('invalid textual source lexeme $lexeme blocks', () {
      expectError('decimal.source_invalid', (root, _) {
        row(entry(root, 0), 1003)['amount_lexeme'] = lexeme;
      });
    });
  }

  test('submitted JSON number cannot hide a source-lexeme mismatch', () {
    final raw = valid.replaceFirst(
      '"canonical_amount": 20',
      '"canonical_amount": 20.1',
    );
    expect(raw, isNot(valid));
    expect(
      errors(checkRaw(raw)),
      contains('decimal.source_canonical_mismatch'),
    );
  });

  test('exported validator has no document-plus-lexeme entry point', () {
    final root = document();
    row(entry(root, 0), 1003)['canonical_amount'] = 20.1;
    final encoded = jsonEncode(root);
    final spoofedLexemes = scanJsonNumberLexemes(encoded, root);
    spoofedLexemes[r'$.entries[0].nutrients[0].canonical_amount'] = '20';
    final dynamic validator = NutrientCurationValidator(
      schema: schema,
      allowTestFixtures: true,
    );
    expect(
      () => validator.validateDocument(
        root,
        sourceSelection: selectionDocument(),
        sourceSelectionPath: selectionPath,
        numericLexemes: spoofedLexemes,
      ),
      throwsNoSuchMethodError,
    );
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
    final root = document();
    final protein = row(entry(root, 1), 1003);
    protein['derivation'] = {'presence': 'absent_from_pinned_record'};
    protein['nutrient_source'] = {'presence': 'absent_from_pinned_record'};
    final report = check(root);
    expect(report.isValid, isTrue);
    expect(warnings(report), contains('metadata.optional_absent'));
  });

  test(
    'parent v1 not-applicable pair remains valid without metadata warnings',
    () {
      final root = document();
      // Restore the two fixture rows changed in 4f6bb3b to their parent shapes.
      for (final id in [1003, 1004]) {
        final nutrient = row(entry(root, 1), id);
        nutrient['derivation'] = {'presence': 'absent_from_pinned_record'};
        nutrient['nutrient_source'] = {'presence': 'absent_from_pinned_record'};
      }
      // The parent schema's absentMetadata branch accepted this exact pair.
      final protein = row(entry(root, 1), 1003);
      protein['derivation'] = {'presence': 'not_applicable'};
      protein['nutrient_source'] = {'presence': 'not_applicable'};
      final report = check(root);
      expect(report.isValid, isTrue);
      expect(errors(report), isEmpty);
      expect(
        report.diagnostics.where(
          (d) =>
              d.severity == NutrientCurationSeverity.warning &&
              d.path.startsWith('/entries/1/nutrients/0'),
        ),
        isEmpty,
      );
    },
  );

  test('fixture preserves the SR Legacy present-object empty-source shape', () {
    final root = document();
    final report = check(root);
    expect(report.isValid, isTrue);
    for (final id in [1003, 1004]) {
      final nutrient = row(entry(root, 1), id);
      expect(nutrient['derivation'], {'presence': 'present_without_details'});
      expect(nutrient['nutrient_source'], {'presence': 'present_empty'});
      final index = rows(entry(root, 1)).indexOf(nutrient);
      expect(
        report.diagnostics,
        contains(
          predicate<NutrientCurationDiagnostic>(
            (d) =>
                d.code == 'metadata.derivation_details_absent' &&
                d.path == '/entries/1/nutrients/$index/derivation',
          ),
        ),
      );
      expect(
        report.diagnostics,
        contains(
          predicate<NutrientCurationDiagnostic>(
            (d) =>
                d.code == 'metadata.nutrient_source_empty' &&
                d.path == '/entries/1/nutrients/$index/nutrient_source',
          ),
        ),
      );
    }
  });

  for (final shape in [
    (
      'absent outer and absent source',
      {'presence': 'absent_from_pinned_record'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.optional_absent',
    ),
    (
      'empty outer and absent source',
      {'presence': 'present_empty'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.derivation_empty',
    ),
    (
      'detail-free outer and populated source',
      {'presence': 'present_without_details'},
      {
        'presence': 'present',
        'id': 2,
        'code': '4',
        'description': 'Calculated or imputed',
      },
      'metadata.derivation_details_absent',
    ),
    (
      'populated outer and absent source',
      {'presence': 'present', 'code': 'NC', 'description': 'Calculated'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.optional_absent',
    ),
    (
      'populated outer and empty source',
      {'presence': 'present', 'code': 'NC', 'description': 'Calculated'},
      {'presence': 'present_empty'},
      'metadata.nutrient_source_empty',
    ),
  ]) {
    test('valid metadata shape: ${shape.$1}', () {
      final root = document();
      final protein = row(entry(root, 1), 1003);
      protein['derivation'] = shape.$2;
      protein['nutrient_source'] = shape.$3;
      final report = check(root);
      expect(report.isValid, isTrue);
      expect(warnings(report), contains(shape.$4));
    });
  }

  for (final invalid in [
    (
      'absent outer with details',
      {'presence': 'absent_from_pinned_record', 'code': 'A'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.derivation_shape_invalid',
      '/entries/1/nutrients/0/derivation',
    ),
    (
      'absent outer with nested source',
      {'presence': 'absent_from_pinned_record'},
      {'presence': 'present_empty'},
      'metadata.source_state_inconsistent',
      '/entries/1/nutrients/0/nutrient_source/presence',
    ),
    (
      'empty outer with fabricated details',
      {'presence': 'present_empty', 'code': 'A'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.derivation_shape_invalid',
      '/entries/1/nutrients/0/derivation',
    ),
    (
      'detail-free outer with fabricated details',
      {'presence': 'present_without_details', 'description': 'Invented'},
      {'presence': 'present_empty'},
      'metadata.derivation_shape_invalid',
      '/entries/1/nutrients/0/derivation',
    ),
    (
      'detail-free outer with fabricated ID',
      {'presence': 'present_without_details', 'id': 1},
      {'presence': 'present_empty'},
      'metadata.derivation_shape_invalid',
      '/entries/1/nutrients/0/derivation',
    ),
    (
      'absent source with details',
      {'presence': 'present', 'code': 'NC', 'description': 'Calculated'},
      {'presence': 'absent_from_pinned_record', 'code': '4'},
      'metadata.source_shape_invalid',
      '/entries/1/nutrients/0/nutrient_source',
    ),
    (
      'empty source with details',
      {'presence': 'present_without_details'},
      {'presence': 'present_empty', 'id': 2},
      'metadata.source_shape_invalid',
      '/entries/1/nutrients/0/nutrient_source',
    ),
    (
      'populated outer missing details',
      {'presence': 'present', 'code': 'NC'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.derivation_shape_invalid',
      '/entries/1/nutrients/0/derivation',
    ),
    (
      'populated source missing details',
      {'presence': 'present_without_details'},
      {'presence': 'present', 'id': 2},
      'metadata.source_shape_invalid',
      '/entries/1/nutrients/0/nutrient_source',
    ),
    (
      'unknown outer state',
      {'presence': 'invented'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.presence_invalid',
      '/entries/1/nutrients/0/derivation/presence',
    ),
    (
      'unknown source state',
      {'presence': 'present_without_details'},
      {'presence': 'invented'},
      'metadata.presence_invalid',
      '/entries/1/nutrients/0/nutrient_source/presence',
    ),
    (
      'detail-free outer without nested source',
      {'presence': 'present_without_details'},
      {'presence': 'absent_from_pinned_record'},
      'metadata.source_state_inconsistent',
      '/entries/1/nutrients/0/nutrient_source/presence',
    ),
    (
      'empty outer with nested source',
      {'presence': 'present_empty'},
      {'presence': 'present_empty'},
      'metadata.source_state_inconsistent',
      '/entries/1/nutrients/0/nutrient_source/presence',
    ),
    (
      'populated outer with inapplicable source',
      {'presence': 'present', 'code': 'NC', 'description': 'Calculated'},
      {'presence': 'not_applicable'},
      'metadata.source_state_inconsistent',
      '/entries/1/nutrients/0/nutrient_source/presence',
    ),
    for (final source in [
      {'presence': 'absent_from_pinned_record'},
      {'presence': 'present_empty'},
      {
        'presence': 'present',
        'id': 2,
        'code': '4',
        'description': 'Calculated or imputed',
      },
    ])
      (
        'inapplicable outer with ${source['presence']} source',
        {'presence': 'not_applicable'},
        source,
        'metadata.source_state_inconsistent',
        '/entries/1/nutrients/0/nutrient_source/presence',
      ),
    for (final derivation in [
      {'presence': 'absent_from_pinned_record'},
      {'presence': 'present_empty'},
      {'presence': 'present_without_details'},
    ])
      (
        '${derivation['presence']} outer with inapplicable source',
        derivation,
        {'presence': 'not_applicable'},
        'metadata.source_state_inconsistent',
        '/entries/1/nutrients/0/nutrient_source/presence',
      ),
    for (final field in ['id', 'code', 'description'])
      (
        'inapplicable outer with $field detail',
        {'presence': 'not_applicable', field: field == 'id' ? 1 : 'invented'},
        {'presence': 'not_applicable'},
        'metadata.derivation_shape_invalid',
        '/entries/1/nutrients/0/derivation',
      ),
    for (final field in ['id', 'code', 'description'])
      (
        'inapplicable source with $field detail',
        {'presence': 'not_applicable'},
        {'presence': 'not_applicable', field: field == 'id' ? 1 : 'invented'},
        'metadata.source_shape_invalid',
        '/entries/1/nutrients/0/nutrient_source',
      ),
  ]) {
    test('invalid metadata shape: ${invalid.$1}', () {
      final root = document();
      final protein = row(entry(root, 1), 1003);
      protein['derivation'] = invalid.$2;
      protein['nutrient_source'] = invalid.$3;
      final report = check(root);
      expect(errors(report), containsAll({'schema.invalid', invalid.$4}));
      expect(
        report.diagnostics,
        contains(
          predicate<NutrientCurationDiagnostic>(
            (d) =>
                d.severity == NutrientCurationSeverity.error &&
                d.code == invalid.$4 &&
                d.path == invalid.$5,
          ),
        ),
      );
    });
  }

  test(
    'every derivation and source presence pairing matches the v1 matrix',
    () {
      final derivations = <String, Map<String, dynamic>>{
        'absent_from_pinned_record': {'presence': 'absent_from_pinned_record'},
        'not_applicable': {'presence': 'not_applicable'},
        'present_empty': {'presence': 'present_empty'},
        'present_without_details': {'presence': 'present_without_details'},
        'present': {
          'presence': 'present',
          'code': 'NC',
          'description': 'Calculated',
        },
      };
      final sources = <String, Map<String, dynamic>>{
        'absent_from_pinned_record': {'presence': 'absent_from_pinned_record'},
        'not_applicable': {'presence': 'not_applicable'},
        'present_empty': {'presence': 'present_empty'},
        'present': {
          'presence': 'present',
          'id': 2,
          'code': '4',
          'description': 'Calculated or imputed',
        },
      };
      const allowed = <String, Set<String>>{
        'absent_from_pinned_record': {'absent_from_pinned_record'},
        'not_applicable': {'not_applicable'},
        'present_empty': {'absent_from_pinned_record'},
        'present_without_details': {'present_empty', 'present'},
        'present': {'absent_from_pinned_record', 'present_empty', 'present'},
      };
      for (final derivation in derivations.entries) {
        for (final source in sources.entries) {
          final root = document();
          final protein = row(entry(root, 1), 1003);
          protein['derivation'] = derivation.value;
          protein['nutrient_source'] = source.value;
          final report = check(root);
          final pair = '${derivation.key}/${source.key}';
          if (allowed[derivation.key]!.contains(source.key)) {
            expect(report.isValid, isTrue, reason: pair);
          } else {
            expect(
              errors(report),
              containsAll({
                'schema.invalid',
                'metadata.source_state_inconsistent',
              }),
              reason: pair,
            );
            expect(
              report.diagnostics,
              contains(
                predicate<NutrientCurationDiagnostic>(
                  (d) =>
                      d.severity == NutrientCurationSeverity.error &&
                      d.code == 'metadata.source_state_inconsistent' &&
                      d.path ==
                          '/entries/1/nutrients/0/nutrient_source/presence',
                ),
              ),
              reason: pair,
            );
          }
        }
      }
    },
  );

  for (final field in ['derivation', 'nutrient_source']) {
    test('not-applicable $field rejects unknown properties', () {
      final root = document();
      final protein = row(entry(root, 1), 1003);
      protein['derivation'] = {'presence': 'not_applicable'};
      protein['nutrient_source'] = {'presence': 'not_applicable'};
      protein[field] = <String, dynamic>{
        'presence': 'not_applicable',
        'unexpected': true,
      };
      final report = check(root);
      expect(
        errors(report),
        containsAll({'schema.invalid', 'schema.unknown_property'}),
      );
      expect(
        report.diagnostics,
        contains(
          predicate<NutrientCurationDiagnostic>(
            (d) =>
                d.severity == NutrientCurationSeverity.error &&
                d.code == 'schema.unknown_property' &&
                d.path == '/entries/1/nutrients/0/$field',
          ),
        ),
      );
    });
  }

  test('unknown method metadata property is rejected at its object', () {
    final root = document();
    row(entry(root, 1), 1003)['derivation']['unexpected'] = true;
    final report = check(root);
    expect(
      errors(report),
      containsAll({'schema.invalid', 'schema.unknown_property'}),
    );
    expect(
      report.diagnostics,
      contains(
        predicate<NutrientCurationDiagnostic>(
          (d) =>
              d.code == 'schema.unknown_property' &&
              d.path == '/entries/1/nutrients/0/derivation',
        ),
      ),
    );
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
    final sorted = [...a]
      ..sort((left, right) {
        final severity = left.severity.index.compareTo(right.severity.index);
        if (severity != 0) return severity;
        final path = left.path.compareTo(right.path);
        return path != 0 ? path : left.code.compareTo(right.code);
      });
    expect(a, orderedEquals(sorted));
    expect(a.any((d) => d.severity == NutrientCurationSeverity.error), isTrue);
    expect(
      a.any((d) => d.severity == NutrientCurationSeverity.warning),
      isTrue,
    );
    expect(a.every((d) => d.path.startsWith('/')), isTrue);
  });

  test('all diagnostics point to existing RFC 6901 locations', () {
    final root = document();
    root['SENSITIVE/~unknown'] = 1;
    entry(root, 0).remove('basis');
    row(entry(root, 0), 1003).remove('amount_lexeme');
    (entry(root, 0)['canonical_values'] as Map<String, dynamic>).remove(
      'protein',
    );
    final report = check(root);
    expect(report.isValid, isFalse);
    for (final diagnostic in report.diagnostics) {
      final pointer = diagnostic.path;
      expect(pointer, isNot(contains('SENSITIVE')));
      if (pointer == '/') continue;
      Object? node = root;
      for (final encoded in pointer.substring(1).split('/')) {
        expect(RegExp(r'~(?![01])').hasMatch(encoded), isFalse);
        final token = encoded.replaceAll('~1', '/').replaceAll('~0', '~');
        if (node is Map) {
          expect(node.containsKey(token), isTrue, reason: pointer);
          node = node[token];
        } else if (node is List) {
          final index = int.tryParse(token);
          expect(index, isNotNull, reason: pointer);
          expect(index, inInclusiveRange(0, node.length - 1));
          node = node[index!];
        } else {
          fail('Diagnostic points through a scalar: $pointer');
        }
      }
    }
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

  test('CLI rejects a repeated test-fixture flag', () async {
    final schemaBefore = File(schemaPath).readAsBytesSync();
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
      '--allow-test-fixtures',
    ]);
    expect(result.exitCode, 64);
    expect(result.stderr.toString(), contains('ERROR arguments.invalid /'));
    expect(result.stderr.toString(), contains('Usage:'));
    expect(result.stdout.toString(), isEmpty);
    expect(result.stderr.toString(), isNot(contains('Chicken')));
    expect(result.stderr.toString(), isNot(contains('TEST_ONLY')));
    expect(result.stderr.toString(), isNot(contains(validPath)));
    expect(File(schemaPath).readAsBytesSync(), schemaBefore);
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
