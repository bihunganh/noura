import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

const _research = '../../data/food_catalog/research/expansion_v1';
const _candidatePath = '$_research/candidate_spec.batch_01.json';
const _ledgerPath = '$_research/source_selection.batch_01.json';
const _foundationName = 'FoodData_Central_foundation_food_json_2026-04-30.zip';
const _foundationSha =
    '186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a';
const _srName = 'FoodData_Central_sr_legacy_food_json_2018-04.zip';
const _srSha =
    '0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef';
const _ownerReviewTimestamp = '2026-10-11T17:40:00Z';
const _acceptedScope =
    'Owner source-selection acceptance only; no nutrient amounts, energy selection, aliases, portions, manifest population, import, deployment, or Supabase access.';

const _expectedRiskCodes = <int, Set<String>>{
  41: {'water.uptake', 'liquid.exclusion'},
  42: {'water.uptake', 'liquid.exclusion'},
  43: {'skin.trim', 'added.fat'},
  44: {'energy.dual_identifiers', 'kernel.skin', 'portion.unspecified'},
  45: {'energy.dual_identifiers', 'calyx.trim', 'portion.unspecified'},
  46: {'cultivar.unspecified', 'trim.unspecified'},
  47: {'color.scope', 'trim.unspecified'},
  48: {'formulation.unspecified', 'origin.unspecified', 'rind.unspecified'},
  49: {'filling.unspecified', 'butter.percentage', 'portion.unspecified'},
  50: {'formulation.unspecified', 'portion.unspecified'},
};

const _selected =
    <
      int,
      ({
        String id,
        String description,
        String date,
        String pointer,
        String type,
      })
    >{
      41: (
        id: '172421',
        description: 'Lentils, mature seeds, cooked, boiled, without salt',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/4909',
        type: 'SR Legacy',
      ),
      42: (
        id: '173757',
        description:
            'Chickpeas (garbanzo beans, bengal gram), mature seeds, cooked, boiled, without salt',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/6245',
        type: 'SR Legacy',
      ),
      43: (
        id: '171956',
        description: 'Fish, cod, Atlantic, cooked, dry heat',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/4444',
        type: 'SR Legacy',
      ),
      44: (
        id: '2346393',
        description: 'Nuts, almonds, whole, raw',
        date: '2022-10-28',
        pointer: '/FoundationFoods/186',
        type: 'Foundation',
      ),
      45: (
        id: '2346409',
        description: 'Strawberries, raw',
        date: '2022-10-28',
        pointer: '/FoundationFoods/202',
        type: 'Foundation',
      ),
      46: (
        id: '169291',
        description: 'Squash, summer, zucchini, includes skin, raw',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/1779',
        type: 'SR Legacy',
      ),
      47: (
        id: '170108',
        description: 'Peppers, sweet, red, raw',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/2596',
        type: 'SR Legacy',
      ),
      48: (
        id: '328637',
        description: 'Cheese, cheddar',
        date: '2019-04-01',
        pointer: '/FoundationFoods/20',
        type: 'Foundation',
      ),
      49: (
        id: '174987',
        description: 'Croissants, butter',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/7475',
        type: 'SR Legacy',
      ),
      50: (
        id: '174967',
        description: 'Cookies, shortbread, commercially prepared, plain',
        date: '2019-04-01',
        pointer: '/SRLegacyFoods/7455',
        type: 'SR Legacy',
      ),
    };

const _rejected = <int, Map<String, String>>{
  41: {
    '172420': 'Lentils, raw',
    '175254': 'Lentils, mature seeds, cooked, boiled, with salt',
    '2644283': 'Lentils, dry',
  },
  42: {
    '173756': 'Chickpeas (garbanzo beans, bengal gram), mature seeds, raw',
    '173799':
        'Chickpeas (garbanzo beans, bengal gram), mature seeds, cooked, boiled, with salt',
    '173800':
        'Chickpeas (garbanzo beans, bengal gram), mature seeds, canned, drained solids',
    '2644288':
        'Chickpeas (garbanzo beans, bengal gram), canned, sodium added, drained and rinsed',
  },
  43: {
    '171955': 'Fish, cod, Atlantic, raw',
    '2684444': 'Fish, cod, Atlantic, wild caught, raw',
    '174189': 'Fish, cod, Atlantic, canned, solids and liquid',
  },
  44: {
    '323294': 'Nuts, almonds, dry roasted, with salt added',
    '170568': 'Nuts, almonds, blanched',
    '168596': 'Nuts, almonds, dry roasted, with salt added',
  },
  45: {
    '167762': 'Strawberries, raw',
    '168173':
        "Strawberries, frozen, unsweetened (Includes foods for USDA's Food Distribution Program)",
    '168172': 'Strawberries, canned, heavy syrup pack, solids and liquids',
  },
  46: {
    '169292':
        'Squash, summer, zucchini, includes skin, cooked, boiled, drained, without salt',
    '168469': 'Squash, summer, zucchini, includes skin, frozen, unprepared',
    '168471': 'Squash, summer, zucchini, italian style, canned',
  },
  47: {
    '170110': 'Peppers, sweet, red, cooked, boiled, drained, without salt',
    '168547': 'Peppers, sweet, red, frozen, chopped, unprepared',
    '168546': 'Peppers, sweet, red, canned, solids and liquids',
  },
  48: {
    '173414':
        "Cheese, cheddar (Includes foods for USDA's Food Distribution Program)",
    '171292':
        "Cheese, cheddar, reduced fat (Includes foods for USDA's Food Distribution Program)",
    '171295': 'Cheese, cheddar, nonfat or fat free',
    '170899': 'Cheese, cheddar, sharp, sliced',
  },
  49: {'174988': 'Croissants, apple', '174989': 'Croissants, cheese'},
  50: {
    '174087': 'Cookies, shortbread, reduced fat',
    '174968': 'Cookies, shortbread, commercially prepared, pecan',
  },
};

Map<String, Object?> _object(Object? value) =>
    (value as Map).cast<String, Object?>();
List<Object?> _list(Object? value) => (value as List).cast<Object?>();

void _assertConservativePendingEdibleBasis(Map<String, Object?> edible) {
  expect(edible['selected_record'], 'unspecified');
  expect(edible['disposition'], 'acceptable_unspecified');
  expect(_list(edible['included_materials']), isEmpty);
  expect(_list(edible['excluded_materials']), isEmpty);
  expect(_list(edible['unspecified_states']), isNotEmpty);
  expect(edible['evidence'], contains('selected record unspecified'));
  expect(edible['household_portion_used'], false);
}

void _assertNoAmountFields(Object? value) {
  const forbidden = {
    'amount',
    'value',
    'amount_lexeme',
    'canonical_amount',
    'converted_nutrient',
    'converted_value',
    'nutrient_amount',
    'selected_energy_id',
    'canonical_energy_id',
    'energy_selection',
    'energy_amount',
    'aliases',
    'portions',
    'manifest_item',
    'recipe',
    'formulation',
    'deployment',
    'supabase',
    'manufacturer_label',
  };
  if (value is Map) {
    for (final entry in value.entries) {
      expect(forbidden, isNot(contains(entry.key)));
      _assertNoAmountFields(entry.value);
    }
  } else if (value is List) {
    for (final item in value) {
      _assertNoAmountFields(item);
    }
  }
}

void main() {
  final candidateBytes = File(_candidatePath).readAsBytesSync();
  final candidateRaw = utf8.decode(candidateBytes);
  final candidateList = _list(jsonDecode(candidateRaw)).map(_object).toList();
  final ledgerRaw = File(_ledgerPath).readAsStringSync();
  final ledger = _object(jsonDecode(ledgerRaw));
  final entries = _list(ledger['entries']).map(_object).toList();

  void assertAcceptedProductionBatch(Map<String, Object?> document) {
    final sourceEntries = _list(document['entries']).map(_object).toList();
    expect(sourceEntries, hasLength(10));
    final batchReview = _object(document['document_review']);
    expect(batchReview['status'], 'accepted');
    expect(batchReview['reviewer_role'], 'project_owner');
    expect(batchReview['reviewed_at'], _ownerReviewTimestamp);
    expect(batchReview['expected_candidate_ids'], [
      for (var n = 41; n <= 50; n++) 'c$n',
    ]);
    expect(batchReview['complete'], true);
    expect(batchReview['cross_entry_unique'], true);
    expect(
      batchReview['rationale'],
      contains('downstream approvals remain separate'),
    );
    expect(_object(document['approval_limits']).values.toSet(), {false});
    for (var index = 0; index < sourceEntries.length; index++) {
      final number = index + 41;
      final entry = sourceEntries[index];
      final binding = _object(entry['candidate_binding']);
      final selected = _object(entry['selected']);
      final source = _object(selected['source']);
      final record = _object(source['record']);
      final review = _object(entry['source_review']);
      final expected = _selected[number]!;
      expect(binding['candidate_id'], 'c$number');
      expect(binding['candidate_number'], number);
      expect(binding['proposed_key'], 'starter-v1-c$number');
      expect(
        binding['candidate_identity'],
        candidateList[index]['proposed_identity'],
      );
      expect(record['fdc_id'], expected.id);
      expect(record['exact_description'], expected.description);
      expect(record['publication_date'], expected.date);
      expect(record['record_pointer'], expected.pointer);
      expect(selected['dataset_type'], expected.type);
      expect(
        source['archive_sha256'],
        expected.type == 'Foundation' ? _foundationSha : _srSha,
      );
      expect(
        source['archive_url'],
        'https://fdc.nal.usda.gov/fdc-datasets/${source['archive_filename']}',
      );
      expect(review['status'], 'accepted');
      expect(review['reviewer_role'], 'project_owner');
      expect(review['reviewed_at'], _ownerReviewTimestamp);
      expect(review['evidence_scope'], _acceptedScope);
      expect(review['rationale'], contains('unresolved risks'));
      expect(review['reviewed_archive'], {
        'archive_url': source['archive_url'],
        'archive_sha256': source['archive_sha256'],
        'record_fdc_id': record['fdc_id'],
      });
      expect(review['reviewed_candidate'], {
        'candidate_id': binding['candidate_id'],
        'proposed_key': binding['proposed_key'],
        'candidate_document_id': binding['candidate_document_id'],
      });
      for (final field in ['preparation', 'edible_basis']) {
        final disposition = _object(entry[field]);
        expect(disposition['disposition'], 'acceptable_unspecified');
        expect(disposition['selected_record'], 'unspecified');
        expect(disposition, isNot(contains('record_support')));
      }
      final edible = _object(entry['edible_basis']);
      expect(_list(edible['included_materials']), isEmpty);
      expect(_list(edible['excluded_materials']), isEmpty);
      final risks = _list(
        _object(entry['risk_review'])['risks'],
      ).map(_object).toList();
      expect(
        risks.map((risk) => risk['code']).toSet(),
        _expectedRiskCodes[number],
      );
      for (final risk in risks) {
        expect(risk['status'], 'unresolved');
      }
      expect(_object(entry['nutrient_presence'])['values_approved'], false);
    }
    _assertNoAmountFields(document);
  }

  test(
    'real candidate and v2 schemas and reusable validator accept the owner-reviewed batch',
    () {
      final candidateSchema = File(
        '$_research/candidate_spec.v1.schema.json',
      ).readAsStringSync();
      final sourceSchema = File(
        '$_research/source_selection.v2.schema.json',
      ).readAsStringSync();
      final schemas = {
        'candidate': candidateSchema,
        'source': sourceSchema,
        'recipe': File(
          '$_research/recipe_evidence.v1.schema.json',
        ).readAsStringSync(),
        'manufacturer': File(
          '$_research/manufacturer_label_evidence.v1.schema.json',
        ).readAsStringSync(),
      };
      for (final candidate in candidateList) {
        JsonSchema.fromJson(jsonDecode(candidateSchema)).validate(candidate);
      }
      JsonSchema.fromJson(jsonDecode(sourceSchema)).validate(ledger);
      final report = const ExpansionResearchContractValidator().validate(
        candidateDocuments: [candidateRaw],
        sourceSelectionDocuments: [ledgerRaw],
        schemaDocuments: schemas,
      );
      expect(report.diagnostics, isEmpty);
    },
  );

  test(
    'all ten candidate, record, archive, and nutrient-presence bindings are exact',
    () {
      expect(ledger['format'], 'noura.expansion_source_selection_batch');
      expect(ledger['format_version'], 2);
      expect(ledger['contract_version'], 'source-selection-v2');
      expect(ledger['batch_id'], 'batch_01');
      expect(entries, hasLength(10));
      final candidateHash = 'sha256:${sha256.convert(candidateBytes)}';
      final seenIds = <String>{};
      final seenNumbers = <int>{};
      final seenKeys = <String>{};
      final seenFdcIds = <String>{};
      for (var index = 0; index < entries.length; index++) {
        final number = index + 41;
        final entry = entries[index];
        final candidate = candidateList[index];
        final binding = _object(entry['candidate_binding']);
        final selected = _object(entry['selected']);
        final source = _object(selected['source']);
        final record = _object(source['record']);
        final expected = _selected[number]!;
        expect(binding['candidate_id'], 'c$number');
        expect(binding['candidate_number'], number);
        expect(binding['proposed_key'], 'starter-v1-c$number');
        expect(
          binding['coverage_group'],
          number <= 47 ? 'fitness_basic' : 'western',
        );
        expect(binding['candidate_identity'], candidate['proposed_identity']);
        expect(binding['candidate_document_id'], candidateHash);
        expect(binding['candidate_format_version'], 1);
        final candidateReview = _object(candidate['independent_review']);
        expect(binding['candidate_review'], {
          'status': candidateReview['status'],
          'reviewer_role': candidateReview['reviewer_role'],
          'reviewed_at': candidateReview['reviewed_at'],
        });
        expect(seenIds.add(binding['candidate_id'] as String), isTrue);
        expect(seenNumbers.add(number), isTrue);
        expect(seenKeys.add(binding['proposed_key'] as String), isTrue);
        expect(record['fdc_id'], expected.id);
        expect(record['exact_description'], expected.description);
        expect(record['publication_date'], expected.date);
        expect(record['record_pointer'], expected.pointer);
        expect(seenFdcIds.add(expected.id), isTrue);
        expect(selected['dataset_type'], expected.type);
        expect(selected['food_class'], 'FinalFood');
        final foundation = expected.type == 'Foundation';
        expect(
          source['family'],
          foundation ? 'usda_foundation' : 'usda_sr_legacy',
        );
        expect(source['release'], foundation ? 'April 2026' : 'April 2018');
        expect(source['release_date'], foundation ? '2026-04' : '2018-04');
        expect(
          source['archive_filename'],
          foundation ? _foundationName : _srName,
        );
        expect(source['archive_bytes'], foundation ? 469303 : 13456312);
        expect(source['archive_sha256'], foundation ? _foundationSha : _srSha);
        expect(
          source['json_root'],
          foundation ? 'FoundationFoods' : 'SRLegacyFoods',
        );
        expect(
          source['archive_url'],
          'https://fdc.nal.usda.gov/fdc-datasets/${source['archive_filename']}',
        );
        expect(source['retrieved_on'], ledger['retrieved_on']);
        expect(
          _object(source['license_review'])['decision'],
          'public_domain_approved',
        );
        final presence = _object(entry['nutrient_presence']);
        final rows = _list(presence['rows']).map(_object).toList();
        expect(
          rows.map((r) => r['nutrient_id']).toSet(),
          number == 44 || number == 45
              ? {'1003', '1004', '1005', '2047', '2048'}
              : {'1003', '1004', '1005', '1008'},
        );
        expect(
          presence['energy_row_set'],
          number == 44 || number == 45 ? '2047_and_2048' : '1008_only',
        );
        expect(presence['values_approved'], false);
        expect(
          rows.map((r) => r['food_nutrient_row_id']).toSet(),
          hasLength(rows.length),
        );
        for (final row in rows) {
          expect(row['presence_state'], 'present');
          expect(
            row['record_locator'],
            startsWith('${expected.pointer}/foodNutrients/'),
          );
          expect(row['unit'], row['role'] == 'energy' ? 'kcal' : 'g');
          expect(
            row['eligible_energy'],
            row['role'] == 'energy' ? 'eligible' : 'not_applicable',
          );
        }
      }
      expect(seenIds, {for (var n = 41; n <= 50; n++) 'c$n'});
      expect(seenFdcIds, hasLength(10));
      final starterIds = <String>{};
      for (final file in Directory(
        '../../data/food_catalog/research/starter_v1',
      ).listSync().whereType<File>()) {
        if (!RegExp(
          r'^source_selection\.batch_[0-9]+\.json$',
        ).hasMatch(file.uri.pathSegments.last)) {
          continue;
        }
        final starter = _object(jsonDecode(file.readAsStringSync()));
        for (final item in _list(starter['selections']).map(_object)) {
          starterIds.add(item['selected_fdc_id'] as String);
        }
      }
      expect(starterIds, hasLength(40));
      expect(seenFdcIds.intersection(starterIds), isEmpty);
    },
  );

  test(
    'rejected alternatives, material dispositions, and unresolved risks remain explicit',
    () {
      final rejectedIds = <String>{};
      final selectedIds = _selected.values.map((value) => value.id).toSet();
      for (var index = 0; index < entries.length; index++) {
        final number = index + 41;
        final entry = entries[index];
        final candidate = candidateList[index];
        final expectedRecord = _selected[number]!;
        final alternatives = _list(
          entry['rejected_alternatives'],
        ).map(_object).toList();
        final expectedAlternatives = _rejected[number]!;
        expect(alternatives, hasLength(expectedAlternatives.length));
        for (final alt in alternatives) {
          final id = alt['fdc_id'] as String;
          expect(expectedAlternatives[id], alt['exact_description']);
          expect(alt['identifier'], 'fdc:$id');
          expect(
            alt['record_locator'],
            startsWith(
              alt['source_family'] == 'usda_foundation'
                  ? '/FoundationFoods/'
                  : '/SRLegacyFoods/',
            ),
          );
          expect(alt['reason_code'], isNot('other'));
          expect(_list(alt['mismatch_fields']), isNotEmpty);
          expect((alt['disposition'] as String).isNotEmpty, isTrue);
          expect(rejectedIds.add(id), isTrue);
        }
        final search = _object(entry['rejection_search']);
        expect(
          _list(search['searched_families']),
          contains(_object(_object(entry['selected'])['source'])['family']),
        );
        expect(search['empty_explanation'], isNull);
        for (final field in ['preparation', 'edible_basis']) {
          final disposition = _object(entry[field]);
          expect(
            disposition['candidate_required'],
            candidate[field == 'preparation'
                ? 'preparation_requirement'
                : 'edible_basis_requirement'],
          );
          expect(disposition['selected_record'], 'unspecified');
          expect(disposition['disposition'], 'acceptable_unspecified');
          expect(
            disposition['evidence'],
            contains('selected record unspecified'),
          );
          expect(
            disposition['record_locator'],
            '${expectedRecord.pointer}/description',
          );
          expect(
            (disposition['evidence'] as String),
            contains(expectedRecord.description),
          );
        }
        final edible = _object(entry['edible_basis']);
        _assertConservativePendingEdibleBasis(edible);
        expect(_list(entry['qualifiers']), isNotEmpty);
        final risks = _list(
          _object(entry['risk_review'])['risks'],
        ).map(_object).toList();
        expect(risks, isNotEmpty);
        for (final risk in risks) {
          expect(risk['status'], 'unresolved');
          expect(risk['required_later_disposition'], isNotEmpty);
        }
      }
      expect(rejectedIds, hasLength(30));
      expect(rejectedIds.intersection(selectedIds), isEmpty);
      for (final number in [44, 45]) {
        final risks = _list(
          _object(entries[number - 41]['risk_review'])['risks'],
        ).map(_object).toList();
        expect(
          risks.any((risk) => risk['code'] == 'energy.dual_identifiers'),
          isTrue,
        );
      }
      for (final number in [41, 42]) {
        final entry = entries[number - 41];
        final edible = _object(entry['edible_basis']);
        final unknowns = _list(edible['unspecified_states']).join(' ');
        expect(unknowns, contains('cooking-liquid'));
        expect(unknowns, contains('drainage'));
        expect(unknowns, contains('yield'));
        expect(
          _list(_object(entry['risk_review'])['risks'])
              .map(_object)
              .any(
                (risk) =>
                    risk['code'] == 'liquid.exclusion' &&
                    risk['status'] == 'unresolved',
              ),
          isTrue,
        );
        expect(edible['evidence'], isNot(contains('liquid excluded')));
        expect(edible['evidence'], isNot(contains('drained')));
        expect(edible['evidence'], isNot(contains('cup')));
      }
      expect(
        _object(entries[5]['edible_basis'])['evidence'],
        contains('Skin inclusion is supported'),
      );
    },
  );

  test(
    'production validator and CLI reject reverted exact liquid exclusions',
    () async {
      final schemaDocuments = {
        'candidate': File(
          '$_research/candidate_spec.v1.schema.json',
        ).readAsStringSync(),
        'source': File(
          '$_research/source_selection.v2.schema.json',
        ).readAsStringSync(),
        'recipe': File(
          '$_research/recipe_evidence.v1.schema.json',
        ).readAsStringSync(),
        'manufacturer': File(
          '$_research/manufacturer_label_evidence.v1.schema.json',
        ).readAsStringSync(),
      };
      for (final number in [41, 42]) {
        final reverted = _object(jsonDecode(ledgerRaw));
        final entry = _object(_list(reverted['entries'])[number - 41]);
        final edible = _object(entry['edible_basis']);
        edible['selected_record'] = edible['candidate_required'];
        edible['disposition'] = 'exact_match';
        edible['excluded_materials'] = ['separate cooking liquid'];
        edible['unspecified_states'] = <String>[];
        JsonSchema.fromJson(
          jsonDecode(schemaDocuments['source']!),
        ).validate(reverted);
        final report = const ExpansionResearchContractValidator().validate(
          candidateDocuments: [candidateRaw],
          sourceSelectionDocuments: [jsonEncode(reverted)],
          schemaDocuments: schemaDocuments,
        );
        expect(
          report.diagnostics.map((diagnostic) => diagnostic.code),
          contains('record_support.required'),
          reason: 'c$number must fail the reusable validator',
        );
        final pointer =
            '/sources/0/entries/${number - 41}/edible_basis/disposition';
        expect(
          report.diagnostics
              .where((d) => d.code == 'record_support.required')
              .single
              .path,
          pointer,
        );
        final directory = Directory.systemTemp.createTempSync(
          'noura_exact_source_test_',
        );
        try {
          final sourceFile = File(
            directory.uri.resolve('source.json').toFilePath(),
          );
          sourceFile.writeAsStringSync(jsonEncode(reverted));
          final result = await Process.run('dart', [
            'run',
            'bin/validate_expansion_research_contract.dart',
            '--candidate',
            _candidatePath,
            '--source-selection',
            sourceFile.path,
            '--candidate-schema',
            '$_research/candidate_spec.v1.schema.json',
            '--source-schema',
            '$_research/source_selection.v2.schema.json',
            '--recipe-schema',
            '$_research/recipe_evidence.v1.schema.json',
            '--manufacturer-schema',
            '$_research/manufacturer_label_evidence.v1.schema.json',
          ]);
          expect(result.exitCode, 1, reason: 'c$number CLI must reject');
          expect(result.stdout, contains('record_support.required'));
          expect(result.stdout, contains(pointer));
        } finally {
          directory.deleteSync(recursive: true);
        }
      }
    },
  );

  test('source and batch reviews are accepted for source selection only', () {
    assertAcceptedProductionBatch(ledger);
    for (final entry in entries) {
      expect(entry, isNot(contains('branded_exact_identity')));
    }
    expect(ledgerRaw, isNot(contains('latest.zip')));
    expect(ledgerRaw, isNot(contains('file://')));
    expect(ledgerRaw, isNot(contains(r'C:\')));
  });

  void productionReject(
    String name,
    void Function(Map<String, Object?>) mutate,
  ) {
    test(name, () {
      final changed = _object(jsonDecode(ledgerRaw));
      mutate(changed);
      expect(
        () => assertAcceptedProductionBatch(changed),
        throwsA(isA<TestFailure>()),
      );
    });
  }

  productionReject('accepted source cannot use another reviewer role', (d) {
    _object(_list(d['entries']).first)['source_review'] = {
      ..._object(_object(_list(d['entries']).first)['source_review']),
      'reviewer_role': 'source_researcher',
    };
  });
  productionReject('accepted source cannot use a different timestamp', (d) {
    _object(
      _object(_list(d['entries']).first)['source_review'],
    )['reviewed_at'] = '2026-10-11T17:40:01Z';
  });
  productionReject('accepted source cannot change selected description', (d) {
    final entry = _object(_list(d['entries']).first);
    _object(
      _object(_object(entry['selected'])['source'])['record'],
    )['exact_description'] = 'TEST ONLY altered selected description';
  });
  productionReject('accepted source cannot remove an unresolved risk', (d) {
    final entry = _object(_list(d['entries']).first);
    _list(_object(entry['risk_review'])['risks']).removeLast();
  });
  productionReject('accepted source cannot claim exact edible basis', (d) {
    final entry = _object(_list(d['entries']).first);
    _object(entry['edible_basis'])['disposition'] = 'exact_match';
  });
  productionReject('accepted source cannot widen approval scope', (d) {
    final entry = _object(_list(d['entries']).first);
    _object(entry['source_review'])['evidence_scope'] =
        'Source and nutrient amounts approved.';
  });

  test('reusable validator rejects invalid accepted lifecycle mutations', () {
    final schemaDocuments = {
      'candidate': File(
        '$_research/candidate_spec.v1.schema.json',
      ).readAsStringSync(),
      'source': File(
        '$_research/source_selection.v2.schema.json',
      ).readAsStringSync(),
      'recipe': File(
        '$_research/recipe_evidence.v1.schema.json',
      ).readAsStringSync(),
      'manufacturer': File(
        '$_research/manufacturer_label_evidence.v1.schema.json',
      ).readAsStringSync(),
    };
    void reject(
      String name,
      void Function(Map<String, Object?>) mutate,
      String code,
    ) {
      final changed = _object(jsonDecode(ledgerRaw));
      mutate(changed);
      final report = const ExpansionResearchContractValidator().validate(
        candidateDocuments: [candidateRaw],
        sourceSelectionDocuments: [jsonEncode(changed)],
        schemaDocuments: schemaDocuments,
      );
      expect(
        report.diagnostics.map((diagnostic) => diagnostic.code),
        contains(code),
        reason: name,
      );
    }

    reject('missing accepted reviewer', (d) {
      final entry = _object(_list(d['entries']).first);
      _object(entry['source_review'])['reviewer_role'] = null;
    }, 'schema.invalid');
    reject('missing accepted timestamp', (d) {
      final entry = _object(_list(d['entries']).first);
      _object(entry['source_review'])['reviewed_at'] = null;
    }, 'schema.invalid');
    reject('accepted batch with pending source', (d) {
      final entry = _object(_list(d['entries']).first);
      _object(entry['source_review'])['status'] = 'pending';
    }, 'review.batch_incomplete');
    reject('accepted source with changed selected FDC ID', (d) {
      final entry = _object(_list(d['entries']).first);
      final source = _object(_object(entry['selected'])['source']);
      _object(source['record'])['fdc_id'] = '999999999999';
    }, 'review.archive_mismatch');
    reject('unsupported exact preparation', (d) {
      final entry = _object(_list(d['entries']).first);
      _object(entry['preparation'])['disposition'] = 'exact_match';
    }, 'record_support.required');
    for (final forbiddenField in [
      'amount',
      'aliases',
      'portions',
      'selected_energy_id',
      'manifest_item',
      'recipe',
      'formulation',
    ]) {
      reject('accepted source cannot add $forbiddenField', (d) {
        final entry = _object(_list(d['entries']).first);
        if (forbiddenField == 'amount') {
          final presence = _object(entry['nutrient_presence']);
          _object(_list(presence['rows']).first)['amount'] = 1;
        } else if (forbiddenField == 'selected_energy_id') {
          _object(entry['nutrient_presence'])[forbiddenField] = '1008';
        } else {
          entry[forbiddenField] = <Object?>[];
        }
      }, 'schema.invalid');
    }
    reject('accepted batch cannot approve nutrients', (d) {
      _object(d['approval_limits'])['nutrients_approved'] = true;
    }, 'schema.invalid');
  });

  test(
    'CLI validates the real accepted batch without rewriting either input',
    () async {
      final beforeCandidate = File(_candidatePath).readAsBytesSync();
      final beforeLedger = File(_ledgerPath).readAsBytesSync();
      final result = await Process.run('dart', [
        'run',
        'bin/validate_expansion_research_contract.dart',
        '--candidate',
        _candidatePath,
        '--source-selection',
        _ledgerPath,
        '--candidate-schema',
        '$_research/candidate_spec.v1.schema.json',
        '--source-schema',
        '$_research/source_selection.v2.schema.json',
        '--recipe-schema',
        '$_research/recipe_evidence.v1.schema.json',
        '--manufacturer-schema',
        '$_research/manufacturer_label_evidence.v1.schema.json',
      ]);
      expect(result.exitCode, 0);
      expect(result.stdout, contains('CONTRACT VALID'));
      expect(File(_candidatePath).readAsBytesSync(), beforeCandidate);
      expect(File(_ledgerPath).readAsBytesSync(), beforeLedger);
    },
  );
}
