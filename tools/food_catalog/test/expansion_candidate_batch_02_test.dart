import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

const _root = '../../data/food_catalog';
const _research = '$_root/research/expansion_v1';
const _names = <(String, String)>[
  ('Bánh pizza Margherita', 'Pizza Margherita'),
  ('Mì lasagna sốt Bolognese', 'Lasagne alla Bolognese'),
  ('Bánh mì baguette nguyên vị', 'Plain baguette'),
  ('Bánh quiche Lorraine', 'Quiche Lorraine'),
  ('Bánh pie táo nướng', 'Baked apple pie'),
  ('Bánh pancake sữa bơ', 'Buttermilk pancakes'),
  ('Bánh waffle Brussels, không phủ sốt', 'Plain Brussels waffle'),
  ('Bánh pretzel mềm', 'Soft pretzel'),
  ('Bánh mì kẹp phô mai nướng', 'Grilled cheese sandwich'),
  ('Bánh brownie sô cô la', 'Chocolate brownie'),
];

Map<String, dynamic> _map(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _batch(String name) =>
    (jsonDecode(File('$_research/$name').readAsStringSync()) as List)
        .map(_map)
        .toList();

List<String> _englishCatalogNames() {
  final names = <String>[];
  for (final line in File(
    '../../docs/FOOD_CATALOG_STARTER_SPEC.md',
  ).readAsLinesSync()) {
    final cells = line.split('|').map((cell) => cell.trim()).toList();
    if (cells.length <= 4 || !RegExp(r'^\d+$').hasMatch(cells[1])) continue;
    final number = int.parse(cells[1]);
    if (number == names.length + 1 && number <= 40) names.add(cells[3]);
  }
  return names;
}

void main() {
  final batch = _batch('candidate_spec.batch_02.json');
  final prior = _batch('candidate_spec.batch_01.json');
  final schema = JsonSchema.fromJson(
    _map(
      jsonDecode(
        File('$_research/candidate_spec.v1.schema.json').readAsStringSync(),
      ),
    ),
  );

  test(
    'batch 02 is closed, schema-valid and owner-reviewed for identity only',
    () {
      expect(batch, hasLength(10));
      for (var i = 0; i < batch.length; i++) {
        final item = batch[i];
        expect(
          () => schema.validate(item),
          returnsNormally,
          reason: 'c${51 + i}',
        );
        expect(item['candidate_id'], 'c${51 + i}');
        expect(item['batch_id'], 'batch_02');
        final identity = _map(item['proposed_identity']);
        expect(identity['vietnamese_name'], _names[i].$1);
        expect(identity['english_name'], _names[i].$2);
        expect(_map(item['allocation'])['state'], 'proposed');
        expect(_map(item['coverage'])['group'], 'western');
        final review = _map(item['independent_review']);
        expect(review['status'], 'accepted');
        expect(review['reviewer_role'], 'project_owner');
        expect(review['reviewed_at'], '2026-10-26T17:10:02Z');
        expect(review['rationale'], isNotEmpty);
        expect(review['rationale'], contains('No source'));
        expect(_map(item['approval_limits']).values, everyElement(isFalse));
        final evidence = (_map(item['coverage'])['evidence'] as List)
            .map(_map)
            .toList();
        expect(evidence, isNotEmpty);
        expect(evidence.first['kind'], 'cultural_identity_reference');
        expect(evidence.first['supports_group'], 'western');
        expect(evidence.first['reference'], startsWith('https://'));
        expect(
          evidence.first['evidence_pointer'],
          '/candidates/$i/coverage/rationale',
        );
        final note = evidence.first['note'] as String;
        expect(note, contains('Publisher:'));
        expect(note, contains('title:'));
        expect(note, contains('retrieved UTC 2026-10-25'));
        final collision = _map(item['collision_review']);
        expect(collision['catalog_version'], '4d3c-reviewed-v1');
        expect(collision['scope'], 'full_catalog_and_expansion');
        for (final kind in ['normalized_name', 'semantic_duplicate']) {
          final decision = _map(collision[kind]);
          expect(decision['status'], 'clear');
          expect(decision['reviewer_role'], 'candidate_research_reviewer');
          expect(
            decision['evidence_pointer'],
            '/candidates/$i/collision_review/$kind/note',
          );
        }
        expect(item.keys, isNot(contains('source_selection')));
        expect(item.keys, isNot(contains('nutrients')));
        expect(item.keys, isNot(contains('aliases')));
        expect(item.keys, isNot(contains('portions')));
        expect(item.keys, isNot(contains('manifest')));
      }
      expect(
        batch[4]['preparation_requirement'],
        contains('Pastry identity must be demonstrated by a governed recipe'),
      );
      expect(
        batch[4]['preparation_requirement'],
        contains('upper-crust geometry unspecified'),
      );
      final pancake = _map(batch[5]['proposed_identity']);
      expect(pancake['vietnamese_name'], 'Bánh pancake sữa bơ');
      expect(pancake['english_name'], 'Buttermilk pancakes');
      expect(
        batch[5]['preparation_requirement'],
        contains('topping and filling presence'),
      );
      expect(
        batch[5]['edible_basis_requirement'],
        contains('topping presence and inclusion remain unresolved'),
      );
      expect(
        batch[7]['preparation_requirement'],
        contains('surface salt and alkali wash are unspecified'),
      );
    },
  );

  test('all 120 existing and proposed identities normalize distinctly', () {
    final manifest = _map(
      jsonDecode(File('$_root/manifest.v1.json').readAsStringSync()),
    );
    expect(manifest['catalog_version'], '4d3c-reviewed-v1');
    final items = (manifest['items'] as List).map(_map).toList();
    expect(items, hasLength(40));
    final english = _englishCatalogNames();
    expect(english, hasLength(40));
    final names = <String>[
      ...items.map((item) => item['display_name'] as String),
      ...english,
      for (final candidate in [...prior, ...batch])
        _map(candidate['proposed_identity'])['vietnamese_name'] as String,
      for (final candidate in [...prior, ...batch])
        _map(candidate['proposed_identity'])['english_name'] as String,
    ];
    expect(names, hasLength(120));
    final normalizer = PostgresFoodNormalizer.fromPinnedRules(
      File('vendor/postgresql/unaccent.rules').readAsStringSync(),
    );
    final outputs = <String>{};
    for (final name in names) {
      expect(unicode.nfc(name), name, reason: name);
      final result = normalizer.normalize(name);
      expect(result.releaseSafe, isTrue, reason: name);
      expect(result.value, isNotEmpty, reason: name);
      expect(outputs.add(result.value), isTrue, reason: name);
    }
    expect(outputs, hasLength(120));
  });

  test(
    'schema rejects an accidental source field or incomplete accepted review',
    () {
      final extra = _map(jsonDecode(jsonEncode(batch.first)));
      extra['source_selection'] = {'fdc_id': 1};
      expect(
        () => schema.validate(extra),
        throwsA(isA<JsonSchemaValidationException>()),
      );
      final falseReview = _map(jsonDecode(jsonEncode(batch.first)));
      _map(falseReview['independent_review'])['reviewer_role'] = null;
      expect(
        () => schema.validate(falseReview),
        throwsA(isA<JsonSchemaValidationException>()),
      );
    },
  );
}
