import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

import 'fixtures/expansion_nutrient_test_only.dart';

typedef _Mutation = void Function(Map<String, Object?>);

ExpansionNutrientReport _check(
  Map<String, Object?> ledger, {
  String? candidateRaw,
  String? sourceRaw,
  List<String>? baselines,
  bool allowFixtures = true,
  String? raw,
}) => ExpansionNutrientCurationValidator(allowTestFixtures: allowFixtures)
    .validateJson(
      nutrientSource: raw ?? jsonEncode(ledger),
      nutrientSchemaSource: ExpansionNutrientTestOnly.nutrientSchemaRaw,
      candidateSource: candidateRaw ?? ExpansionNutrientTestOnly.candidateRaw,
      candidateSchemaSource: ExpansionNutrientTestOnly.candidateSchemaRaw,
      sourceSelectionSource: sourceRaw ?? ExpansionNutrientTestOnly.sourceRaw,
      sourceSelectionSchemaSource: ExpansionNutrientTestOnly.sourceSchemaRaw,
      existingNutrientLedgerSources:
          baselines ?? ExpansionNutrientTestOnly.baselineRaw,
    );

Set<String> _codes(ExpansionNutrientReport report) =>
    report.diagnostics.map((d) => d.code).toSet();

Map<String, Object?> _entry(Map<String, Object?> ledger, int n) =>
    ExpansionNutrientTestOnly.object(
      ExpansionNutrientTestOnly.list(ledger['entries'])[n - 41],
    );

List<Object?> _rows(Map<String, Object?> ledger, int n) =>
    ExpansionNutrientTestOnly.list(_entry(ledger, n)['nutrients']);

void main() {
  test('TEST ONLY schema is Draft 2020-12 and all object boundaries close', () {
    final schema = jsonDecode(ExpansionNutrientTestOnly.nutrientSchemaRaw);
    expect(schema[r'$schema'], 'https://json-schema.org/draft/2020-12/schema');
    expect(
      schema[r'$id'],
      'urn:noura:food-catalog:expansion-nutrient-curation:v1',
    );
    void visit(Object? value) {
      if (value is Map) {
        if (value['type'] == 'object') {
          expect(value['additionalProperties'], false);
        }
        for (final child in value.values) {
          visit(child);
        }
      } else if (value is List) {
        for (final child in value) {
          visit(child);
        }
      }
    }

    visit(schema);
  });

  test('TEST ONLY complete pending and accepted c41-c50 batches validate', () {
    for (final accepted in [false, true]) {
      final ledger = ExpansionNutrientTestOnly.ledger(accepted: accepted);
      JsonSchema.fromJson(
        jsonDecode(ExpansionNutrientTestOnly.nutrientSchemaRaw),
      ).validate(ledger);
      final report = _check(ledger);
      expect(report.errorCount, 0, reason: _codes(report).toString());
      expect(report.isValid, isTrue);
    }
  });

  test('TEST ONLY substituted schema bytes cannot reuse a committed ID', () {
    for (final altered in ['nutrient', 'candidate', 'source']) {
      final report =
          const ExpansionNutrientCurationValidator(
            allowTestFixtures: true,
          ).validateJson(
            nutrientSource: jsonEncode(ExpansionNutrientTestOnly.ledger()),
            nutrientSchemaSource:
                '${ExpansionNutrientTestOnly.nutrientSchemaRaw}${altered == 'nutrient' ? ' ' : ''}',
            candidateSource: ExpansionNutrientTestOnly.candidateRaw,
            candidateSchemaSource:
                '${ExpansionNutrientTestOnly.candidateSchemaRaw}${altered == 'candidate' ? ' ' : ''}',
            sourceSelectionSource: ExpansionNutrientTestOnly.sourceRaw,
            sourceSelectionSchemaSource:
                '${ExpansionNutrientTestOnly.sourceSchemaRaw}${altered == 'source' ? ' ' : ''}',
            existingNutrientLedgerSources:
                ExpansionNutrientTestOnly.baselineRaw,
          );
      expect(_codes(report), contains('schema.hash_mismatch'));
    }
  });

  test('TEST ONLY schema checkout CRLF and LF validate identically', () {
    final report =
        const ExpansionNutrientCurationValidator(
          allowTestFixtures: true,
        ).validateJson(
          nutrientSource: jsonEncode(ExpansionNutrientTestOnly.ledger()),
          nutrientSchemaSource: ExpansionNutrientTestOnly.nutrientSchemaRaw
              .replaceAll('\r\n', '\n')
              .replaceAll('\n', '\r\n'),
          candidateSource: ExpansionNutrientTestOnly.candidateRaw,
          candidateSchemaSource: ExpansionNutrientTestOnly.candidateSchemaRaw
              .replaceAll('\r\n', '\n'),
          sourceSelectionSource: ExpansionNutrientTestOnly.sourceRaw,
          sourceSelectionSchemaSource: ExpansionNutrientTestOnly.sourceSchemaRaw
              .replaceAll('\r\n', '\n'),
          existingNutrientLedgerSources: ExpansionNutrientTestOnly.baselineRaw,
        );
    expect(report.isValid, isTrue, reason: _codes(report).toString());
  });

  test('TEST ONLY c44 and c45 retain dual rows and select 2048', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    for (final n in [44, 45]) {
      final rows = _rows(ledger, n)
          .map(ExpansionNutrientTestOnly.object)
          .where((row) => row['role'] == 'energy')
          .toList();
      expect(rows.map((row) => row['nutrient_id']).toSet(), {'2047', '2048'});
      expect(
        rows.where((row) => row['selected'] == true).single['nutrient_id'],
        '2048',
      );
    }
    expect(_check(ledger).isValid, isTrue);
  });

  void rejected(String name, _Mutation mutate, String code) {
    test('TEST ONLY rejects $name', () {
      final ledger = ExpansionNutrientTestOnly.ledger();
      mutate(ledger);
      final report = _check(ledger);
      expect(_codes(report), contains(code), reason: name);
      expect(report.isValid, isFalse);
    });
  }

  rejected('wrong candidate ID', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['candidate_binding'],
    )['candidate_id'] = 'c42';
  }, 'candidate.binding_mismatch');
  rejected('wrong candidate name', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['candidate_binding'],
    )['english_name'] = 'TEST ONLY wrong identity';
  }, 'candidate.binding_mismatch');
  rejected('wrong selected FDC ID', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_binding'],
    )['selected_fdc_id'] = '999999999';
  }, 'source.binding_mismatch');
  rejected('wrong selected description', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_binding'],
    )['exact_description'] = 'TEST ONLY borrowed identity';
  }, 'source.binding_mismatch');
  rejected('changed archive bytes', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_binding'],
    )['archive_bytes'] = 99;
  }, 'source.binding_mismatch');
  rejected('changed license evidence', (d) {
    ExpansionNutrientTestOnly.object(
      ExpansionNutrientTestOnly.object(
        _entry(d, 41)['source_binding'],
      )['license_review'],
    )['note'] = 'TEST ONLY altered license';
  }, 'source.binding_mismatch');
  rejected('reordered governed risks', (d) {
    final constraints = ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_constraints'],
    );
    final risks = ExpansionNutrientTestOnly.list(
      ExpansionNutrientTestOnly.object(constraints['risk_review'])['risks'],
    );
    risks.insert(0, risks.removeLast());
  }, 'constraints.snapshot_mismatch');
  rejected('removed unresolved risk', (d) {
    final constraints = ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_constraints'],
    );
    ExpansionNutrientTestOnly.list(
      ExpansionNutrientTestOnly.object(constraints['risk_review'])['risks'],
    ).removeLast();
  }, 'constraints.snapshot_mismatch');
  rejected('changed source approval limit', (d) {
    final constraints = ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_constraints'],
    );
    ExpansionNutrientTestOnly.object(
      constraints['approval_limits'],
    )['nutrients_approved'] = true;
  }, 'schema.invalid');
  rejected('unspecified converted to exact match', (d) {
    final constraints = ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_constraints'],
    );
    ExpansionNutrientTestOnly.object(
      constraints['edible_basis'],
    )['disposition'] = 'exact_match';
  }, 'constraints.snapshot_mismatch');
  rejected('added exclusion claim', (d) {
    final constraints = ExpansionNutrientTestOnly.object(
      _entry(d, 41)['source_constraints'],
    );
    ExpansionNutrientTestOnly.list(
      ExpansionNutrientTestOnly.object(
        constraints['edible_basis'],
      )['excluded_materials'],
    ).add('TEST ONLY cooking liquid');
  }, 'constraints.snapshot_mismatch');
  rejected('correct snapshot with wrong digest', (d) {
    _entry(d, 41)['source_constraints_sha256'] = 'sha256:${'0' * 64}';
  }, 'constraints.digest_mismatch');
  rejected('different snapshot with recomputed digest', (d) {
    final entry = _entry(d, 41);
    final constraints = ExpansionNutrientTestOnly.object(
      entry['source_constraints'],
    );
    ExpansionNutrientTestOnly.object(
      constraints['preparation'],
    )['selected_record'] = 'TEST ONLY fabricated exact state';
    entry['source_constraints_sha256'] = expansionSourceConstraintsDigest(
      constraints,
    );
  }, 'constraints.snapshot_mismatch');
  rejected('borrowed rejected-alternative row ID', (d) {
    ExpansionNutrientTestOnly.object(
      _rows(d, 41).first,
    )['food_nutrient_row_id'] = '999999999';
  }, 'nutrient.source_row_mismatch');
  rejected('wrong nutrient ID on a selected row', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 41).first)['nutrient_id'] =
        '1004';
  }, 'nutrient.source_row_mismatch');
  rejected('duplicate foodNutrient row ID', (d) {
    ExpansionNutrientTestOnly.object(
      _rows(d, 41)[1],
    )['food_nutrient_row_id'] = ExpansionNutrientTestOnly.object(
      _rows(d, 41).first,
    )['food_nutrient_row_id'];
  }, 'nutrient.row_id_invalid');
  rejected('duplicate required role', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 41)[1])['role'] = 'protein';
  }, 'nutrient.identity_mismatch');
  rejected('missing required nutrient row', (d) {
    _rows(d, 44).removeAt(1);
  }, 'nutrient.required_missing');
  rejected('missing c44 alternative 2047', (d) {
    _rows(d, 44).removeWhere(
      (row) => ExpansionNutrientTestOnly.object(row)['nutrient_id'] == '2047',
    );
  }, 'energy.source_inventory_mismatch');
  rejected('missing c44 selected 2048', (d) {
    _rows(d, 44).removeWhere(
      (row) => ExpansionNutrientTestOnly.object(row)['nutrient_id'] == '2048',
    );
  }, 'energy.source_inventory_mismatch');
  rejected('unexpected 1008 mixed with dual rows', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 44).last)['nutrient_id'] = '1008';
  }, 'nutrient.source_row_mismatch');
  rejected('wrong selected energy', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 44).last)['selected'] = false;
    ExpansionNutrientTestOnly.object(
      _rows(d, 44)[_rows(d, 44).length - 2],
    )['selected'] = true;
  }, 'energy.selection_invalid');
  rejected('averaged canonical energy', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 44)['canonical_values'],
    )['energy'] = 107.5;
  }, 'canonical.source_mismatch');
  rejected('macro-derived canonical energy', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 41)['canonical_values'],
    )['energy'] = 138;
  }, 'energy.macro_derived');
  rejected('manual energy waiver', (d) {
    ExpansionNutrientTestOnly.object(
      _entry(d, 44)['energy_decision'],
    )['manual_review_required'] = true;
  }, 'energy.manual_review_pending');
  rejected('fifth decimal selected amount', (d) {
    final row = ExpansionNutrientTestOnly.object(_rows(d, 41).first);
    row['amount_lexeme'] = '10.00001';
    row['canonical_decimal'] = '10.00001';
    row['value'] = 10.00001;
  }, 'decimal.scale_exceeded');
  rejected('forged amount token independent of numeric JSON', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 41).first)['amount_lexeme'] =
        '11';
  }, 'decimal.source_mismatch');
  rejected('same value with different source decimal lexeme', (d) {
    final row = ExpansionNutrientTestOnly.object(_rows(d, 41).first);
    row['amount_lexeme'] = '10.0000';
    row['canonical_decimal'] = '10';
  }, 'decimal.source_mismatch');
  rejected('invalid zero classification', (d) {
    ExpansionNutrientTestOnly.object(
      _rows(d, 41).first,
    )['zero_classification'] = 'assumed_zero';
  }, 'zero.classification_invalid');
  rejected('metadata source-state mismatch', (d) {
    ExpansionNutrientTestOnly.object(_rows(d, 41).first)['nutrient_source'] = {
      'presence': 'not_applicable',
    };
  }, 'metadata.source_state_inconsistent');
  rejected('accepted batch with pending entries', (d) {
    d['review'] = ExpansionNutrientTestOnly.review(accepted: true);
  }, 'review.batch_incomplete');
  rejected('aliases cannot be approved', (d) {
    ExpansionNutrientTestOnly.object(d['approval_limits'])['aliases_approved'] =
        true;
  }, 'schema.invalid');
  rejected('unknown manifest item property', (d) {
    _entry(d, 41)['manifest_item'] = {'TEST_ONLY': true};
  }, 'schema.invalid');

  test('TEST ONLY raw negative zero and exponent are rejected', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    final raw = jsonEncode(ledger);
    expect(
      _codes(_check(ledger, raw: raw.replaceFirst('"value":10', '"value":-0'))),
      contains('decimal.negative_zero'),
    );
    expect(
      _codes(
        _check(ledger, raw: raw.replaceFirst('"value":10', '"value":1e1')),
      ),
      contains('decimal.exponent_forbidden'),
    );
  });

  test('TEST ONLY source and candidate review regressions are rejected', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    final source = ExpansionNutrientTestOnly.object(
      jsonDecode(ExpansionNutrientTestOnly.sourceRaw),
    );
    final sourceEntry = ExpansionNutrientTestOnly.object(
      ExpansionNutrientTestOnly.list(source['entries']).first,
    );
    ExpansionNutrientTestOnly.object(sourceEntry['source_review'])['status'] =
        'pending';
    final sourceCodes = _codes(_check(ledger, sourceRaw: jsonEncode(source)));
    expect(sourceCodes, contains('review.source_unaccepted'));
    expect(sourceCodes, contains('source.document_mismatch'));
    final candidate = ExpansionNutrientTestOnly.list(
      jsonDecode(ExpansionNutrientTestOnly.candidateRaw),
    );
    ExpansionNutrientTestOnly.object(
      ExpansionNutrientTestOnly.object(candidate.first)['independent_review'],
    )['reviewer_role'] = 'TEST_ONLY_wrong_reviewer';
    final candidateCodes = _codes(
      _check(ledger, candidateRaw: jsonEncode(candidate)),
    );
    expect(candidateCodes, contains('candidate.document_mismatch'));
  });

  test('TEST ONLY zero and metadata presence states remain explicit', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    final row = ExpansionNutrientTestOnly.object(_rows(ledger, 41).first);
    row['amount_lexeme'] = '0';
    row['canonical_decimal'] = '0';
    row['value'] = 0;
    row['derivation'] = {
      'presence': 'present',
      'code': 'Z',
      'description': 'TEST ONLY assumed-zero method',
    };
    row['nutrient_source'] = {'presence': 'absent_from_pinned_record'};
    row['zero_classification'] = 'assumed_zero';
    ExpansionNutrientTestOnly.object(
      _entry(ledger, 41)['canonical_values'],
    )['protein'] = 0;
    expect(_check(ledger).isValid, isTrue);
    row['derivation'] = {'presence': 'absent_from_pinned_record'};
    row['zero_classification'] = 'published_zero_cause_unknown';
    final report = _check(ledger);
    expect(report.isValid, isTrue);
    expect(_codes(report), contains('zero.published_cause_unknown'));
    row['derivation'] = {'presence': 'present_empty'};
    expect(_check(ledger).isValid, isTrue);
    row['derivation'] = {'presence': 'present_without_details'};
    row['nutrient_source'] = {'presence': 'present_empty'};
    expect(_check(ledger).isValid, isTrue);
    row['derivation'] = {'presence': 'not_applicable'};
    row['nutrient_source'] = {'presence': 'not_applicable'};
    expect(_check(ledger).isValid, isTrue);
  });

  test('TEST ONLY numeric trailing zeros are retained without rounding', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    final row = ExpansionNutrientTestOnly.object(_rows(ledger, 41).first);
    row['amount_lexeme'] = '10.0000';
    row['canonical_decimal'] = '10';
    final raw = jsonEncode(
      ledger,
    ).replaceFirst('"value":10', '"value":10.0000');
    expect(_check(ledger, raw: raw).isValid, isTrue);
  });

  test('TEST ONLY no parsed-document-plus-lexeme public entry point', () {
    final report = _check(ExpansionNutrientTestOnly.ledger());
    expect(report.isValid, isTrue);
    final source = File(
      'lib/src/expansion_nutrient_curation_validator.dart',
    ).readAsStringSync();
    expect(
      RegExp(
        r'ExpansionNutrientReport validate\w*\(',
      ).allMatches(source).map((match) => match.group(0)).toList(),
      ['ExpansionNutrientReport validateJson('],
    );
  });

  test(
    'TEST ONLY diagnostics are deterministic and point into submitted data',
    () {
      final ledger = ExpansionNutrientTestOnly.ledger();
      final entry = _entry(ledger, 41);
      ExpansionNutrientTestOnly.object(
        entry['source_constraints'],
      )['selected_record'] = 'changed';
      _entry(ledger, 44)['source_constraints_sha256'] = 'sha256:${'0' * 64}';
      final first = _check(ledger);
      final second = _check(ledger);
      expect(first.isValid, isFalse);
      expect(
        first.diagnostics.map((d) => '${d.code}:${d.path}').toList(),
        second.diagnostics.map((d) => '${d.code}:${d.path}').toList(),
      );
      final composite = <String, Object?>{
        'nutrient': ledger,
        'candidates': jsonDecode(ExpansionNutrientTestOnly.candidateRaw),
        'source': jsonDecode(ExpansionNutrientTestOnly.sourceRaw),
        'baselines': ExpansionNutrientTestOnly.baselineRaw
            .map(jsonDecode)
            .toList(),
      };
      for (final diagnostic in first.diagnostics) {
        expect(diagnostic.path, startsWith('/'));
        Object? cursor = composite;
        for (final encoded in diagnostic.path.substring(1).split('/')) {
          final segment = encoded.replaceAll('~1', '/').replaceAll('~0', '~');
          if (cursor is List) {
            final index = int.parse(segment);
            expect(index, inInclusiveRange(0, cursor.length - 1));
            cursor = cursor[index];
          } else {
            expect(cursor, isA<Map>());
            final object = cursor as Map;
            expect(object, contains(segment));
            cursor = object[segment];
          }
        }
      }
    },
  );

  test('TEST ONLY baseline collision and incomplete baseline fail', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    final baselines = [...ExpansionNutrientTestOnly.baselineRaw];
    final altered = ExpansionNutrientTestOnly.object(jsonDecode(baselines[0]));
    ExpansionNutrientTestOnly.object(
      ExpansionNutrientTestOnly.list(altered['entries']).first,
    )['selected_fdc_id'] = ExpansionNutrientTestOnly.object(
      _entry(ledger, 41)['source_binding'],
    )['selected_fdc_id'];
    baselines[0] = jsonEncode(altered);
    expect(
      _codes(_check(ledger, baselines: baselines)),
      contains('baseline.collision'),
    );
    expect(
      _codes(_check(ledger, baselines: baselines.take(4).toList())),
      contains('baseline.set_invalid'),
    );
  });

  test('TEST ONLY production mode pins the five accepted baseline bytes', () {
    final ledger = ExpansionNutrientTestOnly.ledger();
    ledger.remove('fixture_id');
    final original = _check(ledger, allowFixtures: false);
    expect(original.isValid, isTrue);
    final baselines = [...ExpansionNutrientTestOnly.baselineRaw];
    baselines[0] = '${baselines[0]} ';
    expect(
      _codes(_check(ledger, baselines: baselines, allowFixtures: false)),
      contains('baseline.hash_mismatch'),
    );
  });

  test(
    'TEST ONLY candidate/source raw byte edits invalidate pinned digests',
    () {
      final ledger = ExpansionNutrientTestOnly.ledger();
      final source = ExpansionNutrientTestOnly.object(
        jsonDecode(ExpansionNutrientTestOnly.sourceRaw),
      );
      final first = ExpansionNutrientTestOnly.object(
        ExpansionNutrientTestOnly.list(source['entries']).first,
      );
      ExpansionNutrientTestOnly.list(
        ExpansionNutrientTestOnly.object(first['risk_review'])['risks'],
      ).removeLast();
      expect(
        _codes(_check(ledger, sourceRaw: jsonEncode(source))),
        contains('source.document_mismatch'),
      );
      expect(
        _codes(
          _check(
            ledger,
            candidateRaw: '${ExpansionNutrientTestOnly.candidateRaw} ',
          ),
        ),
        contains('candidate.document_mismatch'),
      );
    },
  );

  test(
    'TEST ONLY CLI success, validation error, and sanitized argument error',
    () async {
      final dir = await Directory.systemTemp.createTemp('noura-4c3-test-only-');
      try {
        final ledgerPath = '${dir.path}/TEST_ONLY_nutrient.json';
        File(
          ledgerPath,
        ).writeAsStringSync(jsonEncode(ExpansionNutrientTestOnly.ledger()));
        final args = [
          'run',
          'bin/validate_expansion_nutrient_curation.dart',
          '--nutrient-schema',
          '${ExpansionNutrientTestOnly.research}/expansion_nutrient_curation.v1.schema.json',
          '--candidate-schema',
          '${ExpansionNutrientTestOnly.research}/candidate_spec.v1.schema.json',
          '--candidate',
          '${ExpansionNutrientTestOnly.research}/candidate_spec.batch_01.json',
          '--source-schema',
          '${ExpansionNutrientTestOnly.research}/source_selection.v2.schema.json',
          '--source-selection',
          '${ExpansionNutrientTestOnly.research}/source_selection.batch_01.json',
          '--ledger',
          ledgerPath,
          for (var i = 1; i <= 5; i++) ...[
            '--existing-nutrient-ledger',
            '${ExpansionNutrientTestOnly.starter}/nutrient_curation.batch_0$i.json',
          ],
          '--allow-test-fixtures',
        ];
        final before = File(ledgerPath).readAsBytesSync();
        final valid = await Process.run('dart', args);
        expect(valid.exitCode, 0, reason: valid.stdout.toString());
        expect(valid.stdout, contains('EXPANSION CURATION VALID'));
        expect(valid.stdout, isNot(contains(dir.path)));
        expect(File(ledgerPath).readAsBytesSync(), before);
        final invalidLedger = ExpansionNutrientTestOnly.ledger();
        _entry(invalidLedger, 41)['source_constraints_sha256'] =
            'sha256:${'0' * 64}';
        File(ledgerPath).writeAsStringSync(jsonEncode(invalidLedger));
        final invalid = await Process.run('dart', args);
        expect(invalid.exitCode, 1);
        expect(invalid.stdout, contains('constraints.digest_mismatch'));
        final repeated = await Process.run('dart', [
          ...args,
          '--ledger',
          ledgerPath,
        ]);
        expect(repeated.exitCode, 64);
        expect(repeated.stderr, contains('arguments.invalid'));
        final duplicateBaseline = await Process.run('dart', [
          ...args,
          '--existing-nutrient-ledger',
          '${ExpansionNutrientTestOnly.starter}/nutrient_curation.batch_01.json',
        ]);
        expect(duplicateBaseline.exitCode, 64);
        final missing = await Process.run('dart', [...args, '--candidate']);
        expect(missing.exitCode, 64);
        final unknown = await Process.run('dart', [...args, '--unexpected']);
        expect(unknown.exitCode, 64);
        final malformed = File(ledgerPath)..writeAsStringSync('{TEST ONLY');
        final malformedResult = await Process.run('dart', args);
        expect(malformedResult.exitCode, 1);
        expect(malformedResult.stdout, contains('json.invalid'));
        malformed.writeAsStringSync(jsonEncode(invalidLedger));
        final unavailableArgs = [...args];
        unavailableArgs[unavailableArgs.indexOf(ledgerPath)] =
            '${dir.path}/TEST_ONLY_missing.json';
        final unavailable = await Process.run('dart', unavailableArgs);
        expect(unavailable.exitCode, 1);
        expect(unavailable.stderr, contains('file.unavailable'));
      } finally {
        await dir.delete(recursive: true);
      }
    },
  );
}
