import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';
import 'package:test/test.dart';
import 'package:noura_food_catalog/food_catalog.dart';

const _researchRoot = '../../data/food_catalog/research/expansion_v1';
const _manifestPath = '../../data/food_catalog/manifest.v1.json';
const _schemaFiles = {
  'candidate': 'candidate_spec.v1.schema.json',
  'source': 'source_selection.v1.schema.json',
  'recipe': 'recipe_evidence.v1.schema.json',
  'manufacturer': 'manufacturer_label_evidence.v1.schema.json',
};
final _expectedResearchFiles = <String>{
  'README.md',
  ..._schemaFiles.values,
  'candidate_spec.batch_01.json',
  'candidate_spec.batch_02.json',
  'source_selection.v2.schema.json',
  'source_selection.batch_01.json',
  'expansion_nutrient_curation.v1.schema.json',
  'nutrient_curation.batch_01.json',
};

bool _researchDirectoryIsClosed(Set<String> names) =>
    names.length == _expectedResearchFiles.length &&
    names.containsAll(_expectedResearchFiles);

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
  final schemaSources = {
    for (final entry in _schemaFiles.entries)
      entry.key: File('$_researchRoot/${entry.value}').readAsStringSync(),
  };

  ExpansionResearchReport check(
    Map<String, Object?> candidate,
    Map<String, Object?> source, {
    Map<String, Object?>? recipe,
    Map<String, Object?>? manufacturer,
    Map<String, List<int>> artifacts = const {},
  }) {
    final report = const ExpansionResearchContractValidator().validate(
      candidateDocuments: [jsonEncode(candidate)],
      sourceSelectionDocuments: [jsonEncode(source)],
      schemaDocuments: schemaSources,
      recipeEvidenceDocuments: recipe == null ? [] : [jsonEncode(recipe)],
      manufacturerLabelDocuments: manufacturer == null
          ? []
          : [jsonEncode(manufacturer)],
      surveyApprovalArtifacts: artifacts,
    );
    final submitted = {
      'candidates': [candidate],
      'sources': [source],
      'recipes': recipe == null ? <Object?>[] : [recipe],
      'manufacturers': manufacturer == null ? <Object?>[] : [manufacturer],
    };
    for (final diagnostic in report.diagnostics) {
      expect(
        _pointerExists(submitted, diagnostic.path),
        isTrue,
        reason: '${diagnostic.code} ${diagnostic.path}',
      );
    }
    return report;
  }

  Set<String> codes(ExpansionResearchReport report) =>
      report.diagnostics.map((d) => d.code).toSet();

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
      _object(source['separate_policy_approval']).remove('decision_id');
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
        final candidate = _acceptedCandidate(41);
        final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
        final source = _boundSource(candidate, _manufacturerSource());
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          check(candidate, source, manufacturer: evidence).isValid,
          isTrue,
        );
      },
    );

    test('missing market and non-positive serving fail', () {
      final missingMarket = _manufacturerEvidence()..remove('market');
      expect(_isValid(schemas['manufacturer']!, missingMarket), isFalse);

      final zeroServing = _manufacturerEvidence();
      _object(zeroServing['serving'])['grams'] = '0';
      expect(_isValid(schemas['manufacturer']!, zeroServing), isFalse);
    });

    test('inconsistent per-100-g conversion fails semantic contract', () {
      final document = _manufacturerEvidence();
      _object(
        _object(document['per_100g_conversion'])['converted_values'],
      )['protein'] = '11';
      expect(_isValid(schemas['manufacturer']!, document), isTrue);
      final candidate = _acceptedCandidate(41);
      document['candidate_id'] = 'c41';
      final source = _boundSource(candidate, _manufacturerSource());
      _object(source['source'])['evidence_sha256'] = sha256
          .convert(utf8.encode(jsonEncode(document)))
          .toString();
      expect(
        codes(check(candidate, source, manufacturer: document)),
        contains('manufacturer.conversion_mismatch'),
      );
    });

    test('supplements and whey are excluded', () {
      final supplement = _manufacturerEvidence()..['is_supplement'] = true;
      expect(_isValid(schemas['manufacturer']!, supplement), isFalse);

      final whey = _manufacturerEvidence()..['is_whey_product'] = true;
      expect(_isValid(schemas['manufacturer']!, whey), isFalse);
    });
  });

  group('reusable cross-document contract', () {
    test('valid synthetic Foundation and SR bindings pass', () {
      final candidate = _acceptedCandidate(41);
      for (final family in [_foundationSource(), _srLegacySource()]) {
        expect(
          check(candidate, _boundSource(candidate, family)).isValid,
          isTrue,
        );
      }
    });

    for (final number in [41, 50, 51, 60, 61, 70, 71, 80, 81, 90, 91, 100]) {
      test(
        'batch boundary c$number accepts exact group and rejects wrong group',
        () {
          final candidate = _acceptedCandidate(number);
          final source = _boundSource(candidate, _foundationSource());
          expect(check(candidate, source).isValid, isTrue);
          final wrong = _copy(candidate);
          _object(
            wrong['coverage'],
          )['group'] = _object(candidate['coverage'])['group'] == 'western'
              ? 'vietnamese'
              : 'western';
          expect(codes(check(wrong, source)), contains('schema.invalid'));
        },
      );
    }

    test('accepted review cannot omit role, timestamp, or rationale', () {
      for (final field in ['reviewer_role', 'reviewed_at', 'rationale']) {
        final candidate = _acceptedCandidate(41);
        _object(candidate['independent_review'])[field] = null;
        expect(
          codes(check(candidate, _boundSource(candidate, _foundationSource()))),
          contains('schema.invalid'),
          reason: field,
        );
      }
      final invalidDate = _acceptedCandidate(41);
      _object(invalidDate['independent_review'])['reviewed_at'] =
          '2026-02-31T00:00:00Z';
      expect(
        codes(
          check(invalidDate, _boundSource(invalidDate, _foundationSource())),
        ),
        contains('review.timestamp_invalid'),
      );
    });

    test(
      'clear collision requires evidence, reviewer, timestamp, and full scope',
      () {
        for (final field in [
          'evidence_pointer',
          'note',
          'reviewer_role',
          'reviewed_at',
        ]) {
          final candidate = _acceptedCandidate(41);
          _object(
            _object(candidate['collision_review'])['normalized_name'],
          )[field] = null;
          expect(
            codes(
              check(candidate, _boundSource(candidate, _foundationSource())),
            ),
            contains('schema.invalid'),
            reason: field,
          );
        }
        final batchOnly = _acceptedCandidate(41);
        _object(batchOnly['collision_review'])['scope'] = 'batch_01';
        expect(
          codes(check(batchOnly, _boundSource(batchOnly, _foundationSource()))),
          contains('schema.invalid'),
        );
      },
    );

    test('cultural group rejects fitness-only evidence', () {
      for (final number in [48, 71]) {
        final candidate = _acceptedCandidate(number);
        final evidence = _object(
          _list(_object(candidate['coverage'])['evidence']).first,
        );
        evidence['kind'] = 'fitness_logging_policy';
        evidence['supports_group'] = 'fitness_basic';
        expect(
          codes(check(candidate, _boundSource(candidate, _foundationSource()))),
          contains('schema.invalid'),
        );
      }
    });

    test('candidate/source ID, group, and proposed identity must match', () {
      final candidate = _acceptedCandidate(71);
      final source = _boundSource(candidate, _foundationSource());
      for (final (field, value, code) in [
        ('candidate_id', 'c72', 'binding.candidate_missing'),
        ('coverage_group', 'western', 'binding.group_mismatch'),
      ]) {
        final changed = _copy(source)..[field] = value;
        expect(codes(check(candidate, changed)), contains(code));
      }
      final wrongIdentity = _copy(source);
      _object(wrongIdentity['candidate_identity'])['english_name'] =
          'TEST ONLY other candidate identity';
      expect(
        codes(check(candidate, wrongIdentity)),
        contains('binding.identity_mismatch'),
      );
    });

    test('duplicate candidate, source, and evidence IDs fail', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _foundationSource());
      final validator = const ExpansionResearchContractValidator();
      for (final segment in ['candidate', 'source', 'manufacturer']) {
        final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
        final report = validator.validate(
          candidateDocuments: segment == 'candidate'
              ? [jsonEncode(candidate), jsonEncode(candidate)]
              : [jsonEncode(candidate)],
          sourceSelectionDocuments: segment == 'source'
              ? [jsonEncode(source), jsonEncode(source)]
              : [jsonEncode(source)],
          manufacturerLabelDocuments: segment == 'manufacturer'
              ? [jsonEncode(evidence), jsonEncode(evidence)]
              : const [],
          schemaDocuments: schemaSources,
        );
        expect(codes(report), contains('binding.duplicate_candidate_id'));
      }
    });

    test('USDA cannot bind recipe or manufacturer evidence', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _foundationSource());
      final recipe = _recipeEvidence()..['candidate_id'] = 'c41';
      expect(
        codes(check(candidate, source, recipe: recipe)),
        contains('binding.unexpected_recipe'),
      );
      final manufacturer = _manufacturerEvidence()..['candidate_id'] = 'c41';
      expect(
        codes(check(candidate, source, manufacturer: manufacturer)),
        contains('binding.unexpected_manufacturer'),
      );
    });

    test(
      'recipe source requires matching finalized evidence and accepted pins',
      () {
        final candidate = _acceptedCandidate(41);
        final source = _boundSource(candidate, _recipeSource());
        expect(
          codes(check(candidate, source)),
          contains('binding.recipe_missing'),
        );
        final recipe = _recipeEvidence()..['candidate_id'] = 'c41';
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(recipe)))
            .toString();
        final pins = _list(_object(candidate['dependencies'])['pins']);
        pins.add({
          'catalog_key': 'test-only-ingredient',
          'item_version': '1',
          'nutrition_digest': _oneDigest,
        });
        _object(candidate['dependencies'])['state'] = 'accepted';
        expect(check(candidate, source, recipe: recipe).isValid, isTrue);
        _object(candidate['dependencies'])['state'] = 'pending';
        expect(
          codes(check(candidate, source, recipe: recipe)),
          contains('binding.dependencies_mismatch'),
        );
      },
    );

    test('manufacturer source requires matching exact evidence', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _manufacturerSource());
      expect(
        codes(check(candidate, source)),
        contains('binding.manufacturer_missing'),
      );
      final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
      _object(source['source'])['evidence_sha256'] = sha256
          .convert(utf8.encode(jsonEncode(evidence)))
          .toString();
      expect(check(candidate, source, manufacturer: evidence).isValid, isTrue);
      _object(evidence['product_identity'])['formulation_version'] =
          'TEST ONLY v2';
      expect(
        codes(check(candidate, source, manufacturer: evidence)),
        contains('binding.manufacturer_identity_mismatch'),
      );
    });

    test('manufacturer review and reuse decision must agree', () {
      final candidate = _acceptedCandidate(41);
      final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
      final source = _boundSource(candidate, _manufacturerSource());
      _object(source['source'])['evidence_sha256'] = sha256
          .convert(utf8.encode(jsonEncode(evidence)))
          .toString();
      _object(evidence['independent_review'])['status'] = 'rejected';
      expect(
        codes(check(candidate, source, manufacturer: evidence)),
        contains('review.manufacturer_not_accepted'),
      );
      _object(evidence['independent_review'])['status'] = 'accepted';
      _object(evidence['reuse_review'])['decision'] = 'licensed_approved';
      expect(
        codes(check(candidate, source, manufacturer: evidence)),
        contains('review.manufacturer_not_accepted'),
      );
    });

    test('duplicate recipe and manufacturer evidence IDs fail', () {
      final candidates = [_acceptedCandidate(41), _acceptedCandidate(42)];
      final recipeA = _recipeEvidence()..['candidate_id'] = 'c41';
      final recipeB = _recipeEvidence()..['candidate_id'] = 'c42';
      final manufacturerA = _manufacturerEvidence()..['candidate_id'] = 'c41';
      final manufacturerB = _manufacturerEvidence()..['candidate_id'] = 'c42';
      final report = const ExpansionResearchContractValidator().validate(
        candidateDocuments: candidates.map(jsonEncode).toList(),
        sourceSelectionDocuments: [
          jsonEncode(_boundSource(candidates[0], _foundationSource())),
          jsonEncode(_boundSource(candidates[1], _srLegacySource())),
        ],
        recipeEvidenceDocuments: [jsonEncode(recipeA), jsonEncode(recipeB)],
        manufacturerLabelDocuments: [
          jsonEncode(manufacturerA),
          jsonEncode(manufacturerB),
        ],
        schemaDocuments: schemaSources,
      );
      expect(codes(report), contains('binding.duplicate_evidence_id'));
    });

    test(
      'valid synthetic Survey needs the supplied matching approval bytes',
      () {
        final candidate = _acceptedCandidate(41);
        final source = _boundSource(candidate, _surveySource());
        final artifact = _syntheticSurveyArtifact(source);
        final artifacts = _attachSurveyArtifact(source, artifact);
        expect(check(candidate, source, artifacts: artifacts).isValid, isTrue);
        expect(
          codes(check(candidate, source)),
          contains('survey.approval_artifact_missing'),
        );
        final wrongHash = _copy(source);
        _object(
          _object(wrongHash['source'])['separate_policy_approval'],
        )['artifact_sha256'] = _zeroDigest;
        expect(
          codes(check(candidate, wrongHash, artifacts: artifacts)),
          contains('survey.approval_hash_mismatch'),
        );
      },
    );

    test(
      'Survey decision, release, and approval status must match artifact',
      () {
        final candidate = _acceptedCandidate(41);
        final source = _boundSource(candidate, _surveySource());
        for (final (field, value, code) in [
          (
            'decision_id',
            'test-only-other-decision',
            'survey.approval_decision_mismatch',
          ),
          ('approved_release', '2026-05', 'survey.approval_release_mismatch'),
        ]) {
          final changed = _copy(source);
          final artifact = _syntheticSurveyArtifact(changed);
          final artifacts = _attachSurveyArtifact(changed, artifact);
          _object(
            _object(changed['source'])['separate_policy_approval'],
          )[field] = value;
          expect(
            codes(check(candidate, changed, artifacts: artifacts)),
            contains(code),
          );
        }
        for (final status in ['pending', 'rejected']) {
          final changed = _copy(source);
          final artifact = _syntheticSurveyArtifact(changed)
            ..['status'] = status;
          final artifacts = _attachSurveyArtifact(changed, artifact);
          expect(
            codes(check(candidate, changed, artifacts: artifacts)),
            contains('survey.approval_not_granted'),
          );
        }
      },
    );

    test('Survey rejects API, landing, mutable, and non-HTTPS URLs', () {
      final candidate = _acceptedCandidate(41);
      for (final url in [
        'https://fdc.nal.usda.gov/api/v1/foods',
        'https://fdc.nal.usda.gov/download-datasets/',
        'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2026-04.zip?latest=1',
        'http://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2026-04.zip',
      ]) {
        final source = _boundSource(candidate, _surveySource());
        _object(source['source'])['archive_url'] = url;
        expect(codes(check(candidate, source)), contains('schema.invalid'));
      }
    });

    test('Survey accepts each supported release-qualified filename form', () {
      final candidate = _acceptedCandidate(41);
      for (final token in [
        '2026-04-30',
        '2026-04',
        '2021-2023',
        '2024-02-29',
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['release'] = token;
        final approval = _object(family['separate_policy_approval']);
        approval['approved_release'] = family['release'];
        family['archive_filename'] =
            'FoodData_Central_survey_food_json_$token.zip';
        family['archive_url'] =
            'https://fdc.nal.usda.gov/fdc-datasets/${family['archive_filename']}';
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        expect(check(candidate, source, artifacts: artifacts).isValid, isTrue);
      }
    });

    test('Survey release IDs reject all prose and non-ASCII ambiguity', () {
      final candidate = _acceptedCandidate(41);
      for (final release in [
        'wrong-family 2026-04',
        'Survey 2026-04',
        '2025-01 2026-04',
        '2026-04 extra',
        'release-2026-04',
        ' 2026-04',
        '2026-04 ',
        '2026-04  ',
        '2026-04\t',
        '2026-04\r\n',
        '2026-04\u00a0',
        '2026-04\u200b',
        '2026\u201004',
        '２０２６-04',
        '2026-04.',
        '2026',
        '2026-04.0',
        'latest',
        'current',
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['release'] = release;
        _object(family['separate_policy_approval'])['approved_release'] =
            release;
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        final report = check(candidate, source, artifacts: artifacts);
        expect(report.isValid, isFalse, reason: release);
        expect(codes(report), contains('schema.invalid'), reason: release);
        expect(
          report.diagnostics.any(
            (d) =>
                d.code == 'survey.release_noncanonical' &&
                d.path == '/sources/0/source/release',
          ),
          isTrue,
          reason: release,
        );
        expect(
          report.diagnostics.any(
            (d) =>
                d.code == 'survey.approved_release_noncanonical' &&
                d.path ==
                    '/sources/0/source/separate_policy_approval/approved_release',
          ),
          isTrue,
          reason: release,
        );
      }
    });

    test('Survey release parser rejects calendar and range errors', () {
      final candidate = _acceptedCandidate(41);
      for (final (release, code) in [
        ('2026-00', 'survey.release_calendar_invalid'),
        ('2026-13', 'survey.release_calendar_invalid'),
        ('2026-02-29', 'survey.release_calendar_invalid'),
        ('2026-02-30', 'survey.release_calendar_invalid'),
        ('2026-04-31', 'survey.release_calendar_invalid'),
        ('2026-2025', 'survey.release_range_reversed'),
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['release'] = release;
        _object(family['separate_policy_approval'])['approved_release'] =
            release;
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        final report = check(candidate, source, artifacts: artifacts);
        expect(report.isValid, isFalse, reason: release);
        expect(
          report.diagnostics.where((d) => d.code == code).map((d) => d.path),
          containsAll([
            '/sources/0/source/release',
            '/sources/0/source/separate_policy_approval/approved_release',
          ]),
          reason: release,
        );
      }
    });

    test('Survey selected and approved canonical IDs must be identical', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _surveySource());
      final approval = _object(
        _object(source['source'])['separate_policy_approval'],
      );
      approval['approved_release'] = '2026-05';
      final artifact = _syntheticSurveyArtifact(source)
        ..['approved_release'] = '2026-05';
      final artifacts = _attachSurveyArtifact(source, artifact);
      final report = check(candidate, source, artifacts: artifacts);
      expect(
        report.diagnostics.any(
          (d) =>
              d.code == 'survey.release_mismatch' &&
              d.path ==
                  '/sources/0/source/separate_policy_approval/approved_release',
        ),
        isTrue,
      );
    });

    test('Survey rejects moving, unqualified, and wrong-family filenames', () {
      final candidate = _acceptedCandidate(41);
      for (final filename in [
        'latest.zip',
        'current.zip',
        'newest.zip',
        'download.zip',
        'survey.zip',
        'survey_food_json.zip',
        'FoodData_Central_survey_food_json_latest.zip',
        'FoodData_Central_survey_food_json_current.zip',
        'FoodData_Central_survey_food_json_.zip',
        'FoodData_Central_survey_food_json_2026-13.zip',
        'FoodData_Central_survey_food_json_2026-02-30.zip',
        'FoodData_Central_survey_food_json_2027-2026.zip',
        'FoodData_Central_foundation_food_json_2026-04.zip',
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['archive_filename'] = filename;
        family['archive_url'] =
            'https://fdc.nal.usda.gov/fdc-datasets/$filename';
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        final report = check(candidate, source, artifacts: artifacts);
        expect(report.isValid, isFalse, reason: filename);
        expect(
          codes(report),
          contains(
            filename.startsWith('FoodData_Central_foundation_')
                ? 'survey.archive_family_mismatch'
                : 'survey.archive_filename_unqualified',
          ),
          reason: filename,
        );
        expect(
          report.diagnostics.any(
            (d) => d.path == '/sources/0/source/archive_filename',
          ),
          isTrue,
        );
      }
    });

    test('Survey filename token binds to selection and approval releases', () {
      final candidate = _acceptedCandidate(41);
      for (final token in ['2026-05', '2026-04-29', '2024-2026']) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['archive_filename'] =
            'FoodData_Central_survey_food_json_$token.zip';
        family['archive_url'] =
            'https://fdc.nal.usda.gov/fdc-datasets/${family['archive_filename']}';
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        expect(
          codes(check(candidate, source, artifacts: artifacts)),
          contains('survey.archive_release_mismatch'),
          reason: token,
        );
      }
      final wrongSelection = _boundSource(candidate, _surveySource());
      _object(wrongSelection['source'])['release'] = '2026-05';
      final wrongApproval = _object(
        _object(wrongSelection['source'])['separate_policy_approval'],
      );
      wrongApproval['approved_release'] = '2026-05';
      final artifacts = _attachSurveyArtifact(
        wrongSelection,
        _syntheticSurveyArtifact(wrongSelection),
      );
      expect(
        codes(check(candidate, wrongSelection, artifacts: artifacts)),
        contains('survey.archive_release_mismatch'),
      );
    });

    test('Survey canonical URL rejects adversarial URI forms', () {
      final candidate = _acceptedCandidate(41);
      const filename = 'FoodData_Central_survey_food_json_2026-04.zip';
      for (final url in [
        'https://fdc.nal.usda.gov/fdc-datasets/latest.zip',
        'https://fdc.nal.usda.gov/fdc-datasets/%6catest.zip',
        'https://fdc.nal.usda.gov/fdc-datasets/latest.zip?filename=$filename',
        'https://fdc.nal.usda.gov/fdc-datasets/latest.zip#$filename',
        'https://fdc.nal.usda.gov/fdc-datasets/$filename?download=1',
        'https://fdc.nal.usda.gov/fdc-datasets/$filename#download',
        'https://fdc.nal.usda.gov.evil.test/fdc-datasets/$filename',
        'https://evil-fdc.nal.usda.gov/fdc-datasets/$filename',
        'https://evil.test@fdc.nal.usda.gov/fdc-datasets/$filename',
        'https://fdc.nal.usda.gov:8443/fdc-datasets/$filename',
        'https://fdc.nal.usda.gov/fdc-datasets%2f$filename',
        'https://fdc.nal.usda.gov/fdc-datasets/%5c$filename',
        'https://fdc.nal.usda.gov/fdc-datasets/../fdc-datasets/$filename',
        'https://fdc.nal.usda.gov/api/v1/foods/$filename',
        'https://fdc.nal.usda.gov/download-datasets/$filename',
        'http://fdc.nal.usda.gov/fdc-datasets/$filename',
      ]) {
        final source = _boundSource(candidate, _surveySource());
        _object(source['source'])['archive_url'] = url;
        final report = check(candidate, source);
        expect(
          codes(report),
          contains('survey.archive_url_invalid'),
          reason: url,
        );
      }
      final differentBasename = _boundSource(candidate, _surveySource());
      _object(differentBasename['source'])['archive_url'] =
          'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2026-05.zip';
      expect(
        codes(check(candidate, differentBasename)),
        contains('survey.archive_url_filename_mismatch'),
      );
    });

    test('Survey approval binds family, archive identity, and bytes hash', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _surveySource());
      for (final field in [
        'archive_url',
        'archive_filename',
        'archive_sha256',
      ]) {
        final artifact = _syntheticSurveyArtifact(source);
        artifact[field] = field == 'archive_sha256'
            ? _zeroDigest
            : 'TEST ONLY wrong';
        final artifacts = _attachSurveyArtifact(source, artifact);
        expect(
          codes(check(candidate, source, artifacts: artifacts)),
          contains('survey.approval_archive_mismatch'),
          reason: field,
        );
      }
      final artifact = _syntheticSurveyArtifact(source)
        ..['dataset_family'] = 'usda_foundation';
      final artifacts = _attachSurveyArtifact(source, artifact);
      expect(
        codes(check(candidate, source, artifacts: artifacts)),
        contains('survey.approval_family_mismatch'),
      );
      final badHash = _copy(source);
      _object(
        _object(badHash['source'])['separate_policy_approval'],
      )['artifact_sha256'] = _zeroDigest;
      expect(
        codes(check(candidate, badHash, artifacts: artifacts)),
        contains('survey.approval_hash_mismatch'),
      );
    });

    test('Survey diagnostics have stable ordering and existing paths', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _surveySource());
      final family = _object(source['source']);
      family['archive_filename'] = 'latest.zip';
      family['archive_url'] =
          'https://fdc.nal.usda.gov/fdc-datasets/latest.zip?live=1';
      final report = check(candidate, source);
      expect(codes(report), contains('survey.archive_filename_unqualified'));
      expect(codes(report), contains('survey.archive_url_invalid'));
      final sorted = [...report.diagnostics]
        ..sort((a, b) {
          final path = a.path.compareTo(b.path);
          return path != 0 ? path : a.code.compareTo(b.code);
        });
      expect(report.diagnostics, orderedEquals(sorted));
      expect(
        report.diagnostics
            .where((d) => d.code.startsWith('survey.archive_'))
            .map((d) => d.path),
        containsAll([
          '/sources/0/source/archive_filename',
          '/sources/0/source/archive_url',
        ]),
      );
    });

    test(
      'manufacturer exact scale, half-away rounding, and repeating division',
      () {
        final candidate = _acceptedCandidate(41);
        final source = _boundSource(candidate, _manufacturerSource());
        final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
        final serving = _object(evidence['serving']);
        final values = _object(evidence['label_nutrients_per_serving']);
        final conversion = _object(evidence['per_100g_conversion']);
        serving['grams'] = '3';
        values['protein'] = '1';
        conversion['source_serving_grams'] = '3';
        conversion['output_scale'] = 4;
        _object(conversion['converted_values'])['protein'] = '33.3333';
        for (final nutrient in ['calories', 'carbohydrate', 'fat']) {
          _object(conversion['converted_values'])[nutrient] = '0.0000';
        }
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          check(candidate, source, manufacturer: evidence).isValid,
          isTrue,
        );

        values['protein'] = '0.000001';
        _object(conversion['converted_values'])['protein'] = '0.0000';
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          check(candidate, source, manufacturer: evidence).isValid,
          isTrue,
        );

        values['protein'] = '0.000002';
        _object(conversion['converted_values'])['protein'] = '0.0001';
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          check(candidate, source, manufacturer: evidence).isValid,
          isTrue,
        );

        serving['grams'] = '2';
        conversion['source_serving_grams'] = '2';
        values['protein'] = '0.000001';
        _object(conversion['converted_values'])['protein'] = '0.0001';
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          check(candidate, source, manufacturer: evidence).isValid,
          isTrue,
        );
        _object(conversion['converted_values'])['protein'] = '0.0000';
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(evidence)))
            .toString();
        expect(
          codes(check(candidate, source, manufacturer: evidence)),
          contains('manufacturer.conversion_mismatch'),
        );
      },
    );

    test(
      'manufacturer rejects negative zero, exponent, and nonpositive grams',
      () {
        final candidate = _acceptedCandidate(41);
        final source = _boundSource(candidate, _manufacturerSource());
        for (final value in ['-0', '1e1']) {
          final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
          _object(evidence['label_nutrients_per_serving'])['protein'] = value;
          expect(
            codes(check(candidate, source, manufacturer: evidence)),
            contains('schema.invalid'),
          );
        }
        for (final grams in ['0', '-1']) {
          final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
          _object(evidence['serving'])['grams'] = grams;
          expect(
            codes(check(candidate, source, manufacturer: evidence)),
            contains('schema.invalid'),
          );
        }
      },
    );

    test('diagnostics are ordered and every pointer resolves', () {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _manufacturerSource());
      final evidence = _manufacturerEvidence()..['candidate_id'] = 'c41';
      _object(source['source'])['evidence_sha256'] = sha256
          .convert(utf8.encode(jsonEncode(evidence)))
          .toString();
      _object(
        _object(evidence['per_100g_conversion'])['converted_values'],
      )['protein'] = '11';
      _object(evidence['product_identity'])['formulation_version'] =
          'TEST ONLY v2';
      final report = check(candidate, source, manufacturer: evidence);
      expect(report.isValid, isFalse);
      final sorted = [...report.diagnostics]
        ..sort((a, b) {
          final path = a.path.compareTo(b.path);
          return path != 0 ? path : a.code.compareTo(b.code);
        });
      expect(report.diagnostics, orderedEquals(sorted));
      final submitted = {
        'candidates': [candidate],
        'sources': [source],
        'recipes': <Object?>[],
        'manufacturers': [evidence],
      };
      for (final diagnostic in report.diagnostics) {
        expect(
          _pointerExists(submitted, diagnostic.path),
          isTrue,
          reason: '${diagnostic.code} ${diagnostic.path}',
        );
      }
    });
  });

  group('read-only CLI', () {
    test('synthetic Foundation and SR contracts exit 0', () async {
      final candidate = _acceptedCandidate(41);
      for (final family in [_foundationSource(), _srLegacySource()]) {
        final result = await _runCli(
          candidate,
          _boundSource(candidate, family),
        );
        expect(result.exitCode, 0);
        expect(result.stdout, contains('CONTRACT VALID'));
      }
    });

    test('synthetic Survey with explicit approval artifact exits 0', () async {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _surveySource());
      final artifact = _syntheticSurveyArtifact(source);
      final artifacts = _attachSurveyArtifact(source, artifact);
      final result = await _runCli(candidate, source, artifacts: artifacts);
      expect(result.exitCode, 0);
      expect(result.stdout, contains('CONTRACT VALID'));
    });

    test('synthetic Survey year range exits 0 through CLI', () async {
      final candidate = _acceptedCandidate(41);
      final source = _boundSource(candidate, _surveySource());
      final family = _object(source['source']);
      family['release'] = '2021-2023';
      _object(family['separate_policy_approval'])['approved_release'] =
          '2021-2023';
      family['archive_filename'] =
          'FoodData_Central_survey_food_json_2021-2023.zip';
      family['archive_url'] =
          'https://fdc.nal.usda.gov/fdc-datasets/${family['archive_filename']}';
      final artifacts = _attachSurveyArtifact(
        source,
        _syntheticSurveyArtifact(source),
      );
      final result = await _runCli(candidate, source, artifacts: artifacts);
      expect(result.exitCode, 0);
      expect(result.stdout, contains('CONTRACT VALID'));
    });

    test('noncanonical Survey releases exit 1 through CLI', () async {
      final candidate = _acceptedCandidate(41);
      for (final (release, code) in [
        ('wrong-family 2026-04', 'survey.release_noncanonical'),
        ('2025-01 2026-04', 'survey.release_noncanonical'),
        ('2026-02-30', 'survey.release_calendar_invalid'),
        ('2026-2025', 'survey.release_range_reversed'),
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        family['release'] = release;
        _object(family['separate_policy_approval'])['approved_release'] =
            release;
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        final result = await _runCli(candidate, source, artifacts: artifacts);
        expect(result.exitCode, 1, reason: release);
        expect(result.stdout, contains(code), reason: release);
      }
    });

    test('Survey immutable identity failures exit 1 through CLI', () async {
      final candidate = _acceptedCandidate(41);
      for (final (change, code) in [
        ('latest', 'survey.archive_filename_unqualified'),
        ('wrong_release', 'survey.archive_release_mismatch'),
        ('url_mismatch', 'survey.archive_url_filename_mismatch'),
      ]) {
        final source = _boundSource(candidate, _surveySource());
        final family = _object(source['source']);
        if (change == 'latest') {
          family['archive_filename'] = 'latest.zip';
          family['archive_url'] =
              'https://fdc.nal.usda.gov/fdc-datasets/latest.zip';
        } else if (change == 'wrong_release') {
          family['release'] = '2026-05';
          _object(family['separate_policy_approval'])['approved_release'] =
              '2026-05';
        } else {
          family['archive_url'] =
              'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2026-05.zip';
        }
        final artifacts = _attachSurveyArtifact(
          source,
          _syntheticSurveyArtifact(source),
        );
        final result = await _runCli(candidate, source, artifacts: artifacts);
        expect(result.exitCode, 1, reason: change);
        expect(result.stdout, contains(code), reason: change);
      }
    });

    test(
      'invalid cultural binding and manufacturer arithmetic exit 1',
      () async {
        final cultural = _acceptedCandidate(71);
        final culturalSource = _boundSource(cultural, _foundationSource());
        culturalSource['coverage_group'] = 'fitness_basic';
        _object(culturalSource['coverage_qualification'])['kind'] =
            'fitness_logging_policy';
        final culturalResult = await _runCli(cultural, culturalSource);
        expect(culturalResult.exitCode, 1);
        expect(culturalResult.stdout, contains('binding.group_mismatch'));

        final candidate = _acceptedCandidate(41);
        final manufacturer = _manufacturerEvidence()..['candidate_id'] = 'c41';
        _object(
          _object(manufacturer['per_100g_conversion'])['converted_values'],
        )['protein'] = '11';
        final source = _boundSource(candidate, _manufacturerSource());
        _object(source['source'])['evidence_sha256'] = sha256
            .convert(utf8.encode(jsonEncode(manufacturer)))
            .toString();
        final result = await _runCli(
          candidate,
          source,
          manufacturer: manufacturer,
        );
        expect(result.exitCode, 1);
        expect(result.stdout, contains('manufacturer.conversion_mismatch'));
      },
    );

    test('repeated valued option exits 64 before reading inputs', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        '--packages=.dart_tool/package_config.json',
        'bin/validate_expansion_research_contract.dart',
        '--candidate',
        'TEST_ONLY_nonexistent.json',
        '--candidate',
        'TEST_ONLY_nonexistent.json',
      ], workingDirectory: Directory.current.path);
      expect(result.exitCode, 64);
      expect(result.stderr, contains('Usage:'));
      expect(result.stderr, isNot(contains('input.unreadable')));
    });

    test('missing required CLI argument exits 64 before validation', () async {
      final result = await Process.run(Platform.resolvedExecutable, [
        '--packages=.dart_tool/package_config.json',
        'bin/validate_expansion_research_contract.dart',
        '--candidate',
        'TEST_ONLY_nonexistent.json',
      ], workingDirectory: Directory.current.path);
      expect(result.exitCode, 64);
      expect(result.stderr, contains('Usage:'));
      expect(result.stderr, isNot(contains('input.unreadable')));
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
    expect(_researchDirectoryIsClosed(names), isTrue);
    expect(names, _expectedResearchFiles);
    expect(names.where((name) => name.endsWith('.json')).toSet(), {
      ..._schemaFiles.values,
      'candidate_spec.batch_01.json',
      'candidate_spec.batch_02.json',
      'source_selection.v2.schema.json',
      'source_selection.batch_01.json',
      'expansion_nutrient_curation.v1.schema.json',
      'nutrient_curation.batch_01.json',
    });
  });

  test('research directory closure rejects an unexpected file', () {
    expect(
      _researchDirectoryIsClosed({
        ..._expectedResearchFiles,
        'candidate_spec.batch_03.json',
      }),
      isFalse,
    );
    expect(
      _researchDirectoryIsClosed({..._expectedResearchFiles, 'unexpected.txt'}),
      isFalse,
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
          'supports_group': group,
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
        'reviewer_role': null,
        'reviewed_at': null,
      },
      'semantic_duplicate': {
        'status': 'pending',
        'evidence_pointer': null,
        'note': null,
        'reviewer_role': null,
        'reviewed_at': null,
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
  'candidate_identity': {
    'vietnamese_name': 'TEST ONLY Vietnamese identity c41',
    'english_name': 'TEST ONLY English identity c41',
  },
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
  'release': '2026-04',
  'release_date': '2026-04',
  'archive_url':
      'https://fdc.nal.usda.gov/fdc-datasets/FoodData_Central_survey_food_json_2026-04.zip',
  'archive_filename': 'FoodData_Central_survey_food_json_2026-04.zip',
  'archive_bytes': 1,
  'archive_sha256': _oneDigest,
  'json_root': 'TestOnlySurveyFoods',
  'retrieved_on': '2026-10-07',
  'record': _record(),
  'separate_policy_approval': {
    'decision_id': 'test-only-survey-decision',
    'artifact_path': 'docs/test_only_survey_approval.json',
    'artifact_sha256': _oneDigest,
    'approved_release': '2026-04',
    'approver_role': 'test_reviewer',
    'approved_at': '2026-10-07T00:00:00Z',
  },
  'license_review': _publicDomainReview(),
};

Map<String, Object?> _brandedSource() => {
  'family': 'usda_branded',
  'release': 'TEST ONLY release',
  'release_date': '2026-01',
  'archive_url': 'https://fdc.nal.usda.gov/fdc-datasets/test-only-branded.zip',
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
    'output_scale': 0,
    'rounding_mode': 'half_away_from_zero',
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

Map<String, Object?> _acceptedCandidate(int number) {
  final candidate = _copy(_candidate(number));
  final review = _object(candidate['independent_review']);
  review['status'] = 'accepted';
  review['reviewer_role'] = 'test_reviewer';
  review['reviewed_at'] = '2026-10-07T00:00:00Z';
  review['rationale'] = 'TEST ONLY independent acceptance evidence.';
  final collisions = _object(candidate['collision_review']);
  for (final kind in ['normalized_name', 'semantic_duplicate']) {
    final decision = _object(collisions[kind]);
    decision['status'] = 'clear';
    decision['evidence_pointer'] = '/full_catalog/$kind';
    decision['note'] = 'TEST ONLY full catalog comparison.';
    decision['reviewer_role'] = 'test_reviewer';
    decision['reviewed_at'] = '2026-10-07T00:00:00Z';
  }
  return candidate;
}

Map<String, Object?> _boundSource(
  Map<String, Object?> candidate,
  Map<String, Object?> family,
) {
  final source = _sourceSelection(family);
  source['candidate_id'] = candidate['candidate_id'];
  source['candidate_identity'] = _copy(_object(candidate['proposed_identity']));
  source['coverage_group'] = _object(candidate['coverage'])['group'];
  final qualification = _object(source['coverage_qualification']);
  qualification['kind'] = source['coverage_group'] == 'fitness_basic'
      ? 'fitness_logging_policy'
      : 'cultural_identity_reference';
  return source;
}

Map<String, Object?> _syntheticSurveyArtifact(Map<String, Object?> source) {
  final family = _object(source['source']);
  final approval = _object(family['separate_policy_approval']);
  return {
    'format': 'noura.survey_approval',
    'authorization': 'usda_survey_fndds',
    'dataset_family': 'usda_survey_fndds',
    'status': 'approved',
    'decision_id': approval['decision_id'],
    'approved_release': family['release'],
    'archive_url': family['archive_url'],
    'archive_filename': family['archive_filename'],
    'archive_sha256': family['archive_sha256'],
    'approver_role': approval['approver_role'],
    'approved_at': approval['approved_at'],
  };
}

Map<String, List<int>> _attachSurveyArtifact(
  Map<String, Object?> source,
  Map<String, Object?> artifact,
) {
  final approval = _object(
    _object(source['source'])['separate_policy_approval'],
  );
  final bytes = utf8.encode(jsonEncode(artifact));
  approval['artifact_sha256'] = sha256.convert(bytes).toString();
  return {approval['artifact_path']! as String: bytes};
}

bool _pointerExists(Object? root, String pointer) {
  if (pointer.isEmpty) return true;
  if (!pointer.startsWith('/')) return false;
  Object? current = root;
  for (final segment in pointer.substring(1).split('/')) {
    final token = segment.replaceAll('~1', '/').replaceAll('~0', '~');
    if (current is Map) {
      if (!current.containsKey(token)) return false;
      current = current[token];
    } else if (current is List) {
      final index = int.tryParse(token);
      if (index == null || index < 0 || index >= current.length) return false;
      current = current[index];
    } else {
      return false;
    }
  }
  return true;
}

Future<ProcessResult> _runCli(
  Map<String, Object?> candidate,
  Map<String, Object?> source, {
  Map<String, Object?>? manufacturer,
  Map<String, Object?>? recipe,
  Map<String, List<int>> artifacts = const {},
}) async {
  final directory = Directory.systemTemp.createTempSync('noura_4c1_test_');
  try {
    String write(String name, Object value) {
      final file = File('${directory.path}/$name');
      file.writeAsStringSync(jsonEncode(value));
      return file.path;
    }

    final args = <String>[
      '--packages=.dart_tool/package_config.json',
      'bin/validate_expansion_research_contract.dart',
      '--candidate',
      write('candidate.json', candidate),
      '--source-selection',
      write('source.json', source),
      '--candidate-schema',
      '$_researchRoot/${_schemaFiles['candidate']}',
      '--source-schema',
      '$_researchRoot/${_schemaFiles['source']}',
      '--recipe-schema',
      '$_researchRoot/${_schemaFiles['recipe']}',
      '--manufacturer-schema',
      '$_researchRoot/${_schemaFiles['manufacturer']}',
    ];
    if (recipe != null) args.addAll(['--recipe', write('recipe.json', recipe)]);
    if (manufacturer != null) {
      args.addAll(['--manufacturer', write('manufacturer.json', manufacturer)]);
    }
    if (artifacts.isNotEmpty) {
      final entry = artifacts.entries.single;
      final file = File('${directory.path}/approval.json');
      file.writeAsBytesSync(entry.value);
      args.addAll([
        '--survey-approval-artifact',
        file.path,
        '--survey-approval-repository-path',
        entry.key,
      ]);
    }
    return await Process.run(
      Platform.resolvedExecutable,
      args,
      workingDirectory: Directory.current.path,
    );
  } finally {
    directory.deleteSync(recursive: true);
  }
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
