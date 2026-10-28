import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:noura_food_catalog/src/expansion_source_screen.dart';
import 'package:test/test.dart';

const _name = 'FoodData_Central_sr_legacy_food_json_TEST_ONLY.zip';
const _member = 'FoodData_Central_sr_legacy_food_json_TEST_ONLY.json';
const _record =
    '{"fdcId":12345,"foodClass":"FinalFood","dataType":"SR Legacy",'
    '"description":"Pancakes, buttermilk, prepared from recipe",'
    '"publicationDate":"4/1/2019","foodNutrients":['
    '{"id":501,"nutrient":{"id":1003,"unitName":"g"},"amount":1.20},'
    '{"id":502,"nutrient":{"id":1008,"unitName":"kcal"},"amount":10.0}]}';

final class _Fixture {
  _Fixture(this.directory, this.archive, this.candidate, this.plan, this.pins);

  final Directory directory;
  final File archive;
  final List<Object?> candidate;
  final Map<String, Object?> plan;
  final Map<String, Object?> pins;

  Future<Map<String, Object?>> run() => const ExpansionSourceScreen().inspect(
    candidates: candidate,
    plan: plan,
    pinLedger: pins,
    archives: {_name: archive},
  );

  void dispose() => directory.deleteSync(recursive: true);
}

_Fixture _fixture({String record = _record}) {
  final directory = Directory.systemTemp.createTempSync(
    'noura-screen-test-only-',
  );
  final archive = File('${directory.path}${Platform.pathSeparator}$_name');
  final bytes = _storedZip(_member, utf8.encode('{"SRLegacyFoods":[$record]}'));
  archive.writeAsBytesSync(bytes);
  final candidate = <String, Object?>{
    'candidate_id': 'c56',
    'batch_id': 'batch_02',
    'proposed_identity': {
      'vietnamese_name': 'TEST ONLY pancake',
      'english_name': 'TEST ONLY pancakes',
    },
    'independent_review': {
      'status': 'accepted',
      'rationale': 'TEST ONLY identity acceptance; no source acceptance.',
    },
    'preparation_requirement': 'TEST ONLY cooked buttermilk pancake',
    'edible_basis_requirement': 'TEST ONLY cooked edible pancake',
  };
  final plan = <String, Object?>{
    'format': 'noura.source_screen_plan.research_only.v1',
    'status': 'research_only_unselected',
    'batch_id': 'batch_02',
    'entries': [
      {
        'candidate_id': 'c56',
        'route': 'generic_archive_research',
        'recipe': null,
        'qualifier_gaps': ['TEST ONLY topping not established'],
        'records': [
          {
            'archive_filename': _name,
            'fdc_id': '12345',
            'role': 'generic_lead',
            'expected_description':
                'Pancakes, buttermilk, prepared from recipe',
            'description_qualifiers': ['buttermilk', 'prepared from recipe'],
            'reason': 'TEST ONLY generic research lead',
          },
        ],
      },
    ],
  };
  final pins = <String, Object?>{
    'document_review': {'status': 'accepted'},
    'entries': [
      {
        'selected': {
          'source': {
            'family': 'usda_sr_legacy',
            'archive_filename': _name,
            'archive_url': 'https://fdc.nal.usda.gov/fdc-datasets/$_name',
            'archive_bytes': bytes.length,
            'archive_sha256': sha256.convert(bytes).toString(),
            'json_root': 'SRLegacyFoods',
          },
        },
      },
    ],
  };
  return _Fixture(directory, archive, [candidate], plan, pins);
}

Map<String, Object?> _copy(Map<String, Object?> value) =>
    (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();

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
    'TEST ONLY extraction is pinned, read-only, and omits amounts',
    () async {
      final fixture = _fixture();
      try {
        final before = fixture.archive.readAsBytesSync();
        final first = await fixture.run();
        final second = await fixture.run();
        expect(jsonEncode(first), jsonEncode(second));
        expect(fixture.archive.readAsBytesSync(), before);
        expect(fixture.directory.listSync(), hasLength(1));
        expect(first['source_v2_proposals'], 0);
        expect(first['source_reviews_accepted'], 0);
        final entry = ((first['entries'] as List).single as Map);
        expect(entry['source_review'], 'not_started');
        final record = ((entry['archive_records'] as List).single as Map);
        expect(record['fdc_id'], '12345');
        expect(record['record_pointer'], '/SRLegacyFoods/0');
        expect(record['description_qualifiers'], [
          'buttermilk',
          'prepared from recipe',
        ]);
        final rows = (record['nutrient_rows'] as List).cast<Map>();
        expect(rows.map((r) => r['nutrient_id']), ['1003', '1008']);
        expect(rows.map((r) => r['food_nutrient_row_id']), ['501', '502']);
        expect(jsonEncode(first), isNot(contains('"amount"')));
        final codes = (first['exceptions'] as List)
            .map((e) => (e as Map)['code'])
            .toSet();
        expect(codes, isNot(contains('contract.candidate_key_text_missing')));
        expect(codes, contains('qualifier.unproven'));
      } finally {
        fixture.dispose();
      }
    },
  );

  test(
    'TEST ONLY wrong hash and ZIP CRC are rejected before evidence',
    () async {
      final fixture = _fixture();
      try {
        final source = _copy(fixture.pins);
        final selected =
            ((source['entries'] as List).single as Map)['selected'] as Map;
        (selected['source'] as Map)['archive_sha256'] = '0' * 64;
        await expectLater(
          const ExpansionSourceScreen().inspect(
            candidates: fixture.candidate,
            plan: fixture.plan,
            pinLedger: source,
            archives: {_name: fixture.archive},
          ),
          throwsA(
            isA<SourceScreenError>().having(
              (e) => e.code,
              'code',
              'archive.hash_mismatch',
            ),
          ),
        );
        final corrupted = fixture.archive.readAsBytesSync();
        final marker = utf8.encode('"amount":1.20');
        var at = -1;
        for (var i = 0; i <= corrupted.length - marker.length; i++) {
          if (corrupted.sublist(i, i + marker.length).join(',') ==
              marker.join(',')) {
            at = i + marker.length - 4;
            break;
          }
        }
        expect(at, greaterThan(0));
        corrupted[at] = 0x39; // Valid JSON, invalid ZIP CRC.
        fixture.archive.writeAsBytesSync(corrupted);
        final updated = _copy(fixture.pins);
        final updatedSelected =
            ((updated['entries'] as List).single as Map)['selected'] as Map;
        (updatedSelected['source'] as Map)['archive_sha256'] = sha256
            .convert(corrupted)
            .toString();
        await expectLater(
          const ExpansionSourceScreen().inspect(
            candidates: fixture.candidate,
            plan: fixture.plan,
            pinLedger: updated,
            archives: {_name: fixture.archive},
          ),
          throwsA(
            isA<SourceScreenError>().having(
              (e) => e.code,
              'code',
              'archive.zip_integrity_invalid',
            ),
          ),
        );
      } finally {
        fixture.dispose();
      }
    },
  );

  test(
    'TEST ONLY identity mismatch and missing evidence are exceptions',
    () async {
      final fixture = _fixture();
      try {
        final plan = _copy(fixture.plan);
        final request =
            (((plan['entries'] as List).single as Map)['records'] as List)
                    .single
                as Map;
        request['expected_description'] = 'TEST ONLY different food';
        request['description_qualifiers'] = ['TEST ONLY missing qualifier'];
        final report = await const ExpansionSourceScreen().inspect(
          candidates: fixture.candidate,
          plan: plan,
          pinLedger: fixture.pins,
          archives: {_name: fixture.archive},
        );
        expect(
          (report['exceptions'] as List).map((e) => (e as Map)['code']),
          contains('record.description_mismatch'),
        );
        expect(
          (report['exceptions'] as List).map((e) => (e as Map)['code']),
          contains('record.qualifier_text_missing'),
        );
        request['fdc_id'] = '99999';
        final missing = await const ExpansionSourceScreen().inspect(
          candidates: fixture.candidate,
          plan: plan,
          pinLedger: fixture.pins,
          archives: {_name: fixture.archive},
        );
        expect(
          (missing['exceptions'] as List).map((e) => (e as Map)['code']),
          contains('record.missing'),
        );
      } finally {
        fixture.dispose();
      }
    },
  );

  test('TEST ONLY pending candidate review is rejected', () async {
    final fixture = _fixture();
    try {
      final candidate = _copy(fixture.candidate.single as Map<String, Object?>);
      (candidate['independent_review'] as Map)['status'] = 'pending';
      await expectLater(
        const ExpansionSourceScreen().inspect(
          candidates: [candidate],
          plan: fixture.plan,
          pinLedger: fixture.pins,
          archives: {_name: fixture.archive},
        ),
        throwsA(
          isA<SourceScreenError>().having(
            (e) => e.code,
            'code',
            'candidate.binding_invalid',
          ),
        ),
      );
    } finally {
      fixture.dispose();
    }
  });

  test('TEST ONLY wrong archive byte count is rejected', () async {
    final fixture = _fixture();
    try {
      final source = _copy(fixture.pins);
      final selected =
          ((source['entries'] as List).single as Map)['selected'] as Map;
      (selected['source'] as Map)['archive_bytes'] = 1;
      await expectLater(
        const ExpansionSourceScreen().inspect(
          candidates: fixture.candidate,
          plan: fixture.plan,
          pinLedger: source,
          archives: {_name: fixture.archive},
        ),
        throwsA(
          isA<SourceScreenError>().having(
            (e) => e.code,
            'code',
            'archive.size_mismatch',
          ),
        ),
      );
    } finally {
      fixture.dispose();
    }
  });

  test('TEST ONLY archive URL must bind to the pinned USDA filename', () async {
    final fixture = _fixture();
    try {
      final source = _copy(fixture.pins);
      final selected =
          ((source['entries'] as List).single as Map)['selected'] as Map;
      (selected['source'] as Map)['archive_url'] =
          'https://example.invalid/fdc-datasets/$_name';
      await expectLater(
        const ExpansionSourceScreen().inspect(
          candidates: fixture.candidate,
          plan: fixture.plan,
          pinLedger: source,
          archives: {_name: fixture.archive},
        ),
        throwsA(
          isA<SourceScreenError>().having(
            (e) => e.code,
            'code',
            'archive.url_mismatch',
          ),
        ),
      );
    } finally {
      fixture.dispose();
    }
  });

  test('TEST ONLY incomplete recipe stays outside source selection', () async {
    final fixture = _fixture();
    try {
      final plan = _copy(fixture.plan);
      final entry = (plan['entries'] as List).single as Map;
      entry['route'] = 'governed_recipe';
      entry['recipe'] = {
        'reference_uri': 'https://example.test/recipe',
        'verified_ingredients': ['TEST ONLY flour'],
        'exact_ingredient_pins': [],
        'measured_cooked_yield_grams': null,
        'reference_estimate': 'TEST ONLY count, not measured yield',
      };
      final record = (entry['records'] as List).single as Map;
      record['role'] = 'alternative';
      final report = await const ExpansionSourceScreen().inspect(
        candidates: fixture.candidate,
        plan: plan,
        pinLedger: fixture.pins,
        archives: {_name: fixture.archive},
      );
      expect(report['source_v2_proposals'], 0);
      expect(report['source_reviews_accepted'], 0);
      expect(report['routes'], {
        'governed_recipe': 1,
        'generic_archive_research': 0,
      });
      final codes = (report['exceptions'] as List)
          .map((e) => (e as Map)['code'])
          .toSet();
      expect(
        codes,
        containsAll([
          'recipe.ingredient_pins_missing',
          'recipe.measured_yield_missing',
          'record.alternative_excluded',
        ]),
      );
    } finally {
      fixture.dispose();
    }
  });
}
