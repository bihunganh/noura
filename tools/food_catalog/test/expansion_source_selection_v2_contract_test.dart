import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

const _root = '../../data/food_catalog/research/expansion_v1';
const _stamp = '2026-10-07T17:22:53Z';

Map<String, String> _schemas({bool v2 = true}) => {
  'candidate': File('$_root/candidate_spec.v1.schema.json').readAsStringSync(),
  'source': File(
    v2
        ? '$_root/source_selection.v2.schema.json'
        : '$_root/source_selection.v1.schema.json',
  ).readAsStringSync(),
  'recipe': File('$_root/recipe_evidence.v1.schema.json').readAsStringSync(),
  'manufacturer': File(
    '$_root/manufacturer_label_evidence.v1.schema.json',
  ).readAsStringSync(),
};

Map<String, Object?> _candidate(int n) => {
  'format': 'noura.coverage_candidate',
  'format_version': 1,
  'research_specification': 'coverage-expansion-v1',
  'candidate_id': 'c$n',
  'batch_id': 'batch_01',
  'allocation': {
    'kind': 'initial',
    'state': 'proposed',
    'allocated_at': _stamp,
    'replaces_candidate_id': null,
  },
  'proposed_identity': {
    'vietnamese_name': 'TEST ONLY Vietnamese c$n',
    'english_name': 'TEST ONLY English c$n',
  },
  'coverage': {
    'group': 'fitness_basic',
    'rationale': 'TEST ONLY gram-loggable identity.',
    'evidence': [
      {
        'kind': 'fitness_logging_policy',
        'supports_group': 'fitness_basic',
        'reference': 'https://example.invalid/test-only',
        'evidence_pointer': '/test-only',
        'note': 'TEST ONLY evidence.',
      },
    ],
  },
  'preparation_requirement': 'TEST ONLY preparation',
  'edible_basis_requirement': 'TEST ONLY edible material',
  'dependencies': {'state': 'none_required', 'pins': <Object?>[]},
  'collision_review': {
    'catalog_version': '4d3c-reviewed-v1',
    'scope': 'full_catalog_and_expansion',
    'normalized_name': {
      'status': 'clear',
      'evidence_pointer': '/test-only/normalized',
      'note': 'TEST ONLY full catalog.',
      'reviewer_role': 'test_owner',
      'reviewed_at': _stamp,
    },
    'semantic_duplicate': {
      'status': 'clear',
      'evidence_pointer': '/test-only/semantic',
      'note': 'TEST ONLY full catalog.',
      'reviewer_role': 'test_owner',
      'reviewed_at': _stamp,
    },
  },
  'independent_review': {
    'status': 'accepted',
    'reviewer_role': 'test_owner',
    'reviewed_at': _stamp,
    'rationale':
        'TEST ONLY accepted. Prospective key starter-v1-c$n; no source approval.',
  },
  'approval_limits': {
    'source_selected': false,
    'nutrients_approved': false,
    'aliases_approved': false,
    'portions_approved': false,
    'manifest_ready': false,
  },
};

Map<String, Object?> _source(int n) {
  final fdcId = (999999999900 + n).toString();
  return {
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
    'record': {
      'fdc_id': fdcId,
      'exact_description': 'TEST ONLY record c$n',
      'publication_date': '2026-01-01',
      'record_pointer': '/FoundationFoods/$n',
    },
    'license_review': {
      'decision': 'public_domain_approved',
      'reviewer_role': 'test_license',
      'reviewed_at': _stamp,
      'note': 'TEST ONLY separate license review.',
    },
  };
}

Map<String, Object?> _row(String role, String id, int i, int n) => {
  'role': role,
  'nutrient_id': id,
  'food_nutrient_row_id': (10000 + i).toString(),
  'unit': role == 'energy' ? 'kcal' : 'g',
  'presence_state': 'present',
  'eligible_energy': role == 'energy' ? 'eligible' : 'not_applicable',
  'record_locator': '/FoundationFoods/$n/foodNutrients/$i',
};

Map<String, Object?> _entry(int n, String candidateRaw) {
  final source = _source(n);
  final id = (source['record'] as Map)['fdc_id'];
  final digest = sha256.convert(utf8.encode(candidateRaw));
  final documentId = 'sha256:$digest';
  final rejectedId = (999999999800 + n).toString();
  return {
    'candidate_binding': {
      'candidate_id': 'c$n',
      'candidate_number': n,
      'proposed_key': 'starter-v1-c$n',
      'coverage_group': 'fitness_basic',
      'candidate_identity': _candidate(n)['proposed_identity'],
      'candidate_document_id': documentId,
      'candidate_format_version': 1,
      'candidate_review': {
        'status': 'accepted',
        'reviewer_role': 'test_owner',
        'reviewed_at': _stamp,
      },
    },
    'selected': {
      'source': source,
      'dataset_type': 'Foundation',
      'food_class': 'FinalFood',
      'selection_rationale': 'TEST ONLY exact source identity.',
    },
    'rejected_alternatives': [
      {
        'source_family': 'usda_foundation',
        'identifier': 'fdc:$rejectedId',
        'fdc_id': rejectedId,
        'dataset_type': 'Foundation',
        'release': 'TEST ONLY alternate release',
        'exact_description': 'TEST ONLY wrong preparation',
        'record_locator': '/FoundationFoods/999',
        'reason_code': 'wrong_preparation',
        'disposition': 'TEST ONLY reject incompatible preparation.',
        'mismatch_fields': ['preparation'],
        'other_explanation': null,
      },
    ],
    'rejection_search': {
      'searched_families': ['usda_foundation'],
      'empty_explanation': null,
    },
    'nutrient_presence': {
      'rows': [
        _row('protein', '1003', 0, n),
        _row('fat', '1004', 1, n),
        _row('carbohydrate', '1005', 2, n),
        _row('energy', '1008', 3, n),
      ],
      'energy_row_set': '1008_only',
      'values_approved': false,
    },
    'preparation': {
      'candidate_required': 'TEST ONLY preparation',
      'selected_record': 'TEST ONLY preparation',
      'disposition': 'exact_match',
      'evidence': 'TEST ONLY record preparation.',
      'record_locator': '/FoundationFoods/$n/description',
    },
    'edible_basis': {
      'candidate_required': 'TEST ONLY edible material',
      'selected_record': 'TEST ONLY edible material',
      'included_materials': ['TEST ONLY edible material'],
      'excluded_materials': <String>[],
      'unspecified_states': <String>[],
      'disposition': 'exact_match',
      'evidence': 'TEST ONLY record material.',
      'record_locator': '/FoundationFoods/$n/description',
      'household_portion_used': false,
    },
    'qualifiers': [
      {
        'kind': 'preparation',
        'candidate_required': true,
        'candidate_statement': 'TEST ONLY preparation',
        'state': 'explicitly_supported',
        'source_evidence': 'TEST ONLY description.',
        'record_locator': '/FoundationFoods/$n/description',
        'note': 'TEST ONLY qualifier review.',
      },
    ],
    'risk_review': {
      'risks': [
        {
          'code': 'test.only.future.check',
          'severity': 'non_blocking',
          'affected_field': 'TEST ONLY nutrient curation',
          'description': 'TEST ONLY later review.',
          'blocking_stage': 'nutrient_curation',
          'required_later_disposition': 'TEST ONLY review before curation.',
          'status': 'unresolved',
        },
      ],
      'empty_reviewed': false,
      'empty_rationale': null,
    },
    'source_review': {
      'status': 'accepted',
      'reviewer_role': 'test_source',
      'reviewed_at': _stamp,
      'rationale': 'TEST ONLY source research approval.',
      'evidence': 'TEST ONLY archive and record binding.',
      'evidence_scope': 'TEST ONLY not nutrient approval.',
      'reviewed_archive': {
        'archive_url': source['archive_url'],
        'archive_sha256': source['archive_sha256'],
        'record_fdc_id': id,
      },
      'reviewed_candidate': {
        'candidate_id': 'c$n',
        'proposed_key': 'starter-v1-c$n',
        'candidate_document_id': documentId,
      },
    },
  };
}

Map<String, Object?> _document(List<Map<String, Object?>> entries) => {
  'format': 'noura.expansion_source_selection_batch',
  'format_version': 2,
  'contract_version': 'source-selection-v2',
  'research_specification': 'coverage-expansion-v1',
  'document_id': 'source-selection:test-only-batch-01',
  'batch_id': 'batch_01',
  'created_at': _stamp,
  'retrieved_on': '2026-10-07',
  'entries': entries,
  'document_review': {
    'status': 'accepted',
    'expected_candidate_ids': [
      for (final e in entries) (e['candidate_binding'] as Map)['candidate_id'],
    ],
    'complete': true,
    'cross_entry_unique': true,
    'reviewer_role': 'test_batch',
    'reviewed_at': _stamp,
    'rationale': 'TEST ONLY complete synthetic batch.',
    'evidence': 'TEST ONLY entries and uniqueness checked.',
  },
  'approval_limits': {
    'nutrients_approved': false,
    'manifest_ready': false,
    'publication_approved': false,
    'import_approved': false,
  },
};

Map<String, Object?> _copy(Map<String, Object?> value) =>
    (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();
Map<String, Object?> _field(Map<String, Object?> value, String key) =>
    (value[key] as Map).cast<String, Object?>();
List<Object?> _items(Map<String, Object?> value, String key) =>
    (value[key] as List).cast<Object?>();

ExpansionResearchReport _check(
  List<String> candidates,
  Map<String, Object?> document, {
  bool v2 = true,
}) => const ExpansionResearchContractValidator().validate(
  candidateDocuments: candidates,
  sourceSelectionDocuments: [jsonEncode(document)],
  schemaDocuments: _schemas(v2: v2),
);
Set<String> _codes(ExpansionResearchReport report) =>
    report.diagnostics.map((d) => d.code).toSet();

void main() {
  final raw = jsonEncode(_candidate(41));
  final valid = _document([_entry(41, raw)]);
  test('real schema and validator accept TEST ONLY v2 evidence', () {
    JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(valid);
    expect(_check([raw], valid).diagnostics, isEmpty);
  });
  test('v1 and v2 are explicitly distinguished', () {
    final wrong = _copy(valid)..['format_version'] = 1;
    expect(_codes(_check([raw], wrong)), contains('schema.invalid'));
    expect(_codes(_check([raw], valid, v2: false)), contains('schema.invalid'));
    final v1 = <String, Object?>{
      'format': 'noura.expansion_source_selection',
      'format_version': 1,
      'research_specification': 'coverage-expansion-v1',
      'candidate_id': 'c41',
      'candidate_identity': _candidate(41)['proposed_identity'],
      'coverage_group': 'fitness_basic',
      'coverage_qualification': {
        'kind': 'fitness_logging_policy',
        'reference': 'https://example.invalid/test-only',
        'evidence_pointer': '/test-only',
        'rationale': 'TEST ONLY classification.',
      },
      'source': _source(41),
    };
    expect(_codes(_check([raw], v1)), contains('schema.invalid'));
  });

  test('dual 2047/2048 presence and reviewed empty risks are valid', () {
    final document = _copy(valid);
    final entry = _first(document);
    final presence = _field(entry, 'nutrient_presence');
    final rows = _items(presence, 'rows');
    rows.removeLast();
    rows.add(_row('energy', '2047', 3, 41));
    rows.add(_row('energy', '2048', 4, 41));
    presence['energy_row_set'] = '2047_and_2048';
    _field(entry, 'risk_review')
      ..['risks'] = <Object?>[]
      ..['empty_reviewed'] = true
      ..['empty_rationale'] = 'TEST ONLY no remaining risk found.';
    expect(_check([raw], document).diagnostics, isEmpty);
  });

  void rejectedSchemaValid(
    String name,
    void Function(Map<String, Object?>) mutate,
    String code,
  ) {
    test(name, () {
      final document = _copy(valid);
      mutate(document);
      JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(document);
      final report = _check([raw], document);
      expect(_codes(report), contains(code), reason: name);
      _expectPathsResolve(report, [jsonDecode(raw)], [document]);
    });
  }

  rejectedSchemaValid(
    'exact preparation conflicts with selected record',
    (d) {
      _field(_first(d), 'preparation')['selected_record'] =
          'TEST ONLY conflicting preparation';
    },
    'preparation.exact_match_inconsistent',
  );
  rejectedSchemaValid(
    'exact edible basis conflicts with selected record',
    (d) {
      _field(_first(d), 'edible_basis')['selected_record'] =
          'TEST ONLY conflicting edible material';
    },
    'edible_basis.exact_match_inconsistent',
  );
  rejectedSchemaValid(
    'exact preparation does not trim whitespace',
    (d) {
      _field(_first(d), 'preparation')['selected_record'] =
          'TEST  ONLY preparation';
    },
    'preparation.exact_match_inconsistent',
  );
  rejectedSchemaValid(
    'exact edible basis preserves punctuation',
    (d) {
      _field(_first(d), 'edible_basis')['selected_record'] =
          'TEST ONLY edible material.';
    },
    'edible_basis.exact_match_inconsistent',
  );
  rejectedSchemaValid(
    'unspecified preparation cannot hide contradiction',
    (d) {
      _field(_first(d), 'preparation')
        ..['selected_record'] = 'TEST ONLY contradictory preparation'
        ..['disposition'] = 'acceptable_unspecified'
        ..['evidence'] = 'TEST ONLY selected record unspecified.';
    },
    'preparation.unspecified_inconsistent',
  );
  rejectedSchemaValid(
    'unspecified edible basis needs governed state',
    (d) {
      _field(_first(d), 'edible_basis')
        ..['selected_record'] = 'unspecified'
        ..['disposition'] = 'acceptable_unspecified'
        ..['evidence'] = 'TEST ONLY selected record unspecified.';
    },
    'edible_basis.unspecified_inconsistent',
  );
  rejectedSchemaValid(
    'edible included and excluded material conflict',
    (d) {
      _items(
        _field(_first(d), 'edible_basis'),
        'excluded_materials',
      ).add('TEST ONLY edible material');
    },
    'edible_basis.material_conflict',
  );

  rejectedSchemaValid(
    'unspecified edible basis cannot hide contradiction',
    (d) {
      _field(_first(d), 'edible_basis')
        ..['selected_record'] = 'TEST ONLY contradictory edible material'
        ..['disposition'] = 'acceptable_unspecified'
        ..['evidence'] = 'TEST ONLY selected record unspecified.'
        ..['unspecified_states'] = ['TEST ONLY edible material unspecified'];
    },
    'edible_basis.unspecified_inconsistent',
  );
  rejectedSchemaValid(
    'unspecified selected edible basis cannot assert included material',
    (d) {
      _field(_first(d), 'edible_basis')
        ..['selected_record'] = 'unspecified'
        ..['disposition'] = 'acceptable_unspecified'
        ..['evidence'] = 'TEST ONLY selected record unspecified.'
        ..['unspecified_states'] = ['TEST ONLY edible material unspecified'];
    },
    'edible_basis.unspecified_inconsistent',
  );
  rejectedSchemaValid(
    'exact edible basis cannot retain unspecified states',
    (d) {
      _field(_first(d), 'edible_basis')['unspecified_states'] = [
        'TEST ONLY material unspecified',
      ];
    },
    'edible_basis.exact_match_inconsistent',
  );

  test('explicit acceptable unspecified preparation and edible basis pass', () {
    final document = _copy(valid);
    _field(_first(document), 'preparation')
      ..['selected_record'] = 'unspecified'
      ..['disposition'] = 'acceptable_unspecified'
      ..['evidence'] = 'TEST ONLY selected record unspecified.';
    _field(_first(document), 'edible_basis')
      ..['selected_record'] = 'unspecified'
      ..['disposition'] = 'acceptable_unspecified'
      ..['evidence'] = 'TEST ONLY selected record unspecified.'
      ..['included_materials'] = <String>[]
      ..['unspecified_states'] = ['TEST ONLY edible material unspecified'];
    JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(document);
    expect(_check([raw], document).diagnostics, isEmpty);
  });

  test(
    'blocking preparation with pending entry cannot have accepted batch',
    () {
      final document = _copy(valid);
      _field(_first(document), 'preparation')['disposition'] =
          'mismatch_blocking';
      _field(_first(document), 'source_review')['status'] = 'pending';
      expect(
        _codes(_check([raw], document)),
        contains('review.batch_incomplete'),
      );
    },
  );

  test(
    'blocking edible basis with pending entry cannot have accepted batch',
    () {
      final document = _copy(valid);
      _field(_first(document), 'edible_basis')['disposition'] =
          'mismatch_blocking';
      _field(_first(document), 'source_review')['status'] = 'pending';
      expect(
        _codes(_check([raw], document)),
        contains('review.batch_incomplete'),
      );
    },
  );

  void duplicateRowId(String name, int first, int later) {
    rejectedSchemaValid(name, (d) {
      final rows = _items(_field(_first(d), 'nutrient_presence'), 'rows');
      (rows[later] as Map)['food_nutrient_row_id'] =
          (rows[first] as Map)['food_nutrient_row_id'];
    }, 'nutrient_presence.row_id_duplicate');
  }

  duplicateRowId('protein and fat cannot share row ID', 0, 1);
  duplicateRowId('protein and carbohydrate cannot share row ID', 0, 2);
  duplicateRowId('protein and energy cannot share row ID', 0, 3);

  test('dual energy rows cannot share row ID', () {
    final document = _copy(valid);
    final presence = _field(_first(document), 'nutrient_presence');
    final rows = _items(presence, 'rows');
    rows.removeLast();
    rows.add(_row('energy', '2047', 3, 41));
    rows.add(_row('energy', '2048', 4, 41));
    (rows[4] as Map)['food_nutrient_row_id'] =
        (rows[3] as Map)['food_nutrient_row_id'];
    presence['energy_row_set'] = '2047_and_2048';
    JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(document);
    final first = _check([raw], document);
    final second = _check([raw], document);
    expect(
      first.diagnostics.map((d) => (d.code, d.path)).toList(),
      second.diagnostics.map((d) => (d.code, d.path)).toList(),
    );
    expect(
      first.diagnostics
          .where((d) => d.code == 'nutrient_presence.row_id_duplicate')
          .single
          .path,
      '/sources/0/entries/0/nutrient_presence/rows/4/food_nutrient_row_id',
    );
  });

  test('repeated null row IDs and IDs in different records are allowed', () {
    final document = _copy(valid);
    final rows = _items(_field(_first(document), 'nutrient_presence'), 'rows');
    (rows[0] as Map)['food_nutrient_row_id'] = null;
    (rows[1] as Map)['food_nutrient_row_id'] = null;
    expect(_check([raw], document).diagnostics, isEmpty);
    final secondRaw = jsonEncode(_candidate(42));
    final twoRecords = _document([_entry(41, raw), _entry(42, secondRaw)]);
    expect(_check([raw, secondRaw], twoRecords).diagnostics, isEmpty);
  });

  final quantityWording = <String>[
    'TEST ONLY protein 12 mg',
    'TEST ONLY protein 12mg',
    'TEST ONLY protein 12 milligrams',
    'TEST ONLY protein twelve milligrams',
    'TEST ONLY fat: 4.5 g',
    'TEST ONLY carbohydrate 1e2 mg',
    'TEST ONLY energy 100 kcal',
    'TEST ONLY value 12 µg',
    'TEST ONLY value 12 μg',
    'TEST ONLY value 12 ug',
    'TEST ONLY value 12 mcg',
    'TEST ONLY quantity 2 kJ',
    'TEST ONLY 12% protein',
    'TEST ONLY 12 percent protein',
    'TEST ONLY 12\u00a0mg',
    'TEST ONLY 12\tmg',
    'TEST ONLY 12\nmg',
    'TEST ONLY 12-mg',
    'TEST ONLY -0 micrograms',
    'TEST ONLY 1/2 gram',
    'TEST ONLY 12,5 mg',
    'TEST ONLY one gram',
    'TEST ONLY 12 kilojoules',
    'TEST ONLY 12 ounces',
    'TEST ONLY 12 pounds',
    'TEST ONLY 12 G',
    'TEST ONLY 12 grams',
    'TEST ONLY 12 kilograms',
    'TEST ONLY 12 calories',
    'TEST ONLY 12 cal',
    'TEST ONLY 12 joules',
    'TEST ONLY 12 oz',
    'TEST ONLY 12 lbs',
    'TEST ONLY protein 12',
    'TEST ONLY 12 protein',
    'TEST ONLY carbohydrate equals 20',
  ];
  for (final wording in quantityWording) {
    rejectedSchemaValid('narrative quantity: $wording', (d) {
      _field(_first(d), 'selected')['selection_rationale'] = wording;
    }, 'nutrient_presence.quantity_in_narrative');
  }

  final narrativeFamilies = <(String, void Function(Map<String, Object?>))>[
    (
      'rejection disposition',
      (d) {
        (_items(_first(d), 'rejected_alternatives').first
                as Map)['disposition'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'rejection other explanation',
      (d) {
        (_items(_first(d), 'rejected_alternatives').first
                as Map)['other_explanation'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'search-scope explanation',
      (d) {
        _field(_first(d), 'rejection_search')['empty_explanation'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'preparation evidence',
      (d) {
        _field(_first(d), 'preparation')['evidence'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'edible-basis evidence',
      (d) {
        _field(_first(d), 'edible_basis')['evidence'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'edible material claim',
      (d) {
        _items(
          _field(_first(d), 'edible_basis'),
          'included_materials',
        ).add('TEST ONLY protein 12 mg');
      },
    ),
    (
      'qualifier evidence',
      (d) {
        (_items(_first(d), 'qualifiers').first as Map)['source_evidence'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'qualifier note',
      (d) {
        (_items(_first(d), 'qualifiers').first as Map)['note'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'risk description',
      (d) {
        (_items(_field(_first(d), 'risk_review'), 'risks').first
                as Map)['description'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'risk later disposition',
      (d) {
        (_items(_field(_first(d), 'risk_review'), 'risks').first
                as Map)['required_later_disposition'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'empty-risk rationale',
      (d) {
        _field(_first(d), 'risk_review')['empty_rationale'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'license-review note',
      (d) {
        _field(
          _field(_field(_first(d), 'selected'), 'source'),
          'license_review',
        )['note'] = 'TEST ONLY protein 12 mg';
      },
    ),
    (
      'source-review rationale',
      (d) {
        _field(_first(d), 'source_review')['rationale'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'source-review evidence',
      (d) {
        _field(_first(d), 'source_review')['evidence'] =
            'TEST ONLY protein 12 mg';
      },
    ),
    (
      'batch-review rationale',
      (d) {
        _field(d, 'document_review')['rationale'] = 'TEST ONLY protein 12 mg';
      },
    ),
    (
      'batch-review evidence',
      (d) {
        _field(d, 'document_review')['evidence'] = 'TEST ONLY protein 12 mg';
      },
    ),
  ];
  for (final (name, mutate) in narrativeFamilies) {
    rejectedSchemaValid(
      'quantity in $name',
      mutate,
      'nutrient_presence.quantity_in_narrative',
    );
  }

  test('metadata and qualitative nutrient wording are not quantities', () {
    final document = _copy(valid);
    _field(_first(document), 'selected')['selection_rationale'] =
        'TEST ONLY candidate c41; protein identifier present; FDC ID '
        '999999999941; reviewed 2026-10-07; archive bytes 469303 and '
        'SHA 186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a.';
    JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(document);
    expect(_check([raw], document).diagnostics, isEmpty);
  });

  final reasonFields = <String, String>{
    'wrong_preparation': 'preparation',
    'wrong_edible_material': 'edible_material',
    'wrong_species_variety': 'species',
    'wrong_skin_trim_state': 'skin',
    'wrong_salt_state': 'salt_state',
    'wrong_fortification_state': 'fortification',
    'wrong_processing_state': 'processing',
    'wrong_formulation': 'formulation',
    'wrong_brand_product_scope': 'brand_product_scope',
    'insufficient_nutrient_identifiers': 'nutrient_identifiers',
    'superseded_by_higher_priority_exact_record': 'source_priority',
    'duplicate_conflicting_candidate_binding': 'candidate_binding',
    'other': 'other',
  };
  final sourceSchema = (jsonDecode(_schemas()['source']!) as Map)
      .cast<String, Object?>();
  final definitions = (sourceSchema[r'$defs'] as Map).cast<String, Object?>();
  final rejectedDefinition = (definitions['v2Rejected'] as Map)
      .cast<String, Object?>();
  final rejectedProperties = (rejectedDefinition['properties'] as Map)
      .cast<String, Object?>();
  final reasonProperty = (rejectedProperties['reason_code'] as Map)
      .cast<String, Object?>();
  final declaredReasons = (reasonProperty['enum'] as List).cast<String>();
  test('rejection table covers the actual immutable enum', () {
    expect(reasonFields.keys.toSet(), declaredReasons.toSet());
    expect(reasonFields.length, declaredReasons.length);
  });
  for (final reason in declaredReasons) {
    test(
      'rejection reason $reason validates and remains rejected evidence',
      () {
        final document = _copy(valid);
        final alternative =
            (_items(_first(document), 'rejected_alternatives').first as Map)
                .cast<String, Object?>();
        alternative['reason_code'] = reason;
        alternative['disposition'] = 'TEST ONLY rejected for $reason.';
        alternative['mismatch_fields'] = [reasonFields[reason]];
        alternative['other_explanation'] = reason == 'other'
            ? 'TEST ONLY governed other mismatch.'
            : null;
        JsonSchema.fromJson(sourceSchema).validate(document);
        expect(_check([raw], document).diagnostics, isEmpty);

        alternative.remove('disposition');
        expect(
          () => JsonSchema.fromJson(sourceSchema).validate(document),
          throwsA(isA<JsonSchemaValidationException>()),
        );
      },
    );
  }
  test('unknown rejection reason fails the real schema and validator', () {
    final document = _copy(valid);
    (_items(_first(document), 'rejected_alternatives').first
            as Map)['reason_code'] =
        'TEST_ONLY_unknown_reason';
    expect(
      () => JsonSchema.fromJson(sourceSchema).validate(document),
      throwsA(isA<JsonSchemaValidationException>()),
    );
    expect(_codes(_check([raw], document)), contains('schema.invalid'));
  });
  test('other rejection needs its structured explanation', () {
    final document = _copy(valid);
    (_items(_first(document), 'rejected_alternatives').first
            as Map)['reason_code'] =
        'other';
    expect(
      () => JsonSchema.fromJson(sourceSchema).validate(document),
      throwsA(isA<JsonSchemaValidationException>()),
    );
    expect(_codes(_check([raw], document)), contains('schema.invalid'));
  });
  test('rejected record never fills missing selected nutrient evidence', () {
    final document = _copy(valid);
    (_items(_first(document), 'rejected_alternatives').first
            as Map)['reason_code'] =
        'insufficient_nutrient_identifiers';
    _items(
      _field(_first(document), 'nutrient_presence'),
      'rows',
    ).removeWhere((row) => (row as Map)['role'] == 'protein');
    JsonSchema.fromJson(sourceSchema).validate(document);
    expect(
      _codes(_check([raw], document)),
      contains('nutrient.required_missing'),
    );
  });

  rejectedSchemaValid('document batch differs from candidate batch', (d) {
    d['batch_id'] = 'batch_02';
  }, 'binding.batch_mismatch');
  rejectedSchemaValid('accepted batch has wrong expected candidate set', (d) {
    _field(d, 'document_review')['expected_candidate_ids'] = ['c42'];
  }, 'review.batch_incomplete');

  test('candidate allocated to another batch cannot bind batch 01', () {
    final candidate = _candidate(51)..['batch_id'] = 'batch_02';
    _field(candidate, 'coverage')['group'] = 'western';
    (_items(_field(candidate, 'coverage'), 'evidence').first as Map)['kind'] =
        'cultural_identity_reference';
    (_items(_field(candidate, 'coverage'), 'evidence').first
            as Map)['supports_group'] =
        'western';
    final candidateRaw = jsonEncode(candidate);
    final document = _document([_entry(51, candidateRaw)]);
    _field(_first(document), 'candidate_binding')['coverage_group'] = 'western';
    JsonSchema.fromJson(
      jsonDecode(_schemas()['candidate']!),
    ).validate(candidate);
    JsonSchema.fromJson(sourceSchema).validate(document);
    final report = _check([candidateRaw], document);
    expect(_codes(report), contains('binding.batch_mismatch'));
    _expectPathsResolve(report, [candidate], [document]);
  });

  test('pending candidate review cannot be bound as accepted', () {
    final candidate = _copy(_candidate(41));
    _field(candidate, 'independent_review')
      ..['status'] = 'pending'
      ..['reviewer_role'] = null
      ..['reviewed_at'] = null
      ..['rationale'] = null;
    final candidateRaw = jsonEncode(candidate);
    final document = _document([_entry(41, candidateRaw)]);
    JsonSchema.fromJson(
      jsonDecode(_schemas()['candidate']!),
    ).validate(candidate);
    JsonSchema.fromJson(sourceSchema).validate(document);
    final report = _check([candidateRaw], document);
    expect(_codes(report), contains('review.candidate_not_accepted'));
    _expectPathsResolve(report, [candidate], [document]);
  });

  test('same candidate cannot bind twice behind distinct source records', () {
    final first = _entry(41, raw);
    final second = _copy(first);
    _field(_field(_field(second, 'selected'), 'source'), 'record')['fdc_id'] =
        '999999999942';
    _field(
      _field(second, 'source_review'),
      'reviewed_archive',
    )['record_fdc_id'] = '999999999942';
    final document = _document([first, second]);
    _field(document, 'document_review')['expected_candidate_ids'] = ['c41'];
    JsonSchema.fromJson(sourceSchema).validate(document);
    final report = _check([raw], document);
    expect(_codes(report), contains('binding.duplicate_candidate_id'));
    expect(_codes(report), contains('binding.duplicate_candidate_number'));
    expect(_codes(report), contains('binding.duplicate_proposed_key'));
    expect(_codes(report), isNot(contains('source.selected_duplicate')));
    _expectPathsResolve(report, [jsonDecode(raw)], [document]);
  });

  test('different IDs cannot bind the same candidate number', () {
    final secondRaw = jsonEncode(_candidate(42));
    final document = _document([_entry(41, raw), _entry(42, secondRaw)]);
    final second = (_items(document, 'entries')[1] as Map)
        .cast<String, Object?>();
    _field(second, 'candidate_binding')['candidate_number'] = 41;
    JsonSchema.fromJson(sourceSchema).validate(document);
    final report = _check([raw, secondRaw], document);
    expect(_codes(report), contains('binding.duplicate_candidate_number'));
    _expectPathsResolve(
      report,
      [jsonDecode(raw), jsonDecode(secondRaw)],
      [document],
    );
  });

  test('different IDs cannot reuse the same proposed key', () {
    final secondRaw = jsonEncode(_candidate(42));
    final document = _document([_entry(41, raw), _entry(42, secondRaw)]);
    final second = (_items(document, 'entries')[1] as Map)
        .cast<String, Object?>();
    _field(second, 'candidate_binding')['proposed_key'] = 'starter-v1-c41';
    _field(
      _field(second, 'source_review'),
      'reviewed_candidate',
    )['proposed_key'] = 'starter-v1-c41';
    JsonSchema.fromJson(sourceSchema).validate(document);
    final report = _check([raw, secondRaw], document);
    expect(_codes(report), contains('binding.duplicate_proposed_key'));
    _expectPathsResolve(
      report,
      [jsonDecode(raw), jsonDecode(secondRaw)],
      [document],
    );
  });

  void rejected(
    String name,
    void Function(Map<String, Object?>, Map<String, Object?>) mutate,
    String code,
  ) {
    test(name, () {
      final document = _copy(valid);
      mutate(document, _first(document));
      final report = _check([raw], document);
      expect(_codes(report), contains(code), reason: name);
      _expectPathsResolve(report, [jsonDecode(raw)], [document]);
    });
  }

  rejected('proposed key mismatch', (d, e) {
    _field(e, 'candidate_binding')['proposed_key'] = 'starter-v1-c42';
  }, 'binding.proposed_key_mismatch');
  rejected('candidate number mismatch', (d, e) {
    _field(e, 'candidate_binding')['candidate_number'] = 42;
  }, 'binding.candidate_number_mismatch');
  rejected('candidate ID mismatch', (d, e) {
    _field(e, 'candidate_binding')['candidate_id'] = 'c42';
  }, 'binding.candidate_missing');
  rejected('candidate group mismatch', (d, e) {
    _field(e, 'candidate_binding')['coverage_group'] = 'western';
  }, 'binding.group_mismatch');
  rejected('candidate name mismatch', (d, e) {
    _field(
      _field(e, 'candidate_binding'),
      'candidate_identity',
    )['english_name'] = 'TEST ONLY wrong name';
  }, 'binding.identity_mismatch');
  rejected('candidate review mismatch', (d, e) {
    _field(
      _field(e, 'candidate_binding'),
      'candidate_review',
    )['reviewer_role'] = 'test_other';
  }, 'binding.candidate_review_mismatch');
  rejected('candidate document hash mismatch', (d, e) {
    _field(e, 'candidate_binding')['candidate_document_id'] =
        'sha256:0000000000000000000000000000000000000000000000000000000000000000';
  }, 'binding.candidate_document_mismatch');
  rejected('selected ID in own rejected list', (d, e) {
    final selectedId = _field(
      _field(_field(e, 'selected'), 'source'),
      'record',
    )['fdc_id'];
    final rejected = (_items(e, 'rejected_alternatives').first as Map)
        .cast<String, Object?>();
    rejected['fdc_id'] = selectedId;
    rejected['identifier'] = 'fdc:$selectedId';
  }, 'source.selected_rejected_conflict');
  rejected('duplicate rejected ID', (d, e) {
    final rejected = _items(e, 'rejected_alternatives');
    rejected.add(jsonDecode(jsonEncode(rejected.first)));
  }, 'source.rejected_duplicate');
  rejected('other rejection missing explanation', (d, e) {
    (_items(e, 'rejected_alternatives').first as Map)['reason_code'] = 'other';
  }, 'schema.invalid');
  rejected('rejection missing disposition', (d, e) {
    (_items(e, 'rejected_alternatives').first as Map).remove('disposition');
  }, 'schema.invalid');
  rejected(
    'empty rejection list requires search explanation',
    (d, e) {
      _items(e, 'rejected_alternatives').clear();
    },
    'source.empty_search_unexplained',
  );
  rejected('empty risks require explicit review', (d, e) {
    _items(_field(e, 'risk_review'), 'risks').clear();
  }, 'review.empty_risks_unreviewed');
  for (final role in ['protein', 'fat', 'carbohydrate']) {
    rejected('missing $role identifier', (d, e) {
      _items(
        _field(e, 'nutrient_presence'),
        'rows',
      ).removeWhere((r) => (r as Map)['role'] == role);
    }, 'nutrient.required_missing');
  }
  rejected('missing eligible energy', (d, e) {
    _items(
      _field(e, 'nutrient_presence'),
      'rows',
    ).removeWhere((r) => (r as Map)['role'] == 'energy');
  }, 'nutrient.energy_missing');
  rejected('wrong nutrient identifier', (d, e) {
    (_items(_field(e, 'nutrient_presence'), 'rows').first
            as Map)['nutrient_id'] =
        '9999';
  }, 'nutrient.role_id_mismatch');
  rejected('duplicate required role', (d, e) {
    final rows = _items(_field(e, 'nutrient_presence'), 'rows');
    rows.add(jsonDecode(jsonEncode(rows.first)));
  }, 'nutrient.duplicate_role');
  rejected('stored nutrient amount', (d, e) {
    (_items(_field(e, 'nutrient_presence'), 'rows').first as Map)['amount'] =
        'TEST ONLY forbidden amount';
  }, 'nutrient.quantity_forbidden');
  rejected('stored amount lexeme', (d, e) {
    (_items(_field(e, 'nutrient_presence'), 'rows').first
            as Map)['amount_lexeme'] =
        'TEST ONLY forbidden lexeme';
  }, 'nutrient.quantity_forbidden');
  rejected('incomplete dual energy', (d, e) {
    _field(e, 'nutrient_presence')['energy_row_set'] = '2047_and_2048';
  }, 'nutrient.energy_set_mismatch');
  rejected('accepted preparation mismatch', (d, e) {
    _field(e, 'preparation')['disposition'] = 'mismatch_blocking';
  }, 'review.preparation_blocking');
  rejected('accepted edible-basis mismatch', (d, e) {
    _field(e, 'edible_basis')['disposition'] = 'mismatch_blocking';
  }, 'review.edible_basis_blocking');
  rejected('accepted contradicted qualifier', (d, e) {
    (_items(e, 'qualifiers').first as Map)['state'] = 'explicitly_contradicted';
  }, 'review.qualifier_contradicted');
  rejected('accepted unresolved blocking risk', (d, e) {
    (_items(_field(e, 'risk_review'), 'risks').first as Map)['severity'] =
        'blocking';
  }, 'review.risk_blocking');
  rejected('license review cannot replace source review', (d, e) {
    e.remove('source_review');
  }, 'schema.invalid');
  for (final property in [
    'reviewer_role',
    'reviewed_at',
    'rationale',
    'evidence',
  ]) {
    rejected('accepted source review missing $property', (d, e) {
      _field(e, 'source_review')[property] = null;
    }, 'schema.invalid');
  }
  rejected('accepted batch cannot contain pending entry', (d, e) {
    _field(e, 'source_review')['status'] = 'pending';
  }, 'review.batch_incomplete');
  rejected('wrong archive binding', (d, e) {
    _field(_field(e, 'source_review'), 'reviewed_archive')['archive_sha256'] =
        '0000000000000000000000000000000000000000000000000000000000000000';
  }, 'review.archive_mismatch');
  rejected('textual nutrient quantity', (d, e) {
    _field(e, 'selected')['selection_rationale'] =
        'TEST ONLY protein 12 g recorded';
  }, 'nutrient_presence.quantity_in_narrative');

  test('duplicate selected source ID is rejected across entries', () {
    final secondRaw = jsonEncode(_candidate(42));
    final document = _document([_entry(41, raw), _entry(42, secondRaw)]);
    final firstId = _field(
      _field(_field(_first(document), 'selected'), 'source'),
      'record',
    )['fdc_id'];
    final second = (_items(document, 'entries')[1] as Map)
        .cast<String, Object?>();
    _field(_field(_field(second, 'selected'), 'source'), 'record')['fdc_id'] =
        firstId;
    expect(
      _codes(_check([raw, secondRaw], document)),
      contains('source.selected_duplicate'),
    );
  });

  test('selected/rejected conflict across candidates is rejected', () {
    final secondRaw = jsonEncode(_candidate(42));
    final document = _document([_entry(41, raw), _entry(42, secondRaw)]);
    final selectedId = _field(
      _field(_field(_first(document), 'selected'), 'source'),
      'record',
    )['fdc_id'];
    final second = (_items(document, 'entries')[1] as Map)
        .cast<String, Object?>();
    final rejected = (_items(second, 'rejected_alternatives').first as Map)
        .cast<String, Object?>();
    rejected['fdc_id'] = selectedId;
    rejected['identifier'] = 'fdc:$selectedId';
    expect(
      _codes(_check([raw, secondRaw], document)),
      contains('source.cross_candidate_conflict'),
    );
  });

  test('diagnostics are deterministic and paths resolve', () {
    final document = _copy(valid);
    _field(_first(document), 'candidate_binding')['proposed_key'] =
        'starter-v1-c42';
    final first = _check([raw], document);
    final second = _check([raw], document);
    expect(
      first.diagnostics.map((d) => (d.code, d.path)).toList(),
      second.diagnostics.map((d) => (d.code, d.path)).toList(),
    );
    _expectPathsResolve(first, [jsonDecode(raw)], [document]);
  });

  test('all new object boundaries reject unknown properties', () {
    final selectors = <Map<String, Object?> Function(Map<String, Object?>)>[
      (d) => d,
      (d) => _field(d, 'document_review'),
      (d) => _field(d, 'approval_limits'),
      (d) => _first(d),
      (d) => _field(_first(d), 'candidate_binding'),
      (d) => _field(_field(_first(d), 'candidate_binding'), 'candidate_review'),
      (d) =>
          _field(_field(_first(d), 'candidate_binding'), 'candidate_identity'),
      (d) => _field(_first(d), 'selected'),
      (d) => (_items(_first(d), 'rejected_alternatives').first as Map)
          .cast<String, Object?>(),
      (d) => _field(_first(d), 'rejection_search'),
      (d) => _field(_first(d), 'nutrient_presence'),
      (d) =>
          (_items(_field(_first(d), 'nutrient_presence'), 'rows').first as Map)
              .cast<String, Object?>(),
      (d) => _field(_first(d), 'preparation'),
      (d) => _field(_first(d), 'edible_basis'),
      (d) => (_items(_first(d), 'qualifiers').first as Map)
          .cast<String, Object?>(),
      (d) => _field(_first(d), 'risk_review'),
      (d) => (_items(_field(_first(d), 'risk_review'), 'risks').first as Map)
          .cast<String, Object?>(),
      (d) => _field(_first(d), 'source_review'),
      (d) => _field(_field(_first(d), 'source_review'), 'reviewed_archive'),
      (d) => _field(_field(_first(d), 'source_review'), 'reviewed_candidate'),
    ];
    for (var i = 0; i < selectors.length; i++) {
      final document = _copy(valid);
      selectors[i](document)['unexpected_test_only'] = true;
      expect(
        _codes(_check([raw], document)),
        contains('schema.invalid'),
        reason: 'boundary $i',
      );
    }
  });

  for (final family in ['noura_recipe', 'manufacturer_label']) {
    test('$family pending representation is schema-valid research only', () {
      final document = _nonUsdaDocument(valid, family, pending: true);
      JsonSchema.fromJson(sourceSchema).validate(document);
      expect(_check([raw], document).diagnostics, isEmpty);
    });
    test('$family accepted review gets the stable v2 diagnostic', () {
      final document = _nonUsdaDocument(valid, family);
      JsonSchema.fromJson(sourceSchema).validate(document);
      final report = _check([raw], document);
      expect(_codes(report), contains('source.non_usda_evidence_unverified'));
      expect(
        report.diagnostics
            .where((d) => d.code == 'source.non_usda_evidence_unverified')
            .single
            .path,
        '/sources/0/entries/0/selected/source/family',
      );
      _expectPathsResolve(report, [jsonDecode(raw)], [document]);
    });
    test('CLI rejects accepted $family v2 evidence with exit 1', () async {
      final result = await _runCli(raw, _nonUsdaDocument(valid, family));
      expect(result.exitCode, 1);
      expect(result.stdout, contains('source.non_usda_evidence_unverified'));
      expect(result.stdout, contains('CONTRACT INVALID'));
    });
    test('CLI accepts pending $family research representation', () async {
      final result = await _runCli(
        raw,
        _nonUsdaDocument(valid, family, pending: true),
      );
      expect(result.exitCode, 0);
      expect(result.stdout, contains('CONTRACT VALID'));
    });
  }
  test('changing only source family cannot bypass the schema', () {
    final document = _copy(valid);
    _field(_field(_first(document), 'selected'), 'source')['family'] =
        'noura_recipe';
    expect(
      () => JsonSchema.fromJson(sourceSchema).validate(document),
      throwsA(isA<JsonSchemaValidationException>()),
    );
    expect(_codes(_check([raw], document)), contains('schema.invalid'));
  });

  test('CLI accepts valid synthetic v2 evidence', () async {
    final result = await _runCli(raw, valid);
    expect(result.exitCode, 0);
    expect(result.stdout, contains('CONTRACT VALID'));
  });

  final cliMutations = <(String, void Function(Map<String, Object?>), String)>[
    (
      'conflicting exact preparation',
      (d) {
        _field(_first(d), 'preparation')['selected_record'] =
            'TEST ONLY conflicting preparation';
      },
      'preparation.exact_match_inconsistent',
    ),
    (
      'conflicting exact edible basis',
      (d) {
        _field(_first(d), 'edible_basis')['selected_record'] =
            'TEST ONLY conflicting edible material';
      },
      'edible_basis.exact_match_inconsistent',
    ),
    (
      'duplicate foodNutrient row ID',
      (d) {
        final rows = _items(_field(_first(d), 'nutrient_presence'), 'rows');
        (rows[1] as Map)['food_nutrient_row_id'] =
            (rows[0] as Map)['food_nutrient_row_id'];
      },
      'nutrient_presence.row_id_duplicate',
    ),
    (
      'alternate-unit narrative quantity',
      (d) {
        _field(_first(d), 'selected')['selection_rationale'] =
            'TEST ONLY protein 12 mg';
      },
      'nutrient_presence.quantity_in_narrative',
    ),
    (
      'spelled-number narrative quantity',
      (d) {
        _field(_first(d), 'selected')['selection_rationale'] =
            'TEST ONLY protein twelve milligrams';
      },
      'nutrient_presence.quantity_in_narrative',
    ),
    (
      'wrong batch binding',
      (d) {
        d['batch_id'] = 'batch_02';
      },
      'binding.batch_mismatch',
    ),
    (
      'duplicate candidate binding',
      (d) {
        final second = _copy(_first(d));
        _field(
          _field(_field(second, 'selected'), 'source'),
          'record',
        )['fdc_id'] = '999999999942';
        _field(
          _field(second, 'source_review'),
          'reviewed_archive',
        )['record_fdc_id'] = '999999999942';
        _items(d, 'entries').add(second);
        _field(d, 'document_review')['expected_candidate_ids'] = ['c41'];
      },
      'binding.duplicate_candidate_id',
    ),
    (
      'key binding',
      (d) {
        _field(_first(d), 'candidate_binding')['proposed_key'] =
            'starter-v1-c42';
      },
      'binding.proposed_key_mismatch',
    ),
    (
      'selected/rejected conflict',
      (d) {
        final entry = _first(d);
        final id = _field(
          _field(_field(entry, 'selected'), 'source'),
          'record',
        )['fdc_id'];
        final rejected = (_items(entry, 'rejected_alternatives').first as Map)
            .cast<String, Object?>();
        rejected['fdc_id'] = id;
        rejected['identifier'] = 'fdc:$id';
      },
      'source.selected_rejected_conflict',
    ),
    (
      'missing nutrient',
      (d) {
        _items(
          _field(_first(d), 'nutrient_presence'),
          'rows',
        ).removeWhere((r) => (r as Map)['role'] == 'protein');
      },
      'nutrient.required_missing',
    ),
    (
      'stored amount',
      (d) {
        (_items(_field(_first(d), 'nutrient_presence'), 'rows').first
                as Map)['amount'] =
            'TEST ONLY forbidden';
      },
      'nutrient.quantity_forbidden',
    ),
    (
      'blocking preparation',
      (d) {
        _field(_first(d), 'preparation')['disposition'] = 'mismatch_blocking';
      },
      'review.preparation_blocking',
    ),
    (
      'blocking risk',
      (d) {
        (_items(_field(_first(d), 'risk_review'), 'risks').first
                as Map)['severity'] =
            'blocking';
      },
      'review.risk_blocking',
    ),
    (
      'missing review evidence',
      (d) {
        _field(_first(d), 'source_review')['evidence'] = null;
      },
      'schema.invalid',
    ),
  ];
  for (final (name, mutate, code) in cliMutations) {
    test('CLI rejects $name with exit 1', () async {
      final document = _copy(valid);
      mutate(document);
      final result = await _runCli(raw, document);
      expect(result.exitCode, 1);
      expect(result.stdout, contains(code));
      expect(result.stdout, contains('CONTRACT INVALID'));
    });
  }

  test('CLI repeated valued option exits 64 before validation', () async {
    final result = await _runCli(
      raw,
      valid,
      extra: ['--source-selection', 'TEST ONLY repeated option'],
    );
    expect(result.exitCode, 64);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('Usage:'));
  });
}

Map<String, Object?> _first(Map<String, Object?> document) =>
    (_items(document, 'entries').first as Map).cast<String, Object?>();

Map<String, Object?> _nonUsdaDocument(
  Map<String, Object?> valid,
  String family, {
  bool pending = false,
}) {
  final document = _copy(valid);
  final entry = _first(document);
  final recipe = family == 'noura_recipe';
  _field(entry, 'selected')
    ..['source'] = recipe
        ? {
            'family': 'noura_recipe',
            'recipe_id': 'recipe:test-only',
            'recipe_version': '1',
            'evidence_uri': 'https://example.invalid/TEST_ONLY_recipe',
            'evidence_sha256':
                '0000000000000000000000000000000000000000000000000000000000000000',
            'license_review': {
              'decision': 'internal_recipe_approved',
              'reviewer_role': 'test_license',
              'reviewed_at': _stamp,
              'note': 'TEST ONLY recipe reuse review.',
            },
          }
        : {
            'family': 'manufacturer_label',
            'product_reference': 'manufacturer:TEST_ONLY',
            'formulation_version': 'test-only-v1',
            'evidence_uri': 'https://example.invalid/TEST_ONLY_label',
            'evidence_sha256':
                '0000000000000000000000000000000000000000000000000000000000000000',
            'license_review': {
              'decision': 'manufacturer_facts_approved',
              'reviewer_role': 'test_license',
              'reviewed_at': _stamp,
              'note': 'TEST ONLY label reuse review.',
            },
          }
    ..['dataset_type'] = recipe ? 'NOURA Recipe' : 'Manufacturer Label'
    ..['food_class'] = null;
  _field(entry, 'nutrient_presence')
    ..['rows'] = <Object?>[]
    ..['energy_row_set'] = 'not_applicable';
  _field(entry, 'source_review')
    ..['status'] = pending ? 'pending' : 'accepted'
    ..['reviewed_archive'] = pending
        ? null
        : {
            'archive_url': 'https://example.invalid/TEST_ONLY_no_archive',
            'archive_sha256':
                '0000000000000000000000000000000000000000000000000000000000000000',
            'record_fdc_id': '999999999999',
          };
  if (pending) {
    _field(document, 'document_review')
      ..['status'] = 'pending'
      ..['complete'] = false;
  }
  return document;
}

void _expectPathsResolve(
  ExpansionResearchReport report,
  List<Object?> candidates,
  List<Object?> sources,
) {
  final root = <String, Object?>{
    'candidates': candidates,
    'sources': sources,
    'recipes': <Object?>[],
    'manufacturers': <Object?>[],
  };
  for (final diagnostic in report.diagnostics) {
    Object? current = root;
    expect(diagnostic.path, startsWith('/'));
    for (final segment in diagnostic.path.substring(1).split('/')) {
      final token = segment.replaceAll('~1', '/').replaceAll('~0', '~');
      if (current is Map) {
        expect(current.containsKey(token), isTrue, reason: diagnostic.path);
        current = current[token];
      } else if (current is List) {
        final index = int.parse(token);
        expect(index, inInclusiveRange(0, current.length - 1));
        current = current[index];
      } else {
        fail('Unresolvable diagnostic path');
      }
    }
  }
}

Future<ProcessResult> _runCli(
  String candidateRaw,
  Map<String, Object?> document, {
  List<String> extra = const [],
}) async {
  final directory = Directory.systemTemp.createTempSync('noura_4c2b_v2_test_');
  try {
    final candidateFile = File(
      directory.uri.resolve('candidate.json').toFilePath(),
    );
    final sourceFile = File(directory.uri.resolve('source.json').toFilePath());
    candidateFile.writeAsStringSync(candidateRaw);
    sourceFile.writeAsStringSync(jsonEncode(document));
    return await Process.run(Platform.resolvedExecutable, [
      '--packages=.dart_tool/package_config.json',
      'bin/validate_expansion_research_contract.dart',
      '--candidate',
      candidateFile.path,
      '--source-selection',
      sourceFile.path,
      '--candidate-schema',
      '$_root/candidate_spec.v1.schema.json',
      '--source-schema',
      '$_root/source_selection.v2.schema.json',
      '--recipe-schema',
      '$_root/recipe_evidence.v1.schema.json',
      '--manufacturer-schema',
      '$_root/manufacturer_label_evidence.v1.schema.json',
      ...extra,
    ], workingDirectory: Directory.current.path);
  } finally {
    directory.deleteSync(recursive: true);
  }
}
