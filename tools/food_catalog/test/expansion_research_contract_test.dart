import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:test/test.dart';

const _researchRoot = '../../data/food_catalog/research/expansion_v1';
const _manifestPath = '../../data/food_catalog/manifest.v1.json';
const _schemaFiles = {
  'candidate': 'candidate_spec.v1.schema.json',
  'source': 'source_selection.v1.schema.json',
  'recipe': 'recipe_evidence.v1.schema.json',
  'manufacturer': 'manufacturer_label_evidence.v1.schema.json',
};
const _zeroDigest =
    '0000000000000000000000000000000000000000000000000000000000000000';
const _oneDigest =
    '1111111111111111111111111111111111111111111111111111111111111111';

void main() {
  final schemas = {
    for (final entry in _schemaFiles.entries)
      entry.key: _object(
        jsonDecode(File('$_researchRoot/${entry.value}').readAsStringSync()),
      ),
  };

  group('closed schema contracts', () {
    test('all schemas are Draft 2020-12 and every object schema is closed', () {
      for (final entry in schemas.entries) {
        expect(
          entry.value[r'$schema'],
          'https://json-schema.org/draft/2020-12/schema',
          reason: entry.key,
        );
        _expectObjectSchemasClosed(entry.value, entry.key);
      }
    });

    test('every schema rejects an unknown root property', () {
      final documents = {
        'candidate': _candidate(41),
        'source': _sourceSelection(_foundationSource()),
        'recipe': _recipeEvidence(),
        'manufacturer': _manufacturerEvidence(),
      };
      for (final entry in documents.entries) {
        entry.value['unknown'] = true;
        expect(
          _isValid(schemas[entry.key]!, entry.value),
          isFalse,
          reason: entry.key,
        );
      }
    });

    test('nested unknown properties are rejected', () {
      final candidate = _candidate(41);
      _object(candidate['coverage'])['unknown'] = true;
      expect(_isValid(schemas['candidate']!, candidate), isFalse);

      final source = _sourceSelection(_foundationSource());
      _object(source['source'])['unknown'] = true;
      expect(_isValid(schemas['source']!, source), isFalse);

      final recipe = _copy(_recipeEvidence());
      _object(_list(recipe['ingredients']).first)['unknown'] = true;
      expect(_isValid(schemas['recipe']!, recipe), isFalse);

      final manufacturer = _copy(_manufacturerEvidence());
      _object(manufacturer['market'])['unknown'] = true;
      expect(_isValid(schemas['manufacturer']!, manufacturer), isFalse);
    });
  });

  group('candidate allocation and boundaries', () {
    test('c41-c100 are exactly 7 fitness, 23 Western, and 30 Vietnamese', () {
      final candidates = [
        for (var number = 41; number <= 100; number++) _candidate(number),
      ];
      for (final candidate in candidates) {
        expect(
          _isValid(schemas['candidate']!, candidate),
          isTrue,
          reason: candidate['candidate_id'] as String,
        );
      }

      final counts = <String, int>{};
      for (final candidate in candidates) {
        final group = _object(candidate['coverage'])['group']! as String;
        counts[group] = (counts[group] ?? 0) + 1;
      }
      expect(counts, {'fitness_basic': 7, 'western': 23, 'vietnamese': 30});
      expect(
        candidates.map((candidate) => candidate['candidate_id']).toList(),
        [for (var number = 41; number <= 100; number++) 'c$number'],
      );
    });

    test(
      'the schema rejects a batch or group outside the frozen allocation',
      () {
        final wrongGroup = _candidate(41);
        _object(wrongGroup['coverage'])['group'] = 'western';
        expect(_isValid(schemas['candidate']!, wrongGroup), isFalse);

        final wrongBatch = _candidate(71)..['batch_id'] = 'batch_05';
        expect(_isValid(schemas['candidate']!, wrongBatch), isFalse);
      },
    );

    test('one scalar coverage group is required', () {
      final missing = _candidate(41);
      _object(missing['coverage']).remove('group');
      expect(_isValid(schemas['candidate']!, missing), isFalse);

      final multiple = _candidate(41);
      _object(multiple['coverage'])['group'] = ['fitness_basic', 'western'];
      expect(_isValid(schemas['candidate']!, multiple), isFalse);
    });

    test('allocated identifiers cannot be silently reused', () {
      final candidates = [
        for (var number = 41; number <= 100; number++) _candidate(number),
      ];
      expect(_allocationErrors(candidates), isEmpty);

      final reused = [...candidates, _candidate(41)];
      expect(_allocationErrors(reused), contains('duplicate:c41'));

      final replacement = _candidate(101);
      expect(_isValid(schemas['candidate']!, replacement), isTrue);
      expect(_allocationErrors([...candidates, replacement]), isEmpty);

      final missingReplacementLink = _candidate(101);
      _object(missingReplacementLink['allocation'])['replaces_candidate_id'] =
          null;
      expect(_isValid(schemas['candidate']!, missingReplacementLink), isFalse);
    });

    test('candidate evidence cannot claim downstream approval', () {
      final candidate = _candidate(41);
      final limits = _object(candidate['approval_limits']);
      for (final field in limits.keys.toList()) {
        final changed = _copy(candidate);
        _object(changed['approval_limits'])[field] = true;
        expect(
          _isValid(schemas['candidate']!, changed),
          isFalse,
          reason: field,
        );
      }
    });
  });

  group('source-selection variants', () {
    test('all six explicit source families have a valid contract state', () {
      final sources = [
        _foundationSource(),
        _srLegacySource(),
        _surveySource(),
        _brandedSource(),
        _recipeSource(),
        _manufacturerSource(),
      ];
      for (final source in sources) {
        final document = _sourceSelection(source);
        expect(
          _isValid(schemas['source']!, document),
          isTrue,
          reason: source['family'] as String,
        );
      }
    });

    test('pinned USDA evidence rejects a changed archive digest', () {
      final source = _foundationSource()..['archive_sha256'] = _zeroDigest;
      expect(_isValid(schemas['source']!, _sourceSelection(source)), isFalse);
    });

    test('Survey/FNDDS requires separate approved policy evidence', () {
      final source = _surveySource();
      _object(source['separate_policy_approval'])['decision'] = 'pending';
      expect(_isValid(schemas['source']!, _sourceSelection(source)), isFalse);
    });

    test('branded evidence cannot be a generic proxy', () {
      final source = _brandedSource()..['generic_proxy'] = true;
      expect(_isValid(schemas['source']!, _sourceSelection(source)), isFalse);
    });

    test('an English USDA description cannot prove cultural identity', () {
      final document = _sourceSelection(_foundationSource());
      document['candidate_id'] = 'c71';
      document['coverage_group'] = 'vietnamese';
      _object(document['coverage_qualification'])['kind'] =
          'usda_description_only';
      expect(_isValid(schemas['source']!, document), isFalse);
    });

    test('incomplete exact product and evidence references fail', () {
      final branded = _brandedSource()..remove('product_code');
      expect(_isValid(schemas['source']!, _sourceSelection(branded)), isFalse);

      final manufacturer = _manufacturerSource()..remove('evidence_sha256');
      expect(
        _isValid(schemas['source']!, _sourceSelection(manufacturer)),
        isFalse,
      );
    });
  });

  group('recipe evidence', () {
    test('finalized no-retention recipe with accepted pins is valid', () {
      expect(_isValid(schemas['recipe']!, _recipeEvidence()), isTrue);
    });

    test('retention adjustment and non-estimated nutrition fail', () {
      final retention = _recipeEvidence()
        ..['cooking_retention_adjusted'] = true;
      expect(_isValid(schemas['recipe']!, retention), isFalse);

      final notEstimated = _recipeEvidence()..['nutrition_estimated'] = false;
      expect(_isValid(schemas['recipe']!, notEstimated), isFalse);
    });

    test('finalized evidence requires accepted dependency review', () {
      final recipe = _copy(_recipeEvidence());
      _object(recipe['dependency_review'])
        ..['status'] = 'pending'
        ..['reviewer_role'] = null
        ..['reviewed_at'] = null
        ..['rationale'] = null;
      expect(_isValid(schemas['recipe']!, recipe), isFalse);
    });

    test('missing pins and impossible yield fail', () {
      final missingDigest = _copy(_recipeEvidence());
      _object(
        _list(missingDigest['ingredients']).first,
      ).remove('nutrition_digest');
      expect(_isValid(schemas['recipe']!, missingDigest), isFalse);

      final zeroYield = _recipeEvidence()..['final_edible_yield_grams'] = '0';
      expect(_isValid(schemas['recipe']!, zeroYield), isFalse);
    });
  });

  group('manufacturer-label evidence', () {
    test(
      'exact formulation, market, conversion, reuse, and history are valid',
      () {
        expect(
          _manufacturerContractIsValid(
            schemas['manufacturer']!,
            _manufacturerEvidence(),
          ),
          isTrue,
        );
      },
    );

    test('missing market and non-positive serving fail', () {
      final missingMarket = _manufacturerEvidence()..remove('market');
      expect(
        _manufacturerContractIsValid(schemas['manufacturer']!, missingMarket),
        isFalse,
      );

      final zeroServing = _manufacturerEvidence();
      _object(zeroServing['serving'])['grams'] = '0';
      expect(
        _manufacturerContractIsValid(schemas['manufacturer']!, zeroServing),
        isFalse,
      );
    });

    test('inconsistent per-100-g conversion fails semantic contract', () {
      final document = _manufacturerEvidence();
      _object(
        _object(document['per_100g_conversion'])['converted_values'],
      )['protein'] = '11';
      expect(_isValid(schemas['manufacturer']!, document), isTrue);
      expect(
        _manufacturerContractIsValid(schemas['manufacturer']!, document),
        isFalse,
      );
    });

    test('supplements and whey are excluded', () {
      final supplement = _manufacturerEvidence()..['is_supplement'] = true;
      expect(_isValid(schemas['manufacturer']!, supplement), isFalse);

      final whey = _manufacturerEvidence()..['is_whey_product'] = true;
      expect(_isValid(schemas['manufacturer']!, whey), isFalse);
    });
  });

  test('current 40 manifest assignments remain c01-c40 at 23/10/7', () {
    final manifest = _object(
      jsonDecode(File(_manifestPath).readAsStringSync()),
    );
    final items = _list(manifest['items']).map(_object).toList();
    expect(items, hasLength(40));
    expect(items.map((item) => item['catalog_key']).toList(), [
      for (var number = 1; number <= 40; number++)
        'starter-v1-c${number.toString().padLeft(2, '0')}',
    ]);
    final counts = <String, int>{};
    for (final item in items) {
      final group = item['coverage_group']! as String;
      counts[group] = (counts[group] ?? 0) + 1;
    }
    expect(counts, {'fitness_basic': 23, 'vietnamese': 10, 'western': 7});
    expect(manifest['catalog_version'], '4d3c-reviewed-v1');
    expect(manifest['catalog_status'], 'curation');
  });

  test('research directory contains contracts only', () {
    final names = Directory(_researchRoot)
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .toSet();
    expect(names, {'README.md', ..._schemaFiles.values});
    expect(
      names.where((name) => name.endsWith('.json')),
      everyElement(endsWith('.schema.json')),
    );
  });
}

Map<String, Object?> _candidate(int number) {
  final initial = number <= 100;
  final group = switch (number) {
    >= 41 && <= 47 => 'fitness_basic',
    >= 48 && <= 70 => 'western',
    _ => 'vietnamese',
  };
  final batch = switch (number) {
    >= 41 && <= 50 => 'batch_01',
    >= 51 && <= 60 => 'batch_02',
    >= 61 && <= 70 => 'batch_03',
    >= 71 && <= 80 => 'batch_04',
    >= 81 && <= 90 => 'batch_05',
    >= 91 && <= 100 => 'batch_06',
    _ => 'replacement_pool',
  };
  return {
    'format': 'noura.coverage_candidate',
    'format_version': 1,
    'research_specification': 'coverage-expansion-v1',
    'candidate_id': 'c$number',
    'batch_id': batch,
    'allocation': {
      'kind': initial ? 'initial' : 'replacement',
      'state': 'proposed',
      'allocated_at': '2026-10-07T00:00:00Z',
      'replaces_candidate_id': initial ? null : 'c41',
    },
    'proposed_identity': {
      'vietnamese_name': 'TEST ONLY Vietnamese identity c$number',
      'english_name': 'TEST ONLY English identity c$number',
    },
    'coverage': {
      'group': group,
      'rationale': 'TEST ONLY objective allocation rationale.',
      'evidence': [
        {
          'kind': group == 'fitness_basic'
              ? 'fitness_logging_policy'
              : 'cultural_identity_reference',
          'reference': 'https://example.invalid/evidence/$number',
          'evidence_pointer': '/test/$number',
          'note': 'TEST ONLY evidence note.',
        },
      ],
    },
    'preparation_requirement': 'TEST ONLY preparation requirement.',
    'edible_basis_requirement': 'TEST ONLY edible basis requirement.',
    'dependencies': {'state': 'none_required', 'pins': <Object?>[]},
    'collision_review': {
      'catalog_version': '4d3c-reviewed-v1',
      'scope': 'full_catalog_and_expansion',
      'normalized_name': {
        'status': 'pending',
        'evidence_pointer': null,
        'note': null,
      },
      'semantic_duplicate': {
        'status': 'pending',
        'evidence_pointer': null,
        'note': null,
      },
    },
    'independent_review': {
      'status': 'pending',
      'reviewer_role': null,
      'reviewed_at': null,
      'rationale': null,
    },
    'approval_limits': {
      'source_selected': false,
      'nutrients_approved': false,
      'aliases_approved': false,
      'portions_approved': false,
      'manifest_ready': false,
    },
  };
}

Map<String, Object?> _sourceSelection(Map<String, Object?> source) => {
  'format': 'noura.expansion_source_selection',
  'format_version': 1,
  'research_specification': 'coverage-expansion-v1',
  'candidate_id': 'c41',
  'coverage_group': 'fitness_basic',
  'coverage_qualification': {
    'kind': 'fitness_logging_policy',
    'reference': 'https://example.invalid/policy',
    'evidence_pointer': '/policy/fitness',
    'rationale': 'TEST ONLY fitness logging rationale.',
  },
  'source': source,
};

Map<String, Object?> _record() => {
  'fdc_id': '999999999999',
  'exact_description': 'TEST ONLY USDA record description',
  'publication_date': '2026-01-01',
  'record_pointer': '/records/0',
};

Map<String, Object?> _publicDomainReview() => {
  'decision': 'public_domain_approved',
  'reviewer_role': 'test_reviewer',
  'reviewed_at': '2026-10-07T00:00:00Z',
  'note': 'TEST ONLY reuse review.',
};

Map<String, Object?> _foundationSource() => {
  'family': 'usda_foundation',
  'release': 'April 2026',
  'release_date': '2026-04',
  'archive_url':
      'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2026-04-30.zip',
  'archive_filename': 'FoodData_Central_foundation_food_json_2026-04-30.zip',
  'archive_bytes': 469303,
  'archive_sha256':
      '186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a',
  'json_root': 'FoundationFoods',
  'retrieved_on': '2026-10-07',
  'record': _record(),
  'license_review': _publicDomainReview(),
};

Map<String, Object?> _srLegacySource() => {
  'family': 'usda_sr_legacy',
  'release': 'April 2018',
  'release_date': '2018-04',
  'archive_url':
      'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip',
  'archive_filename': 'FoodData_Central_sr_legacy_food_json_2018-04.zip',
  'archive_bytes': 13456312,
  'archive_sha256':
      '0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef',
  'json_root': 'SRLegacyFoods',
  'retrieved_on': '2026-10-07',
  'record': _record(),
  'license_review': _publicDomainReview(),
};

Map<String, Object?> _surveySource() => {
  'family': 'usda_survey_fndds',
  'release': 'TEST ONLY release',
  'release_date': '2026-01',
  'archive_url': 'https://fdc.nal.usda.gov/test-only-survey.zip',
  'archive_filename': 'test-only-survey.zip',
  'archive_bytes': 1,
  'archive_sha256': _oneDigest,
  'json_root': 'TestOnlySurveyFoods',
  'retrieved_on': '2026-10-07',
  'record': _record(),
  'separate_policy_approval': {
    'decision': 'approved',
    'policy_version': 'TEST ONLY policy',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'rationale': 'TEST ONLY separate policy approval.',
  },
  'license_review': _publicDomainReview(),
};

Map<String, Object?> _brandedSource() => {
  'family': 'usda_branded',
  'release': 'TEST ONLY release',
  'release_date': '2026-01',
  'archive_url': 'https://fdc.nal.usda.gov/test-only-branded.zip',
  'archive_filename': 'test-only-branded.zip',
  'archive_bytes': 1,
  'archive_sha256': _oneDigest,
  'json_root': 'TestOnlyBrandedFoods',
  'retrieved_on': '2026-10-07',
  'record': _record(),
  'brand_owner': 'TEST ONLY owner',
  'brand_name': 'TEST ONLY brand',
  'product_description': 'TEST ONLY exact product',
  'product_code': 'TEST-ONLY-001',
  'brand_retained': true,
  'generic_proxy': false,
  'license_review': _publicDomainReview(),
};

Map<String, Object?> _recipeSource() => {
  'family': 'noura_recipe',
  'recipe_id': 'recipe:test-only',
  'recipe_version': '1',
  'evidence_uri': 'https://example.invalid/recipe/test-only',
  'evidence_sha256': _oneDigest,
  'license_review': {
    'decision': 'internal_recipe_approved',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'note': 'TEST ONLY recipe reuse review.',
  },
};

Map<String, Object?> _manufacturerSource() => {
  'family': 'manufacturer_label',
  'product_reference': 'manufacturer:TEST-ONLY-001',
  'formulation_version': 'TEST ONLY v1',
  'evidence_uri': 'https://example.invalid/label/test-only',
  'evidence_sha256': _oneDigest,
  'license_review': {
    'decision': 'manufacturer_facts_approved',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'note': 'TEST ONLY manufacturer facts review.',
  },
};

Map<String, Object?> _recipeEvidence() => {
  'format': 'noura.recipe_evidence',
  'format_version': 1,
  'research_specification': 'coverage-expansion-v1',
  'candidate_id': 'c71',
  'recipe_id': 'recipe:test-only',
  'recipe_version': '1',
  'evidence_status': 'finalized',
  'calculation_method': 'mass_weighted_no_retention',
  'nutrition_estimated': true,
  'cooking_retention_adjusted': false,
  'final_edible_yield_grams': '100',
  'ingredients': [
    {
      'catalog_key': 'test-only-ingredient',
      'item_version': '1',
      'nutrition_digest': _oneDigest,
      'grams': '100',
    },
  ],
  'dependency_review': {
    'status': 'accepted',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'rationale': 'TEST ONLY accepted dependency evidence.',
  },
  'calculation_evidence': {
    'formula':
        'sum(ingredient_nutrient_per_100g * ingredient_grams / 100) * 100 / final_edible_yield_grams',
    'input_manifest_version': 'test-only-v1',
    'calculated_per_100g': {
      'calories': '0',
      'carbohydrate': '0',
      'protein': '0',
      'fat': '0',
    },
    'calculation_sha256': _oneDigest,
    'calculated_at': '2026-10-07T00:00:00Z',
  },
  'version_history': [
    {
      'recipe_version': '1',
      'changed_at': '2026-10-07T00:00:00Z',
      'change_kind': 'initial',
      'rationale': 'TEST ONLY initial recipe evidence.',
      'reviewer_role': 'test_reviewer',
    },
  ],
  'independent_review': {
    'status': 'accepted',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'rationale': 'TEST ONLY independent review.',
  },
};

Map<String, Object?> _manufacturerEvidence() => {
  'format': 'noura.manufacturer_label_evidence',
  'format_version': 1,
  'research_specification': 'coverage-expansion-v1',
  'candidate_id': 'c48',
  'product_reference': 'manufacturer:TEST-ONLY-001',
  'product_identity': {
    'manufacturer': 'TEST ONLY manufacturer',
    'brand': 'TEST ONLY brand',
    'product_name': 'TEST ONLY exact product',
    'product_code': 'TEST-ONLY-001',
    'formulation_version': 'TEST ONLY v1',
    'exact_identity_retained': true,
  },
  'market': {'country_code': 'ZZ', 'subdivision': null, 'label_language': 'en'},
  'serving': {'label_text': 'TEST ONLY serving', 'grams': '50'},
  'label_nutrients_per_serving': {
    'calories': '0',
    'carbohydrate': '0',
    'protein': '5',
    'fat': '0',
  },
  'per_100g_conversion': {
    'formula': 'label_value_per_serving * 100 / serving_grams',
    'source_serving_grams': '50',
    'converted_values': {
      'calories': '0',
      'carbohydrate': '0',
      'protein': '10',
      'fat': '0',
    },
    'calculation_sha256': _oneDigest,
    'calculated_at': '2026-10-07T00:00:00Z',
  },
  'retrieved_on': '2026-10-07',
  'evidence_uri': 'https://example.invalid/label/test-only',
  'evidence_sha256': _oneDigest,
  'reuse_review': {
    'decision': 'manufacturer_facts_approved',
    'disposition_reference': 'https://example.invalid/reuse/test-only',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'rationale': 'TEST ONLY manufacturer facts reuse review.',
  },
  'version_history': [
    {
      'formulation_version': 'TEST ONLY v1',
      'observed_at': '2026-10-07T00:00:00Z',
      'change_kind': 'initial',
      'rationale': 'TEST ONLY initial formulation evidence.',
      'evidence_sha256': _oneDigest,
    },
  ],
  'independent_review': {
    'status': 'accepted',
    'reviewer_role': 'test_reviewer',
    'reviewed_at': '2026-10-07T00:00:00Z',
    'rationale': 'TEST ONLY independent label review.',
  },
  'is_supplement': false,
  'is_whey_product': false,
};

List<String> _allocationErrors(List<Map<String, Object?>> candidates) {
  final errors = <String>[];
  final seen = <String>{};
  for (final candidate in candidates) {
    final id = candidate['candidate_id']! as String;
    if (!seen.add(id)) errors.add('duplicate:$id');
  }
  final initial = candidates
      .where((candidate) {
        final number = int.parse(
          (candidate['candidate_id']! as String).substring(1),
        );
        return number <= 100;
      })
      .map((candidate) => candidate['candidate_id'])
      .toSet();
  final expectedInitial = {
    for (var number = 41; number <= 100; number++) 'c$number',
  };
  if (initial.length >= expectedInitial.length &&
      !initial.containsAll(expectedInitial)) {
    errors.add('initial_allocation_changed');
  }
  return errors;
}

bool _manufacturerContractIsValid(
  Map<String, Object?> schema,
  Map<String, Object?> document,
) {
  if (!_isValid(schema, document)) return false;
  final serving = _object(document['serving']);
  final conversion = _object(document['per_100g_conversion']);
  if (serving['grams'] != conversion['source_serving_grams']) return false;
  final grams = double.parse(serving['grams']! as String);
  final source = _object(document['label_nutrients_per_serving']);
  final converted = _object(conversion['converted_values']);
  for (final nutrient in ['calories', 'carbohydrate', 'protein', 'fat']) {
    final expected = double.parse(source[nutrient]! as String) * 100 / grams;
    final actual = double.parse(converted[nutrient]! as String);
    if ((expected - actual).abs() > 0.000001) return false;
  }
  return true;
}

bool _isValid(Map<String, Object?> schema, Object? document) {
  try {
    JsonSchema.fromJson(schema).validate(document);
    return true;
  } on JsonSchemaValidationException {
    return false;
  } on FormatException {
    return false;
  }
}

void _expectObjectSchemasClosed(Object? value, String path) {
  if (value is Map) {
    if (value['type'] == 'object') {
      expect(value['additionalProperties'], false, reason: path);
    }
    for (final entry in value.entries) {
      _expectObjectSchemasClosed(entry.value, '$path/${entry.key}');
    }
  } else if (value is List) {
    for (var index = 0; index < value.length; index++) {
      _expectObjectSchemasClosed(value[index], '$path/$index');
    }
  }
}

Map<String, Object?> _copy(Map<String, Object?> value) =>
    _object(jsonDecode(jsonEncode(value)));

Map<String, Object?> _object(Object? value) =>
    (value! as Map).cast<String, Object?>();

List<Object?> _list(Object? value) => (value! as List).cast<Object?>();
