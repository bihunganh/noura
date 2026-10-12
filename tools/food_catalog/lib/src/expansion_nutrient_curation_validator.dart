import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'exact_decimal.dart';

enum ExpansionNutrientSeverity { error, warning }

/// Paths address the submitted composite input: /nutrient, /candidates/N,
/// /source, or /baselines/N. Only stable codes and pointers are emitted.
final class ExpansionNutrientDiagnostic
    implements Comparable<ExpansionNutrientDiagnostic> {
  const ExpansionNutrientDiagnostic(this.severity, this.code, this.path);

  final ExpansionNutrientSeverity severity;
  final String code;
  final String path;

  @override
  int compareTo(ExpansionNutrientDiagnostic other) {
    final severityOrder = severity.index.compareTo(other.severity.index);
    if (severityOrder != 0) return severityOrder;
    final pathOrder = path.compareTo(other.path);
    return pathOrder != 0 ? pathOrder : code.compareTo(other.code);
  }
}

final class ExpansionNutrientReport {
  ExpansionNutrientReport(List<ExpansionNutrientDiagnostic> diagnostics)
    : diagnostics = List.unmodifiable(diagnostics..sort());

  final List<ExpansionNutrientDiagnostic> diagnostics;
  int get errorCount => diagnostics
      .where((d) => d.severity == ExpansionNutrientSeverity.error)
      .length;
  int get warningCount => diagnostics.length - errorCount;
  bool get isValid => errorCount == 0;
}

/// Canonical source-constraint digest: recursively sort object keys by Unicode
/// code-point order; preserve array order; compact JSON; UTF-8; lowercase SHA.
String expansionSourceConstraintsDigest(Object? value) =>
    'sha256:${sha256.convert(utf8.encode(jsonEncode(_canonical(value))))}';

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.map((key) => key.toString()).toList()
      ..sort(_codePointCompare);
    return <String, Object?>{
      for (final key in keys) key: _canonical(value[key]),
    };
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

int _codePointCompare(String a, String b) {
  final left = a.runes.iterator;
  final right = b.runes.iterator;
  while (true) {
    final hasLeft = left.moveNext();
    final hasRight = right.moveNext();
    if (!hasLeft || !hasRight) {
      return hasLeft == hasRight ? 0 : (hasLeft ? 1 : -1);
    }
    final comparison = left.current.compareTo(right.current);
    if (comparison != 0) return comparison;
  }
}

bool _same(Object? a, Object? b) =>
    jsonEncode(_canonical(a)) == jsonEncode(_canonical(b));

Map<String, Object?>? _map(Object? value) => value is Map
    ? value.map((key, value) => MapEntry(key.toString(), value))
    : null;

List<Object?> _list(Object? value) => value is List ? value : const [];

ExactDecimal? _decimal(Object? value) {
  if (value is! String) return null;
  try {
    return ExactDecimal.parse(value);
  } on FormatException {
    return null;
  }
}

const _nutrientIdentity = <String, (String, String, String, String)>{
  '1003': ('protein', '203', 'Protein', 'g'),
  '1004': ('fat', '204', 'Total lipid (fat)', 'g'),
  '1005': ('carbohydrate', '205', 'Carbohydrate, by difference', 'g'),
  '1008': ('energy', '208', 'Energy', 'kcal'),
  '2047': ('energy', '957', 'Energy (Atwater General Factors)', 'kcal'),
  '2048': ('energy', '958', 'Energy (Atwater Specific Factors)', 'kcal'),
};

// The five accepted 4D3b ledgers are the complete, immutable global baseline.
// Paths are caller-supplied; only their content identities are pinned.
const _baselineSha256 = <String, String>{
  'starter_v1_nutrient_batch_01':
      '2482579df5a00d3bfa11256658efb84eca602942a530ab9f63b41ba75abeb2f4',
  'starter_v1_nutrient_batch_02':
      '48bbe335d3c1a4e2064a0ff1b893d6f35a893fe29310016c8c3dc06e4cd14b5d',
  'starter_v1_nutrient_batch_03':
      '61a2113f953230995dded13d749ecd69c8f5e181688c3016360ebbf107bc4b86',
  'starter_v1_nutrient_batch_04':
      '7a5a3f88d35e9ab95885ababde1011d5cc7239291e0ecbed34cd7797a4c9c173',
  'starter_v1_nutrient_batch_05':
      '743e8b1336372ff568c14ff458c20932a7dd5c45811ec1ea1332601445c7337e',
};

// Explicit CLI paths remain auditable, but a substituted schema with the same
// $id must not weaken any closed production contract. Normalize only CRLF/LF
// checkout conversion here; candidate/source ledger hashes stay raw-byte pins.
const _schemaSha256 = <String, String>{
  'nutrient':
      '3375ed4ea714839b22c1448ff21b321fab4af36e5d3c78b797a0a6d5cc6ac61d',
  'candidate':
      '821d24b430b349069aef8a9631505449f5c9abdb429738656190ab874e409950',
  'source': '91553a0fd45de688772656498e5bcc784414295042e813e8bcd0f3870313fac9',
};

/// This public API accepts raw submitted JSON only. It never accepts a parsed
/// document paired with independently supplied numeric lexemes.
final class ExpansionNutrientCurationValidator {
  const ExpansionNutrientCurationValidator({this.allowTestFixtures = false});

  final bool allowTestFixtures;

  ExpansionNutrientReport validateJson({
    required String nutrientSource,
    required String nutrientSchemaSource,
    required String candidateSource,
    required String candidateSchemaSource,
    required String sourceSelectionSource,
    required String sourceSelectionSchemaSource,
    required List<String> existingNutrientLedgerSources,
  }) {
    final diagnostics = <ExpansionNutrientDiagnostic>[];
    void error(String code, String path) => diagnostics.add(
      ExpansionNutrientDiagnostic(ExpansionNutrientSeverity.error, code, path),
    );
    void warning(String code, String path) => diagnostics.add(
      ExpansionNutrientDiagnostic(
        ExpansionNutrientSeverity.warning,
        code,
        path,
      ),
    );

    Object? decode(String raw, String path) {
      try {
        return jsonDecode(raw);
      } on FormatException {
        error('json.invalid', path);
        return null;
      }
    }

    final nutrient = decode(nutrientSource, '/nutrient');
    final candidates = decode(candidateSource, '/candidates');
    final source = decode(sourceSelectionSource, '/source');
    final nutrientSchema = decode(nutrientSchemaSource, '/nutrient');
    final candidateSchema = decode(candidateSchemaSource, '/candidates');
    final sourceSchema = decode(sourceSelectionSchemaSource, '/source');
    if (nutrient == null ||
        candidates == null ||
        source == null ||
        nutrientSchema is! Map ||
        candidateSchema is! Map ||
        sourceSchema is! Map) {
      return ExpansionNutrientReport(diagnostics);
    }

    for (final schema in <(String, String, String)>[
      ('nutrient', nutrientSchemaSource, '/nutrient'),
      ('candidate', candidateSchemaSource, '/candidates'),
      ('source', sourceSelectionSchemaSource, '/source'),
    ]) {
      if (sha256
              .convert(utf8.encode(schema.$2.replaceAll('\r\n', '\n')))
              .toString() !=
          _schemaSha256[schema.$1]) {
        error('schema.hash_mismatch', schema.$3);
      }
    }
    if (diagnostics.isNotEmpty) return ExpansionNutrientReport(diagnostics);

    bool schemaValid(Object? value, Object schema, String path) {
      try {
        JsonSchema.fromJson(_map(schema)!).validate(value);
        return true;
      } on JsonSchemaValidationException {
        error('schema.invalid', path);
      } on FormatException {
        error('schema.definition_invalid', path);
      } on TypeError {
        error('schema.definition_invalid', path);
      }
      return false;
    }

    if (nutrientSchema[r'$id'] !=
        'urn:noura:food-catalog:expansion-nutrient-curation:v1') {
      error('schema.version_invalid', '/nutrient');
      return ExpansionNutrientReport(diagnostics);
    }
    if (candidateSchema[r'$id'] !=
        'urn:noura:food-catalog:coverage-candidate:v1') {
      // The precise committed candidate schema ID is checked below too; a
      // wrong contract must never be interpreted as an equivalent shape.
      error('schema.candidate_version_invalid', '/candidates');
    }
    if (sourceSchema[r'$id'] !=
        'urn:noura:food-catalog:expansion-source-selection:v2') {
      error('schema.source_version_invalid', '/source');
    }
    if (diagnostics.isNotEmpty) return ExpansionNutrientReport(diagnostics);

    if (!schemaValid(nutrient, nutrientSchema, '/nutrient')) {
      _scanForbiddenNumericTokens(nutrientSource, nutrient, error);
      return ExpansionNutrientReport(diagnostics);
    }
    if (candidates is! List || candidates.length != 10) {
      error('candidate.set_invalid', '/candidates');
      return ExpansionNutrientReport(diagnostics);
    }
    for (var i = 0; i < candidates.length; i++) {
      if (!schemaValid(candidates[i], candidateSchema, '/candidates/$i')) {
        return ExpansionNutrientReport(diagnostics);
      }
    }
    if (!schemaValid(source, sourceSchema, '/source')) {
      return ExpansionNutrientReport(diagnostics);
    }
    final ledger = _map(nutrient)!;
    final sourceLedger = _map(source)!;
    if (sourceLedger['format'] != 'noura.expansion_source_selection_batch' ||
        sourceLedger['format_version'] != 2 ||
        sourceLedger['batch_id'] != 'batch_01') {
      error('source.version_invalid', '/source');
      return ExpansionNutrientReport(diagnostics);
    }
    if (ledger.containsKey('fixture_id') && !allowTestFixtures) {
      error('fixture.production_forbidden', '/nutrient/fixture_id');
    }
    final candidateDigest =
        'sha256:${sha256.convert(utf8.encode(candidateSource))}';
    final sourceDigest =
        'sha256:${sha256.convert(utf8.encode(sourceSelectionSource))}';
    if (ledger['candidate_document_sha256'] != candidateDigest) {
      error(
        'candidate.document_mismatch',
        '/nutrient/candidate_document_sha256',
      );
    }
    if (ledger['source_document_sha256'] != sourceDigest) {
      error('source.document_mismatch', '/nutrient/source_document_sha256');
    }
    if (sourceLedger['document_review'] is! Map ||
        _map(sourceLedger['document_review'])?['status'] != 'accepted' ||
        _map(sourceLedger['document_review'])?['reviewer_role'] !=
            'project_owner' ||
        _map(sourceLedger['document_review'])?['complete'] != true ||
        !_same(
          _map(sourceLedger['document_review'])?['expected_candidate_ids'],
          ledger['expected_candidate_ids'],
        )) {
      error('review.source_batch_unaccepted', '/source/document_review');
    }
    final sourceEntries = _list(sourceLedger['entries']);
    if (sourceEntries.length != 10) {
      error('source.set_invalid', '/source/entries');
      return ExpansionNutrientReport(diagnostics);
    }
    final candidateById = <String, Map<String, Object?>>{};
    final sourceById = <String, Map<String, Object?>>{};
    for (var i = 0; i < candidates.length; i++) {
      final candidate = _map(candidates[i]);
      final id = candidate?['candidate_id'];
      if (id is! String || candidateById.containsKey(id)) {
        error('candidate.duplicate_id', '/candidates/$i');
      } else {
        candidateById[id] = candidate!;
      }
    }
    for (var i = 0; i < sourceEntries.length; i++) {
      final sourceEntry = _map(sourceEntries[i]);
      final id = _map(sourceEntry?['candidate_binding'])?['candidate_id'];
      if (id is! String || sourceById.containsKey(id)) {
        error('source.duplicate_candidate', '/source/entries/$i');
      } else {
        sourceById[id] = sourceEntry!;
      }
    }
    final baselineCandidates = <int>{};
    final baselineFdc = <String>{};
    final baselineBatches = <String>{};
    if (existingNutrientLedgerSources.length != 5) {
      error('baseline.set_invalid', '/baselines');
    }
    for (var i = 0; i < existingNutrientLedgerSources.length; i++) {
      final baseline = decode(
        existingNutrientLedgerSources[i],
        '/baselines/$i',
      );
      final data = _map(baseline);
      final review = _map(data?['review']);
      final batch = data?['batch_id'];
      if (data == null ||
          data['schema_version'] != 1 ||
          data['policy_version'] != '4D3a.v1' ||
          review?['status'] != 'reviewed' ||
          review?['disposition'] != 'accepted' ||
          review?['reviewer_role'] != 'project_owner' ||
          review?['reviewed_at'] is! String ||
          batch is! String ||
          !RegExp(r'^starter_v1_nutrient_batch_0[1-5]$').hasMatch(batch) ||
          !baselineBatches.add(batch)) {
        error('baseline.invalid', '/baselines/$i');
        continue;
      }
      if (!allowTestFixtures &&
          sha256
                  .convert(utf8.encode(existingNutrientLedgerSources[i]))
                  .toString() !=
              _baselineSha256[batch]) {
        error('baseline.hash_mismatch', '/baselines/$i');
      }
      final entries = _list(data['entries']);
      for (final item in entries) {
        final entry = _map(item);
        final number = entry?['candidate_number'];
        final fdc = entry?['selected_fdc_id'];
        if (number is! int ||
            number < 1 ||
            number > 40 ||
            !baselineCandidates.add(number) ||
            fdc is! String ||
            !baselineFdc.add(fdc) ||
            _map(entry?['review'])?['disposition'] != 'accepted' ||
            _map(entry?['review'])?['reviewer_role'] != 'project_owner') {
          error('baseline.invalid', '/baselines/$i/entries');
        }
      }
    }
    if (baselineBatches.length != 5 || baselineCandidates.length != 40) {
      error('baseline.set_invalid', '/baselines');
    }

    Map<String, String> numericLexemes;
    try {
      numericLexemes = scanJsonNumberLexemes(nutrientSource, nutrient);
    } on FormatException {
      error('decimal.lexeme_invalid', '/nutrient');
      return ExpansionNutrientReport(diagnostics);
    }
    _scanForbiddenNumericTokens(nutrientSource, nutrient, error);
    final entries = _list(ledger['entries']);
    final seenIds = <String>{};
    final seenNumbers = <int>{};
    final seenKeys = <String>{};
    final seenFdc = <String>{};
    for (var i = 0; i < entries.length; i++) {
      final entry = _map(entries[i])!;
      final path = '/nutrient/entries/$i';
      final binding = _map(entry['candidate_binding'])!;
      final sourceBinding = _map(entry['source_binding'])!;
      final id = binding['candidate_id'] as String;
      final number = binding['candidate_number'] as int;
      final key = binding['proposed_key'] as String;
      final fdc = sourceBinding['selected_fdc_id'] as String;
      if (!seenIds.add(id) || !seenNumbers.add(number) || !seenKeys.add(key)) {
        error('candidate.duplicate', '$path/candidate_binding');
      }
      if (!seenFdc.add(fdc)) {
        error('source.duplicate_fdc', '$path/source_binding');
      }
      if (baselineCandidates.contains(number) || baselineFdc.contains(fdc)) {
        error('baseline.collision', '$path/source_binding/selected_fdc_id');
      }
      final candidate = candidateById[id];
      if (candidate == null || number != int.tryParse(id.substring(1))) {
        error('candidate.binding_mismatch', '$path/candidate_binding');
      } else {
        final identity = _map(candidate['proposed_identity'])!;
        final review = _map(candidate['independent_review'])!;
        final expected = {
          'candidate_id': id,
          'candidate_number': number,
          'proposed_key': 'starter-v1-$id',
          'coverage_group': _map(candidate['coverage'])?['group'],
          'vietnamese_name': identity['vietnamese_name'],
          'english_name': identity['english_name'],
          'batch_id': candidate['batch_id'],
          'candidate_review': {
            'status': review['status'],
            'reviewer_role': review['reviewer_role'],
            'reviewed_at': review['reviewed_at'],
          },
        };
        if (!_same(binding, expected) ||
            review['status'] != 'accepted' ||
            review['reviewer_role'] != 'project_owner') {
          error('candidate.binding_mismatch', '$path/candidate_binding');
        }
      }
      final sourceEntry = sourceById[id];
      if (sourceEntry == null) {
        error('source.binding_mismatch', '$path/source_binding');
        continue;
      }
      final sourceCandidate = _map(sourceEntry['candidate_binding'])!;
      if (sourceCandidate['candidate_id'] != id ||
          sourceCandidate['candidate_number'] != number ||
          sourceCandidate['proposed_key'] != key ||
          sourceCandidate['coverage_group'] != binding['coverage_group'] ||
          !_same(
            sourceCandidate['candidate_review'],
            binding['candidate_review'],
          ) ||
          !_same(sourceCandidate['candidate_identity'], {
            'vietnamese_name': binding['vietnamese_name'],
            'english_name': binding['english_name'],
          }) ||
          sourceCandidate['candidate_document_id'] != candidateDigest) {
        error('source.candidate_mismatch', '$path/candidate_binding');
      }
      final selected = _map(sourceEntry['selected'])!;
      final sourceObject = _map(selected['source'])!;
      final record = _map(sourceObject['record'])!;
      final sourceReview = _map(sourceEntry['source_review'])!;
      final expectedSource = <String, Object?>{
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
          field: sourceObject[field],
        'source_review': sourceReview,
      };
      if (!_same(sourceBinding, expectedSource)) {
        error('source.binding_mismatch', '$path/source_binding');
      }
      if (sourceReview['status'] != 'accepted' ||
          sourceReview['reviewer_role'] != 'project_owner' ||
          sourceReview['reviewed_at'] !=
              _map(sourceLedger['document_review'])?['reviewed_at']) {
        error('review.source_unaccepted', '$path/source_binding/source_review');
      }
      if (!(_map(sourceObject['license_review'])?['note'] as String).contains(
        'USDA FoodData Central',
      )) {
        error(
          'archive.attribution_missing',
          '$path/source_binding/attribution',
        );
      }
      if (sourceObject['archive_sha256'] !=
              _map(sourceReview['reviewed_archive'])?['archive_sha256'] ||
          record['fdc_id'] !=
              _map(sourceReview['reviewed_archive'])?['record_fdc_id']) {
        error('archive.provenance_mismatch', '$path/source_binding');
      }
      final constraints = {
        'preparation': sourceEntry['preparation'],
        'edible_basis': sourceEntry['edible_basis'],
        'risk_review': sourceEntry['risk_review'],
        'approval_limits': sourceLedger['approval_limits'],
      };
      if (!_same(entry['source_constraints'], constraints)) {
        error('constraints.snapshot_mismatch', '$path/source_constraints');
      }
      final digest = expansionSourceConstraintsDigest(constraints);
      if (entry['source_constraints_sha256'] != digest) {
        error('constraints.digest_mismatch', '$path/source_constraints_sha256');
      }
      _validateRows(entry, sourceEntry, path, numericLexemes, error, warning);
      final review = _map(entry['review'])!;
      if (entry['curation_status'] != review['status']) {
        error('review.status_mismatch', '$path/curation_status');
      }
      if (review['status'] == 'accepted' &&
          _list(
            entry['nutrients'],
          ).any((row) => _map(_map(row)?['review'])?['status'] != 'accepted')) {
        error('review.rows_incomplete', '$path/review');
      }
    }
    if (seenIds.length != 10 ||
        !seenIds.containsAll([for (var n = 41; n <= 50; n++) 'c$n']) ||
        seenNumbers.length != 10 ||
        seenKeys.length != 10 ||
        seenFdc.length != 10) {
      error('candidate.set_invalid', '/nutrient/entries');
    }
    if (_map(ledger['review'])?['status'] == 'accepted' &&
        entries.any(
          (entry) => _map(_map(entry)?['review'])?['status'] != 'accepted',
        )) {
      error('review.batch_incomplete', '/nutrient/review');
    }
    return ExpansionNutrientReport(diagnostics);
  }
}

void _validateRows(
  Map<String, Object?> entry,
  Map<String, Object?> sourceEntry,
  String path,
  Map<String, String> lexemes,
  void Function(String, String) error,
  void Function(String, String) warning,
) {
  final selectedFdc = _map(entry['source_binding'])?['selected_fdc_id'];
  final sourceRows = _list(
    _map(sourceEntry['nutrient_presence'])?['rows'],
  ).map(_map).whereType<Map<String, Object?>>().toList();
  final sourceByRowId = <String, Map<String, Object?>>{
    for (final row in sourceRows)
      if (row['food_nutrient_row_id'] is String)
        row['food_nutrient_row_id'] as String: row,
  };
  final rows = _list(entry['nutrients']);
  final seenRows = <String>{};
  final seenNutrients = <String>{};
  final selected = <String, ExactDecimal>{};
  final energyIds = <String>{};
  final sourceEnergyIds = <String>{
    for (final row in sourceRows)
      if (row['role'] == 'energy' && row['eligible_energy'] == 'eligible')
        row['nutrient_id'] as String,
  };
  for (var j = 0; j < rows.length; j++) {
    final row = _map(rows[j])!;
    final rowPath = '$path/nutrients/$j';
    final id = row['nutrient_id'] as String;
    final rowId = row['food_nutrient_row_id'];
    if (rowId is! String || !seenRows.add(rowId)) {
      error('nutrient.row_id_invalid', '$rowPath/food_nutrient_row_id');
    }
    if (!seenNutrients.add(id)) {
      error('nutrient.duplicate_role', '$rowPath/nutrient_id');
    }
    final sourceRow = sourceByRowId[rowId];
    if (sourceRow == null ||
        sourceRow['nutrient_id'] != id ||
        sourceRow['role'] != row['role'] ||
        sourceRow['unit'] != row['unit'] ||
        sourceRow['record_locator'] != row['record_locator'] ||
        row['source_fdc_id'] != selectedFdc) {
      error('nutrient.source_row_mismatch', '$rowPath/food_nutrient_row_id');
    }
    final identity = _nutrientIdentity[id];
    if (identity == null ||
        row['role'] != identity.$1 ||
        row['nutrient_number'] != identity.$2 ||
        row['nutrient_name'] != identity.$3 ||
        row['unit'] != identity.$4) {
      error('nutrient.identity_mismatch', '$rowPath/nutrient_id');
    }
    final amount = _decimal(row['amount_lexeme']);
    if (amount == null || amount.isNegative) {
      error('decimal.amount_invalid', '$rowPath/amount_lexeme');
      continue;
    }
    if (row['canonical_decimal'] != amount.normalized().toString()) {
      error('decimal.canonical_mismatch', '$rowPath/canonical_decimal');
    }
    final numeric =
        lexemes['\$.entries[${path.split('/').last}].nutrients[$j].value'];
    final parsedNumeric = _decimal(numeric);
    if (numeric == null ||
        numeric != row['amount_lexeme'] ||
        parsedNumeric == null ||
        parsedNumeric != amount) {
      error('decimal.source_mismatch', '$rowPath/value');
    }
    if (row['selected'] == true) {
      if (amount.fractionalDigits > 4) {
        error('decimal.scale_exceeded', '$rowPath/amount_lexeme');
      }
      if (selected.containsKey(row['role'])) {
        error('nutrient.duplicate_role', '$rowPath/role');
      }
      selected[row['role'] as String] = amount;
    }
    if (row['role'] == 'energy') energyIds.add(id);
    final derivation = _map(row['derivation'])!;
    final nutrientSource = _map(row['nutrient_source'])!;
    final derivationState = derivation['presence'];
    final sourceState = nutrientSource['presence'];
    final compatible = switch (derivationState) {
      'absent_from_pinned_record' => sourceState == 'absent_from_pinned_record',
      'not_applicable' => sourceState == 'not_applicable',
      'present_empty' => sourceState == 'absent_from_pinned_record',
      'present_without_details' =>
        sourceState == 'present_empty' || sourceState == 'present',
      'present' => const {
        'absent_from_pinned_record',
        'present_empty',
        'present',
      }.contains(sourceState),
      _ => false,
    };
    if (!compatible) {
      error('metadata.source_state_inconsistent', '$rowPath/nutrient_source');
    }
    for (final key in ['data_points', 'min', 'max', 'median', 'footnote']) {
      if (_map(row[key])?['presence'] == 'absent_from_pinned_record') {
        warning('metadata.optional_absent', '$rowPath/$key');
      }
    }
    if (derivationState == 'present_empty') {
      warning('metadata.derivation_empty', '$rowPath/derivation');
    } else if (derivationState == 'present_without_details') {
      warning('metadata.derivation_details_absent', '$rowPath/derivation');
    }
    if (sourceState == 'present_empty') {
      warning('metadata.nutrient_source_empty', '$rowPath/nutrient_source');
    }
    final assumed =
        (derivationState == 'present' && derivation['code'] == 'Z') ||
        (sourceState == 'present' && nutrientSource['code'] == '7');
    final zero = row['zero_classification'];
    if (!amount.isZero && zero != 'not_zero' ||
        amount.isZero && assumed && zero != 'assumed_zero' ||
        amount.isZero && !assumed && zero == 'assumed_zero' ||
        amount.isZero && zero == 'not_zero') {
      error('zero.classification_invalid', '$rowPath/zero_classification');
    } else if (amount.isZero && zero == 'published_zero_cause_unknown') {
      warning('zero.published_cause_unknown', '$rowPath/zero_classification');
    }
  }
  for (final required in ['1003', '1004', '1005']) {
    if (!seenNutrients.contains(required) ||
        !selected.containsKey(_nutrientIdentity[required]!.$1)) {
      error('nutrient.required_missing', '$path/nutrients');
    }
  }
  if (sourceByRowId.length != rows.length ||
      !sourceByRowId.keys.every(seenRows.contains)) {
    error('nutrient.source_inventory_mismatch', '$path/nutrients');
  }
  if (!_same(energyIds.toList()..sort(), sourceEnergyIds.toList()..sort())) {
    error('energy.source_inventory_mismatch', '$path/nutrients');
  }
  final expectedEnergy =
      sourceEnergyIds.length == 1 && sourceEnergyIds.contains('1008')
      ? '1008'
      : sourceEnergyIds.length == 2 &&
            sourceEnergyIds.containsAll({'2047', '2048'})
      ? '2048'
      : null;
  if (expectedEnergy == null) {
    error('energy.combination_invalid', '$path/nutrients');
  }
  final decision = _map(entry['energy_decision'])!;
  if (decision['selected_id'] != expectedEnergy ||
      decision['policy_rule'] !=
          (expectedEnergy == '1008' ? 'sole_1008' : 'dual_specific_2048') ||
      !_same(
        _list(decision['exposed_ids']).toSet().toList()..sort(),
        sourceEnergyIds.toList()..sort(),
      )) {
    error('energy.selection_invalid', '$path/energy_decision');
  }
  if (decision['manual_review_required'] == true) {
    error(
      'energy.manual_review_pending',
      '$path/energy_decision/manual_review_required',
    );
  }
  final selectedEnergy = rows.where((raw) {
    final row = _map(raw);
    return row?['role'] == 'energy' && row?['selected'] == true;
  }).toList();
  if (selectedEnergy.length != 1 ||
      _map(selectedEnergy.singleOrNull)?['nutrient_id'] != expectedEnergy ||
      sourceEnergyIds.contains('2047') &&
          !rows.any(
            (raw) =>
                _map(raw)?['nutrient_id'] == '2047' &&
                _map(raw)?['selected'] == false,
          )) {
    error('energy.selection_invalid', '$path/nutrients');
  }
  final canonical = _map(entry['canonical_values'])!;
  for (final role in ['energy', 'protein', 'carbohydrate', 'fat']) {
    final raw =
        lexemes['\$.entries[${path.split('/').last}].canonical_values.$role'];
    final value = _decimal(raw);
    if (raw == null || value == null || selected[role] != value) {
      error('canonical.source_mismatch', '$path/canonical_values/$role');
    }
    if (canonical[role] is! num) {
      error('canonical.amount_invalid', '$path/canonical_values/$role');
    }
  }
  final e = selected['energy'];
  final p = selected['protein'];
  final c = selected['carbohydrate'];
  final f = selected['fat'];
  if (e != null && p != null && c != null && f != null) {
    final macro =
        c * ExactDecimal.fromInt(4) +
        p * ExactDecimal.fromInt(4) +
        f * ExactDecimal.fromInt(9);
    final difference = (macro - e).abs();
    final relative = e * ExactDecimal.parse('0.35');
    final threshold = relative.compareTo(ExactDecimal.fromInt(50)) > 0
        ? relative
        : ExactDecimal.fromInt(50);
    if (difference.compareTo(threshold) > 0) {
      warning(
        'nutrition.macro_energy_plausibility',
        '$path/canonical_values/energy',
      );
    }
    if (canonical['energy'] is num &&
        _decimal(
              lexemes['\$.entries[${path.split('/').last}].canonical_values.energy'],
            ) ==
            macro &&
        macro != e) {
      error('energy.macro_derived', '$path/canonical_values/energy');
    }
    if (energyIds.containsAll({'2047', '2048'})) {
      final general = rows
          .map(_map)
          .where((row) => row?['nutrient_id'] == '2047')
          .firstOrNull;
      final specific = rows
          .map(_map)
          .where((row) => row?['nutrient_id'] == '2048')
          .firstOrNull;
      if (general != null &&
          specific != null &&
          _decimal(general['amount_lexeme']) !=
              _decimal(specific['amount_lexeme'])) {
        warning('energy.dual_difference_retained', '$path/nutrients');
      }
    }
  }
}

void _scanForbiddenNumericTokens(
  String source,
  Object? document,
  void Function(String, String) error,
) {
  Map<String, String> lexemes;
  try {
    lexemes = scanJsonNumberLexemes(source, document);
  } on FormatException {
    error('decimal.lexeme_invalid', '/nutrient');
    return;
  }
  for (final entry in lexemes.entries) {
    final token = entry.value;
    if (!token.contains(RegExp(r'[eE]')) && !token.startsWith('-')) {
      continue;
    }
    final pointer = _lexemePointer(entry.key);
    if (token.contains(RegExp(r'[eE]'))) {
      error('decimal.exponent_forbidden', pointer);
    } else if (RegExp(r'^-0(?:\.0+)?$').hasMatch(token)) {
      error('decimal.negative_zero', pointer);
    } else {
      error('decimal.negative_amount', pointer);
    }
  }
}

String _lexemePointer(String path) {
  final segments = path
      .replaceFirst(r'$', '')
      .replaceAll('[', '.')
      .replaceAll(']', '')
      .split('.')
      .where((segment) => segment.isNotEmpty);
  return '/nutrient/${segments.map((segment) => segment.replaceAll('~', '~0').replaceAll('/', '~1')).join('/')}';
}
