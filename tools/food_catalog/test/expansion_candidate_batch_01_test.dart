import 'dart:convert';
import 'dart:io';

import 'package:mcp_dart/mcp_dart.dart';
import 'package:noura_food_catalog/food_catalog.dart';
import 'package:test/test.dart';
import 'package:unorm_dart/unorm_dart.dart' as unicode;

const _root = '../../data/food_catalog';
const _batchPath = '$_root/research/expansion_v1/candidate_spec.batch_01.json';
const _schemaPath =
    '$_root/research/expansion_v1/candidate_spec.v1.schema.json';
const _manifestPath = '$_root/manifest.v1.json';
const _starterSpecPath = '../../docs/FOOD_CATALOG_STARTER_SPEC.md';
const _ownerReviewTime = '2026-10-07T17:22:53Z';
const _fitnessPolicy =
    'https://github.com/bihunganh/noura/blob/'
    '250f31efec5bed537266295619ece07bb0f9b8f1/'
    'docs/FOOD_CATALOG_EXPANSION_SPEC.md';

const _identities = <(String, String, String)>[
  (
    'Đậu lăng hạt khô, luộc chín, không muối',
    'Lentils, mature seeds, cooked, boiled, without salt',
    'fitness_basic',
  ),
  (
    'Đậu gà hạt khô, luộc chín, không muối',
    'Chickpeas, mature seeds, cooked, boiled, without salt',
    'fitness_basic',
  ),
  (
    'Cá tuyết Đại Tây Dương, nấu chín bằng nhiệt khô',
    'Atlantic cod, cooked, dry heat',
    'fitness_basic',
  ),
  ('Hạnh nhân nguyên hạt, sống', 'Almonds, whole, raw', 'fitness_basic'),
  ('Dâu tây tươi', 'Strawberries, raw', 'fitness_basic'),
  (
    'Bí ngòi cả vỏ, sống',
    'Squash, summer, zucchini, includes skin, raw',
    'fitness_basic',
  ),
  ('Ớt chuông đỏ, sống', 'Peppers, sweet, red, raw', 'fitness_basic'),
  ('Phô mai cheddar', 'Cheddar cheese', 'western'),
  ('Bánh croissant bơ', 'Butter croissant', 'western'),
  (
    'Bánh quy shortbread nguyên vị, sản xuất thương mại',
    'Cookies, shortbread, commercially prepared, plain',
    'western',
  ),
];

const _culturalReferences = <String>[
  'https://blogs.fcdo.gov.uk/martinoxley/2014/03/12/say-cheese-say-somerset-say-cheddar/',
  'https://www.france.fr/en/article/art-french-breakfast/',
  'https://www.visitscotland.com/things-to-do/food-drink/must-try-food',
];

Map<String, dynamic> _map(Object? value) =>
    (value as Map).cast<String, dynamic>();

List<Map<String, dynamic>> _batch() =>
    (jsonDecode(File(_batchPath).readAsStringSync()) as List)
        .map(_map)
        .toList();

Map<String, dynamic> _clone(Map<String, dynamic> value) =>
    _map(jsonDecode(jsonEncode(value)));

List<Map<String, dynamic>> _cloneBatch(List<Map<String, dynamic>> batch) =>
    batch.map(_clone).toList();

bool _schemaValid(JsonSchema schema, Object? value) {
  try {
    schema.validate(value);
    return true;
  } on JsonSchemaValidationException {
    return false;
  }
}

List<String> _existingEnglishLookupNames() {
  final names = <String>[];
  for (final line in File(_starterSpecPath).readAsLinesSync()) {
    final cells = line.split('|').map((cell) => cell.trim()).toList();
    if (cells.length <= 4 || !RegExp(r'^\d+$').hasMatch(cells[1])) continue;
    final number = int.parse(cells[1]);
    if (number == names.length + 1 && number <= 40) names.add(cells[3]);
  }
  return names;
}

List<String> _auditErrors(
  List<Map<String, dynamic>> batch,
  JsonSchema schema,
  PostgresFoodNormalizer normalizer,
) {
  final errors = <String>[];
  if (batch.length != 10) errors.add('batch.count');
  final manifest = _map(jsonDecode(File(_manifestPath).readAsStringSync()));
  final existing = (manifest['items'] as List).map(_map).toList();
  final english = _existingEnglishLookupNames();
  if (existing.length != 40 || english.length != 40) {
    errors.add('catalog.snapshot_count');
  }
  if (manifest['catalog_version'] != '4d3c-reviewed-v1') {
    errors.add('catalog.version');
  }
  final names = <String>[
    ...existing.map((item) => item['display_name'] as String),
    ...english,
    for (final candidate in batch)
      _map(candidate['proposed_identity'])['vietnamese_name'] as String,
    for (final candidate in batch)
      _map(candidate['proposed_identity'])['english_name'] as String,
  ];
  final normalized = <String>{};
  for (final name in names) {
    final result = normalizer.normalize(name);
    if (unicode.nfc(name) != name ||
        !result.releaseSafe ||
        result.value.isEmpty) {
      errors.add('identity.unsafe_or_non_nfc');
    }
    if (!normalized.add(result.value)) errors.add('identity.collision');
  }
  if (names.length != 100 || normalized.length != 100) {
    errors.add('identity.complete_scope');
  }
  final seenIds = <String>{};
  for (var i = 0; i < batch.length; i++) {
    final candidate = batch[i];
    if (!_schemaValid(schema, candidate)) errors.add('schema.invalid');
    final expectedId = 'c${41 + i}';
    if (candidate['candidate_id'] != expectedId ||
        !seenIds.add(candidate['candidate_id'] as String)) {
      errors.add('allocation.id');
    }
    if (candidate['format'] != 'noura.coverage_candidate' ||
        candidate['research_specification'] != 'coverage-expansion-v1' ||
        candidate['batch_id'] != 'batch_01') {
      errors.add('allocation.contract');
    }
    final allocation = _map(candidate['allocation']);
    if (allocation['kind'] != 'initial' ||
        allocation['state'] != 'proposed' ||
        allocation['replaces_candidate_id'] != null) {
      errors.add('allocation.state');
    }
    final identity = _map(candidate['proposed_identity']);
    final coverage = _map(candidate['coverage']);
    if (identity['vietnamese_name'] != _identities[i].$1 ||
        identity['english_name'] != _identities[i].$2 ||
        coverage['group'] != _identities[i].$3) {
      errors.add('identity.or_group');
    }
    final evidence = (coverage['evidence'] as List).map(_map).toList();
    if (evidence.isEmpty) {
      errors.add('coverage.evidence');
    } else if (i < 7) {
      if (!evidence.any(
        (entry) =>
            entry['kind'] == 'fitness_logging_policy' &&
            entry['supports_group'] == 'fitness_basic' &&
            entry['reference'] == _fitnessPolicy,
      )) {
        errors.add('coverage.fitness_policy');
      }
      final classificationText = [
        coverage['rationale'] as String,
        ...evidence.map((entry) => entry['note'] as String),
      ].join(' ').toLowerCase();
      if (!classificationText.contains('gram') ||
          !classificationText.contains('neutral') ||
          !classificationText.contains('distinct')) {
        errors.add('coverage.fitness_rationale');
      }
    } else {
      if (!evidence.any(
        (entry) =>
            (entry['kind'] == 'cultural_identity_reference' ||
                entry['kind'] == 'culinary_reference') &&
            entry['supports_group'] == 'western' &&
            entry['reference'] == _culturalReferences[i - 7] &&
            (entry['note'] as String).contains('Publisher:') &&
            (entry['note'] as String).contains('title:') &&
            (entry['note'] as String).contains('retrieved UTC 2026-10-07') &&
            (entry['note'] as String).contains('scope:'),
      )) {
        errors.add('coverage.cultural_evidence');
      }
    }
    final review = _map(candidate['independent_review']);
    if (review['status'] != 'accepted' ||
        review['reviewer_role'] != 'project_owner' ||
        review['reviewed_at'] != _ownerReviewTime ||
        !(review['rationale'] as String).contains('starter-v1-$expectedId') ||
        !(review['rationale'] as String).contains('research progression')) {
      errors.add('review.metadata_or_key');
    }
    final collision = _map(candidate['collision_review']);
    if (collision['catalog_version'] != '4d3c-reviewed-v1' ||
        collision['scope'] != 'full_catalog_and_expansion') {
      errors.add('collision.scope');
    }
    for (final kind in ['normalized_name', 'semantic_duplicate']) {
      final decision = _map(collision[kind]);
      final note = decision['note'] as String? ?? '';
      if (decision['status'] != 'clear' ||
          decision['evidence_pointer'] !=
              '/candidates/$i/collision_review/$kind/note' ||
          decision['reviewer_role'] != 'candidate_research_reviewer' ||
          decision['reviewed_at'] == null ||
          !note.contains('40-item catalog') && kind == 'semantic_duplicate' ||
          !note.contains('40 current Vietnamese names') &&
              kind == 'normalized_name' ||
          !note.contains('ten-item batch') && kind == 'semantic_duplicate' ||
          !note.contains('ten Vietnamese plus ten English') &&
              kind == 'normalized_name') {
        errors.add('collision.evidence');
      }
    }
    final limits = _map(candidate['approval_limits']);
    if (limits.values.any((value) => value != false) ||
        _map(candidate['dependencies'])['state'] != 'none_required' ||
        (_map(candidate['dependencies'])['pins'] as List).isNotEmpty) {
      errors.add('approval.boundary');
    }
    const prohibitedFields = {
      'source',
      'source_selection',
      'fdc_id',
      'nutrition',
      'nutrients',
      'aliases',
      'portions',
      'recipe',
      'product',
      'manifest',
      'published',
    };
    if (_containsField(candidate, prohibitedFields)) {
      errors.add('approval.prohibited_field');
    }
  }
  return errors;
}

bool _containsField(Object? value, Set<String> prohibited) {
  if (value is Map) {
    for (final entry in value.entries) {
      if (prohibited.contains(entry.key)) return true;
      if (_containsField(entry.value, prohibited)) return true;
    }
  } else if (value is List) {
    for (final child in value) {
      if (_containsField(child, prohibited)) return true;
    }
  }
  return false;
}

void main() {
  final schema = JsonSchema.fromJson(
    _map(jsonDecode(File(_schemaPath).readAsStringSync())),
  );
  final normalizer = PostgresFoodNormalizer.fromPinnedRules(
    File('vendor/postgresql/unaccent.rules').readAsStringSync(),
  );
  final committed = _batch();

  test('committed batch has ten schema-valid, owner-accepted candidates and '
      'complete-catalog evidence', () {
    expect(_auditErrors(committed, schema, normalizer), isEmpty);
  });

  test('canonical manifest remains forty reviewed items at 23/10/7', () {
    final manifest = _map(jsonDecode(File(_manifestPath).readAsStringSync()));
    final items = (manifest['items'] as List).map(_map).toList();
    expect(manifest['catalog_version'], '4d3c-reviewed-v1');
    expect(manifest['catalog_status'], 'curation');
    expect(items, hasLength(40));
    expect(
      items.every((item) => _map(item['review'])['status'] == 'reviewed'),
      isTrue,
    );
    final counts = <String, int>{};
    for (final item in items) {
      final group = item['coverage_group'] as String;
      counts[group] = (counts[group] ?? 0) + 1;
    }
    expect(counts, {'fitness_basic': 23, 'vietnamese': 10, 'western': 7});
  });

  test(
    'semantic review distinguishes each material identity beyond name equality',
    () {
      const required = <List<String>>[
        ['lentils', 'soybeans', 'mung beans'],
        ['chickpeas', 'soybeans', 'mung beans'],
        ['Atlantic cod', 'salmon', 'tilapia'],
        ['almond', 'peanut butter'],
        ['strawberry', 'banana', 'apple'],
        ['zucchini', 'cucumber'],
        ['red sweet', 'hot/chili'],
        ['cheddar', 'milk', 'yogurt'],
        ['croissant', 'whole-wheat bread', 'shortbread'],
        ['shortbread', 'bread', 'croissant'],
      ];
      for (var i = 0; i < committed.length; i++) {
        final note =
            _map(
                  _map(committed[i]['collision_review'])['semantic_duplicate'],
                )['note']
                as String;
        for (final term in required[i]) {
          expect(
            note.toLowerCase(),
            contains(term.toLowerCase()),
            reason: 'c${41 + i}: $term',
          );
        }
      }
    },
  );

  test(
    'negative mutations reject IDs, allocation, and missing cultural evidence',
    () {
      final wrongId = _cloneBatch(committed);
      wrongId[0]['candidate_id'] = 'c51';
      expect(
        _auditErrors(wrongId, schema, normalizer),
        contains('allocation.id'),
      );

      final wrongGroup = _cloneBatch(committed);
      _map(wrongGroup[7]['coverage'])['group'] = 'fitness_basic';
      expect(
        _auditErrors(wrongGroup, schema, normalizer),
        contains('identity.or_group'),
      );

      final missingCulture = _cloneBatch(committed);
      _map(missingCulture[7]['coverage'])['evidence'] = <Object?>[];
      expect(
        _auditErrors(missingCulture, schema, normalizer),
        contains('coverage.evidence'),
      );

      final fitnessOnlyWestern = _cloneBatch(committed);
      _map(fitnessOnlyWestern[7]['coverage'])['evidence'] = [
        {
          'kind': 'fitness_logging_policy',
          'supports_group': 'western',
          'reference': _fitnessPolicy,
          'evidence_pointer': '/candidates/7/coverage/rationale',
          'note': 'Fitness only.',
        },
      ];
      expect(
        _auditErrors(fitnessOnlyWestern, schema, normalizer),
        contains('coverage.cultural_evidence'),
      );
    },
  );

  test(
    'negative mutations reject incomplete review and collision evidence',
    () {
      final missingReview = _cloneBatch(committed);
      _map(missingReview[0]['independent_review'])['reviewed_at'] = null;
      expect(
        _auditErrors(missingReview, schema, normalizer),
        contains('review.metadata_or_key'),
      );

      final incompleteCollision = _cloneBatch(committed);
      _map(
        _map(incompleteCollision[0]['collision_review'])['normalized_name'],
      )['note'] = 'Batch-only comparison.';
      expect(
        _auditErrors(incompleteCollision, schema, normalizer),
        contains('collision.evidence'),
      );

      final wrongScope = _cloneBatch(committed);
      _map(wrongScope[0]['collision_review'])['scope'] = 'batch_01';
      expect(
        _auditErrors(wrongScope, schema, normalizer),
        contains('collision.scope'),
      );
    },
  );

  test(
    'negative mutations reject collisions, unknown properties, and source/nutrient fields',
    () {
      final duplicate = _cloneBatch(committed);
      _map(duplicate[1]['proposed_identity'])['vietnamese_name'] = _map(
        duplicate[0]['proposed_identity'],
      )['vietnamese_name'];
      expect(
        _auditErrors(duplicate, schema, normalizer),
        contains('identity.collision'),
      );

      final unknown = _cloneBatch(committed);
      unknown[0]['unknown'] = true;
      expect(
        _auditErrors(unknown, schema, normalizer),
        contains('schema.invalid'),
      );

      final source = _cloneBatch(committed);
      source[0]['source'] = {'fdc_id': '123'};
      expect(
        _auditErrors(source, schema, normalizer),
        contains('approval.prohibited_field'),
      );

      final nutrient = _cloneBatch(committed);
      nutrient[0]['nutrients'] = {'protein': '1'};
      expect(
        _auditErrors(nutrient, schema, normalizer),
        contains('approval.prohibited_field'),
      );
    },
  );
}
