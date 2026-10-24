import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noura_food_catalog/src/expansion_nutrient_draft.dart';
import 'package:test/test.dart';

const _filename = 'FoodData_Central_foundation_food_json_TEST_ONLY.zip';
const _root = 'FoundationFoods';
const _record =
    '{"fdcId":12345,"foodClass":"FinalFood",'
    '"description":"TEST ONLY food","publicationDate":"1/2/2026",'
    '"foodNutrients":['
    '{"id":11,"nutrient":{"id":1003,"number":"203","name":"Protein","unitName":"g","rank":600},"amount":1.20,"foodNutrientDerivation":{"code":"A","foodNutrientSource":{}}},'
    '{"id":12,"nutrient":{"id":1005,"number":"205","name":"Carbohydrate, by difference","unitName":"g","rank":1110},"amount":0.000,"foodNutrientDerivation":{"code":"Z","foodNutrientSource":{"code":"1"}}},'
    '{"id":13,"nutrient":{"id":1004,"number":"204","name":"Total lipid (fat)","unitName":"g","rank":800},"amount":2.50},'
    '{"id":14,"nutrient":{"id":2047,"number":"957","name":"Energy (Atwater General Factors)","unitName":"kcal","rank":290},"amount":10.0},'
    '{"id":15,"nutrient":{"id":2048,"number":"958","name":"Energy (Atwater Specific Factors)","unitName":"kcal","rank":300},"amount":11.0}'
    ']}';

Map<String, Object?> _copy(Map<String, Object?> value) =>
    (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();

final class _Fixture {
  _Fixture(
    this.directory,
    this.archive,
    this.source,
    this.candidates,
    this.archiveBytes,
  );

  final Directory directory;
  final File archive;
  final Map<String, Object?> source;
  final List<Object?> candidates;
  final List<int> archiveBytes;

  Future<ExpansionDraftResult> run({Map<String, Object?>? compare}) =>
      const ExpansionNutrientDraftGenerator().generate(
        source: source,
        candidates: candidates,
        archives: {_filename: archive},
        compareLedger: compare,
      );

  void dispose() => directory.deleteSync(recursive: true);
}

_Fixture _fixture([String rawRecord = _record]) {
  final directory = Directory.systemTemp.createTempSync(
    'noura-draft-test-only-',
  );
  final archive = File('${directory.path}${Platform.pathSeparator}$_filename');
  final member = _filename.replaceFirst('.zip', '.json');
  final bytes = _storedZip(member, utf8.encode('{"$_root":[$rawRecord,null]}'));
  archive.writeAsBytesSync(bytes);
  final rows = <Map<String, Object?>>[];
  const ids = ['1003', '1005', '1004', '2047', '2048'];
  const rowIds = ['11', '12', '13', '14', '15'];
  const roles = ['protein', 'carbohydrate', 'fat', 'energy', 'energy'];
  const units = ['g', 'g', 'g', 'kcal', 'kcal'];
  for (var i = 0; i < ids.length; i++) {
    rows.add({
      'role': roles[i],
      'nutrient_id': ids[i],
      'food_nutrient_row_id': rowIds[i],
      'unit': units[i],
      'record_locator': '/$_root/0/foodNutrients/$i',
    });
  }
  final candidate = <String, Object?>{
    'candidate_id': 'c51',
    'batch_id': 'batch_02',
    'proposed_identity': {
      'vietnamese_name': 'TEST ONLY',
      'english_name': 'TEST ONLY food',
    },
    'coverage': {'group': 'western'},
    'independent_review': {'status': 'accepted'},
  };
  final source = <String, Object?>{
    'batch_id': 'batch_02',
    'document_review': {'status': 'accepted'},
    'approval_limits': {'nutrients_approved': false},
    'entries': [
      {
        'candidate_binding': {
          'candidate_id': 'c51',
          'candidate_number': 51,
          'proposed_key': 'starter-v1-c51',
          'coverage_group': 'western',
          'candidate_identity': candidate['proposed_identity'],
          'candidate_review': {'status': 'accepted'},
        },
        'selected': {
          'source': {
            'family': 'usda_foundation',
            'archive_url': 'https://fdc.nal.usda.gov/fdc-datasets/$_filename',
            'archive_filename': _filename,
            'archive_bytes': bytes.length,
            'archive_sha256': sha256.convert(bytes).toString(),
            'json_root': _root,
            'record': {
              'fdc_id': '12345',
              'exact_description': 'TEST ONLY food',
              'publication_date': '2026-01-02',
              'record_pointer': '/$_root/0',
            },
          },
        },
        'source_review': {'status': 'accepted'},
        'nutrient_presence': {'rows': rows},
        'preparation': {'disposition': 'acceptable_unspecified'},
        'edible_basis': {'disposition': 'acceptable_unspecified'},
        'risk_review': {'risks': []},
        'approval_limits': {'nutrients_approved': false},
      },
    ],
  };
  return _Fixture(directory, archive, source, [candidate], bytes);
}

List<int> _storedZip(String member, List<int> payload) {
  final name = utf8.encode(member);
  var crc = 0xffffffff;
  for (final byte in payload) {
    crc ^= byte;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xedb88320 : crc >> 1;
    }
  }
  crc = (crc ^ 0xffffffff) & 0xffffffff;
  final out = BytesBuilder();
  void u16(int value) => out.add([value & 255, (value >> 8) & 255]);
  void u32(int value) {
    u16(value);
    u16(value >> 16);
  }

  u32(0x04034b50);
  u16(20);
  u16(0);
  u16(0);
  u16(0);
  u16(0);
  u32(crc);
  u32(payload.length);
  u32(payload.length);
  u16(name.length);
  u16(0);
  out.add(name);
  out.add(payload);
  final centralOffset = out.length;
  u32(0x02014b50);
  u16(20);
  u16(20);
  u16(0);
  u16(0);
  u16(0);
  u16(0);
  u32(crc);
  u32(payload.length);
  u32(payload.length);
  u16(name.length);
  u16(0);
  u16(0);
  u16(0);
  u16(0);
  u32(0);
  u32(0);
  out.add(name);
  final centralLength = out.length - centralOffset;
  u32(0x06054b50);
  u16(0);
  u16(0);
  u16(1);
  u16(1);
  u32(centralLength);
  u32(centralOffset);
  u16(0);
  return out.takeBytes();
}

void main() {
  test(
    'TEST ONLY ZIP preserves lexemes, dual energy, zero and metadata states',
    () async {
      final fixture = _fixture();
      try {
        final before = sha256
            .convert(fixture.archive.readAsBytesSync())
            .toString();
        final first = await fixture.run();
        final second = await fixture.run();
        expect(jsonEncode(first.draft), jsonEncode(second.draft));
        expect(jsonEncode(first.exceptions), jsonEncode(second.exceptions));
        expect(
          sha256.convert(fixture.archive.readAsBytesSync()).toString(),
          before,
        );
        final entry = (first.draft['entries'] as List).single as Map;
        final rows = (entry['nutrients'] as List).cast<Map>();
        expect(rows.length, 5);
        expect(rows.map((r) => r['food_nutrient_row_id']), [
          '11',
          '12',
          '13',
          '14',
          '15',
        ]);
        expect(rows.map((r) => r['amount_lexeme']), [
          '1.20',
          '0.000',
          '2.50',
          '10.0',
          '11.0',
        ]);
        expect(entry['energy_policy_selected_id'], '2048');
        expect(rows[3]['policy_selected'], false);
        expect(rows[4]['policy_selected'], true);
        expect(rows[1]['zero_classification'], 'assumed_zero');
        final firstMeta = rows[0]['metadata'] as Map;
        final thirdMeta = rows[2]['metadata'] as Map;
        expect(
          (firstMeta['foodNutrientSource'] as Map)['presence'],
          'present_empty',
        );
        expect((thirdMeta['foodNutrientSource'] as Map)['presence'], 'absent');
        expect(first.hasBlocking, false);
        expect(
          (first.exceptions['items'] as List).any(
            (i) => (i as Map)['code'] == 'energy.dual_2048_policy',
          ),
          true,
        );
      } finally {
        fixture.dispose();
      }
    },
  );

  test('missing amount and comparison mismatch are blocking', () async {
    final fixture = _fixture(
      _record.replaceFirst('"amount":2.50', '"amount":null'),
    );
    try {
      final report = await fixture.run(
        compare: {
          'entries': [
            {
              'candidate_binding': {'candidate_id': 'c51'},
              'source_binding': {'selected_fdc_id': '12345'},
              'nutrients': [
                {
                  'nutrient_id': '1003',
                  'food_nutrient_row_id': 'wrong',
                  'amount_lexeme': '9',
                },
              ],
            },
          ],
        },
      );
      expect(report.hasBlocking, true);
      final codes = (report.exceptions['items'] as List)
          .map((i) => (i as Map)['code'])
          .toSet();
      expect(codes, contains('nutrient.amount_missing'));
      expect(codes, contains('comparison.row_or_token_mismatch'));
    } finally {
      fixture.dispose();
    }
  });

  test('missing required nutrient row is blocking', () async {
    final fixture = _fixture(_record.replaceFirst('"id":1004', '"id":9999'));
    try {
      final report = await fixture.run();
      expect(report.hasBlocking, true);
      expect(
        (report.exceptions['items'] as List).any(
          (item) => (item as Map)['code'] == 'nutrient.identity_mismatch',
        ),
        true,
      );
    } finally {
      fixture.dispose();
    }
  });

  test('selected FDC mismatch and wrong archive hash fail closed', () async {
    final fixture = _fixture();
    try {
      final changed = _copy(fixture.source);
      final entry = (changed['entries'] as List).single as Map;
      final source = ((entry['selected'] as Map)['source'] as Map);
      (source['record'] as Map)['fdc_id'] = '99999';
      await expectLater(
        const ExpansionNutrientDraftGenerator().generate(
          source: changed,
          candidates: fixture.candidates,
          archives: {_filename: fixture.archive},
        ),
        throwsA(
          isA<DraftEvidenceException>().having(
            (e) => e.code,
            'code',
            'record.fdc_mismatch',
          ),
        ),
      );
      (source['record'] as Map)['fdc_id'] = '12345';
      source['archive_sha256'] = '0' * 64;
      await expectLater(
        const ExpansionNutrientDraftGenerator().generate(
          source: changed,
          candidates: fixture.candidates,
          archives: {_filename: fixture.archive},
        ),
        throwsA(
          isA<DraftEvidenceException>().having(
            (e) => e.code,
            'code',
            'archive.hash_mismatch',
          ),
        ),
      );
    } finally {
      fixture.dispose();
    }
  });

  final sr = Platform.environment['NOURA_SR_ARCHIVE'];
  final foundation = Platform.environment['NOURA_FOUNDATION_ARCHIVE'];
  test(
    'accepted c41-c50: 42 actual ZIP row IDs and amount tokens match',
    () async {
      const research = '../../data/food_catalog/research/expansion_v1';
      final source =
          (jsonDecode(
                    File(
                      '$research/source_selection.batch_01.json',
                    ).readAsStringSync(),
                  )
                  as Map)
              .cast<String, Object?>();
      final candidates =
          (jsonDecode(
                    File(
                      '$research/candidate_spec.batch_01.json',
                    ).readAsStringSync(),
                  )
                  as List)
              .cast<Object?>();
      final ledger =
          (jsonDecode(
                    File(
                      '$research/nutrient_curation.batch_01.json',
                    ).readAsStringSync(),
                  )
                  as Map)
              .cast<String, Object?>();
      final inputs = [
        '$research/source_selection.batch_01.json',
        '$research/candidate_spec.batch_01.json',
        '$research/nutrient_curation.batch_01.json',
      ];
      final before = [
        for (final path in inputs)
          sha256.convert(File(path).readAsBytesSync()).toString(),
      ];
      final result = await const ExpansionNutrientDraftGenerator().generate(
        source: source,
        candidates: candidates,
        archives: {
          File(sr!).uri.pathSegments.last: File(sr),
          File(foundation!).uri.pathSegments.last: File(foundation),
        },
        compareLedger: ledger,
      );
      final rows = (result.draft['entries'] as List).expand(
        (entry) => ((entry as Map)['nutrients'] as List),
      );
      expect(rows.length, 42);
      expect([
        for (final path in inputs)
          sha256.convert(File(path).readAsBytesSync()).toString(),
      ], before);
      final entries = {
        for (final entry in result.draft['entries'] as List)
          (entry as Map)['candidate_id']: entry,
      };
      final codRows = ((entries['c43'] as Map)['nutrients'] as List)
          .cast<Map>();
      expect(
        codRows.singleWhere(
          (row) => row['nutrient_id'] == '1005',
        )['amount_lexeme'],
        '0.000',
      );
      expect(
        codRows.singleWhere(
          (row) => row['nutrient_id'] == '1005',
        )['zero_classification'],
        'assumed_zero',
      );
      for (final id in ['c44', 'c45']) {
        final entry = entries[id] as Map;
        final energyRows = ((entry['nutrients'] as List).cast<Map>())
            .where((row) => row['role'] == 'energy')
            .toList();
        expect(energyRows.map((row) => row['nutrient_id']), ['2047', '2048']);
        expect(energyRows.map((row) => row['policy_selected']), [false, true]);
      }
      expect(result.hasBlocking, false, reason: jsonEncode(result.exceptions));
      expect(
        (result.exceptions['items'] as List).any(
          (item) => (item as Map)['code'].toString().startsWith('comparison.'),
        ),
        false,
      );
    },
    skip: sr == null || foundation == null,
  );
}
