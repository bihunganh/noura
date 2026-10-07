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
