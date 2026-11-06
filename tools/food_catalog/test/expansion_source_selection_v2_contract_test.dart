import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

const _root = '../../data/food_catalog/research/expansion_v1';
const _stamp = '2026-10-07T17:22:53Z';
const _testBrandedDimensions = [
  'manufacturer',
  'brand',
  'product',
  'formulation',
  'market',
];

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
  'batch_id': n <= 50 ? 'batch_01' : 'batch_02',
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
    'group': n <= 47 ? 'fitness_basic' : 'western',
    'rationale': 'TEST ONLY gram-loggable identity.',
    'evidence': [
      {
        'kind': n <= 47
            ? 'fitness_logging_policy'
            : 'cultural_identity_reference',
        'supports_group': n <= 47 ? 'fitness_basic' : 'western',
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
    'rationale': 'TEST ONLY accepted identity; no source approval.',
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
      'exact_description': 'TEST ONLY preparation; TEST ONLY edible material',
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

Map<String, Object?> _recordSupport(
  String id,
  String description,
  String assertion,
  String text,
) => {
  'field': 'exact_description',
  'selected_fdc_id': id,
  'record_description': description,
  'assertion': assertion,
  'supporting_text': text,
};

Map<String, Object?> _entry(int n, String candidateRaw) {
  final source = _source(n);
  final id = (source['record'] as Map)['fdc_id'] as String;
  final description = (source['record'] as Map)['exact_description'] as String;
  final digest = sha256.convert(utf8.encode(candidateRaw));
  final documentId = 'sha256:$digest';
  final rejectedId = (999999999800 + n).toString();
  return {
    'candidate_binding': {
      'candidate_id': 'c$n',
      'candidate_number': n,
      'proposed_key': 'starter-v1-c$n',
      'coverage_group': n <= 47 ? 'fitness_basic' : 'western',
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
      'record_support': [
        _recordSupport(
          id,
          description,
          'selected_record',
          'TEST ONLY preparation',
        ),
      ],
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
      'record_support': [
        _recordSupport(
          id,
          description,
          'selected_record',
          'TEST ONLY edible material',
        ),
        _recordSupport(
          id,
          description,
          'included_material',
          'TEST ONLY edible material',
        ),
      ],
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

({String candidateRaw, Map<String, Object?> document}) _pendingBatch02() {
  final candidateRaw = jsonEncode([
    for (var n = 51; n <= 60; n++) _candidate(n),
  ]);
  final document = _copy(
    _document([for (var n = 51; n <= 60; n++) _entry(n, candidateRaw)]),
  );
  document
    ..['batch_id'] = 'batch_02'
    ..['document_id'] = 'source-selection:test-only-batch-02';
  for (final value in _items(document, 'entries')) {
    _field((value as Map).cast<String, Object?>(), 'source_review')
      ..['status'] = 'pending'
      ..['reviewer_role'] = null
      ..['reviewed_at'] = null
      ..['rationale'] = null
      ..['evidence'] = null
      ..['evidence_scope'] = null
      ..['reviewed_archive'] = null
      ..['reviewed_candidate'] = null;
  }
  _field(document, 'document_review')
    ..['status'] = 'pending'
    ..['complete'] = false
    ..['reviewer_role'] = null
    ..['reviewed_at'] = null
    ..['rationale'] = null
    ..['evidence'] = null;
  return (candidateRaw: candidateRaw, document: document);
}

({String candidateRaw, Map<String, Object?> document}) _brandedFixture(
  String release,
) {
  final candidate = _candidate(41);
  _field(candidate, 'proposed_identity')['english_name'] =
      'TEST ONLY Brand TEST ONLY product c41';
  _field(candidate, 'proposed_identity')['vietnamese_name'] =
      'TEST ONLY Brand Vietnamese product c41';
  final candidateRaw = jsonEncode(candidate);
  final entry = _entry(41, candidateRaw);
  _field(
    _field(entry, 'candidate_binding'),
    'candidate_identity',
  )['english_name'] = 'TEST ONLY Brand TEST ONLY product c41';
  _field(
    _field(entry, 'candidate_binding'),
    'candidate_identity',
  )['vietnamese_name'] = 'TEST ONLY Brand Vietnamese product c41';
  final selected = _field(entry, 'selected');
  final source = _field(selected, 'source');
  final filename = 'FoodData_Central_branded_food_json_$release.zip';
  final url = 'https://fdc.nal.usda.gov/fdc-datasets/$filename';
  source
    ..['family'] = 'usda_branded'
    ..['release'] = release
    ..['release_date'] = release.substring(0, 7)
    ..['archive_url'] = url
    ..['archive_filename'] = filename
    ..['archive_bytes'] = 123456
    ..['archive_sha256'] =
        '0000000000000000000000000000000000000000000000000000000000000000'
    ..['json_root'] = 'BrandedFoods'
    ..['brand_owner'] = 'TEST ONLY manufacturer'
    ..['brand_name'] = 'TEST ONLY Brand'
    ..['product_description'] = 'TEST ONLY Brand TEST ONLY product c41'
    ..['product_code'] = 'TEST-ONLY-41'
    ..['brand_retained'] = true
    ..['generic_proxy'] = false;
  _field(source, 'record')['record_pointer'] = '/BrandedFoods/41';
  _field(source, 'record')['exact_description'] =
      'TEST ONLY Brand TEST ONLY product c41';
  selected['dataset_type'] = 'Branded';
  for (final row in _items(_field(entry, 'nutrient_presence'), 'rows')) {
    (row as Map)['record_locator'] = (row['record_locator'] as String)
        .replaceFirst('/FoundationFoods/', '/BrandedFoods/');
  }
  for (final field in ['preparation', 'edible_basis']) {
    final claim = _field(entry, field);
    claim
      ..['record_locator'] = '/BrandedFoods/41/description'
      ..['selected_record'] = 'unspecified'
      ..['disposition'] = 'acceptable_unspecified'
      ..['evidence'] = 'TEST ONLY selected record unspecified.';
    claim.remove('record_support');
  }
  _field(entry, 'edible_basis')
    ..['included_materials'] = <String>[]
    ..['unspecified_states'] = ['TEST ONLY edible material unspecified'];
  (_items(entry, 'qualifiers').first as Map)['record_locator'] =
      '/BrandedFoods/41/description';
  final archive = _field(_field(entry, 'source_review'), 'reviewed_archive');
  archive
    ..['archive_url'] = url
    ..['archive_sha256'] = source['archive_sha256']
    ..['archive_filename'] = filename
    ..['archive_bytes'] = source['archive_bytes']
    ..['release'] = release
    ..['json_root'] = source['json_root']
    ..['record_pointer'] = '/BrandedFoods/41';
  final fdcId = _field(source, 'record')['fdc_id'];
  Map<String, Object?> dimension(String value, String field) => {
    'state': 'record_supported',
    'identity_text': value,
    'selected_record_text': value,
    'record_locator': '/BrandedFoods/41/$field',
    'evidence': 'TEST ONLY selected record FDC $fdcId states $value.',
  };
  entry['branded_exact_identity'] = {
    'scope': 'exact_commercial_product',
    'binding': {
      'candidate': _copy(_field(entry, 'candidate_binding')),
      'selected_record': _copy(_field(source, 'record')),
      'source_review': _copy(_field(entry, 'source_review')),
      'brand_owner': source['brand_owner'],
      'brand_name': source['brand_name'],
      'product_description': source['product_description'],
      'product_code': source['product_code'],
      'source_family': source['family'],
      'dataset_type': selected['dataset_type'],
      'release': source['release'],
      'archive_filename': source['archive_filename'],
      'archive_url': source['archive_url'],
      'archive_bytes': source['archive_bytes'],
      'archive_sha256': source['archive_sha256'],
      'json_root': source['json_root'],
    },
    'dimensions': {
      'manufacturer': dimension('TEST ONLY manufacturer', 'brandOwner'),
      'brand': dimension('TEST ONLY Brand', 'brandName'),
      'product': dimension(
        'TEST ONLY Brand TEST ONLY product c41',
        'description',
      ),
      'formulation': dimension('TEST ONLY formulation v1', 'ingredients'),
      'market': dimension('TEST ONLY US market', 'marketCountry'),
    },
    'independent_review': {
      'status': 'accepted',
      'reviewer_role': 'test_source',
      'reviewed_at': _stamp,
      'rationale': 'TEST ONLY five-dimension exact product review.',
      'evidence': 'TEST ONLY pinned record and archive review.',
    },
  };
  return (candidateRaw: candidateRaw, document: _document([entry]));
}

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
  test('TEST ONLY c51-c60 pending structured bindings pass CLI', () async {
    final fixture = _pendingBatch02();
    JsonSchema.fromJson(
      jsonDecode(_schemas()['source']!),
    ).validate(fixture.document);
    final report = _check([fixture.candidateRaw], fixture.document);
    expect(
      report.isValid,
      isTrue,
      reason: report.diagnostics.map((d) => '${d.code} ${d.path}').join('\n'),
    );
    final cli = await _runCli(fixture.candidateRaw, fixture.document);
    expect(cli.exitCode, 0, reason: '${cli.stdout}\n${cli.stderr}');
    expect(cli.stdout, contains('CONTRACT VALID'));
  });
  test('TEST ONLY owner rationale wording never supplies the key', () async {
    final fixture = _pendingBatch02();
    final candidates = (jsonDecode(fixture.candidateRaw) as List)
        .cast<Map<String, Object?>>();
    _field(candidates[5], 'independent_review')['rationale'] =
        'TEST ONLY revised prose with no prospective-key phrase.';
    final candidateRaw = jsonEncode(candidates);
    final documentId = 'sha256:${sha256.convert(utf8.encode(candidateRaw))}';
    for (final value in _items(fixture.document, 'entries')) {
      _field(
        (value as Map).cast<String, Object?>(),
        'candidate_binding',
      )['candidate_document_id'] = documentId;
    }
    expect(_check([candidateRaw], fixture.document).isValid, isTrue);
    final cli = await _runCli(candidateRaw, fixture.document);
    expect(cli.exitCode, 0, reason: '${cli.stdout}\n${cli.stderr}');
    expect(cli.stdout, contains('CONTRACT VALID'));
  });
  test('TEST ONLY missing key points to existing binding object', () async {
    final fixture = _pendingBatch02();
    _field(
      (_items(fixture.document, 'entries')[5] as Map).cast<String, Object?>(),
      'candidate_binding',
    ).remove('proposed_key');
    final report = _check([fixture.candidateRaw], fixture.document);
    expect(
      report.diagnostics
          .where((d) => d.code == 'binding.proposed_key_missing')
          .map((d) => d.path),
      ['/sources/0/entries/5/candidate_binding'],
    );
    _expectPathsResolve(
      report,
      [jsonDecode(fixture.candidateRaw)],
      [fixture.document],
    );
    final cli = await _runCli(fixture.candidateRaw, fixture.document);
    expect(cli.exitCode, 1);
    expect(
      cli.stdout,
      contains(
        'binding.proposed_key_missing '
        '/sources/0/entries/5/candidate_binding',
      ),
    );
  });
  for (final (name, mutate, code, path)
      in <(String, void Function(Map<String, Object?>), String, String)>[
        (
          'wrong key',
          (binding) => binding['proposed_key'] = 'starter-v1-c91',
          'binding.proposed_key_mismatch',
          '/sources/0/entries/5/candidate_binding/proposed_key',
        ),
        (
          'duplicate key',
          (binding) => binding['proposed_key'] = 'starter-v1-c55',
          'binding.duplicate_proposed_key',
          '/sources/0/entries/5/candidate_binding/proposed_key',
        ),
        (
          'wrong number',
          (binding) => binding['candidate_number'] = 57,
          'binding.candidate_number_mismatch',
          '/sources/0/entries/5/candidate_binding/candidate_number',
        ),
        (
          'wrong candidate',
          (binding) => binding['candidate_id'] = 'c61',
          'binding.candidate_missing',
          '/sources/0/entries/5/candidate_binding/candidate_id',
        ),
        (
          'wrong bilingual identity',
          (binding) => _field(binding, 'candidate_identity')['english_name'] =
              'TEST ONLY unrelated identity',
          'binding.identity_mismatch',
          '/sources/0/entries/5/candidate_binding/candidate_identity',
        ),
      ]) {
    test('TEST ONLY c56 $name is rejected by validator and CLI', () async {
      final fixture = _pendingBatch02();
      final entry = (_items(fixture.document, 'entries')[5] as Map)
          .cast<String, Object?>();
      mutate(_field(entry, 'candidate_binding'));
      final report = _check([fixture.candidateRaw], fixture.document);
      expect(
        report.diagnostics.where((d) => d.code == code).map((d) => d.path),
        contains(path),
      );
      _expectPathsResolve(
        report,
        [jsonDecode(fixture.candidateRaw)],
        [fixture.document],
      );
      final cli = await _runCli(fixture.candidateRaw, fixture.document);
      expect(cli.exitCode, 1);
      expect(cli.stdout, contains('ERROR $code $path'));
    });
  }
  test('accepted c41-c50 ledger remains valid through CLI', () async {
    final candidateRaw = File(
      '$_root/candidate_spec.batch_01.json',
    ).readAsStringSync();
    final document =
        (jsonDecode(
                  File(
                    '$_root/source_selection.batch_01.json',
                  ).readAsStringSync(),
                )
                as Map)
            .cast<String, Object?>();
    expect(_check([candidateRaw], document).isValid, isTrue);
    final cli = await _runCli(candidateRaw, document);
    expect(cli.exitCode, 0, reason: '${cli.stdout}\n${cli.stderr}');
    expect(cli.stdout, contains('CONTRACT VALID'));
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

  group('TEST ONLY Branded immutable archive identity', () {
    final schema = JsonSchema.fromJson(jsonDecode(_schemas()['source']!));

    void rejects(
      String name,
      void Function(Map<String, Object?>) mutate,
      String code, {
      bool schemaInvalid = true,
    }) {
      test(name, () {
        final fixture = _brandedFixture('2026-04');
        final document = _copy(fixture.document);
        mutate(document);
        if (schemaInvalid) {
          expect(
            () => schema.validate(document),
            throwsA(isA<JsonSchemaValidationException>()),
          );
        } else {
          schema.validate(document);
        }
        final report = _check([fixture.candidateRaw], document);
        expect(_codes(report), contains(code), reason: name);
        _expectPathsResolve(
          report,
          [jsonDecode(fixture.candidateRaw)],
          [document],
        );
      });
    }

    for (final release in ['2026-04', '2026-04-30', '2024-02-29']) {
      test(
        'canonical release $release passes schema, validator, and CLI',
        () async {
          final fixture = _brandedFixture(release);
          schema.validate(fixture.document);
          expect(
            _check([fixture.candidateRaw], fixture.document).isValid,
            isTrue,
            reason: _check(
              [fixture.candidateRaw],
              fixture.document,
            ).diagnostics.map((d) => '${d.code}: ${d.path}').join(', '),
          );
          final result = await _runCli(fixture.candidateRaw, fixture.document);
          expect(result.exitCode, 0);
          expect(result.stdout, contains('CONTRACT VALID'));
        },
      );
    }

    Future<void> rejectsIdentity(
      String name,
      void Function(Map<String, Object?>) mutate,
      String code, {
      bool schemaInvalid = false,
      String? expectedPath,
    }) async {
      final fixture = _brandedFixture('2026-04');
      final document = _copy(fixture.document);
      mutate(document);
      if (schemaInvalid) {
        expect(
          () => schema.validate(document),
          throwsA(isA<JsonSchemaValidationException>()),
          reason: name,
        );
      } else {
        schema.validate(document);
      }
      final first = _check([fixture.candidateRaw], document);
      final second = _check([fixture.candidateRaw], document);
      expect(_codes(first), contains(code), reason: name);
      if (expectedPath != null) {
        expect(
          first.diagnostics.where((d) => d.code == code).map((d) => d.path),
          contains(expectedPath),
          reason: name,
        );
      }
      expect(
        first.diagnostics.map((d) => '${d.code}:${d.path}').toList(),
        second.diagnostics.map((d) => '${d.code}:${d.path}').toList(),
        reason: name,
      );
      _expectPathsResolve(
        first,
        [jsonDecode(fixture.candidateRaw)],
        [document],
      );
      final cli = await _runCli(fixture.candidateRaw, document);
      expect(cli.exitCode, 1, reason: name);
      expect(cli.stdout, contains(code), reason: name);
    }

    Map<String, Object?> identity(Map<String, Object?> document) =>
        _field(_first(document), 'branded_exact_identity');
    Map<String, Object?> dimension(
      Map<String, Object?> document,
      String name,
    ) => _field(_field(identity(document), 'dimensions'), name);

    const productPath =
        '/sources/0/entries/0/branded_exact_identity/dimensions/product/identity_text';
    const copiedDescriptionPath =
        '/sources/0/entries/0/branded_exact_identity/binding/selected_record/exact_description';
    test(
      'audit mutation: copied and selected descriptions disagree with product',
      () async {
        await rejectsIdentity(
          'both record descriptions changed',
          (d) {
            final entry = _first(d);
            _field(
              _field(_field(entry, 'selected'), 'source'),
              'record',
            )['exact_description'] = 'TEST ONLY unrelated canned tomatoes';
            _field(
              _field(identity(d), 'binding'),
              'selected_record',
            )['exact_description'] = 'TEST ONLY unrelated canned tomatoes';
          },
          'branded.product_record_mismatch',
          expectedPath: productPath,
        );
      },
    );
    test('copied description alone cannot override selected record', () async {
      await rejectsIdentity(
        'copied description changed',
        (d) => _field(
          _field(identity(d), 'binding'),
          'selected_record',
        )['exact_description'] = 'TEST ONLY unrelated canned tomatoes',
        'branded.record_binding_mismatch',
        expectedPath: copiedDescriptionPath,
      );
    });
    test('authoritative description alone invalidates both bindings', () async {
      final fixture = _brandedFixture('2026-04');
      final document = _copy(fixture.document);
      _field(
        _field(_field(_first(document), 'selected'), 'source'),
        'record',
      )['exact_description'] = 'TEST ONLY unrelated canned tomatoes';
      schema.validate(document);
      final first = _check([fixture.candidateRaw], document);
      final second = _check([fixture.candidateRaw], document);
      expect(
        first.diagnostics.map((d) => (d.code, d.path)).toList(),
        second.diagnostics.map((d) => (d.code, d.path)).toList(),
      );
      expect(
        first.diagnostics.map((d) => (d.code, d.path)),
        contains(('branded.product_record_mismatch', productPath)),
      );
      expect(
        first.diagnostics.map((d) => (d.code, d.path)),
        contains(('branded.record_binding_mismatch', copiedDescriptionPath)),
      );
      _expectPathsResolve(
        first,
        [jsonDecode(fixture.candidateRaw)],
        [document],
      );
      final cli = await _runCli(fixture.candidateRaw, document);
      expect(cli.exitCode, 1);
      expect(cli.stdout, contains('branded.product_record_mismatch'));
    });
    for (final (name, value) in <(String, String)>[
      ('case', 'TEST ONLY BRAND TEST ONLY product c41'),
      ('punctuation', 'TEST ONLY Brand, TEST ONLY product c41'),
      ('generic substring', 'TEST ONLY product c41'),
    ]) {
      test(
        'product $name difference fails exact selected-record binding',
        () async {
          await rejectsIdentity(
            name,
            (d) => dimension(d, 'product')['identity_text'] = value,
            'branded.product_record_mismatch',
            expectedPath: productPath,
          );
        },
      );
    }
    test(
      'Unicode composition difference fails exact selected-record binding',
      () async {
        await rejectsIdentity(
          'Unicode composition',
          (d) {
            final entry = _first(d);
            const composed = 'TEST ONLY Brand caf\u00e9 product';
            _field(
              _field(_field(entry, 'selected'), 'source'),
              'record',
            )['exact_description'] = composed;
            _field(
              _field(identity(d), 'binding'),
              'selected_record',
            )['exact_description'] = composed;
            dimension(d, 'product')['identity_text'] =
                'TEST ONLY Brand cafe\u0301 product';
          },
          'branded.product_record_mismatch',
          expectedPath: productPath,
        );
      },
    );

    test('accepted Branded cannot rely on preparation alone', () async {
      await rejectsIdentity(
        'missing complete identity',
        (d) => _first(d).remove('branded_exact_identity'),
        'branded.identity_missing',
        schemaInvalid: true,
      );
    });
    for (final name in _testBrandedDimensions) {
      test(
        'missing $name evidence is rejected by schema, validator, CLI',
        () async {
          await rejectsIdentity(
            'missing $name',
            (d) => _field(identity(d), 'dimensions').remove(name),
            'branded.identity_missing',
            schemaInvalid: true,
          );
        },
      );
      test('null and blank $name evidence is rejected', () async {
        await rejectsIdentity(
          'null $name',
          (d) => dimension(d, name)['identity_text'] = null,
          'branded.identity_missing',
          schemaInvalid: true,
        );
        await rejectsIdentity(
          'blank $name',
          (d) => dimension(d, name)['selected_record_text'] = '   ',
          'branded.identity_missing',
          schemaInvalid: true,
        );
      });
      test('contradicted $name evidence is rejected', () async {
        await rejectsIdentity(
          'contradicted $name',
          (d) => dimension(d, name)['state'] = 'contradicted',
          'branded.identity_contradicted',
        );
      });
      test('$name mismatch is rejected', () async {
        await rejectsIdentity(
          'mismatched $name',
          (d) => dimension(d, name)['identity_text'] = 'TEST ONLY other $name',
          'branded.identity_mismatch',
        );
      });
      test('$name unrelated-record locator is rejected', () async {
        await rejectsIdentity(
          'unrelated $name',
          (d) => dimension(d, name)['record_locator'] =
              '/BrandedFoods/42/description',
          'branded.identity_record_mismatch',
        );
      });
      test('$name generic or preparation-only evidence is rejected', () async {
        await rejectsIdentity(
          'generic $name evidence',
          (d) => dimension(d, name)['evidence'] = 'TEST ONLY generic category.',
          'branded.identity_evidence_unsupported',
        );
        await rejectsIdentity(
          'preparation-only $name evidence',
          (d) => dimension(d, name)['record_locator'] =
              '/BrandedFoods/41/preparation',
          'branded.identity_record_mismatch',
        );
      });
    }
    for (final (name, value) in <(String, String)>[
      ('leading whitespace', ' TEST ONLY Brand TEST ONLY product c41'),
      ('trailing whitespace', 'TEST ONLY Brand TEST ONLY product c41 '),
    ]) {
      test('product $name is rejected before acceptance', () async {
        await rejectsIdentity(
          name,
          (d) => dimension(d, 'product')['identity_text'] = value,
          'schema.invalid',
          schemaInvalid: true,
          expectedPath: '/sources/0',
        );
      });
    }
    for (final (name, mutate, code)
        in <(String, void Function(Map<String, Object?>), String)>[
          (
            'candidate',
            (d) => _field(
              _field(identity(d), 'binding'),
              'candidate',
            )['candidate_id'] = 'c42',
            'branded.candidate_binding_mismatch',
          ),
          (
            'FDC ID',
            (d) => _field(
              _field(identity(d), 'binding'),
              'selected_record',
            )['fdc_id'] = '999999999942',
            'branded.record_binding_mismatch',
          ),
          (
            'archive digest',
            (d) => _field(identity(d), 'binding')['archive_sha256'] =
                '1111111111111111111111111111111111111111111111111111111111111111',
            'branded.source_binding_mismatch',
          ),
          (
            'brand owner',
            (d) => _field(identity(d), 'binding')['brand_owner'] =
                'TEST ONLY other manufacturer',
            'branded.source_binding_mismatch',
          ),
          (
            'product code',
            (d) => _field(identity(d), 'binding')['product_code'] =
                'TEST-ONLY-OTHER',
            'branded.source_binding_mismatch',
          ),
          (
            'independent review',
            (d) => _field(identity(d), 'independent_review')['reviewed_at'] =
                '2026-10-08T17:22:53Z',
            'branded.review_binding_mismatch',
          ),
          (
            'source review evidence',
            (d) => _field(
              _field(identity(d), 'binding'),
              'source_review',
            )['evidence'] = 'TEST ONLY unrelated source review.',
            'branded.review_binding_mismatch',
          ),
          (
            'generic candidate',
            (d) => _field(
              _field(_first(d), 'candidate_binding'),
              'candidate_identity',
            )['english_name'] = 'TEST ONLY generic food',
            'branded.generic_product_proxy',
          ),
        ]) {
      test('$name binding or identity mismatch is rejected', () async {
        await rejectsIdentity(name, mutate, code);
      });
    }
    test('pending Branded research does not claim accepted identity', () async {
      final fixture = _brandedFixture('2026-04');
      final document = _copy(fixture.document);
      _first(document).remove('branded_exact_identity');
      _field(_first(document), 'source_review')['status'] = 'pending';
      _field(document, 'document_review')
        ..['status'] = 'pending'
        ..['complete'] = false;
      schema.validate(document);
      expect(_check([fixture.candidateRaw], document).diagnostics, isEmpty);
      final cli = await _runCli(fixture.candidateRaw, document);
      expect(cli.exitCode, 0);
    });
    test(
      'fully rebound generic candidate still cannot proxy a product',
      () async {
        final fixture = _brandedFixture('2026-04');
        final candidate = (jsonDecode(fixture.candidateRaw) as Map)
            .cast<String, Object?>();
        final names = _field(candidate, 'proposed_identity');
        names
          ..['english_name'] = 'TEST ONLY generic category'
          ..['vietnamese_name'] = 'TEST ONLY Vietnamese generic category';
        final candidateRaw = jsonEncode(candidate);
        final document = _copy(fixture.document);
        final entry = _first(document);
        final binding = _field(entry, 'candidate_binding');
        binding
          ..['candidate_identity'] = _copy(names)
          ..['candidate_document_id'] =
              'sha256:${sha256.convert(utf8.encode(candidateRaw))}';
        _field(
          _field(entry, 'source_review'),
          'reviewed_candidate',
        )['candidate_document_id'] = binding['candidate_document_id'];
        _field(_field(identity(document), 'binding'), 'candidate')
          ..['candidate_identity'] = _copy(names)
          ..['candidate_document_id'] = binding['candidate_document_id'];
        _field(identity(document), 'binding')['source_review'] = _copy(
          _field(entry, 'source_review'),
        );
        schema.validate(document);
        final report = _check([candidateRaw], document);
        expect(_codes(report), contains('branded.generic_product_proxy'));
        _expectPathsResolve(report, [candidate], [document]);
        final cli = await _runCli(candidateRaw, document);
        expect(cli.exitCode, 1);
        expect(cli.stdout, contains('branded.generic_product_proxy'));
      },
    );
    test('all new Branded object boundaries are closed', () {
      final fixture = _brandedFixture('2026-04');
      final selectors = <Map<String, Object?> Function(Map<String, Object?>)>[
        identity,
        (d) => _field(identity(d), 'binding'),
        (d) => _field(identity(d), 'dimensions'),
        (d) => dimension(d, 'manufacturer'),
        (d) => _field(identity(d), 'independent_review'),
      ];
      for (final selector in selectors) {
        final document = _copy(fixture.document);
        selector(document)['unexpected_test_only'] = true;
        expect(
          () => schema.validate(document),
          throwsA(isA<JsonSchemaValidationException>()),
        );
        expect(
          _codes(_check([fixture.candidateRaw], document)),
          contains('schema.invalid'),
        );
      }
    });
    test(
      'Branded identity narrative cannot contain nutrient quantities',
      () async {
        await rejectsIdentity(
          'nutrient quantity in identity evidence',
          (d) => dimension(d, 'formulation')['evidence'] =
              'TEST ONLY FDC 999999999941 TEST ONLY formulation v1; protein 12 g.',
          'nutrient_presence.quantity_in_narrative',
        );
      },
    );

    for (final release in [
      'latest',
      'current',
      'newest',
      'rolling',
      'download',
      '2026',
      'April 2026-04',
      '2026-04 and 2026-05',
      ' 2026-04',
      '2026-04 ',
      '2026-04\u00a0',
      '2026-04\u200b',
      '２０２６-０４',
      '2026–04',
    ]) {
      rejects('noncanonical release $release', (d) {
        _field(_field(_first(d), 'selected'), 'source')['release'] = release;
      }, 'branded.release_noncanonical');
    }
    for (final release in [
      '0000-01',
      '2026-00',
      '2026-13',
      '2026-02-29',
      '2024-02-30',
      '2026-04-31',
      '2026-04-00',
    ]) {
      rejects(
        'invalid calendar release $release',
        (d) {
          _field(_field(_first(d), 'selected'), 'source')['release'] = release;
        },
        'branded.release_calendar_invalid',
        schemaInvalid: false,
      );
    }

    for (final (filename, code, schemaInvalid) in <(String, String, bool)>[
      ('latest.zip', 'branded.archive_filename_unqualified', true),
      ('current.zip', 'branded.archive_filename_unqualified', true),
      ('newest.zip', 'branded.archive_filename_unqualified', true),
      ('download.zip', 'branded.archive_filename_unqualified', true),
      ('branded.zip', 'branded.archive_filename_unqualified', true),
      ('branded_food_json.zip', 'branded.archive_filename_unqualified', true),
      (
        'FoodData_Central_branded_food_json_latest.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_current.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_2026.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_2026-13.zip',
        'branded.release_calendar_invalid',
        false,
      ),
      (
        'FoodData_Central_branded_food_json_2026-02-29.zip',
        'branded.release_calendar_invalid',
        false,
      ),
      (
        'FoodData_Central_foundation_food_json_2026-04.zip',
        'branded.archive_family_mismatch',
        true,
      ),
      (
        'FoodData_Central_sr_legacy_food_json_2018-04.zip',
        'branded.archive_family_mismatch',
        true,
      ),
      (
        'FoodData_Central_survey_food_json_2026-04.zip',
        'branded.archive_family_mismatch',
        true,
      ),
      (
        'xFoodData_Central_branded_food_json_2026-04.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_2026-04.zip.exe',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_2026-04.zip.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FoodData_Central_branded_food_json_2026-04.zip ',
        'branded.archive_filename_unqualified',
        true,
      ),
      (
        'FOODData_Central_branded_food_json_2026-04.zip',
        'branded.archive_filename_unqualified',
        true,
      ),
    ]) {
      rejects(
        'rejects filename $filename',
        (d) {
          _field(_field(_first(d), 'selected'), 'source')['archive_filename'] =
              filename;
        },
        code,
        schemaInvalid: schemaInvalid,
      );
    }

    final canonical = 'FoodData_Central_branded_food_json_2026-04.zip';
    for (final url in [
      'https://fdc.nal.usda.gov/fdc-datasets/latest.zip',
      'https://fdc.nal.usda.gov/api/v1/foods/$canonical',
      'https://fdc.nal.usda.gov/food-details/$canonical',
      'http://fdc.nal.usda.gov/fdc-datasets/$canonical',
      'https://fdc.nal.usda.gov.evil.invalid/fdc-datasets/$canonical',
      'https://x-fdc.nal.usda.gov/fdc-datasets/$canonical',
      'https://evil.fdc.nal.usda.gov/fdc-datasets/$canonical',
      'https://fdc.nal.usda.gov./fdc-datasets/$canonical',
      'https://user@fdc.nal.usda.gov/fdc-datasets/$canonical',
      'https://fdc.nal.usda.gov:443/fdc-datasets/$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/$canonical?file=$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/$canonical#file',
      'https://fdc.nal.usda.gov/fdc-datasets/latest.zip?file=$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/latest.zip#file=$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/%6catest.zip',
      'https://fdc.nal.usda.gov/fdc-datasets%2F$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/%5C$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets//$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/../fdc-datasets/$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/$canonical/',
      'https://fdc.nal.usda.gov/fdc-datasets/%46oodData_Central_branded_food_json_2026-04.zip',
      'https://fdc.nal.usda.gov/fdc-datasets/$canonical/$canonical',
      'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_foundation_food_json_2026-04-30.zip',
    ]) {
      rejects('rejects URL $url', (d) {
        _field(_field(_first(d), 'selected'), 'source')['archive_url'] = url;
      }, 'branded.archive_url_invalid');
    }

    rejects(
      'all fields agreeing on latest.zip still fail',
      (d) {
        final entry = _first(d);
        final source = _field(_field(entry, 'selected'), 'source');
        source
          ..['release'] = 'latest'
          ..['archive_filename'] = 'latest.zip'
          ..['archive_url'] =
              'https://fdc.nal.usda.gov/fdc-datasets/latest.zip';
        final reviewed = _field(
          _field(entry, 'source_review'),
          'reviewed_archive',
        );
        reviewed
          ..['release'] = 'latest'
          ..['archive_filename'] = 'latest.zip'
          ..['archive_url'] = source['archive_url'];
      },
      'branded.release_noncanonical',
    );
    rejects(
      'filename release differs from selected release',
      (d) {
        final source = _field(_field(_first(d), 'selected'), 'source');
        source['archive_filename'] =
            'FoodData_Central_branded_food_json_2026-05.zip';
      },
      'branded.archive_release_mismatch',
      schemaInvalid: false,
    );
    rejects(
      'URL basename differs from filename',
      (d) {
        final source = _field(_field(_first(d), 'selected'), 'source');
        source['archive_url'] =
            'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_branded_food_json_2026-05.zip';
      },
      'branded.archive_url_filename_mismatch',
      schemaInvalid: false,
    );
    rejects(
      'selected release month differs from archive',
      (d) {
        _field(_field(_first(d), 'selected'), 'source')['release_date'] =
            '2026-05';
      },
      'branded.selected_record_release_mismatch',
      schemaInvalid: false,
    );
    rejects(
      'record locator must use Branded root',
      (d) {
        _field(
          _field(_field(_first(d), 'selected'), 'source'),
          'record',
        )['record_pointer'] = '/FoundationFoods/41';
      },
      'branded.record_locator_mismatch',
      schemaInvalid: false,
    );
    for (final field in [
      'archive_filename',
      'archive_bytes',
      'release',
      'json_root',
      'record_pointer',
      'archive_sha256',
    ]) {
      rejects(
        'reviewed archive must bind $field',
        (d) {
          _field(
            _field(_first(d), 'source_review'),
            'reviewed_archive',
          ).remove(field);
        },
        field == 'archive_sha256'
            ? 'schema.invalid'
            : 'branded.reviewed_archive_mismatch',
        schemaInvalid: field == 'archive_sha256',
      );
    }
    rejects(
      'changed source archive hash fails independent review binding',
      (d) {
        _field(_field(_first(d), 'selected'), 'source')['archive_sha256'] =
            '1111111111111111111111111111111111111111111111111111111111111111';
      },
      'review.archive_mismatch',
      schemaInvalid: false,
    );
    rejects(
      'changed source archive byte size fails independent review binding',
      (d) {
        _field(_field(_first(d), 'selected'), 'source')['archive_bytes'] =
            123457;
      },
      'branded.reviewed_archive_mismatch',
      schemaInvalid: false,
    );
    rejects('generic-food proxy fails even with canonical archive', (d) {
      _field(_field(_first(d), 'selected'), 'source')['generic_proxy'] = true;
    }, 'schema.invalid');
    for (final field in [
      'brand_owner',
      'brand_name',
      'product_description',
      'product_code',
    ]) {
      rejects('Branded identity cannot omit $field', (d) {
        _field(_field(_first(d), 'selected'), 'source').remove(field);
      }, 'schema.invalid');
    }
    rejects('Branded identity cannot drop brand retention', (d) {
      _field(_field(_first(d), 'selected'), 'source')['brand_retained'] = false;
    }, 'schema.invalid');

    for (final (name, mutate, code)
        in <(String, void Function(Map<String, Object?>), String)>[
          (
            'latest',
            (d) => _field(
              _field(_first(d), 'selected'),
              'source',
            )['archive_filename'] = 'latest.zip',
            'branded.archive_filename_unqualified',
          ),
          (
            'all fields agree on latest',
            (d) {
              final entry = _first(d);
              final source = _field(_field(entry, 'selected'), 'source');
              source
                ..['release'] = 'latest'
                ..['archive_filename'] = 'latest.zip'
                ..['archive_url'] =
                    'https://fdc.nal.usda.gov/fdc-datasets/latest.zip';
              _field(_field(entry, 'source_review'), 'reviewed_archive')
                ..['release'] = 'latest'
                ..['archive_filename'] = 'latest.zip'
                ..['archive_url'] = source['archive_url'];
            },
            'branded.release_noncanonical',
          ),
          (
            'calendar',
            (d) => _field(_field(_first(d), 'selected'), 'source')['release'] =
                '2026-02-29',
            'branded.release_calendar_invalid',
          ),
          (
            'release mismatch',
            (d) =>
                _field(
                      _field(_first(d), 'selected'),
                      'source',
                    )['archive_filename'] =
                    'FoodData_Central_branded_food_json_2026-05.zip',
            'branded.archive_release_mismatch',
          ),
          (
            'URL mismatch',
            (
              d,
            ) => _field(_field(_first(d), 'selected'), 'source')['archive_url'] =
                'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_branded_food_json_2026-05.zip',
            'branded.archive_url_filename_mismatch',
          ),
          (
            'wrong family',
            (d) =>
                _field(
                      _field(_first(d), 'selected'),
                      'source',
                    )['archive_filename'] =
                    'FoodData_Central_survey_food_json_2026-04.zip',
            'branded.archive_family_mismatch',
          ),
          (
            'generic proxy',
            (d) => _field(
              _field(_first(d), 'selected'),
              'source',
            )['generic_proxy'] = true,
            'schema.invalid',
          ),
        ]) {
      test('CLI rejects Branded $name with exit 1', () async {
        final fixture = _brandedFixture('2026-04');
        final document = _copy(fixture.document);
        mutate(document);
        final result = await _runCli(fixture.candidateRaw, document);
        expect(result.exitCode, 1);
        expect(result.stdout, contains(code));
      });
    }
  });

  test(
    'TEST ONLY SR Legacy v2 source remains valid through schema and CLI',
    () async {
      final document = _copy(valid);
      final entry = _first(document);
      final selected = _field(entry, 'selected');
      final source = _field(selected, 'source');
      source
        ..['family'] = 'usda_sr_legacy'
        ..['release'] = 'April 2018'
        ..['release_date'] = '2018-04'
        ..['archive_url'] =
            'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_sr_legacy_food_json_2018-04.zip'
        ..['archive_filename'] =
            'FoodData_Central_sr_legacy_food_json_2018-04.zip'
        ..['archive_bytes'] = 13456312
        ..['archive_sha256'] =
            '0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef'
        ..['json_root'] = 'SRLegacyFoods';
      _field(source, 'record')['record_pointer'] = '/SRLegacyFoods/41';
      selected['dataset_type'] = 'SR Legacy';
      for (final field in ['preparation', 'edible_basis']) {
        _field(entry, field)['record_locator'] =
            '/SRLegacyFoods/41/description';
      }
      for (final row in _items(_field(entry, 'nutrient_presence'), 'rows')) {
        (row as Map)['record_locator'] = (row['record_locator'] as String)
            .replaceFirst('/FoundationFoods/', '/SRLegacyFoods/');
      }
      final reviewed = _field(
        _field(entry, 'source_review'),
        'reviewed_archive',
      );
      reviewed
        ..['archive_url'] = source['archive_url']
        ..['archive_sha256'] = source['archive_sha256'];
      JsonSchema.fromJson(jsonDecode(_schemas()['source']!)).validate(document);
      expect(_check([raw], document).isValid, isTrue);
      final result = await _runCli(raw, document);
      expect(result.exitCode, 0);
    },
  );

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
    'exact preparation needs record support',
    (d) => _field(_first(d), 'preparation').remove('record_support'),
    'record_support.required',
  );
  rejectedSchemaValid(
    'exact edible basis needs record support',
    (d) => _field(_first(d), 'edible_basis').remove('record_support'),
    'record_support.required',
  );
  rejectedSchemaValid(
    'support cannot bind another selected FDC record',
    (d) =>
        (_items(_field(_first(d), 'preparation'), 'record_support').first
                as Map)['selected_fdc_id'] =
            '999999999999',
    'record_support.record_mismatch',
  );
  rejectedSchemaValid(
    'support cannot survive a changed authoritative description',
    (d) =>
        _field(
              _field(_field(_first(d), 'selected'), 'source'),
              'record',
            )['exact_description'] =
            'TEST ONLY changed preparation; TEST ONLY edible material',
    'record_support.record_mismatch',
  );
  rejectedSchemaValid(
    'support copied from a rejected alternative is not selected evidence',
    (d) =>
        (_items(_field(_first(d), 'preparation'), 'record_support').first
                as Map)['supporting_text'] =
            'TEST ONLY wrong preparation',
    'record_support.text_mismatch',
  );
  rejectedSchemaValid(
    'fabricated material excerpt absent from selected description is rejected',
    (d) {
      final edible = _field(_first(d), 'edible_basis');
      _items(edible, 'excluded_materials').add('cooking liquid excluded');
      final record = _field(
        _field(_field(_first(d), 'selected'), 'source'),
        'record',
      );
      _items(edible, 'record_support').add(
        _recordSupport(
          record['fdc_id'] as String,
          record['exact_description'] as String,
          'excluded_material',
          'cooking liquid excluded',
        ),
      );
    },
    'record_support.text_mismatch',
  );
  for (final field in ['included_materials', 'excluded_materials']) {
    rejectedSchemaValid(
      'exact $field needs its own record support',
      (d) {
        _items(
          _field(_first(d), 'edible_basis'),
          field,
        ).add('TEST ONLY preparation');
      },
      'record_support.assertion_uncovered',
    );
  }
  rejectedSchemaValid(
    'generic cooked excerpt cannot cover an excluded material',
    (d) {
      final entry = _first(d);
      final edible = _field(entry, 'edible_basis');
      final record = _field(
        _field(_field(entry, 'selected'), 'source'),
        'record',
      );
      record['exact_description'] = '${record['exact_description']}; cooked';
      for (final field in ['preparation', 'edible_basis']) {
        for (final support in _items(_field(entry, field), 'record_support')) {
          (support as Map)['record_description'] = record['exact_description'];
        }
      }
      _items(edible, 'excluded_materials').add('cooking liquid excluded');
      _items(edible, 'record_support').add(
        _recordSupport(
          record['fdc_id'] as String,
          record['exact_description'] as String,
          'excluded_material',
          'cooked',
        ),
      );
    },
    'record_support.assertion_uncovered',
  );
  for (final (name, excerpt) in <(String, String)>[
    ('case', 'TEST only preparation'),
    ('punctuation', 'TEST ONLY preparation.'),
    ('whitespace', 'TEST  ONLY preparation'),
  ]) {
    rejectedSchemaValid('record excerpt rejects $name difference', (d) {
      (_items(_field(_first(d), 'preparation'), 'record_support').first
              as Map)['supporting_text'] =
          excerpt;
    }, 'record_support.text_mismatch');
  }
  test('record excerpt rejects Unicode-composition difference', () {
    final candidate = _candidate(41)
      ..['preparation_requirement'] = 'TEST ONLY café preparation';
    final candidateRaw = jsonEncode(candidate);
    final document = _document([_entry(41, candidateRaw)]);
    final entry = _first(document);
    final record = _field(
      _field(_field(entry, 'selected'), 'source'),
      'record',
    );
    record['exact_description'] =
        'TEST ONLY café preparation; TEST ONLY edible material';
    final preparation = _field(entry, 'preparation')
      ..['candidate_required'] = 'TEST ONLY café preparation'
      ..['selected_record'] = 'TEST ONLY café preparation';
    final support = (_items(preparation, 'record_support').first as Map);
    support['record_description'] = record['exact_description'];
    support['supporting_text'] = 'TEST ONLY cafe\u0301 preparation';
    for (final edibleSupport in _items(
      _field(entry, 'edible_basis'),
      'record_support',
    )) {
      (edibleSupport as Map)['record_description'] =
          record['exact_description'];
    }
    final report = _check([candidateRaw], document);
    expect(_codes(report), contains('record_support.text_mismatch'));
    _expectPathsResolve(report, [jsonDecode(candidateRaw)], [document]);
  });
  test('unknown support field is rejected by the closed schema', () {
    final document = _copy(valid);
    (_items(_field(_first(document), 'preparation'), 'record_support').first
            as Map)['field'] =
        'candidate_required';
    expect(_codes(_check([raw], document)), contains('schema.invalid'));
  });
  test(
    'unsupported exact claim exits 1 with a resolving CLI diagnostic',
    () async {
      final document = _copy(valid);
      _field(_first(document), 'preparation').remove('record_support');
      final report = _check([raw], document);
      expect(_codes(report), contains('record_support.required'));
      _expectPathsResolve(report, [jsonDecode(raw)], [document]);
      final result = await _runCli(raw, document);
      expect(result.exitCode, 1);
      expect(result.stdout, contains('record_support.required'));
      expect(
        result.stdout,
        contains('/sources/0/entries/0/preparation/disposition'),
      );
    },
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
  test('CLI missing valued option exits 64 before validation', () async {
    final result = await _runCli(raw, valid, extra: ['--source-selection']);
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
  for (final field in ['preparation', 'edible_basis']) {
    final claim = _field(entry, field);
    claim
      ..['selected_record'] = 'unspecified'
      ..['disposition'] = 'acceptable_unspecified'
      ..['evidence'] = 'TEST ONLY selected record unspecified.';
    claim.remove('record_support');
  }
  _field(entry, 'edible_basis')
    ..['included_materials'] = <String>[]
    ..['unspecified_states'] = ['TEST ONLY edible material unspecified'];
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
