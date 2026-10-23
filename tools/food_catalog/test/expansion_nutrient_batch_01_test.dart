import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';

const _research = '../../data/food_catalog/research/expansion_v1';
const _starter = '../../data/food_catalog/research/starter_v1';
const _reviewedAt = '2026-10-23T10:27:34Z';

Map<String, Object?> _object(Object? value) =>
    (value as Map).cast<String, Object?>();
List<Object?> _list(Object? value) => (value as List).cast<Object?>();
Map<String, Object?> _copy(Map<String, Object?> value) =>
    _object(jsonDecode(jsonEncode(value)));

final _paths = [
  '$_research/nutrient_curation.batch_01.json',
  '$_research/expansion_nutrient_curation.v1.schema.json',
  '$_research/candidate_spec.batch_01.json',
  '$_research/candidate_spec.v1.schema.json',
  '$_research/source_selection.batch_01.json',
  '$_research/source_selection.v2.schema.json',
  for (var i = 1; i <= 5; i++) '$_starter/nutrient_curation.batch_0$i.json',
];

ExpansionNutrientReport _validate(List<List<int>> bytes) =>
    const ExpansionNutrientCurationValidator().validateBytes(
      nutrientBytes: bytes[0],
      nutrientSchemaSource: utf8.decode(bytes[1]),
      candidateBytes: bytes[2],
      candidateSchemaSource: utf8.decode(bytes[3]),
      sourceSelectionBytes: bytes[4],
      sourceSelectionSchemaSource: utf8.decode(bytes[5]),
      existingNutrientLedgerBytes: bytes.sublist(6),
    );

Object? _at(Object? root, String pointer) {
  Object? current = root;
  for (final segment in pointer.split('/').skip(1)) {
    if (current is Map) {
      if (!current.containsKey(segment)) return null;
      current = current[segment];
    } else if (current is List) {
      final index = int.tryParse(segment);
      if (index == null || index < 0 || index >= current.length) return null;
      current = current[index];
    } else {
      return null;
    }
  }
  return current;
}

void main() {
  final bytes = [for (final path in _paths) File(path).readAsBytesSync()];
  final ledger = _object(jsonDecode(utf8.decode(bytes[0])));
  final candidates = _list(jsonDecode(utf8.decode(bytes[2])));
  final source = _object(jsonDecode(utf8.decode(bytes[4])));
  final sourceEntries = _list(source['entries']);
  final entries = _list(ledger['entries']);

  test(
    'real production batch passes merged contract without altering inputs',
    () {
      final before = [
        for (final value in bytes) sha256.convert(value).toString(),
      ];
      final report = _validate(bytes);
      expect(report.errorCount, 0, reason: report.diagnostics.toString());
      expect(report.warningCount, greaterThan(0));
      expect(
        report.diagnostics.every(
          (diagnostic) => _at({'nutrient': ledger}, diagnostic.path) != null,
        ),
        isTrue,
      );
      expect([
        for (final path in _paths)
          sha256.convert(File(path).readAsBytesSync()).toString(),
      ], before);
    },
  );

  test('ten exact bindings have accepted nutrient evidence only', () {
    expect(ledger['fixture_id'], isNull);
    expect(_object(ledger['review'])['status'], 'accepted');
    expect(_object(ledger['review'])['reviewer_role'], 'project_owner');
    expect(_object(ledger['review'])['reviewed_at'], _reviewedAt);
    expect(_object(source['document_review'])['status'], 'accepted');
    expect(entries.length, 10);
    final ids = <String>{};
    final keys = <String>{};
    final fdcIds = <String>{};
    var acceptedEntries = 0;
    for (var i = 0; i < entries.length; i++) {
      final entry = _object(entries[i]);
      final candidate = _object(candidates[i]);
      final selection = _object(sourceEntries[i]);
      final binding = _object(entry['candidate_binding']);
      final sourceBinding = _object(entry['source_binding']);
      final selected = _object(_object(selection['selected'])['source']);
      final record = _object(selected['record']);
      final id = 'c${41 + i}';
      expect(binding['candidate_id'], id);
      expect(binding['proposed_key'], 'starter-v1-$id');
      expect(
        binding['vietnamese_name'],
        _object(candidate['proposed_identity'])['vietnamese_name'],
      );
      expect(
        binding['english_name'],
        _object(candidate['proposed_identity'])['english_name'],
      );
      expect(_object(binding['candidate_review'])['status'], 'accepted');
      expect(_object(sourceBinding['source_review'])['status'], 'accepted');
      expect(sourceBinding['selected_fdc_id'], record['fdc_id']);
      expect(sourceBinding['exact_description'], record['exact_description']);
      expect(sourceBinding['record_pointer'], record['record_pointer']);
      expect(ids.add(id), isTrue);
      expect(keys.add(binding['proposed_key'] as String), isTrue);
      expect(fdcIds.add(record['fdc_id'] as String), isTrue);
      final constraints = _object(entry['source_constraints']);
      expect(constraints['preparation'], selection['preparation']);
      expect(constraints['edible_basis'], selection['edible_basis']);
      expect(constraints['risk_review'], selection['risk_review']);
      expect(constraints['approval_limits'], source['approval_limits']);
      expect(
        _object(selection['preparation'])['disposition'],
        'acceptable_unspecified',
      );
      expect(
        _object(selection['edible_basis'])['disposition'],
        'acceptable_unspecified',
      );
      final risks = _list(_object(constraints['risk_review'])['risks']);
      expect(risks, isNotEmpty);
      expect(
        risks.every((risk) => _object(risk)['status'] == 'unresolved'),
        isTrue,
      );
      expect(
        entry['source_constraints_sha256'],
        expansionSourceConstraintsDigest(constraints),
      );
      expect(entry['curation_status'], 'accepted');
      expect(_object(entry['review'])['status'], 'accepted');
      expect(_object(entry['review'])['reviewer_role'], 'project_owner');
      expect(_object(entry['review'])['reviewed_at'], _reviewedAt);
      acceptedEntries++;
    }
    expect(acceptedEntries, 10);
    expect(ids, {for (var n = 41; n <= 50; n++) 'c$n'});
    expect(keys.length, 10);
    expect(fdcIds.length, 10);
    final starterNumbers = <int>{};
    final starterFdcIds = <String>{};
    for (final baselineBytes in bytes.sublist(6)) {
      final baseline = _object(jsonDecode(utf8.decode(baselineBytes)));
      for (final item in _list(baseline['entries'])) {
        final starter = _object(item);
        starterNumbers.add(starter['candidate_number'] as int);
        starterFdcIds.add(starter['selected_fdc_id'] as String);
      }
    }
    expect(starterNumbers.length, 40);
    expect(
      starterNumbers.intersection({for (var n = 41; n <= 50; n++) n}),
      isEmpty,
    );
    expect(starterFdcIds.intersection(fdcIds), isEmpty);
    final approvalLimits = _object(ledger['approval_limits']);
    expect(approvalLimits.values.every((value) => value == false), isTrue);
    for (final field in [
      'aliases_approved',
      'portions_approved',
      'manifest_ready',
      'publication_approved',
      'import_approved',
      'deployment_approved',
      'supabase_approved',
    ]) {
      expect(approvalLimits[field], false);
    }
  });

  test('exact archive-transcribed token and energy table is retained', () {
    const expected = <String, Map<String, String>>{
      'c41': {'1003': '9.02', '1004': '0.380', '1005': '20.1', '1008': '116'},
      'c42': {'1003': '8.86', '1004': '2.59', '1005': '27.4', '1008': '164'},
      'c43': {'1003': '22.8', '1004': '0.860', '1005': '0.000', '1008': '105'},
      'c44': {
        '1003': '21.5',
        '1004': '51.1',
        '1005': '20.0',
        '2047': '626',
        '2048': '584',
      },
      'c45': {
        '1003': '0.641',
        '1004': '0.220',
        '1005': '7.96',
        '2047': '36.4',
        '2048': '32.7',
      },
      'c46': {'1003': '1.21', '1004': '0.320', '1005': '3.11', '1008': '17.0'},
      'c47': {'1003': '0.990', '1004': '0.300', '1005': '6.03', '1008': '26.0'},
      'c48': {'1003': '23.3', '1004': '34.0', '1005': '2.44', '1008': '408'},
      'c49': {'1003': '8.20', '1004': '21.0', '1005': '45.8', '1008': '406'},
      'c50': {'1003': '5.37', '1004': '26.2', '1005': '63.8', '1008': '514'},
    };
    var acceptedRows = 0;
    for (final entryValue in entries) {
      final entry = _object(entryValue);
      final id = _object(entry['candidate_binding'])['candidate_id'] as String;
      final rows = _list(entry['nutrients']);
      expect(rows.length, expected[id]!.length);
      final byId = {
        for (final value in rows)
          _object(value)['nutrient_id'] as String: _object(value),
      };
      expect(byId.keys.toSet(), expected[id]!.keys.toSet());
      expect(
        rows
            .map((value) => _object(value)['food_nutrient_row_id'])
            .toSet()
            .length,
        rows.length,
      );
      for (final item in expected[id]!.entries) {
        final row = byId[item.key]!;
        expect(row['amount_lexeme'], item.value, reason: '$id ${item.key}');
        final canonical = item.value.contains('.')
            ? item.value
                  .replaceFirst(RegExp(r'0+$'), '')
                  .replaceFirst(RegExp(r'\.$'), '')
            : item.value;
        expect(row['canonical_decimal'], canonical);
        expect(_object(row['review'])['status'], 'accepted');
        expect(_object(row['review'])['reviewer_role'], 'project_owner');
        expect(_object(row['review'])['reviewed_at'], _reviewedAt);
        acceptedRows++;
        expect(row['selected'], item.key != '2047');
        expect(
          row['zero_classification'],
          id == 'c43' && item.key == '1005' ? 'assumed_zero' : 'not_zero',
        );
        for (final field in [
          'data_points',
          'min',
          'max',
          'median',
          'footnote',
          'derivation',
          'nutrient_source',
        ]) {
          expect(_object(row[field])['presence'], isNotNull);
        }
      }
      final dual = id == 'c44' || id == 'c45';
      final decision = _object(entry['energy_decision']);
      expect(decision['selected_id'], dual ? '2048' : '1008');
      expect(
        decision['policy_rule'],
        dual ? 'dual_specific_2048' : 'sole_1008',
      );
      expect(decision['exposed_ids'], dual ? ['2047', '2048'] : ['1008']);
    }
    expect(acceptedRows, 42);
  });

  test('metadata states and approval exclusions stay explicit', () {
    final rows = [
      for (final entry in entries)
        for (final row in _list(_object(entry)['nutrients'])) _object(row),
    ];
    expect(rows.length, 42);
    final present = <String, int>{};
    for (final field in ['data_points', 'min', 'max', 'median', 'footnote']) {
      present[field] = rows
          .where((row) => _object(row[field])['presence'] == 'present')
          .length;
    }
    expect(present, {
      'data_points': 31,
      'min': 12,
      'max': 12,
      'median': 6,
      'footnote': 0,
    });
    expect(
      rows
          .where(
            (row) =>
                _object(row['derivation'])['presence'] ==
                'present_without_details',
          )
          .length,
      9,
    );
    expect(
      rows
          .where(
            (row) =>
                _object(row['nutrient_source'])['presence'] == 'present_empty',
          )
          .length,
      9,
    );
    const forbidden = {
      'aliases',
      'portions',
      'recipes',
      'manifest',
      'manifest_item',
      'published',
      'imported',
    };
    expect(
      _object(ledger['approval_limits']).keys.any(forbidden.contains),
      isFalse,
    );
    for (final entry in entries) {
      expect(_object(entry).keys.any(forbidden.contains), isFalse);
    }
  });

  void rejectsAcceptedLifecycle(
    String name,
    void Function(Map<String, Object?>) mutate,
    String code,
  ) {
    test('accepted lifecycle rejects $name', () {
      final changed = _copy(ledger);
      mutate(changed);
      final changedBytes = [...bytes]..[0] = utf8.encode(jsonEncode(changed));
      final report = _validate(changedBytes);
      expect(report.isValid, isFalse);
      expect(
        report.diagnostics.any((diagnostic) => diagnostic.code == code),
        isTrue,
        reason: report.diagnostics.toString(),
      );
    });
  }

  rejectsAcceptedLifecycle('pending curation status', (changed) {
    _object(_list(changed['entries']).first)['curation_status'] = 'pending';
  }, 'review.status_mismatch');

  rejectsAcceptedLifecycle('pending entry review', (changed) {
    final first = _object(_list(changed['entries']).first);
    _object(first['review'])['status'] = 'pending';
  }, 'review.status_mismatch');

  rejectsAcceptedLifecycle('pending nutrient-row review', (changed) {
    final first = _object(_list(changed['entries']).first);
    final row = _object(_list(first['nutrients']).first);
    _object(row['review'])['status'] = 'pending';
  }, 'review.rows_incomplete');

  rejectsAcceptedLifecycle('row reviewer metadata missing', (changed) {
    final first = _object(_list(changed['entries']).first);
    final row = _object(_list(first['nutrients']).first);
    _object(row['review'])['reviewer_role'] = null;
  }, 'schema.invalid');

  rejectsAcceptedLifecycle('altered source preparation', (changed) {
    final first = _object(_list(changed['entries']).first);
    final constraints = _object(first['source_constraints']);
    _object(constraints['preparation'])['selected_record'] =
        'TEST ONLY altered preparation';
  }, 'constraints.snapshot_mismatch');

  rejectsAcceptedLifecycle('resolved source risk', (changed) {
    final first = _object(_list(changed['entries']).first);
    final constraints = _object(first['source_constraints']);
    final risks = _list(_object(constraints['risk_review'])['risks']);
    _object(risks.first)['status'] = 'resolved';
  }, 'constraints.snapshot_mismatch');

  rejectsAcceptedLifecycle('source nutrient approval', (changed) {
    final first = _object(_list(changed['entries']).first);
    final constraints = _object(first['source_constraints']);
    _object(constraints['approval_limits'])['nutrients_approved'] = true;
  }, 'schema.invalid');

  rejectsAcceptedLifecycle('portion approval', (changed) {
    _object(changed['approval_limits'])['portions_approved'] = true;
  }, 'schema.invalid');

  rejectsAcceptedLifecycle('manifest approval', (changed) {
    _object(changed['approval_limits'])['manifest_ready'] = true;
  }, 'schema.invalid');

  test('invalid energy mutation fails at a resolvable diagnostic pointer', () {
    final changed = _copy(ledger);
    final first = _object(_list(changed['entries']).first);
    _object(first['energy_decision'])['selected_id'] = '2048';
    final changedBytes = [...bytes]..[0] = utf8.encode(jsonEncode(changed));
    final report = _validate(changedBytes);
    expect(report.errorCount, greaterThan(0));
    expect(
      report.diagnostics.any(
        (d) =>
            d.code == 'energy.selection_invalid' &&
            _at({'nutrient': changed}, d.path) != null,
      ),
      isTrue,
    );
  });
}
