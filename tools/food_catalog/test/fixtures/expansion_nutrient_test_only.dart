import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:noura_food_catalog/food_catalog.dart';

/// TEST ONLY: invented values below are not USDA amounts or c41-c50 curation.
final class ExpansionNutrientTestOnly {
  static const research = '../../data/food_catalog/research/expansion_v1';
  static const starter = '../../data/food_catalog/research/starter_v1';
  static final candidateBytes = File(
    '$research/candidate_spec.batch_01.json',
  ).readAsBytesSync();
  static final candidateRaw = utf8.decode(candidateBytes);
  static final sourceBytes = File(
    '$research/source_selection.batch_01.json',
  ).readAsBytesSync();
  static final sourceRaw = utf8.decode(sourceBytes);
  static final nutrientSchemaRaw = File(
    '$research/expansion_nutrient_curation.v1.schema.json',
  ).readAsStringSync();
  static final candidateSchemaRaw = File(
    '$research/candidate_spec.v1.schema.json',
  ).readAsStringSync();
  static final sourceSchemaRaw = File(
    '$research/source_selection.v2.schema.json',
  ).readAsStringSync();
  static final baselineRaw = [
    for (var i = 1; i <= 5; i++)
      File('$starter/nutrient_curation.batch_0$i.json').readAsStringSync(),
  ];
  static final baselineBytes = [
    for (var i = 1; i <= 5; i++)
      File('$starter/nutrient_curation.batch_0$i.json').readAsBytesSync(),
  ];

  static Map<String, Object?> copy(Object? value) =>
      (jsonDecode(jsonEncode(value)) as Map).cast<String, Object?>();

  static Map<String, Object?> object(Object? value) =>
      (value as Map).cast<String, Object?>();

  static List<Object?> list(Object? value) => (value as List).cast<Object?>();

  static Map<String, Object?> review({bool accepted = false}) => {
    'status': accepted ? 'accepted' : 'pending',
    'reviewer_role': accepted ? 'project_owner' : null,
    'reviewed_at': accepted ? '2026-10-13T00:00:00Z' : null,
    'rationale': 'TEST ONLY synthetic nutrient policy exercise.',
    'evidence': 'TEST ONLY no USDA nutrient amount is asserted.',
  };

  static Map<String, Object?> ledger({
    bool accepted = false,
    List<int>? candidateDocumentBytes,
    List<int>? sourceDocumentBytes,
    List<List<int>>? baselineDocumentBytes,
  }) {
    final candidateInput = candidateDocumentBytes ?? candidateBytes;
    final sourceInput = sourceDocumentBytes ?? sourceBytes;
    final baselineInputs = baselineDocumentBytes ?? baselineBytes;
    final candidates = list(jsonDecode(utf8.decode(candidateInput)));
    final source = object(jsonDecode(utf8.decode(sourceInput)));
    final sourceEntries = list(source['entries']);
    final candidateDigest = 'sha256:${sha256.convert(candidateInput)}';
    final sourceDigest = 'sha256:${sha256.convert(sourceInput)}';
    final candidateRepresentation = candidateInput.contains(13) ? 'crlf' : 'lf';
    final sourceRepresentation = sourceInput.contains(13) ? 'crlf' : 'lf';
    final entries = <Map<String, Object?>>[];
    for (var i = 0; i < 10; i++) {
      final candidate = object(candidates[i]);
      final selection = object(sourceEntries[i]);
      final binding = object(selection['candidate_binding']);
      final selected = object(selection['selected']);
      final archive = object(selected['source']);
      final record = object(archive['record']);
      final identity = object(candidate['proposed_identity']);
      final candidateReview = object(candidate['independent_review']);
      final constraints = <String, Object?>{
        'preparation': selection['preparation'],
        'edible_basis': selection['edible_basis'],
        'risk_review': selection['risk_review'],
        'approval_limits': source['approval_limits'],
      };
      final sourceRows = list(object(selection['nutrient_presence'])['rows']);
      final rows = <Map<String, Object?>>[];
      for (final raw in sourceRows) {
        final sourceRow = object(raw);
        final id = sourceRow['nutrient_id'] as String;
        final identityData = switch (id) {
          '1003' => ('protein', '203', 'Protein', 'g'),
          '1004' => ('fat', '204', 'Total lipid (fat)', 'g'),
          '1005' => ('carbohydrate', '205', 'Carbohydrate, by difference', 'g'),
          '1008' => ('energy', '208', 'Energy', 'kcal'),
          '2047' => (
            'energy',
            '957',
            'Energy (Atwater General Factors)',
            'kcal',
          ),
          '2048' => (
            'energy',
            '958',
            'Energy (Atwater Specific Factors)',
            'kcal',
          ),
          _ => throw StateError('Unexpected TEST ONLY identifier'),
        };
        final amount = switch (id) {
          '1003' => 10,
          '1004' => 2,
          '1005' => 20,
          '1008' => 100,
          '2047' => 105,
          '2048' => 110,
          _ => 1,
        };
        rows.add({
          'role': identityData.$1,
          'source_fdc_id': record['fdc_id'],
          'food_nutrient_row_id': sourceRow['food_nutrient_row_id'],
          'nutrient_id': id,
          'nutrient_number': identityData.$2,
          'nutrient_name': identityData.$3,
          'unit': identityData.$4,
          'rank': null,
          'record_locator': sourceRow['record_locator'],
          'amount_lexeme': '$amount',
          'canonical_decimal': '$amount',
          'value': amount,
          'basis': 'per_100g',
          'data_points': {'presence': 'absent_from_pinned_record'},
          'min': {'presence': 'absent_from_pinned_record'},
          'max': {'presence': 'absent_from_pinned_record'},
          'median': {'presence': 'absent_from_pinned_record'},
          'footnote': {'presence': 'absent_from_pinned_record'},
          'derivation': {'presence': 'absent_from_pinned_record'},
          'nutrient_source': {'presence': 'absent_from_pinned_record'},
          'zero_classification': 'not_zero',
          'selected': id != '2047',
          'rationale': 'TEST ONLY copied identifier with invented amount.',
          'review': review(accepted: accepted),
        });
      }
      final dual = rows.any((row) => row['nutrient_id'] == '2048');
      entries.add({
        'candidate_binding': {
          'candidate_id': candidate['candidate_id'],
          'candidate_number': int.parse(
            (candidate['candidate_id'] as String).substring(1),
          ),
          'proposed_key': binding['proposed_key'],
          'coverage_group': object(candidate['coverage'])['group'],
          'vietnamese_name': identity['vietnamese_name'],
          'english_name': identity['english_name'],
          'batch_id': candidate['batch_id'],
          'candidate_review': {
            'status': candidateReview['status'],
            'reviewer_role': candidateReview['reviewer_role'],
            'reviewed_at': candidateReview['reviewed_at'],
          },
        },
        'source_binding': {
          'selected_fdc_id': record['fdc_id'],
          'exact_description': record['exact_description'],
          'dataset_type': selected['dataset_type'],
          'food_class': selected['food_class'],
          'publication_date': record['publication_date'],
          'record_pointer': record['record_pointer'],
          'attribution': 'USDA FoodData Central',
          for (final field in [
            'family',
            'release',
            'release_date',
            'archive_url',
            'archive_filename',
            'archive_bytes',
            'archive_sha256',
            'json_root',
            'retrieved_on',
            'license_review',
          ])
            field: archive[field],
          'source_review': selection['source_review'],
        },
        'source_constraints': constraints,
        'source_constraints_sha256': expansionSourceConstraintsDigest(
          constraints,
        ),
        'basis': 'per_100g',
        'transformation_mode': 'direct_transcription',
        'nutrition_estimated': false,
        'curation_status': accepted ? 'accepted' : 'pending',
        'review': review(accepted: accepted),
        'canonical_values': <String, Object?>{
          'energy': dual ? 110 : 100,
          'protein': 10,
          'carbohydrate': 20,
          'fat': 2,
        },
        'energy_decision': {
          'selected_id': dual ? '2048' : '1008',
          'exposed_ids': dual ? ['2047', '2048'] : ['1008'],
          'policy_rule': dual ? 'dual_specific_2048' : 'sole_1008',
          'selection_rationale': 'TEST ONLY explicit NOURA expansion rule.',
          'manual_review_required': false,
        },
        'nutrients': rows,
      });
    }
    return {
      'format': 'noura.expansion_nutrient_curation.v1',
      'format_version': 1,
      'policy_version': '4C3.v1',
      'batch_id': 'batch_01',
      'candidate_document_id': 'expansion_candidate_batch_01',
      'candidate_document_representation': candidateRepresentation,
      'candidate_document_sha256': candidateDigest,
      'source_document_id': 'expansion_source_batch_01',
      'source_document_representation': sourceRepresentation,
      'source_document_sha256': sourceDigest,
      'baseline_document_pins': [
        for (var i = 0; i < baselineInputs.length; i++)
          {
            'logical_id': 'starter_v1_nutrient_batch_0${i + 1}',
            'representation': baselineInputs[i].contains(13) ? 'crlf' : 'lf',
            'sha256': 'sha256:${sha256.convert(baselineInputs[i])}',
          },
      ],
      'expected_candidate_ids': [for (var n = 41; n <= 50; n++) 'c$n'],
      'review': review(accepted: accepted),
      'approval_limits': {
        'aliases_approved': false,
        'portions_approved': false,
        'manifest_ready': false,
        'publication_approved': false,
        'import_approved': false,
        'sql_approved': false,
        'deployment_approved': false,
        'supabase_approved': false,
      },
      'entries': entries,
      'fixture_id': 'TEST_ONLY_expansion_nutrient_batch_01',
    };
  }
}
