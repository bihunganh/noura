import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'exact_decimal.dart';

/// A pointer addresses the composite submitted input: /candidates,
/// /sources, /recipes, or /manufacturers. No repository file is inferred.
final class ExpansionResearchDiagnostic {
  const ExpansionResearchDiagnostic(this.code, this.path);

  final String code;
  final String path;
}

final class ExpansionResearchReport {
  ExpansionResearchReport(List<ExpansionResearchDiagnostic> diagnostics)
    : diagnostics = List.unmodifiable(
        diagnostics..sort((a, b) {
          final path = a.path.compareTo(b.path);
          return path != 0 ? path : a.code.compareTo(b.code);
        }),
      );

  final List<ExpansionResearchDiagnostic> diagnostics;
  bool get isValid => diagnostics.isEmpty;
}

/// Validates only caller-supplied bytes and schemas. Source/archive truth still
/// requires the separate evidence review described in the expansion policy.
final class ExpansionResearchContractValidator {
  const ExpansionResearchContractValidator();

  ExpansionResearchReport validate({
    required List<String> candidateDocuments,
    required List<String> sourceSelectionDocuments,
    required Map<String, String> schemaDocuments,
    List<String> recipeEvidenceDocuments = const [],
    List<String> manufacturerLabelDocuments = const [],
    Map<String, List<int>> surveyApprovalArtifacts = const {},
  }) {
    final diagnostics = <ExpansionResearchDiagnostic>[];
    void error(String code, String path) {
      diagnostics.add(ExpansionResearchDiagnostic(code, path));
    }

    final schemas = <String, Map<String, Object?>>{};
    for (final kind in ['candidate', 'source', 'recipe', 'manufacturer']) {
      final raw = schemaDocuments[kind];
      if (raw == null) {
        error('schema.missing', '');
        continue;
      }
      try {
        schemas[kind] = (jsonDecode(raw) as Map).cast<String, Object?>();
      } on FormatException {
        error('schema.invalid', '');
      } on TypeError {
        error('schema.invalid', '');
      }
    }
    if (schemas.length != 4) return ExpansionResearchReport(diagnostics);
    final sourceSchemaId = schemas['source']?[r'$id'];
    if (sourceSchemaId ==
        'urn:noura:food-catalog:expansion-source-selection:v2') {
      return _validateSourceSelectionV2(
        candidateDocuments: candidateDocuments,
        sourceSelectionDocuments: sourceSelectionDocuments,
        schemas: schemas,
        surveyApprovalArtifacts: surveyApprovalArtifacts,
      );
    }
    if (sourceSchemaId !=
        'urn:noura:food-catalog:expansion-source-selection:v1') {
      error('schema.version_unknown', '/sources');
      return ExpansionResearchReport(diagnostics);
    }

    List<Map<String, Object?>?> decode(
      List<String> documents,
      String kind,
      String segment,
    ) {
      final decoded = <Map<String, Object?>?>[];
      for (var index = 0; index < documents.length; index++) {
        final path = '/$segment/$index';
        Object? value;
        try {
          value = jsonDecode(documents[index]);
        } on FormatException {
          error('json.invalid', path);
          decoded.add(null);
          continue;
        }
        if (kind == 'source' && value is Map) {
          final source = value['source'];
          if (source is Map && source['family'] == 'usda_survey_fndds') {
            _validateSurveyArchiveIdentity(
              source.cast<String, Object?>(),
              '$path/source',
              error,
            );
          }
        }
        try {
          JsonSchema.fromJson(schemas[kind]!).validate(value);
        } on JsonSchemaValidationException {
          error('schema.invalid', path);
          decoded.add(null);
          continue;
        } on FormatException {
          error('schema.definition_invalid', path);
          decoded.add(null);
          continue;
        } on TypeError {
          error('schema.definition_invalid', path);
          decoded.add(null);
          continue;
        }
        if (value is! Map) {
          error('schema.invalid', path);
          decoded.add(null);
          continue;
        }
        decoded.add(value.cast<String, Object?>());
      }
      return decoded;
    }

    final candidates = decode(candidateDocuments, 'candidate', 'candidates');
    final sources = decode(sourceSelectionDocuments, 'source', 'sources');
    final recipes = decode(recipeEvidenceDocuments, 'recipe', 'recipes');
    final manufacturers = decode(
      manufacturerLabelDocuments,
      'manufacturer',
      'manufacturers',
    );

    final candidateIndex = <String, int>{};
    final sourceIndex = <String, int>{};
    final recipeIndex = <String, int>{};
    final manufacturerIndex = <String, int>{};
    void indexIds(
      List<Map<String, Object?>?> documents,
      Map<String, int> index,
      String segment,
    ) {
      for (var i = 0; i < documents.length; i++) {
        final id = documents[i]?['candidate_id'];
        if (id is! String) continue;
        if (index.containsKey(id)) {
          error('binding.duplicate_candidate_id', '/$segment/$i/candidate_id');
        } else {
          index[id] = i;
        }
      }
    }

    indexIds(candidates, candidateIndex, 'candidates');
    indexIds(sources, sourceIndex, 'sources');
    indexIds(recipes, recipeIndex, 'recipes');
    indexIds(manufacturers, manufacturerIndex, 'manufacturers');
    final recipeIds = <String>{};
    for (var i = 0; i < recipes.length; i++) {
      final id = recipes[i]?['recipe_id'];
      if (id is String && !recipeIds.add(id)) {
        error('binding.duplicate_evidence_id', '/recipes/$i/recipe_id');
      }
    }
    final productReferences = <String>{};
    for (var i = 0; i < manufacturers.length; i++) {
      final id = manufacturers[i]?['product_reference'];
      if (id is String && !productReferences.add(id)) {
        error(
          'binding.duplicate_evidence_id',
          '/manufacturers/$i/product_reference',
        );
      }
    }
    final usdaRecords = <String>{};
    for (var i = 0; i < sources.length; i++) {
      final sourceDocument = sources[i];
      if (sourceDocument == null) continue;
      final source = _map(sourceDocument['source']);
      final family = source['family'];
      if (family is String && family.startsWith('usda_')) {
        final id = '$family:${_map(source['record'])['fdc_id']}';
        if (!usdaRecords.add(id)) {
          error(
            'binding.duplicate_evidence_id',
            '/sources/$i/source/record/fdc_id',
          );
        }
      }
    }
    if (candidates.isEmpty) error('candidate.missing', '/candidates');
    if (sources.isEmpty) error('source.missing', '/sources');

    for (var i = 0; i < candidates.length; i++) {
      final candidate = candidates[i];
      if (candidate == null) continue;
      final id = candidate['candidate_id']! as String;
      final number = int.parse(id.substring(1));
      if (number <= 100) {
        final batch = switch (number) {
          <= 50 => 'batch_01',
          <= 60 => 'batch_02',
          <= 70 => 'batch_03',
          <= 80 => 'batch_04',
          <= 90 => 'batch_05',
          _ => 'batch_06',
        };
        final group = number <= 47
            ? 'fitness_basic'
            : number <= 70
            ? 'western'
            : 'vietnamese';
        if (candidate['batch_id'] != batch) {
          error('allocation.batch_mismatch', '/candidates/$i/batch_id');
        }
        if (_map(candidate['coverage'])['group'] != group) {
          error('allocation.group_mismatch', '/candidates/$i/coverage/group');
        }
      }
      if (!sourceIndex.containsKey(id)) {
        error('binding.source_missing', '/candidates/$i/candidate_id');
      }
    }

    for (var i = 0; i < sources.length; i++) {
      final sourceDocument = sources[i];
      if (sourceDocument == null) continue;
      final base = '/sources/$i';
      final id = sourceDocument['candidate_id']! as String;
      final candidatePosition = candidateIndex[id];
      if (candidatePosition == null || candidates[candidatePosition] == null) {
        error('binding.candidate_missing', '$base/candidate_id');
        continue;
      }
      final candidate = candidates[candidatePosition]!;
      if (_map(candidate['coverage'])['group'] !=
          sourceDocument['coverage_group']) {
        error('binding.group_mismatch', '$base/coverage_group');
      }
      final proposed = _map(candidate['proposed_identity']);
      final claimed = _map(sourceDocument['candidate_identity']);
      if (proposed['vietnamese_name'] != claimed['vietnamese_name'] ||
          proposed['english_name'] != claimed['english_name']) {
        error('binding.identity_mismatch', '$base/candidate_identity');
      }
      final candidateReview = _map(candidate['independent_review']);
      if (candidateReview['status'] != 'accepted') {
        error(
          'review.candidate_not_accepted',
          '/candidates/$candidatePosition/independent_review/status',
        );
      }
      if (candidateReview['status'] == 'accepted' &&
          !_validUtcTimestamp(candidateReview['reviewed_at'])) {
        error(
          'review.timestamp_invalid',
          '/candidates/$candidatePosition/independent_review/reviewed_at',
        );
      }
      final collisions = _map(candidate['collision_review']);
      for (final kind in ['normalized_name', 'semantic_duplicate']) {
        final collision = _map(collisions[kind]);
        if (collision['status'] != 'clear') {
          error(
            'review.collision_not_clear',
            '/candidates/$candidatePosition/collision_review/$kind/status',
          );
        } else if (!_validUtcTimestamp(collision['reviewed_at'])) {
          error(
            'review.timestamp_invalid',
            '/candidates/$candidatePosition/collision_review/$kind/reviewed_at',
          );
        }
      }
      final source = _map(sourceDocument['source']);
      final family = source['family']! as String;
      final recipePosition = recipeIndex[id];
      final manufacturerPosition = manufacturerIndex[id];
      if (family == 'noura_recipe') {
        if (recipePosition == null || recipes[recipePosition] == null) {
          error('binding.recipe_missing', '$base/source/family');
        } else {
          final recipe = recipes[recipePosition]!;
          if (recipe['recipe_id'] != source['recipe_id'] ||
              recipe['recipe_version'] != source['recipe_version'] ||
              sha256
                      .convert(
                        utf8.encode(recipeEvidenceDocuments[recipePosition]),
                      )
                      .toString() !=
                  source['evidence_sha256']) {
            error(
              'binding.recipe_identity_mismatch',
              '/recipes/$recipePosition/recipe_id',
            );
          }
          if (recipe['evidence_status'] != 'finalized' ||
              _map(recipe['dependency_review'])['status'] != 'accepted' ||
              _map(recipe['independent_review'])['status'] != 'accepted') {
            error(
              'review.recipe_not_accepted',
              '/recipes/$recipePosition/evidence_status',
            );
          }
          final dependencies = _map(candidate['dependencies']);
          if (dependencies['state'] != 'accepted' ||
              !_samePins(
                _list(dependencies['pins']),
                _list(recipe['ingredients']),
              )) {
            error(
              'binding.dependencies_mismatch',
              '/candidates/$candidatePosition/dependencies',
            );
          }
        }
      } else if (recipePosition != null) {
        error(
          'binding.unexpected_recipe',
          '/recipes/$recipePosition/candidate_id',
        );
      }
      if (family == 'manufacturer_label') {
        if (manufacturerPosition == null ||
            manufacturers[manufacturerPosition] == null) {
          error('binding.manufacturer_missing', '$base/source/family');
        } else {
          final manufacturer = manufacturers[manufacturerPosition]!;
          if (manufacturer['product_reference'] !=
                  source['product_reference'] ||
              _map(manufacturer['product_identity'])['formulation_version'] !=
                  source['formulation_version'] ||
              sha256
                      .convert(
                        utf8.encode(
                          manufacturerLabelDocuments[manufacturerPosition],
                        ),
                      )
                      .toString() !=
                  source['evidence_sha256']) {
            error(
              'binding.manufacturer_identity_mismatch',
              '/manufacturers/$manufacturerPosition/product_reference',
            );
          }
          if (_map(manufacturer['independent_review'])['status'] !=
                  'accepted' ||
              _map(manufacturer['reuse_review'])['decision'] !=
                  _map(source['license_review'])['decision']) {
            error(
              'review.manufacturer_not_accepted',
              '/manufacturers/$manufacturerPosition/independent_review/status',
            );
          }
          _validateManufacturer(manufacturer, manufacturerPosition, error);
        }
      } else if (manufacturerPosition != null) {
        error(
          'binding.unexpected_manufacturer',
          '/manufacturers/$manufacturerPosition/candidate_id',
        );
      }
      if (family == 'usda_survey_fndds') {
        _validateSurvey(source, base, surveyApprovalArtifacts, error);
      }
      if (family.startsWith('usda_') && family != 'usda_survey_fndds') {
        final archiveUrl = source['archive_url']! as String;
        final filename = source['archive_filename']! as String;
        if (!archiveUrl.endsWith('/$filename')) {
          error(
            'source.archive_filename_mismatch',
            '$base/source/archive_filename',
          );
        }
      }
    }
    for (var i = 0; i < recipes.length; i++) {
      final recipe = recipes[i];
      if (recipe != null && !sourceIndex.containsKey(recipe['candidate_id'])) {
        error('binding.source_missing', '/recipes/$i/candidate_id');
      }
    }
    for (var i = 0; i < manufacturers.length; i++) {
      final manufacturer = manufacturers[i];
      if (manufacturer != null &&
          !sourceIndex.containsKey(manufacturer['candidate_id'])) {
        error('binding.source_missing', '/manufacturers/$i/candidate_id');
      }
    }
    return ExpansionResearchReport(diagnostics);
  }
}

final class _V2Candidate {
  const _V2Candidate(this.value, this.path, this.documentId);

  final Map<String, Object?> value;
  final String path;
  final String documentId;
}

ExpansionResearchReport _validateSourceSelectionV2({
  required List<String> candidateDocuments,
  required List<String> sourceSelectionDocuments,
  required Map<String, Map<String, Object?>> schemas,
  required Map<String, List<int>> surveyApprovalArtifacts,
}) {
  final diagnostics = <ExpansionResearchDiagnostic>[];
  void error(String code, String path) {
    diagnostics.add(ExpansionResearchDiagnostic(code, path));
  }

  final candidateSchema = JsonSchema.fromJson(schemas['candidate']!);
  final sourceSchema = JsonSchema.fromJson(schemas['source']!);
  final candidates = <String, _V2Candidate>{};
  for (
    var documentIndex = 0;
    documentIndex < candidateDocuments.length;
    documentIndex++
  ) {
    final raw = candidateDocuments[documentIndex];
    final documentPath = '/candidates/$documentIndex';
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      error('json.invalid', documentPath);
      continue;
    }
    final values = decoded is List ? decoded : [decoded];
    final documentId = 'sha256:${sha256.convert(utf8.encode(raw))}';
    for (var itemIndex = 0; itemIndex < values.length; itemIndex++) {
      final path = decoded is List ? '$documentPath/$itemIndex' : documentPath;
      final value = values[itemIndex];
      try {
        candidateSchema.validate(value);
      } on JsonSchemaValidationException {
        error('schema.invalid', path);
        continue;
      }
      if (value is! Map) {
        error('schema.invalid', path);
        continue;
      }
      final candidate = value.cast<String, Object?>();
      final id = candidate['candidate_id'] as String;
      if (candidates.containsKey(id)) {
        error('binding.duplicate_candidate_id', '$path/candidate_id');
      } else {
        candidates[id] = _V2Candidate(candidate, path, documentId);
      }
    }
  }
  if (candidates.isEmpty) error('candidate.missing', '/candidates');
  if (sourceSelectionDocuments.isEmpty) error('source.missing', '/sources');

  final boundIds = <String>{};
  final boundNumbers = <int, String>{};
  final boundKeys = <String, String>{};
  final documentIds = <String>{};
  final selectedIds = <String, String>{};
  final rejectedIds = <(String, String)>[];
  for (
    var documentIndex = 0;
    documentIndex < sourceSelectionDocuments.length;
    documentIndex++
  ) {
    final raw = sourceSelectionDocuments[documentIndex];
    final base = '/sources/$documentIndex';
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      error('json.invalid', base);
      continue;
    }
    _scanV2ForbiddenQuantityFields(decoded, base, error);
    _scanV2BrandedArchiveIdentity(decoded, base, error);
    _scanV2BrandedExactIdentity(decoded, base, error);
    _scanV2MissingProposedKeys(decoded, base, error);
    try {
      sourceSchema.validate(decoded);
    } on JsonSchemaValidationException {
      error('schema.invalid', base);
      continue;
    }
    if (decoded is! Map) {
      error('schema.invalid', base);
      continue;
    }
    final document = decoded.cast<String, Object?>();
    _scanV2Narratives(document, base, error);
    final documentId = document['document_id'] as String;
    if (!documentIds.add(documentId)) {
      error('binding.duplicate_document_id', '$base/document_id');
    }
    final entries = _list(document['entries']).map(_map).toList();
    final entryIds = <String>[];
    var allAccepted = true;
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      final path = '$base/entries/$i';
      final binding = _map(entry['candidate_binding']);
      final id = binding['candidate_id'] as String;
      entryIds.add(id);
      if (!boundIds.add(id)) {
        error(
          'binding.duplicate_candidate_id',
          '$path/candidate_binding/candidate_id',
        );
      }
      final number = binding['candidate_number'] as int;
      if (boundNumbers.containsKey(number)) {
        error(
          'binding.duplicate_candidate_number',
          '$path/candidate_binding/candidate_number',
        );
      } else {
        boundNumbers[number] = path;
      }
      final proposedKey = binding['proposed_key'] as String;
      if (boundKeys.containsKey(proposedKey)) {
        error(
          'binding.duplicate_proposed_key',
          '$path/candidate_binding/proposed_key',
        );
      } else {
        boundKeys[proposedKey] = path;
      }
      final candidateReference = candidates[id];
      if (candidateReference == null) {
        error(
          'binding.candidate_missing',
          '$path/candidate_binding/candidate_id',
        );
      } else {
        _validateV2CandidateBinding(
          binding,
          candidateReference,
          document['batch_id'] as String,
          '$path/candidate_binding',
          error,
        );
      }
      _validateV2Entry(
        entry,
        path,
        candidateReference,
        binding,
        selectedIds,
        rejectedIds,
        surveyApprovalArtifacts,
        error,
      );
      if (_map(entry['source_review'])['status'] != 'accepted') {
        allAccepted = false;
      }
    }
    final review = _map(document['document_review']);
    final expected = _list(review['expected_candidate_ids']).cast<String>();
    if (expected.length != entryIds.length ||
        expected.toSet().length != entryIds.length ||
        !expected.toSet().containsAll(entryIds) ||
        (review['status'] == 'accepted' &&
            (review['complete'] != true ||
                review['cross_entry_unique'] != true ||
                !allAccepted))) {
      error('review.batch_incomplete', '$base/document_review');
    }
  }
  for (final (id, path) in rejectedIds) {
    if (selectedIds.containsKey(id)) {
      error('source.cross_candidate_conflict', path);
    }
  }
  for (final candidate in candidates.entries) {
    if (!boundIds.contains(candidate.key)) {
      error('binding.source_missing', '${candidate.value.path}/candidate_id');
    }
  }
  return ExpansionResearchReport(diagnostics);
}

void _validateV2CandidateBinding(
  Map<String, Object?> binding,
  _V2Candidate reference,
  String batchId,
  String path,
  void Function(String, String) error,
) {
  final candidate = reference.value;
  final candidateId = candidate['candidate_id'] as String;
  final number = int.parse(candidateId.substring(1));
  if (number <= 100) {
    final expectedBatch = switch (number) {
      <= 50 => 'batch_01',
      <= 60 => 'batch_02',
      <= 70 => 'batch_03',
      <= 80 => 'batch_04',
      <= 90 => 'batch_05',
      _ => 'batch_06',
    };
    final expectedGroup = number <= 47
        ? 'fitness_basic'
        : number <= 70
        ? 'western'
        : 'vietnamese';
    if (candidate['batch_id'] != expectedBatch) {
      error('allocation.batch_mismatch', '${reference.path}/batch_id');
    }
    if (_map(candidate['coverage'])['group'] != expectedGroup) {
      error('allocation.group_mismatch', '${reference.path}/coverage/group');
    }
  }
  if (binding['candidate_number'] != number) {
    error('binding.candidate_number_mismatch', '$path/candidate_number');
  }
  if (candidate['batch_id'] != batchId) {
    error('binding.batch_mismatch', '$path/candidate_id');
  }
  // Candidate IDs and the v2 binding are structured. Owner review rationale
  // records a decision, not a machine-readable catalog key.
  if (binding['proposed_key'] != 'starter-v1-$candidateId') {
    error('binding.proposed_key_mismatch', '$path/proposed_key');
  }
  final candidateReview = _map(candidate['independent_review']);
  if (binding['candidate_document_id'] != reference.documentId ||
      binding['candidate_format_version'] != candidate['format_version']) {
    error('binding.candidate_document_mismatch', '$path/candidate_document_id');
  }
  if (binding['coverage_group'] != _map(candidate['coverage'])['group']) {
    error('binding.group_mismatch', '$path/coverage_group');
  }
  final identity = _map(binding['candidate_identity']);
  final proposed = _map(candidate['proposed_identity']);
  if (identity['vietnamese_name'] != proposed['vietnamese_name'] ||
      identity['english_name'] != proposed['english_name']) {
    error('binding.identity_mismatch', '$path/candidate_identity');
  }
  final reviewBinding = _map(binding['candidate_review']);
  if (candidateReview['status'] != 'accepted') {
    error(
      'review.candidate_not_accepted',
      '${reference.path}/independent_review/status',
    );
  }
  if (candidateReview['status'] != 'accepted' ||
      reviewBinding['status'] != candidateReview['status'] ||
      reviewBinding['reviewer_role'] != candidateReview['reviewer_role'] ||
      reviewBinding['reviewed_at'] != candidateReview['reviewed_at']) {
    error('binding.candidate_review_mismatch', '$path/candidate_review');
  }
  final collisionReview = _map(candidate['collision_review']);
  for (final kind in ['normalized_name', 'semantic_duplicate']) {
    final decision = _map(collisionReview[kind]);
    if (decision['status'] != 'clear') {
      error(
        'review.collision_not_clear',
        '${reference.path}/collision_review/$kind/status',
      );
    }
  }
}

// Narrative evidence is not a nutrient ledger. This bounded English policy
// detects numeric or spelled quantities paired with mass/energy units, plus
// nutrient/amount terms paired with numeric tokens. It is applied only to the
// explicit commentary fields below, never to IDs, dates, digests or byte sizes.
const _v2QuantityNumber =
    r'[-+−]?(?:[0-9]+(?:[.,][0-9]+)?|\.[0-9]+)(?:[eE][-+]?[0-9]+)?(?:\s*/\s*[0-9]+(?:[.,][0-9]+)?)?';
const _v2QuantityGap = r'[\s\u00a0\u202f.,:;_/\-–—]*';
const _v2QuantityUnit =
    r'(?:milligrams?|micrograms?|kilograms?|kilojoules?|kilocalories?|calories?|grams?|joules?|ounces?|pounds?|percent|mcg|µg|μg|ug|mg|kg|kcal|cal|kj|oz|lbs?|g|%)';
const _v2QuantityTerm =
    r'(?:protein|fat|carbohydrates?|carbs?|energy|calories?|amount|value|quantity)';
const _v2SpelledNumber =
    r'(?:zero|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|half|quarter)';
final _v2NumericUnitPattern = RegExp(
  '(^|[^A-Za-z0-9])$_v2QuantityNumber$_v2QuantityGap$_v2QuantityUnit(?![A-Za-z])',
  caseSensitive: false,
  unicode: true,
);
final _v2TermBeforeNumberPattern = RegExp(
  '\\b$_v2QuantityTerm\\b(?:\\s*(?:content|equals|is|of|:|=))?\\s*$_v2QuantityNumber(?![0-9])',
  caseSensitive: false,
  unicode: true,
);
final _v2NumberBeforeTermPattern = RegExp(
  '(^|[^A-Za-z0-9])$_v2QuantityNumber\\s*$_v2QuantityTerm\\b',
  caseSensitive: false,
  unicode: true,
);
final _v2SpelledUnitPattern = RegExp(
  '\\b$_v2SpelledNumber(?:[-\\s]+$_v2SpelledNumber)?[-\\s]+$_v2QuantityUnit(?![A-Za-z])',
  caseSensitive: false,
  unicode: true,
);

bool _v2NarrativeContainsQuantity(String value) =>
    _v2NumericUnitPattern.hasMatch(value) ||
    _v2TermBeforeNumberPattern.hasMatch(value) ||
    _v2NumberBeforeTermPattern.hasMatch(value) ||
    _v2SpelledUnitPattern.hasMatch(value);

// A missing required field has no JSON Pointer of its own. Report it at the
// existing binding object before the closed schema rejects the document.
void _scanV2MissingProposedKeys(
  Object? value,
  String path,
  void Function(String, String) error,
) {
  if (value is! Map || value['entries'] is! List) return;
  final entries = value['entries'] as List;
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (entry is! Map || entry['candidate_binding'] is! Map) continue;
    final binding = entry['candidate_binding'] as Map;
    final bindingPath = '$path/entries/$i/candidate_binding';
    if (!binding.containsKey('proposed_key')) {
      error('binding.proposed_key_missing', bindingPath);
    } else if (binding['proposed_key'] == null) {
      error('binding.proposed_key_missing', '$bindingPath/proposed_key');
    }
  }
}

// Structural key scan is separate from the narrative policy: it preserves
// precise paths for a forbidden amount field even when schema closure fails.
void _scanV2ForbiddenQuantityFields(
  Object? value,
  String path,
  void Function(String, String) error,
) {
  const forbidden = {
    'amount',
    'value',
    'amount_lexeme',
    'canonical_amount',
    'converted_nutrient',
    'converted_value',
    'nutrient_amount',
  };
  if (value is Map) {
    for (final entry in value.entries) {
      final key = entry.key.toString();
      final childPath =
          '$path/${key.replaceAll('~', '~0').replaceAll('/', '~1')}';
      if (forbidden.contains(key.toLowerCase())) {
        error('nutrient.quantity_forbidden', childPath);
      }
      _scanV2ForbiddenQuantityFields(entry.value, childPath, error);
    }
  } else if (value is List) {
    for (var i = 0; i < value.length; i++) {
      _scanV2ForbiddenQuantityFields(value[i], '$path/$i', error);
    }
  }
}

void _scanV2Narratives(
  Map<String, Object?> document,
  String base,
  void Function(String, String) error,
) {
  void fields(Map<String, Object?> value, String path, List<String> names) {
    for (final name in names) {
      final narrative = value[name];
      if (narrative is String && _v2NarrativeContainsQuantity(narrative)) {
        error('nutrient_presence.quantity_in_narrative', '$path/$name');
      }
    }
  }

  void strings(Object? value, String path) {
    if (value is! List) return;
    for (var i = 0; i < value.length; i++) {
      final narrative = value[i];
      if (narrative is String && _v2NarrativeContainsQuantity(narrative)) {
        error('nutrient_presence.quantity_in_narrative', '$path/$i');
      }
    }
  }

  fields(_map(document['document_review']), '$base/document_review', [
    'rationale',
    'evidence',
  ]);
  final entries = _list(document['entries']).map(_map).toList();
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    final path = '$base/entries/$i';
    final selected = _map(entry['selected']);
    fields(selected, '$path/selected', ['selection_rationale']);
    fields(
      _map(_map(selected['source'])['license_review']),
      '$path/selected/source/license_review',
      ['note'],
    );
    final rejected = _list(entry['rejected_alternatives']).map(_map).toList();
    for (var j = 0; j < rejected.length; j++) {
      fields(rejected[j], '$path/rejected_alternatives/$j', [
        'disposition',
        'other_explanation',
      ]);
    }
    fields(_map(entry['rejection_search']), '$path/rejection_search', [
      'empty_explanation',
    ]);
    fields(_map(entry['preparation']), '$path/preparation', [
      'candidate_required',
      'selected_record',
      'evidence',
    ]);
    final edible = _map(entry['edible_basis']);
    fields(edible, '$path/edible_basis', [
      'candidate_required',
      'selected_record',
      'evidence',
    ]);
    for (final key in [
      'included_materials',
      'excluded_materials',
      'unspecified_states',
    ]) {
      strings(edible[key], '$path/edible_basis/$key');
    }
    final qualifiers = _list(entry['qualifiers']).map(_map).toList();
    for (var j = 0; j < qualifiers.length; j++) {
      fields(qualifiers[j], '$path/qualifiers/$j', [
        'candidate_statement',
        'source_evidence',
        'note',
      ]);
    }
    final riskReview = _map(entry['risk_review']);
    fields(riskReview, '$path/risk_review', ['empty_rationale']);
    final risks = _list(riskReview['risks']).map(_map).toList();
    for (var j = 0; j < risks.length; j++) {
      fields(risks[j], '$path/risk_review/risks/$j', [
        'affected_field',
        'description',
        'required_later_disposition',
      ]);
    }
    fields(_map(entry['source_review']), '$path/source_review', [
      'rationale',
      'evidence',
      'evidence_scope',
    ]);
    if (entry['branded_exact_identity'] is Map) {
      final brandedIdentity = _map(entry['branded_exact_identity']);
      final identityPath = '$path/branded_exact_identity';
      final dimensions = _map(brandedIdentity['dimensions']);
      for (final name in _brandedDimensions) {
        fields(_map(dimensions[name]), '$identityPath/dimensions/$name', [
          'evidence',
        ]);
      }
      fields(
        _map(brandedIdentity['independent_review']),
        '$identityPath/independent_review',
        ['rationale', 'evidence'],
      );
    }
  }
}

void _validateV2NutrientPresence(
  Map<String, Object?> presence,
  Map<String, Object?> source,
  String path,
  void Function(String, String) error,
) {
  final rows = _list(presence['rows']).map(_map).toList();
  final family = source['family'] as String;
  if (!family.startsWith('usda_')) {
    if (rows.isNotEmpty || presence['energy_row_set'] != 'not_applicable') {
      error('nutrient.non_usda_presence', path);
    }
    return;
  }
  const required = {'protein': '1003', 'fat': '1004', 'carbohydrate': '1005'};
  final seenRoles = <String>{};
  final energyIds = <String>{};
  // A row ID identifies one foodNutrient row of this selected record. It is
  // not compared across records or archives, which may use distinct ID spaces.
  final rowIds = <String>{};
  final recordPointer = _map(source['record'])['record_pointer'] as String;
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    final rowPath = '$path/rows/$i';
    final role = row['role'] as String;
    final id = row['nutrient_id'] as String;
    final rowId = row['food_nutrient_row_id'];
    if (rowId is String && !rowIds.add(rowId)) {
      error(
        'nutrient_presence.row_id_duplicate',
        '$rowPath/food_nutrient_row_id',
      );
    }
    if (row['presence_state'] != 'present') {
      error('nutrient.required_missing', '$rowPath/presence_state');
    }
    if (!(row['record_locator'] as String).startsWith(
      '$recordPointer/foodNutrients/',
    )) {
      error('nutrient.locator_mismatch', '$rowPath/record_locator');
    }
    if (role == 'energy') {
      if (!{'1008', '2047', '2048'}.contains(id) ||
          row['eligible_energy'] != 'eligible') {
        error('nutrient.energy_ineligible', '$rowPath/nutrient_id');
      }
      if (!energyIds.add(id)) {
        error('nutrient.duplicate_energy', '$rowPath/nutrient_id');
      }
    } else {
      if (!seenRoles.add(role)) {
        error('nutrient.duplicate_role', '$rowPath/role');
      }
      if (required[role] != id || row['eligible_energy'] != 'not_applicable') {
        error('nutrient.role_id_mismatch', '$rowPath/nutrient_id');
      }
    }
  }
  for (final role in required.keys) {
    if (!seenRoles.contains(role)) {
      error('nutrient.required_missing', '$path/rows');
    }
  }
  if (energyIds.isEmpty) {
    error('nutrient.energy_missing', '$path/rows');
  }
  final expectedSet = switch (energyIds) {
    _ when energyIds.length == 1 && energyIds.contains('1008') => '1008_only',
    _ when energyIds.length == 1 && energyIds.contains('2047') => '2047_only',
    _ when energyIds.length == 1 && energyIds.contains('2048') => '2048_only',
    _
        when energyIds.length == 2 &&
            energyIds.contains('2047') &&
            energyIds.contains('2048') =>
      '2047_and_2048',
    _ => null,
  };
  if (expectedSet == null || presence['energy_row_set'] != expectedSet) {
    error('nutrient.energy_set_mismatch', '$path/energy_row_set');
  }
}

void _validateV2Entry(
  Map<String, Object?> entry,
  String path,
  _V2Candidate? candidate,
  Map<String, Object?> binding,
  Map<String, String> selectedIds,
  List<(String, String)> rejectedIds,
  Map<String, List<int>> surveyApprovalArtifacts,
  void Function(String, String) error,
) {
  final selected = _map(entry['selected']);
  final source = _map(selected['source']);
  final family = source['family'] as String;
  final expectedType = switch (family) {
    'usda_foundation' => 'Foundation',
    'usda_sr_legacy' => 'SR Legacy',
    'usda_survey_fndds' => 'Survey/FNDDS',
    'usda_branded' => 'Branded',
    'noura_recipe' => 'NOURA Recipe',
    _ => 'Manufacturer Label',
  };
  if (selected['dataset_type'] != expectedType ||
      (family.startsWith('usda_') && selected['food_class'] != 'FinalFood') ||
      (!family.startsWith('usda_') && selected['food_class'] != null)) {
    error('source.dataset_mismatch', '$path/selected/dataset_type');
  }
  String? selectedFdcId;
  if (family.startsWith('usda_')) {
    final record = _map(source['record']);
    selectedFdcId = record['fdc_id'] as String;
    if (selectedIds.containsKey(selectedFdcId)) {
      error('source.selected_duplicate', '$path/selected/source/record/fdc_id');
    } else {
      selectedIds[selectedFdcId] = '$path/selected/source/record/fdc_id';
    }
    final archiveUrl = source['archive_url'] as String;
    final filename = source['archive_filename'] as String;
    if (!archiveUrl.endsWith('/$filename')) {
      error(
        'source.archive_filename_mismatch',
        '$path/selected/source/archive_filename',
      );
    }
    if (family == 'usda_survey_fndds') {
      _validateSurveyArchiveIdentity(source, '$path/selected/source', error);
      _validateSurvey(source, '$path/selected', surveyApprovalArtifacts, error);
    }
    final license = _map(source['license_review']);
    if (!_validUtcTimestamp(license['reviewed_at']) ||
        (license['note'] as String).trim().isEmpty) {
      error('review.license_invalid', '$path/selected/source/license_review');
    }
  }
  final rejected = _list(entry['rejected_alternatives']).map(_map).toList();
  final localRejected = <String>{};
  for (var j = 0; j < rejected.length; j++) {
    final alternative = rejected[j];
    final rejectedPath = '$path/rejected_alternatives/$j';
    final rejectedId = alternative['fdc_id'];
    if (rejectedId is String) {
      if (!localRejected.add(rejectedId)) {
        error('source.rejected_duplicate', '$rejectedPath/fdc_id');
      }
      rejectedIds.add((rejectedId, '$rejectedPath/fdc_id'));
      if (rejectedId == selectedFdcId) {
        error('source.selected_rejected_conflict', '$rejectedPath/fdc_id');
      }
      if (alternative['identifier'] != 'fdc:$rejectedId') {
        error(
          'source.rejected_identifier_mismatch',
          '$rejectedPath/identifier',
        );
      }
    }
    if (alternative['reason_code'] == 'other' &&
        (alternative['other_explanation'] as String?)?.trim().isEmpty !=
            false) {
      error(
        'source.rejection_reason_missing',
        '$rejectedPath/other_explanation',
      );
    }
  }
  final rejectionSearch = _map(entry['rejection_search']);
  if (rejected.isEmpty &&
      (rejectionSearch['empty_explanation'] as String?)?.trim().isEmpty !=
          false) {
    error(
      'source.empty_search_unexplained',
      '$path/rejection_search/empty_explanation',
    );
  }
  _validateV2NutrientPresence(
    _map(entry['nutrient_presence']),
    source,
    '$path/nutrient_presence',
    error,
  );
  final preparation = _map(entry['preparation']);
  final edibleBasis = _map(entry['edible_basis']);
  final selectedRecord = source['record'] is Map
      ? _map(source['record'])
      : <String, Object?>{};
  _validateV2Disposition(
    preparation,
    selectedRecord,
    '$path/preparation',
    'preparation',
    error,
  );
  _validateV2Disposition(
    edibleBasis,
    selectedRecord,
    '$path/edible_basis',
    'edible_basis',
    error,
  );
  final included = _list(edibleBasis['included_materials']).cast<String>();
  final excluded = _list(edibleBasis['excluded_materials']).cast<String>();
  if (included.toSet().intersection(excluded.toSet()).isNotEmpty) {
    error('edible_basis.material_conflict', '$path/edible_basis');
  }
  if (candidate != null) {
    if (preparation['candidate_required'] !=
        candidate.value['preparation_requirement']) {
      error(
        'binding.preparation_mismatch',
        '$path/preparation/candidate_required',
      );
    }
    if (edibleBasis['candidate_required'] !=
        candidate.value['edible_basis_requirement']) {
      error(
        'binding.edible_basis_mismatch',
        '$path/edible_basis/candidate_required',
      );
    }
  }
  final riskReview = _map(entry['risk_review']);
  final risks = _list(riskReview['risks']).map(_map).toList();
  if (risks.isEmpty &&
      (riskReview['empty_reviewed'] != true ||
          (riskReview['empty_rationale'] as String?)?.trim().isEmpty !=
              false)) {
    error('review.empty_risks_unreviewed', '$path/risk_review');
  }
  final sourceReview = _map(entry['source_review']);
  if (sourceReview['status'] != 'accepted') return;
  if (!family.startsWith('usda_')) {
    error(
      'source.non_usda_evidence_unverified',
      '$path/selected/source/family',
    );
    return;
  }
  if (family == 'usda_branded') {
    _validateV2BrandedExactIdentity(entry, path, error);
  }
  if (preparation['disposition'] == 'mismatch_blocking') {
    error('review.preparation_blocking', '$path/preparation/disposition');
  }
  if (edibleBasis['disposition'] == 'mismatch_blocking') {
    error('review.edible_basis_blocking', '$path/edible_basis/disposition');
  }
  final qualifiers = _list(entry['qualifiers']).map(_map).toList();
  for (var q = 0; q < qualifiers.length; q++) {
    if (qualifiers[q]['candidate_required'] == true &&
        qualifiers[q]['state'] == 'explicitly_contradicted') {
      error('review.qualifier_contradicted', '$path/qualifiers/$q/state');
    }
  }
  for (var r = 0; r < risks.length; r++) {
    if (risks[r]['severity'] == 'blocking' &&
        risks[r]['status'] == 'unresolved') {
      error('review.risk_blocking', '$path/risk_review/risks/$r/status');
    }
  }
  if (family.startsWith('usda_')) {
    final reviewedArchive = _map(sourceReview['reviewed_archive']);
    if (reviewedArchive['archive_url'] != source['archive_url'] ||
        reviewedArchive['archive_sha256'] != source['archive_sha256'] ||
        reviewedArchive['record_fdc_id'] != selectedFdcId) {
      error('review.archive_mismatch', '$path/source_review/reviewed_archive');
    }
    if (family == 'usda_branded') {
      final record = _map(source['record']);
      for (final (field, expected) in <(String, Object?)>[
        ('archive_filename', source['archive_filename']),
        ('archive_bytes', source['archive_bytes']),
        ('release', source['release']),
        ('json_root', source['json_root']),
        ('record_pointer', record['record_pointer']),
      ]) {
        if (reviewedArchive[field] != expected) {
          error(
            'branded.reviewed_archive_mismatch',
            reviewedArchive.containsKey(field)
                ? '$path/source_review/reviewed_archive/$field'
                : '$path/source_review/reviewed_archive',
          );
        }
      }
    }
  }
  final reviewedCandidate = _map(sourceReview['reviewed_candidate']);
  if (reviewedCandidate['candidate_id'] != binding['candidate_id'] ||
      reviewedCandidate['proposed_key'] != binding['proposed_key'] ||
      reviewedCandidate['candidate_document_id'] !=
          binding['candidate_document_id']) {
    error(
      'review.candidate_mismatch',
      '$path/source_review/reviewed_candidate',
    );
  }
}

const _brandedDimensions = <String>[
  'manufacturer',
  'brand',
  'product',
  'formulation',
  'market',
];

// Inspect submitted locations before schema validation so a missing identity
// has a stable, actionable diagnostic in addition to schema.invalid.
void _scanV2BrandedExactIdentity(
  Object? document,
  String base,
  void Function(String, String) error,
) {
  if (document is! Map || document['entries'] is! List) return;
  final entries = document['entries'] as List;
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (entry is! Map || entry['selected'] is! Map) continue;
    final selected = entry['selected'] as Map;
    if (selected['source'] is! Map ||
        (selected['source'] as Map)['family'] != 'usda_branded' ||
        entry['source_review'] is! Map ||
        (entry['source_review'] as Map)['status'] != 'accepted') {
      continue;
    }
    final path = '$base/entries/$i';
    final identity = entry['branded_exact_identity'];
    if (identity is! Map) {
      error('branded.identity_missing', path);
      continue;
    }
    final dimensions = identity['dimensions'];
    if (dimensions is! Map) {
      error('branded.identity_missing', '$path/branded_exact_identity');
      continue;
    }
    for (final name in _brandedDimensions) {
      final dimension = dimensions[name];
      final dimensionPath = '$path/branded_exact_identity/dimensions';
      if (dimension is! Map) {
        error('branded.identity_missing', dimensionPath);
        continue;
      }
      for (final field in [
        'identity_text',
        'selected_record_text',
        'record_locator',
        'evidence',
      ]) {
        final value = dimension[field];
        if (value is! String || value.trim().isEmpty) {
          error(
            'branded.identity_missing',
            dimension.containsKey(field)
                ? '$dimensionPath/$name/$field'
                : '$dimensionPath/$name',
          );
        }
      }
    }
  }
}

void _validateV2BrandedExactIdentity(
  Map<String, Object?> entry,
  String path,
  void Function(String, String) error,
) {
  final identity = _map(entry['branded_exact_identity']);
  final identityPath = '$path/branded_exact_identity';
  final binding = _map(identity['binding']);
  final selected = _map(entry['selected']);
  final source = _map(selected['source']);
  final record = _map(source['record']);
  final candidate = _map(entry['candidate_binding']);
  final review = _map(entry['source_review']);

  if (!_sameJsonValue(binding['candidate'], candidate)) {
    error(
      'branded.candidate_binding_mismatch',
      '$identityPath/binding/candidate',
    );
  }
  final copiedRecord = _map(binding['selected_record']);
  if (!_sameJsonValue(copiedRecord, record)) {
    error(
      'branded.record_binding_mismatch',
      copiedRecord['exact_description'] != record['exact_description']
          ? '$identityPath/binding/selected_record/exact_description'
          : '$identityPath/binding/selected_record',
    );
  }
  if (!_sameJsonValue(binding['source_review'], review)) {
    error(
      'branded.review_binding_mismatch',
      '$identityPath/binding/source_review',
    );
  }
  for (final (field, expected) in <(String, Object?)>[
    ('source_family', source['family']),
    ('dataset_type', selected['dataset_type']),
    ('brand_owner', source['brand_owner']),
    ('brand_name', source['brand_name']),
    ('product_description', source['product_description']),
    ('product_code', source['product_code']),
    ('release', source['release']),
    ('archive_filename', source['archive_filename']),
    ('archive_url', source['archive_url']),
    ('archive_bytes', source['archive_bytes']),
    ('archive_sha256', source['archive_sha256']),
    ('json_root', source['json_root']),
  ]) {
    if (binding[field] != expected) {
      error('branded.source_binding_mismatch', '$identityPath/binding/$field');
    }
  }
  final identityReview = _map(identity['independent_review']);
  if (identityReview['reviewer_role'] != review['reviewer_role'] ||
      identityReview['reviewed_at'] != review['reviewed_at']) {
    error(
      'branded.review_binding_mismatch',
      '$identityPath/independent_review',
    );
  }

  final dimensions = _map(identity['dimensions']);
  final recordPointer = record['record_pointer'] as String;
  final fdcId = record['fdc_id'] as String;
  const expectedFields = <String, List<String>>{
    'manufacturer': ['brandOwner'],
    'brand': ['brandName'],
    'product': ['description', 'productDescription'],
    'formulation': ['ingredients', 'formulation'],
    'market': ['marketCountry', 'marketScope', 'countries'],
  };
  for (final name in _brandedDimensions) {
    final dimension = _map(dimensions[name]);
    final dimensionPath = '$identityPath/dimensions/$name';
    if (dimension['state'] != 'record_supported') {
      error('branded.identity_contradicted', '$dimensionPath/state');
    }
    final value = dimension['identity_text'] as String;
    final recordValue = dimension['selected_record_text'] as String;
    final locator = dimension['record_locator'] as String;
    final evidence = dimension['evidence'] as String;
    if (value.trim() != value ||
        recordValue.trim() != recordValue ||
        value != recordValue) {
      error('branded.identity_mismatch', '$dimensionPath/identity_text');
    }
    if (name == 'manufacturer' && value != source['brand_owner'] ||
        name == 'brand' && value != source['brand_name'] ||
        name == 'product' && value != source['product_description']) {
      error('branded.identity_mismatch', '$dimensionPath/identity_text');
    }
    if (name == 'product' && value != record['exact_description']) {
      error('branded.product_record_mismatch', '$dimensionPath/identity_text');
    }
    if (!expectedFields[name]!.any(
      (field) => locator == '$recordPointer/$field',
    )) {
      error(
        'branded.identity_record_mismatch',
        '$dimensionPath/record_locator',
      );
    }
    if (!evidence.contains(recordValue) || !evidence.contains(fdcId)) {
      error('branded.identity_evidence_unsupported', '$dimensionPath/evidence');
    }
  }
  final candidateIdentity = _map(candidate['candidate_identity']);
  final english = (candidateIdentity['english_name'] as String).toLowerCase();
  final vietnamese = (candidateIdentity['vietnamese_name'] as String)
      .toLowerCase();
  final brand = (source['brand_name'] as String).toLowerCase();
  final product = (source['product_description'] as String).toLowerCase();
  if (!english.contains(brand) ||
      !english.contains(product) ||
      !vietnamese.contains(brand)) {
    error(
      'branded.generic_product_proxy',
      '$path/candidate_binding/candidate_identity',
    );
  }
}

bool _sameJsonValue(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every(
          (key) => b.containsKey(key) && _sameJsonValue(a[key], b[key]),
        );
  }
  if (a is List && b is List) {
    return a.length == b.length &&
        List.generate(
          a.length,
          (i) => i,
        ).every((i) => _sameJsonValue(a[i], b[i]));
  }
  return a == b;
}

void _validateV2Disposition(
  Map<String, Object?> disposition,
  Map<String, Object?> selectedRecord,
  String path,
  String kind,
  void Function(String, String) error,
) {
  final required = disposition['candidate_required'] as String;
  final selected = disposition['selected_record'] as String;
  final state = disposition['disposition'];
  if (state == 'exact_match' && required != selected) {
    error('$kind.exact_match_inconsistent', '$path/selected_record');
  }
  final states = disposition['unspecified_states'];
  if (kind == 'edible_basis' &&
      state == 'exact_match' &&
      states is List &&
      states.isNotEmpty) {
    error('$kind.exact_match_inconsistent', '$path/unspecified_states');
  }
  if (state == 'exact_match') {
    _validateV2RecordSupport(disposition, selectedRecord, path, kind, error);
  }
  if (state != 'acceptable_unspecified') return;

  // The schema's explicit disposition is used only with an unambiguous
  // unspecified side. Free-text qualifiers cannot override a direct mismatch.
  final candidateUnspecified = required == 'unspecified';
  final sourceUnspecified = selected == 'unspecified';
  final evidence = (disposition['evidence'] as String).toLowerCase();
  final sideExplained =
      (candidateUnspecified &&
          evidence.contains('candidate requirement unspecified')) ||
      (sourceUnspecified && evidence.contains('selected record unspecified'));
  final edibleStatesRecorded =
      kind != 'edible_basis' || (states is List && states.isNotEmpty);
  final unsupportedMaterialClaims =
      kind == 'edible_basis' &&
      sourceUnspecified &&
      (_list(disposition['included_materials']).isNotEmpty ||
          _list(disposition['excluded_materials']).isNotEmpty);
  if ((!candidateUnspecified && !sourceUnspecified) ||
      !sideExplained ||
      !edibleStatesRecorded ||
      unsupportedMaterialClaims) {
    error('$kind.unspecified_inconsistent', '$path/disposition');
  }
}

/// An exact claim is a verbatim excerpt, not a semantic inference from a word
/// in the description. Each material has its own independently bound excerpt.
void _validateV2RecordSupport(
  Map<String, Object?> disposition,
  Map<String, Object?> selectedRecord,
  String path,
  String kind,
  void Function(String, String) error,
) {
  final supportValue = disposition['record_support'];
  if (supportValue is! List || supportValue.isEmpty) {
    error('record_support.required', '$path/disposition');
    return;
  }
  final description = selectedRecord['exact_description'] as String? ?? '';
  final fdcId = selectedRecord['fdc_id'] as String? ?? '';
  final recordPointer = selectedRecord['record_pointer'] as String? ?? '';
  if (disposition['record_locator'] != '$recordPointer/description') {
    error('record_support.record_mismatch', '$path/record_locator');
  }
  final expected = <(String, String, String)>[
    (
      'selected_record',
      disposition['selected_record'] as String,
      '$path/selected_record',
    ),
  ];
  if (kind == 'edible_basis') {
    for (final (assertion, field) in <(String, String)>[
      ('included_material', 'included_materials'),
      ('excluded_material', 'excluded_materials'),
    ]) {
      final materials = _list(disposition[field]);
      for (var i = 0; i < materials.length; i++) {
        expected.add((assertion, materials[i] as String, '$path/$field/$i'));
      }
    }
  }
  final covered = <int>{};
  final support = supportValue.map(_map).toList();
  for (var i = 0; i < support.length; i++) {
    final item = support[i];
    final itemPath = '$path/record_support/$i';
    if (item['field'] != 'exact_description') {
      error('record_support.field_invalid', '$itemPath/field');
    }
    if (item['selected_fdc_id'] != fdcId) {
      error('record_support.record_mismatch', '$itemPath/selected_fdc_id');
    }
    if (item['record_description'] != description) {
      error('record_support.record_mismatch', '$itemPath/record_description');
    }
    final excerpt = item['supporting_text'] as String;
    if (excerpt.isEmpty || !description.contains(excerpt)) {
      error('record_support.text_mismatch', '$itemPath/supporting_text');
    }
    final match = expected.indexed
        .where(
          (pair) => pair.$2.$1 == item['assertion'] && pair.$2.$2 == excerpt,
        )
        .toList();
    if (match.length != 1 || !covered.add(match.single.$1)) {
      error('record_support.assertion_uncovered', '$itemPath/assertion');
    }
  }
  for (var i = 0; i < expected.length; i++) {
    if (!covered.contains(i)) {
      error('record_support.assertion_uncovered', expected[i].$3);
    }
  }
}

const _brandedFilenamePrefix = 'FoodData_Central_branded_food_json_';
final _brandedFilenamePattern = RegExp(
  r'^FoodData_Central_branded_food_json_([0-9]{4}-[0-9]{2}(?:-[0-9]{2})?)\.zip(?![\s\S])',
);
final _brandedReleasePattern = RegExp(
  r'^([0-9]{4})-([0-9]{2})(?:-([0-9]{2}))?(?![\s\S])',
);

enum _BrandedReleaseIssue { noncanonical, invalidCalendar }

({String? id, _BrandedReleaseIssue? issue}) _parseBrandedRelease(
  Object? value,
) {
  if (value is! String) {
    return (id: null, issue: _BrandedReleaseIssue.noncanonical);
  }
  final match = _brandedReleasePattern.firstMatch(value);
  if (match == null || match.end != value.length) {
    return (id: null, issue: _BrandedReleaseIssue.noncanonical);
  }
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  if (year == 0 || month < 1 || month > 12) {
    return (id: null, issue: _BrandedReleaseIssue.invalidCalendar);
  }
  if (match[3] != null) {
    final day = int.parse(match[3]!);
    final date = DateTime.utc(year, month, day);
    if (date.year != year || date.month != month || date.day != day) {
      return (id: null, issue: _BrandedReleaseIssue.invalidCalendar);
    }
  }
  return (id: value, issue: null);
}

void _scanV2BrandedArchiveIdentity(
  Object? document,
  String base,
  void Function(String, String) error,
) {
  if (document is! Map || document['entries'] is! List) return;
  final entries = document['entries'] as List;
  for (var i = 0; i < entries.length; i++) {
    final entry = entries[i];
    if (entry is! Map || entry['selected'] is! Map) continue;
    final selected = entry['selected'] as Map;
    if (selected['source'] is! Map) continue;
    final source = selected['source'] as Map;
    if (source['family'] != 'usda_branded') continue;
    _validateBrandedArchiveIdentity(
      source.cast<String, Object?>(),
      '$base/entries/$i/selected',
      error,
    );
  }
}

void _validateBrandedArchiveIdentity(
  Map<String, Object?> source,
  String selectedPath,
  void Function(String, String) error,
) {
  final base = '$selectedPath/source';
  final release = _parseBrandedRelease(source['release']);
  if (release.issue != null) {
    error(
      release.issue == _BrandedReleaseIssue.invalidCalendar
          ? 'branded.release_calendar_invalid'
          : 'branded.release_noncanonical',
      source.containsKey('release') ? '$base/release' : base,
    );
  }

  final filename = source['archive_filename'];
  String? filenameRelease;
  if (filename is String) {
    final match = _brandedFilenamePattern.firstMatch(filename);
    if (match == null || match.end != filename.length) {
      final wrongFamily =
          filename.startsWith('FoodData_Central_') &&
          !filename.startsWith(_brandedFilenamePrefix);
      error(
        wrongFamily
            ? 'branded.archive_family_mismatch'
            : 'branded.archive_filename_unqualified',
        '$base/archive_filename',
      );
    } else {
      final parsed = _parseBrandedRelease(match[1]);
      if (parsed.issue == _BrandedReleaseIssue.invalidCalendar) {
        error('branded.release_calendar_invalid', '$base/archive_filename');
      } else {
        filenameRelease = parsed.id;
      }
    }
  }
  if (release.id != null &&
      filenameRelease != null &&
      release.id != filenameRelease) {
    error('branded.archive_release_mismatch', '$base/archive_filename');
  }
  final releaseDate = source['release_date'];
  if (release.id != null &&
      releaseDate is String &&
      releaseDate != release.id!.substring(0, 7)) {
    error('branded.selected_record_release_mismatch', '$base/release_date');
  }
  final record = source['record'];
  if (record is Map &&
      record['record_pointer'] is String &&
      !(record['record_pointer'] as String).startsWith('/BrandedFoods/')) {
    error('branded.record_locator_mismatch', '$base/record/record_pointer');
  }

  final url = source['archive_url'];
  if (url is! String) return;
  final uri = Uri.tryParse(url);
  final canonical =
      uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'fdc.nal.usda.gov' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == 'fdc-datasets' &&
      _brandedFilenamePattern.hasMatch(uri.pathSegments.last) &&
      url == 'https://fdc.nal.usda.gov/fdc-datasets/${uri.pathSegments.last}';
  if (!canonical) {
    error('branded.archive_url_invalid', '$base/archive_url');
  } else if (filename is String && uri.pathSegments.last != filename) {
    error('branded.archive_url_filename_mismatch', '$base/archive_url');
  }
}

const _surveyFilenamePrefix = 'FoodData_Central_survey_food_json_';
final _surveyFilenamePattern = RegExp(
  r'^FoodData_Central_survey_food_json_([0-9]{4}-[0-9]{2}-[0-9]{2}|[0-9]{4}-[0-9]{2}|[0-9]{4}-[0-9]{4})\.zip(?![\s\S])',
);
final _surveyReleasePattern = RegExp(
  r'^(?:([0-9]{4})-([0-9]{2})-([0-9]{2})|([0-9]{4})-([0-9]{2})|([0-9]{4})-([0-9]{4}))(?![\s\S])',
);

enum _SurveyReleaseIssue { noncanonical, invalidCalendar, reversedRange }

final class _SurveyReleaseId {
  const _SurveyReleaseId(this.value);

  final String value;
}

final class _SurveyReleaseParse {
  const _SurveyReleaseParse(this.id, this.issue);

  final _SurveyReleaseId? id;
  final _SurveyReleaseIssue? issue;
}

// No trimming, Unicode normalization, or token extraction: the entire ASCII
// release identifier is parsed once and reused for every binding.
_SurveyReleaseParse _parseSurveyRelease(Object? value) {
  if (value is! String) {
    return const _SurveyReleaseParse(null, _SurveyReleaseIssue.noncanonical);
  }
  final match = _surveyReleasePattern.firstMatch(value);
  if (match == null || match.start != 0 || match.end != value.length) {
    return const _SurveyReleaseParse(null, _SurveyReleaseIssue.noncanonical);
  }
  if (match[6] != null) {
    final start = int.parse(match[6]!);
    final end = int.parse(match[7]!);
    if (start == 0 || end == 0) {
      return const _SurveyReleaseParse(
        null,
        _SurveyReleaseIssue.invalidCalendar,
      );
    }
    if (end < start) {
      return const _SurveyReleaseParse(null, _SurveyReleaseIssue.reversedRange);
    }
  } else {
    final year = int.parse(match[1] ?? match[4]!);
    final month = int.parse(match[2] ?? match[5]!);
    if (year == 0 || month < 1 || month > 12) {
      return const _SurveyReleaseParse(
        null,
        _SurveyReleaseIssue.invalidCalendar,
      );
    }
    if (match[3] != null) {
      final day = int.parse(match[3]!);
      final date = DateTime.utc(year, month, day);
      if (date.year != year || date.month != month || date.day != day) {
        return const _SurveyReleaseParse(
          null,
          _SurveyReleaseIssue.invalidCalendar,
        );
      }
    }
  }
  return _SurveyReleaseParse(_SurveyReleaseId(value), null);
}

void _validateSurveyArchiveIdentity(
  Map<String, Object?> source,
  String base,
  void Function(String, String) error,
) {
  final filename = source['archive_filename'];
  final filenamePath = source.containsKey('archive_filename')
      ? '$base/archive_filename'
      : base;
  String? filenameToken;
  if (filename is String) {
    filenameToken = _surveyFilenameToken(filename);
    if (filenameToken == null) {
      final wrongFamily =
          filename.startsWith('FoodData_Central_') &&
          !filename.startsWith(_surveyFilenamePrefix);
      error(
        wrongFamily
            ? 'survey.archive_family_mismatch'
            : 'survey.archive_filename_unqualified',
        filenamePath,
      );
      filenameToken = null;
    }
  }
  final release = source['release'];
  final approval = source['separate_policy_approval'];
  final approvedRelease = approval is Map ? approval['approved_release'] : null;
  final selected = _parseSurveyRelease(release);
  final approved = _parseSurveyRelease(approvedRelease);
  final selectedPath = source.containsKey('release') ? '$base/release' : base;
  final approvedPath = approval is Map
      ? approval.containsKey('approved_release')
            ? '$base/separate_policy_approval/approved_release'
            : '$base/separate_policy_approval'
      : base;
  if (selected.issue != null) {
    error(switch (selected.issue!) {
      _SurveyReleaseIssue.noncanonical => 'survey.release_noncanonical',
      _SurveyReleaseIssue.invalidCalendar => 'survey.release_calendar_invalid',
      _SurveyReleaseIssue.reversedRange => 'survey.release_range_reversed',
    }, selectedPath);
  }
  if (approved.issue != null) {
    error(switch (approved.issue!) {
      _SurveyReleaseIssue.noncanonical =>
        'survey.approved_release_noncanonical',
      _SurveyReleaseIssue.invalidCalendar => 'survey.release_calendar_invalid',
      _SurveyReleaseIssue.reversedRange => 'survey.release_range_reversed',
    }, approvedPath);
  }
  if (selected.id != null &&
      approved.id != null &&
      selected.id!.value != approved.id!.value) {
    error('survey.release_mismatch', approvedPath);
  }
  if (filenameToken != null &&
      ((selected.id != null && selected.id!.value != filenameToken) ||
          (approved.id != null && approved.id!.value != filenameToken))) {
    error('survey.archive_release_mismatch', filenamePath);
  }

  final url = source['archive_url'];
  if (url is! String) return;
  final uri = Uri.tryParse(url);
  final canonical =
      uri != null &&
      uri.scheme == 'https' &&
      uri.host == 'fdc.nal.usda.gov' &&
      uri.userInfo.isEmpty &&
      !uri.hasPort &&
      !uri.hasQuery &&
      !uri.hasFragment &&
      uri.pathSegments.length == 2 &&
      uri.pathSegments.first == 'fdc-datasets' &&
      _surveyFilenameToken(uri.pathSegments.last) != null &&
      url == 'https://fdc.nal.usda.gov/fdc-datasets/${uri.pathSegments.last}';
  if (!canonical) {
    error('survey.archive_url_invalid', '$base/archive_url');
  } else if (filename is String && uri.pathSegments.last != filename) {
    error('survey.archive_url_filename_mismatch', '$base/archive_url');
  }
}

String? _surveyFilenameToken(String filename) {
  final match = _surveyFilenamePattern.firstMatch(filename);
  if (match == null || match.end != filename.length) return null;
  return _parseSurveyRelease(match[1]).id?.value;
}

void _validateSurvey(
  Map<String, Object?> source,
  String base,
  Map<String, List<int>> artifacts,
  void Function(String, String) error,
) {
  final binding = _map(source['separate_policy_approval']);
  final path = binding['artifact_path']! as String;
  final bytes = artifacts[path];
  final pointer = '$base/source/separate_policy_approval/artifact_path';
  if (bytes == null) {
    error('survey.approval_artifact_missing', pointer);
    return;
  }
  if (sha256.convert(bytes).toString() != binding['artifact_sha256']) {
    error(
      'survey.approval_hash_mismatch',
      '$base/source/separate_policy_approval/artifact_sha256',
    );
    return;
  }
  Map<String, Object?> artifact;
  try {
    artifact = (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
  } on FormatException {
    error('survey.approval_artifact_invalid', pointer);
    return;
  } on TypeError {
    error('survey.approval_artifact_invalid', pointer);
    return;
  }
  const requiredArtifactKeys = {
    'format',
    'authorization',
    'dataset_family',
    'status',
    'decision_id',
    'approved_release',
    'archive_url',
    'archive_filename',
    'archive_sha256',
    'approver_role',
    'approved_at',
  };
  if (artifact.keys.toSet().length != requiredArtifactKeys.length ||
      !artifact.keys.toSet().containsAll(requiredArtifactKeys)) {
    error('survey.approval_artifact_invalid', pointer);
    return;
  }
  if (artifact['format'] != 'noura.survey_approval' ||
      artifact['authorization'] != 'usda_survey_fndds' ||
      artifact['status'] != 'approved') {
    error('survey.approval_not_granted', pointer);
  }
  if (artifact['dataset_family'] != source['family']) {
    error('survey.approval_family_mismatch', pointer);
  }
  if (artifact['decision_id'] != binding['decision_id']) {
    error(
      'survey.approval_decision_mismatch',
      '$base/source/separate_policy_approval/decision_id',
    );
  }
  if (artifact['approved_release'] != binding['approved_release'] ||
      artifact['approved_release'] != source['release']) {
    error(
      'survey.approval_release_mismatch',
      '$base/source/separate_policy_approval/approved_release',
    );
  }
  if (artifact['archive_sha256'] != source['archive_sha256'] ||
      artifact['archive_url'] != source['archive_url'] ||
      artifact['archive_filename'] != source['archive_filename']) {
    error('survey.approval_archive_mismatch', pointer);
  }
  if (artifact['approver_role'] != binding['approver_role'] ||
      artifact['approved_at'] != binding['approved_at']) {
    error('survey.approval_reviewer_mismatch', pointer);
  }
  if (!_validUtcTimestamp(binding['approved_at']) ||
      !_validUtcTimestamp(artifact['approved_at'])) {
    error(
      'survey.approval_timestamp_invalid',
      '$base/source/separate_policy_approval/approved_at',
    );
  }
}

bool _validUtcTimestamp(Object? value) {
  if (value is! String || !value.endsWith('Z')) return false;
  final match = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d{1,6})?Z$',
  ).firstMatch(value);
  if (match == null) return false;
  final parsed = DateTime.tryParse(value);
  if (parsed == null || !parsed.isUtc) return false;
  return parsed.year == int.parse(match[1]!) &&
      parsed.month == int.parse(match[2]!) &&
      parsed.day == int.parse(match[3]!) &&
      parsed.hour == int.parse(match[4]!) &&
      parsed.minute == int.parse(match[5]!) &&
      parsed.second == int.parse(match[6]!);
}

void _validateManufacturer(
  Map<String, Object?> document,
  int index,
  void Function(String, String) error,
) {
  final prefix = '/manufacturers/$index';
  final serving = _map(document['serving']);
  final conversion = _map(document['per_100g_conversion']);
  final scale = conversion['output_scale']! as int;
  final grams = ExactDecimal.parse(serving['grams']! as String);
  final conversionGrams = ExactDecimal.parse(
    conversion['source_serving_grams']! as String,
  );
  if (!grams.isPositive || grams != conversionGrams) {
    error(
      'manufacturer.serving_mismatch',
      '$prefix/per_100g_conversion/source_serving_grams',
    );
    return;
  }
  final source = _map(document['label_nutrients_per_serving']);
  final derived = _map(conversion['converted_values']);
  for (final nutrient in ['calories', 'carbohydrate', 'protein', 'fat']) {
    final value = ExactDecimal.parse(source[nutrient]! as String);
    final committed = derived[nutrient]! as String;
    if (value.isNegative ||
        committed.startsWith('-') ||
        _fixed(
              (value * ExactDecimal.fromInt(100)).divideToScale(
                grams,
                resultScale: scale,
              ),
              scale,
            ) !=
            committed) {
      error(
        'manufacturer.conversion_mismatch',
        '$prefix/per_100g_conversion/converted_values/$nutrient',
      );
    }
  }
}

String _fixed(ExactDecimal value, int scale) {
  final text = value.toString();
  if (scale == 0) return text;
  final parts = text.split('.');
  return '${parts[0]}.${(parts.length == 1 ? '' : parts[1]).padRight(scale, '0')}';
}

bool _samePins(List<Object?> candidatePins, List<Object?> ingredients) {
  String key(Map<String, Object?> pin) =>
      '${pin['catalog_key']}|${pin['item_version']}|${pin['nutrition_digest']}';
  final a = candidatePins.map((pin) => key(_map(pin))).toList()..sort();
  final b = ingredients.map((pin) => key(_map(pin))).toList()..sort();
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Map<String, Object?> _map(Object? value) =>
    (value! as Map).cast<String, Object?>();

List<Object?> _list(Object? value) => (value! as List).cast<Object?>();
