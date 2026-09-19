import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:mcp_dart/mcp_dart.dart';

import 'exact_decimal.dart';
import 'postgres_normalizer.dart';

enum CatalogDiagnosticSeverity { error, warning }

final class CatalogDiagnostic implements Comparable<CatalogDiagnostic> {
  const CatalogDiagnostic({
    required this.severity,
    required this.code,
    required this.path,
  });

  final CatalogDiagnosticSeverity severity;
  final String code;
  final String path;

  @override
  int compareTo(CatalogDiagnostic other) {
    final severityOrder = severity.index.compareTo(other.severity.index);
    if (severityOrder != 0) return severityOrder;
    final pathOrder = path.compareTo(other.path);
    if (pathOrder != 0) return pathOrder;
    final codeOrder = code.compareTo(other.code);
    return codeOrder;
  }
}

final class CatalogValidationReport {
  CatalogValidationReport({
    required List<CatalogDiagnostic> diagnostics,
    required Map<String, int> coverage,
    required this.catalogStatus,
    required this.releaseReady,
  }) : diagnostics = List.unmodifiable(diagnostics..sort()),
       coverage = Map.unmodifiable(
         Map.fromEntries(
           coverage.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
         ),
       );

  final List<CatalogDiagnostic> diagnostics;
  final Map<String, int> coverage;

  final String? catalogStatus;
  final bool releaseReady;

  bool get structurallyValid => diagnostics.every(
    (diagnostic) => diagnostic.severity != CatalogDiagnosticSeverity.error,
  );

  @Deprecated('Use structurallyValid or releaseReady explicitly.')
  bool get isValid => structurallyValid;

  int get errorCount => diagnostics
      .where(
        (diagnostic) => diagnostic.severity == CatalogDiagnosticSeverity.error,
      )
      .length;

  int get warningCount => diagnostics.length - errorCount;
}

final class FoodCatalogValidator {
  FoodCatalogValidator({
    required this.schema,
    required this.normalizer,
    this.allowTestFixtures = false,
    DateTime? validationDate,
  }) : validationDate = _utcCalendarDate(
         validationDate ?? DateTime.now().toUtc(),
       );

  static const schemaVersion = 1;
  static const coverageGroups = <String>{
    'vietnamese',
    'western',
    'fitness_basic',
  };
  static const sourceTypes = <String>{
    'usda_fdc',
    'noura_recipe',
    'manufacturer_label',
  };

  final bool allowTestFixtures;
  final Map<String, Object?> schema;
  final PostgresFoodNormalizer normalizer;
  final DateTime validationDate;

  CatalogValidationReport validateJson(String source) {
    final (sourceNumberTokens, hasNonFiniteToken) = _scanSourceNumberTokens(
      source,
    );
    Object? document;
    try {
      document = jsonDecode(source);
    } on FormatException {
      return CatalogValidationReport(
        diagnostics: [
          CatalogDiagnostic(
            severity: CatalogDiagnosticSeverity.error,
            code: hasNonFiniteToken ? 'number.non_finite' : 'json.invalid',
            path: r'$',
          ),
        ],
        coverage: _emptyCoverage(),
        catalogStatus: null,
        releaseReady: false,
      );
    }
    final lexemes = <String, String>{};
    try {
      lexemes.addAll(scanJsonNumberLexemes(source, document));
      final mappedTokens = lexemes.values.toList();
      if (mappedTokens.length != sourceNumberTokens.length ||
          Iterable<int>.generate(
            mappedTokens.length,
          ).any((index) => mappedTokens[index] != sourceNumberTokens[index])) {
        throw const FormatException('JSON numeric lexeme traversal mismatch.');
      }
    } on FormatException {
      return CatalogValidationReport(
        diagnostics: const [
          CatalogDiagnostic(
            severity: CatalogDiagnosticSeverity.error,
            code: 'json.numeric_lexeme_invalid',
            path: r'$',
          ),
        ],
        coverage: _emptyCoverage(),
        catalogStatus: null,
        releaseReady: false,
      );
    }
    return _validateDocument(document, numericLexemes: lexemes);
  }

  CatalogValidationReport _validateDocument(
    Object? document, {
    required Map<String, String> numericLexemes,
  }) {
    final state = _ValidationState(
      numericLexemes: numericLexemes,
      normalizer: normalizer,
    );
    if (!_schemaUsesOnlyApprovedKeywords(schema)) {
      state.error(
        'schema.keyword_unsupported',
        r'$',
        'Schema contains an unreviewed or unsupported keyword.',
      );
    }
    try {
      JsonSchema.fromJson(schema).validate(document);
    } on JsonSchemaValidationException catch (error) {
      state.error(
        'schema.invalid',
        _safeSchemaPath(error.path),
        'Document does not satisfy JSON Schema Draft 2020-12.',
      );
    } on FormatException {
      state.error(
        'schema.definition_invalid',
        r'$',
        'The catalog schema is invalid or unsupported.',
      );
    }
    final root = _object(document, r'$', state);
    if (root == null) {
      return CatalogValidationReport(
        diagnostics: state.diagnostics,
        coverage: _emptyCoverage(),
        catalogStatus: null,
        releaseReady: false,
      );
    }

    _keys(
      root,
      path: r'$',
      required: const {
        'schema_version',
        'catalog_version',
        'catalog_status',
        'soft_targets',
        'items',
        'waivers',
      },
      optional: const {'fixture_id'},
      state: state,
    );
    _exactInteger(
      root['schema_version'],
      schemaVersion,
      r'$.schema_version',
      state,
    );
    _nonEmptyString(root['catalog_version'], r'$.catalog_version', state);
    _enumString(
      root['catalog_status'],
      const {'foundation', 'curation', 'approved', 'import_ready'},
      r'$.catalog_status',
      state,
    );

    final fixtureId = root['fixture_id'];
    if (fixtureId != null) {
      final value = _nonEmptyString(fixtureId, r'$.fixture_id', state);
      if (value != null && !value.startsWith('TEST_ONLY')) {
        state.error(
          'fixture.invalid_marker',
          r'$.fixture_id',
          'Fixture identifiers must start with TEST_ONLY.',
        );
      }
      if (!allowTestFixtures) {
        state.error(
          'fixture.production_forbidden',
          r'$.fixture_id',
          'Production validation rejects test fixtures.',
        );
      }
    }

    final targets = _validateTargets(root['soft_targets'], state);
    final items = _list(root['items'], r'$.items', state);
    final coverage = _emptyCoverage();
    final itemRecords = <_ItemRecord>[];
    if (items != null) {
      for (var index = 0; index < items.length; index += 1) {
        final record = _validateItem(items[index], index, state);
        if (record != null) {
          itemRecords.add(record);
          if (coverage.containsKey(record.coverageGroup)) {
            coverage[record.coverageGroup] =
                coverage[record.coverageGroup]! + 1;
          }
        }
      }
    }

    _validateIdentityCollisions(itemRecords, state);
    _validateRecipeGraph(itemRecords, state);
    _validateRecipes(itemRecords, state);
    _scanSensitiveData(root, r'$', state);

    if (itemRecords.isEmpty) {
      state.warning(
        'catalog.empty',
        r'$.items',
        'No production catalog items are present.',
      );
    }
    for (final group in coverageGroups.toList()..sort()) {
      final target = targets[group];
      if (target != null && coverage[group]! < target) {
        state.warning(
          'coverage.below_soft_target',
          '${r'$.soft_targets'}.$group',
          '${coverage[group]} item(s) present; soft target is $target.',
        );
      }
    }

    final status = root['catalog_status'];
    if ((status == 'approved' || status == 'import_ready') &&
        itemRecords.isEmpty) {
      state.error(
        'catalog.approval_requires_items',
        r'$.catalog_status',
        'An approved or import-ready catalog cannot be empty.',
      );
    }
    if (status == 'import_ready' &&
        itemRecords.any((item) => item.reviewStatus != 'published')) {
      state.error(
        'catalog.import_ready_requires_published',
        r'$.catalog_status',
        'Every import-ready item must have published review status.',
      );
    }

    if (status == 'approved' &&
        itemRecords.any(
          (item) =>
              item.reviewStatus != 'reviewed' &&
              item.reviewStatus != 'published',
        )) {
      state.error(
        'catalog.approved_requires_reviewed',
        r'$.catalog_status',
        'Every approved item must be reviewed or published.',
      );
    }
    final waived = _validateWaivers(
      root['waivers'],
      root['catalog_version'],
      state,
    );
    final releaseBlockingWarnings = state.diagnostics.where(
      (diagnostic) =>
          _releaseBlockingWarningCodes.contains(diagnostic.code) &&
          !waived.contains('${diagnostic.code}|${diagnostic.path}'),
    );
    final structurallyValid = state.diagnostics.every(
      (diagnostic) => diagnostic.severity != CatalogDiagnosticSeverity.error,
    );
    final releaseReady =
        structurallyValid &&
        (status == 'approved' || status == 'import_ready') &&
        releaseBlockingWarnings.isEmpty;

    return CatalogValidationReport(
      diagnostics: state.diagnostics,
      coverage: coverage,
      catalogStatus: status is String ? status : null,
      releaseReady: releaseReady,
    );
  }

  Set<String> _validateWaivers(
    Object? value,
    Object? catalogVersion,
    _ValidationState state,
  ) {
    final waivers = _list(value, r'$.waivers', state);
    final accepted = <String>{};
    if (waivers == null) return accepted;
    for (var index = 0; index < waivers.length; index += 1) {
      final path = '${r'$.waivers'}[$index]';
      final waiver = _object(waivers[index], path, state);
      if (waiver == null) continue;
      _keys(
        waiver,
        path: path,
        required: const {
          'diagnostic_code',
          'diagnostic_path',
          'rationale',
          'reviewer_role',
          'reviewed_at',
          'catalog_version',
        },
        optional: const {},
        state: state,
      );
      final code = _nonEmptyString(
        waiver['diagnostic_code'],
        '$path.diagnostic_code',
        state,
      );
      final diagnosticPath = _nonEmptyString(
        waiver['diagnostic_path'],
        '$path.diagnostic_path',
        state,
      );
      _dbText(waiver['rationale'], '$path.rationale', state, rawMaximum: 500);
      _dbText(
        waiver['reviewer_role'],
        '$path.reviewer_role',
        state,
        rawMaximum: 80,
      );
      final reviewedAt = _nullableTimestamp(
        waiver['reviewed_at'],
        '$path.reviewed_at',
        state,
      );
      final version = _nonEmptyString(
        waiver['catalog_version'],
        '$path.catalog_version',
        state,
      );
      var valid = true;
      if (code != null && !_waivableWarningCodes.contains(code)) {
        state.error(
          'waiver.code_not_waivable',
          '$path.diagnostic_code',
          'This diagnostic cannot be waived.',
        );
        valid = false;
      }
      if (diagnosticPath != null &&
          !RegExp(
            r'^\$(?:\.[a-z][a-z0-9_]*|\[[0-9]+\])+$',
          ).hasMatch(diagnosticPath)) {
        state.error(
          'waiver.path_invalid',
          '$path.diagnostic_path',
          'Waiver path must be an exact safe JSON path.',
        );
        valid = false;
      }
      if (version == null || version != catalogVersion) {
        state.error(
          'waiver.version_mismatch',
          '$path.catalog_version',
          'Waiver must bind to this catalog version.',
        );
        valid = false;
      }
      if (reviewedAt != null &&
          !reviewedAt.isBefore(validationDate.add(const Duration(days: 1)))) {
        state.error(
          'waiver.future_review',
          '$path.reviewed_at',
          'Future waiver review timestamps are forbidden.',
        );
        valid = false;
      }
      final targetExists =
          code != null &&
          diagnosticPath != null &&
          state.diagnostics.any(
            (diagnostic) =>
                diagnostic.code == code && diagnostic.path == diagnosticPath,
          );
      if (!targetExists) {
        state.error(
          'waiver.target_missing',
          path,
          'Waiver does not match an emitted diagnostic.',
        );
        valid = false;
      }
      if (valid && code != null && diagnosticPath != null) {
        accepted.add('$code|$diagnosticPath');
      }
    }
    return accepted;
  }

  void _validateEvidence(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.source.evidence';
    final evidence = _object(value, path, state);
    if (evidence == null) return;
    _keys(
      evidence,
      path: path,
      required: const {'locator', 'sha256'},
      optional: const {},
      state: state,
    );
    _dbText(evidence['locator'], '$path.locator', state, rawMaximum: 240);
    _sha256Text(evidence['sha256'], '$path.sha256', state);
  }

  String? _validateLicenseReview(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.source.license_review';
    final review = _object(value, path, state);
    if (review == null) return null;
    _keys(
      review,
      path: path,
      required: const {'decision', 'reviewer_role', 'reviewed_at'},
      optional: const {},
      state: state,
    );
    final decision = _enumString(
      review['decision'],
      const {
        'public_domain_approved',
        'licensed_approved',
        'manufacturer_facts_approved',
        'internal_recipe_approved',
      },
      '$path.decision',
      state,
    );
    _dbText(
      review['reviewer_role'],
      '$path.reviewer_role',
      state,
      rawMaximum: 80,
    );
    final reviewedAt = _nullableTimestamp(
      review['reviewed_at'],
      '$path.reviewed_at',
      state,
    );
    if (reviewedAt != null &&
        !reviewedAt.isBefore(validationDate.add(const Duration(days: 1)))) {
      state.error(
        'source.future_license_review',
        '$path.reviewed_at',
        'Future license review timestamps are forbidden.',
      );
    }
    return decision;
  }

  Map<String, int> _validateTargets(Object? value, _ValidationState state) {
    final result = _emptyCoverage();
    final object = _object(value, r'$.soft_targets', state);
    if (object == null) return result;
    _keys(
      object,
      path: r'$.soft_targets',
      required: coverageGroups,
      optional: const {},
      state: state,
    );
    for (final group in coverageGroups) {
      final target = _integer(
        object[group],
        '${r'$.soft_targets'}.$group',
        state,
      );
      if (target != null) {
        if (target < 0) {
          state.error(
            'number.negative',
            '${r'$.soft_targets'}.$group',
            'Soft targets cannot be negative.',
          );
        } else {
          result[group] = target;
        }
      }
    }
    return result;
  }

  _ItemRecord? _validateItem(Object? value, int index, _ValidationState state) {
    final path = '${r'$.items'}[$index]';
    final item = _object(value, path, state);
    if (item == null) return null;
    _keys(
      item,
      path: path,
      required: const {
        'catalog_key',
        'item_version',
        'nutrition_digest',
        'display_name',
        'brand',
        'preparation_state',
        'coverage_group',
        'source',
        'nutrition',
        'aliases',
        'default_portion_applicable',
        'portions',
        'mixed_dish',
        'recipe',
        'review',
      },
      optional: const {},
      state: state,
    );

    final key = _nonEmptyString(
      item['catalog_key'],
      '$path.catalog_key',
      state,
    );
    if (key != null && key.length > 96) {
      state.error(
        'string.too_long',
        '$path.catalog_key',
        'Text exceeds the database limit.',
      );
    }
    if (key != null && !RegExp(r'^[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(key)) {
      state.error(
        'identity.invalid_catalog_key',
        '$path.catalog_key',
        'catalog_key must use lowercase kebab-case.',
      );
    }
    final itemVersion = _dbText(
      item['item_version'],
      '$path.item_version',
      state,
      rawMaximum: 120,
    );
    final nutritionDigest = _sha256Text(
      item['nutrition_digest'],
      '$path.nutrition_digest',
      state,
    );
    final name = _dbIdentityText(
      item['display_name'],
      '$path.display_name',
      state,
      rawMaximum: 160,
      normalizedMaximum: 320,
    );
    _nullableDbIdentityText(
      item['brand'],
      '$path.brand',
      state,
      rawMaximum: 120,
      normalizedMaximum: 240,
    );
    _dbText(
      item['preparation_state'],
      '$path.preparation_state',
      state,
      rawMaximum: 120,
    );
    final coverageGroup = _enumString(
      item['coverage_group'],
      coverageGroups,
      '$path.coverage_group',
      state,
    );
    final sourceType = _validateSource(item['source'], path, state);
    final nutritionResult = _validateNutrition(item['nutrition'], path, state);
    final aliases = _validateAliases(item['aliases'], path, state);
    final mixedDish = _boolean(item['mixed_dish'], '$path.mixed_dish', state);
    final defaultApplicable = _boolean(
      item['default_portion_applicable'],
      '$path.default_portion_applicable',
      state,
    );
    _validatePortions(
      item['portions'],
      path,
      defaultApplicable,
      mixedDish,
      state,
    );
    final recipe = _validateRecipe(
      item['recipe'],
      path,
      sourceType,
      mixedDish,
      state,
    );
    if (mixedDish == true && nutritionResult.estimated != true) {
      state.error(
        'nutrition.mixed_dish_must_be_estimated',
        '$path.nutrition.nutrition_estimated',
        'Mixed-dish nutrition must be marked estimated.',
      );
    }
    if (sourceType == 'noura_recipe' &&
        item['source'] is Map &&
        item['recipe'] is Map) {
      final source = (item['source'] as Map).cast<String, Object?>();
      final recipe = (item['recipe'] as Map).cast<String, Object?>();
      if (source['reference'] is String &&
          recipe['id'] is String &&
          source['reference'] != recipe['id']) {
        state.error(
          'recipe.source_id_mismatch',
          '$path.recipe.id',
          'Recipe ID must match the source reference.',
        );
      }
      if (source['version'] is String &&
          recipe['version'] is String &&
          source['version'] != recipe['version']) {
        state.error(
          'recipe.source_version_mismatch',
          '$path.recipe.version',
          'Recipe version must match the source version.',
        );
      }
    }
    final reviewStatus = _validateReview(item['review'], path, state);

    if (key == null ||
        itemVersion == null ||
        nutritionDigest == null ||
        name == null ||
        coverageGroup == null) {
      return null;
    }
    final expectedDigest = canonicalNutritionDigest(
      key,
      itemVersion,
      nutritionResult.values,
    );
    if (expectedDigest != null && nutritionDigest != expectedDigest) {
      state.error(
        'nutrition.digest_mismatch',
        '$path.nutrition_digest',
        'Nutrition digest does not match canonical item nutrition.',
      );
    }
    return _ItemRecord(
      index: index,
      key: key,
      itemVersion: itemVersion,
      nutritionDigest: nutritionDigest,
      normalizedName: state.normalizer.normalize(name).value,
      normalizedAliases: aliases,
      coverageGroup: coverageGroup,
      nutrition: nutritionResult.values,
      recipe: recipe,
      reviewStatus: reviewStatus,
    );
  }

  String? _validateSource(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.source';
    final source = _object(value, path, state);
    if (source == null) return null;
    _keys(
      source,
      path: path,
      required: const {
        'type',
        'reference',
        'version',
        'retrieved_on',
        'publication_date',
        'license_classification',
        'license_note',
        'attribution',
        'dataset_type',
        'manufacturer_product_reference',
        'evidence',
        'license_review',
      },
      optional: const {},
      state: state,
    );
    final type = _enumString(source['type'], sourceTypes, '$path.type', state);
    final reference = _dbText(
      source['reference'],
      '$path.reference',
      state,
      rawMaximum: 240,
    );
    _dbText(source['version'], '$path.version', state, rawMaximum: 120);
    final retrieved = _requiredDate(
      source['retrieved_on'],
      '$path.retrieved_on',
      state,
    );
    final published = _requiredDate(
      source['publication_date'],
      '$path.publication_date',
      state,
    );
    final license = _enumString(
      source['license_classification'],
      const {
        'public_domain',
        'licensed',
        'manufacturer_provided',
        'internal_recipe',
      },
      '$path.license_classification',
      state,
    );
    _dbText(
      source['license_note'],
      '$path.license_note',
      state,
      rawMaximum: 500,
    );
    final attribution = _nullableDbText(
      source['attribution'],
      '$path.attribution',
      state,
      rawMaximum: 500,
    );
    final datasetType = _nullableString(
      source['dataset_type'],
      '$path.dataset_type',
      state,
    );
    final manufacturerReference = _nullableDbText(
      source['manufacturer_product_reference'],
      '$path.manufacturer_product_reference',
      state,
      rawMaximum: 240,
    );
    _validateEvidence(source['evidence'], path, state);
    final licenseDecision = _validateLicenseReview(
      source['license_review'],
      path,
      state,
    );

    if (retrieved != null && retrieved.isAfter(validationDate)) {
      state.error(
        'source.future_retrieval',
        '$path.retrieved_on',
        'Future retrieval dates are forbidden.',
      );
    }
    if (published != null && published.isAfter(validationDate)) {
      state.error(
        'source.future_publication',
        '$path.publication_date',
        'Future publication dates are forbidden.',
      );
    }
    if (retrieved != null &&
        published != null &&
        retrieved.isBefore(published)) {
      state.error(
        'source.invalid_chronology',
        path,
        'Retrieval cannot precede publication.',
      );
    }
    if (type == 'usda_fdc' && attribution == null) {
      state.error(
        'source.attribution_required',
        '$path.attribution',
        'USDA FDC records require attribution.',
      );
    }
    if (type == 'usda_fdc') {
      if (reference == null ||
          !RegExp(r'^fdc:[1-9][0-9]*$').hasMatch(reference)) {
        state.error(
          'source.usda_reference_invalid',
          '$path.reference',
          'USDA reference must use the structured FDC form.',
        );
      }
      if (!const {
        'foundation',
        'sr_legacy',
        'survey',
        'branded',
      }.contains(datasetType)) {
        state.error(
          'source.usda_dataset_required',
          '$path.dataset_type',
          'USDA dataset type is required.',
        );
      }
      if (manufacturerReference != null) {
        state.error(
          'source.manufacturer_reference_forbidden',
          '$path.manufacturer_product_reference',
          'Manufacturer reference is not valid for this source.',
        );
      }
    } else if (type == 'manufacturer_label') {
      if (reference == null || !reference.startsWith('manufacturer:')) {
        state.error(
          'source.manufacturer_reference_invalid',
          '$path.reference',
          'Manufacturer source requires a structured reference.',
        );
      }
      if (manufacturerReference == null) {
        state.error(
          'source.manufacturer_product_required',
          '$path.manufacturer_product_reference',
          'Manufacturer product reference is required.',
        );
      }
      if (datasetType != null) {
        state.error(
          'source.dataset_type_forbidden',
          '$path.dataset_type',
          'Dataset type is not valid for this source.',
        );
      }
    } else if (type == 'noura_recipe') {
      if (reference == null ||
          !RegExp(r'^recipe:[a-z0-9]+(?:-[a-z0-9]+)*$').hasMatch(reference)) {
        state.error(
          'source.recipe_reference_invalid',
          '$path.reference',
          'Recipe source requires a stable structured reference.',
        );
      }
      if (datasetType != null || manufacturerReference != null) {
        state.error(
          'source.external_fields_forbidden',
          path,
          'External-source identifiers are not valid for recipes.',
        );
      }
    }
    const expectedLicenses = <String, Set<String>>{
      'usda_fdc': {'public_domain'},
      'noura_recipe': {'internal_recipe'},
      'manufacturer_label': {'licensed', 'manufacturer_provided'},
    };
    if (type != null &&
        license != null &&
        !expectedLicenses[type]!.contains(license)) {
      state.error(
        'source.license_mismatch',
        '$path.license_classification',
        'License classification does not match the source type.',
      );
    }
    final expectedDecision = switch ((type, license)) {
      ('usda_fdc', _) => 'public_domain_approved',
      ('noura_recipe', _) => 'internal_recipe_approved',
      ('manufacturer_label', 'licensed') => 'licensed_approved',
      ('manufacturer_label', _) => 'manufacturer_facts_approved',
      _ => null,
    };
    if (type != null && licenseDecision != expectedDecision) {
      state.error(
        'source.license_review_mismatch',
        '$path.license_review.decision',
        'License review decision does not match the source contract.',
      );
    }
    return type;
  }

  _NutritionResult _validateNutrition(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.nutrition';
    final nutrition = _object(value, path, state);
    if (nutrition == null) return const _NutritionResult(null, {});
    _keys(
      nutrition,
      path: path,
      required: const {
        'declaration_basis',
        'calories_per_100g',
        'carbohydrate_per_100g',
        'protein_per_100g',
        'fat_per_100g',
        'nutrition_estimated',
        'raw_source_values',
      },
      optional: const {},
      state: state,
    );
    _exactString(
      nutrition['declaration_basis'],
      'per_100g',
      '$path.declaration_basis',
      state,
    );
    final calories = _boundedNumber(
      nutrition['calories_per_100g'],
      '0',
      '2000',
      '$path.calories_per_100g',
      state,
      databaseScale: 4,
    );
    final carbohydrate = _boundedNumber(
      nutrition['carbohydrate_per_100g'],
      '0',
      '100',
      '$path.carbohydrate_per_100g',
      state,
      databaseScale: 4,
    );
    final protein = _boundedNumber(
      nutrition['protein_per_100g'],
      '0',
      '100',
      '$path.protein_per_100g',
      state,
      databaseScale: 4,
    );
    final fat = _boundedNumber(
      nutrition['fat_per_100g'],
      '0',
      '100',
      '$path.fat_per_100g',
      state,
      databaseScale: 4,
    );
    final estimated = _boolean(
      nutrition['nutrition_estimated'],
      '$path.nutrition_estimated',
      state,
    );
    _validateRawSourceValues(
      nutrition['raw_source_values'],
      path,
      nutrition,
      state,
    );

    if (calories != null &&
        carbohydrate != null &&
        protein != null &&
        fat != null) {
      final macroCalories =
          carbohydrate * ExactDecimal.fromInt(4) +
          protein * ExactDecimal.fromInt(4) +
          fat * ExactDecimal.fromInt(9);
      final relativeTolerance = calories * ExactDecimal.parse('0.35');
      final fifty = ExactDecimal.fromInt(50);
      final tolerance = relativeTolerance.compareTo(fifty) > 0
          ? relativeTolerance
          : fifty;
      if ((calories - macroCalories).abs().compareTo(tolerance) > 0) {
        state.warning(
          'nutrition.macro_energy_plausibility',
          path,
          'Declared calories differ materially from 4/4/9 macro energy.',
        );
      }
    }
    return _NutritionResult(estimated, {
      if (calories != null) 'calories': calories,
      if (carbohydrate != null) 'carbohydrate': carbohydrate,
      if (protein != null) 'protein': protein,
      if (fat != null) 'fat': fat,
    });
  }

  void _validateRawSourceValues(
    Object? value,
    String nutritionPath,
    Map<String, Object?> nutrition,
    _ValidationState state,
  ) {
    if (value == null) return;
    final path = '$nutritionPath.raw_source_values';
    final raw = _object(value, path, state);
    if (raw == null) return;
    _keys(
      raw,
      path: path,
      required: const {
        'basis',
        'calories',
        'carbohydrate',
        'protein',
        'fat',
        'serving_grams',
      },
      optional: const {},
      state: state,
    );
    final basis = _enumString(
      raw['basis'],
      const {'per_100g', 'per_serving'},
      '$path.basis',
      state,
    );
    final calories = _nonNegativeNumber(
      raw['calories'],
      '$path.calories',
      state,
    );
    final carbohydrate = _nonNegativeNumber(
      raw['carbohydrate'],
      '$path.carbohydrate',
      state,
    );
    final protein = _nonNegativeNumber(raw['protein'], '$path.protein', state);
    final fat = _nonNegativeNumber(raw['fat'], '$path.fat', state);
    final servingGrams = raw['serving_grams'] == null
        ? null
        : _positiveNumber(raw['serving_grams'], '$path.serving_grams', state);
    if (basis == 'per_serving' && servingGrams == null) {
      state.error(
        'nutrition.serving_grams_required',
        '$path.serving_grams',
        'Per-serving raw values require positive serving grams.',
      );
    }
    if (basis == 'per_100g' && raw['serving_grams'] != null) {
      state.error(
        'nutrition.serving_grams_forbidden',
        '$path.serving_grams',
        'Per-100-g raw values must not set serving grams.',
      );
    }
    if (basis == null ||
        calories == null ||
        carbohydrate == null ||
        protein == null ||
        fat == null ||
        (basis == 'per_serving' && servingGrams == null)) {
      return;
    }
    final divisor = basis == 'per_serving'
        ? servingGrams!
        : ExactDecimal.fromInt(100);
    final expected = <String, ExactDecimal>{
      'calories_per_100g': (calories * ExactDecimal.fromInt(100)).divideToScale(
        divisor,
        resultScale: 4,
      ),
      'carbohydrate_per_100g': (carbohydrate * ExactDecimal.fromInt(100))
          .divideToScale(divisor, resultScale: 4),
      'protein_per_100g': (protein * ExactDecimal.fromInt(100)).divideToScale(
        divisor,
        resultScale: 4,
      ),
      'fat_per_100g': (fat * ExactDecimal.fromInt(100)).divideToScale(
        divisor,
        resultScale: 4,
      ),
    };
    for (final entry in expected.entries) {
      final declared = _exactNumber(
        nutrition[entry.key],
        '$nutritionPath.${entry.key}',
        state,
        reportTypeError: false,
      );
      if (declared != null) {
        if (declared.compareTo(entry.value) != 0) {
          state.error(
            'nutrition.raw_conversion_mismatch',
            '$nutritionPath.${entry.key}',
            'Value must equal the raw-source conversion rounded once to 4 decimals.',
          );
        }
      }
    }
  }

  Map<String, String> _validateAliases(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.aliases';
    final aliases = _list(value, path, state);
    final normalized = <String, String>{};
    if (aliases == null) return normalized;
    for (var index = 0; index < aliases.length; index += 1) {
      final aliasPath = '$path[$index]';
      final alias = _object(aliases[index], aliasPath, state);
      if (alias == null) continue;
      _keys(
        alias,
        path: aliasPath,
        required: const {'text', 'locale', 'type'},
        optional: const {},
        state: state,
      );
      final text = _dbIdentityText(
        alias['text'],
        '$aliasPath.text',
        state,
        rawMaximum: 160,
        normalizedMaximum: 320,
      );
      _nullableDbText(
        alias['locale'],
        '$aliasPath.locale',
        state,
        rawMaximum: 35,
      );
      _enumString(
        alias['type'],
        const {'translation', 'unaccented', 'common', 'alternate', 'brand'},
        '$aliasPath.type',
        state,
      );
      if (text != null) {
        final key = state.normalizer.normalize(text).value;
        if (key.isEmpty) {
          state.error(
            'alias.normalizes_empty',
            '$aliasPath.text',
            'Alias must not normalize to empty text.',
          );
        } else if (normalized.containsKey(key)) {
          state.error(
            'alias.duplicate_normalized',
            '$aliasPath.text',
            'Alias duplicates ${normalized[key]} after normalization.',
          );
        } else {
          normalized[key] = '$aliasPath.text';
        }
      }
    }
    return normalized;
  }

  void _validatePortions(
    Object? value,
    String itemPath,
    bool? defaultApplicable,
    bool? mixedDish,
    _ValidationState state,
  ) {
    final path = '$itemPath.portions';
    final portions = _list(value, path, state);
    if (portions == null) return;
    final labels = <String, String>{};
    var activeDefaults = 0;
    for (var index = 0; index < portions.length; index += 1) {
      final portionPath = '$path[$index]';
      final portion = _object(portions[index], portionPath, state);
      if (portion == null) continue;
      _keys(
        portion,
        path: portionPath,
        required: const {
          'label',
          'grams',
          'active',
          'default',
          'estimated',
          'sort_order',
          'source_reference',
          'source_version',
          'source_inheritance',
          'rationale',
        },
        optional: const {},
        state: state,
      );
      final label = _dbIdentityText(
        portion['label'],
        '$portionPath.label',
        state,
        rawMaximum: 80,
        normalizedMaximum: 160,
      );
      _boundedNumber(
        portion['grams'],
        '0.0001',
        '5000',
        '$portionPath.grams',
        state,
        databaseScale: 4,
      );
      final active = _boolean(portion['active'], '$portionPath.active', state);
      final isDefault = _boolean(
        portion['default'],
        '$portionPath.default',
        state,
      );
      final estimated = _boolean(
        portion['estimated'],
        '$portionPath.estimated',
        state,
      );
      final sortOrder = _integer(
        portion['sort_order'],
        '$portionPath.sort_order',
        state,
      );
      if (sortOrder != null && sortOrder < 0) {
        state.error(
          'portion.negative_sort_order',
          '$portionPath.sort_order',
          'sort_order cannot be negative.',
        );
      }
      final sourceReference = _nullableDbText(
        portion['source_reference'],
        '$portionPath.source_reference',
        state,
        rawMaximum: 240,
      );
      final sourceVersion = _nullableDbText(
        portion['source_version'],
        '$portionPath.source_version',
        state,
        rawMaximum: 120,
      );
      final sourceInheritance = _enumString(
        portion['source_inheritance'],
        const {'item', 'explicit'},
        '$portionPath.source_inheritance',
        state,
      );
      final rationale = _nullableString(
        portion['rationale'],
        '$portionPath.rationale',
        state,
      );
      if ((sourceReference == null) != (sourceVersion == null)) {
        state.error(
          'portion.source_pair_incomplete',
          portionPath,
          'Portion source reference and version must both be set or both be null.',
        );
      }
      if (sourceInheritance == 'item' &&
          (sourceReference != null || sourceVersion != null)) {
        state.error(
          'portion.inheritance_conflict',
          portionPath,
          'Inherited portions must not duplicate source identifiers.',
        );
      }
      if (sourceInheritance == 'explicit' &&
          (sourceReference == null || sourceVersion == null)) {
        state.error(
          'portion.explicit_source_required',
          portionPath,
          'Explicit portion provenance requires source reference and version.',
        );
      }
      if (estimated == true && rationale == null) {
        state.error(
          'portion.estimated_rationale_required',
          '$portionPath.rationale',
          'Estimated portions require a rationale.',
        );
      }
      if (active == true && isDefault == true) activeDefaults += 1;
      if (isDefault == true && active == false) {
        state.error(
          'portion.inactive_default',
          '$portionPath.default',
          'A default portion must be active.',
        );
      }
      if (mixedDish == true && isDefault == true && estimated != true) {
        state.error(
          'portion.mixed_dish_default_must_be_estimated',
          '$portionPath.estimated',
          'A mixed-dish default portion must be marked estimated.',
        );
      }
      if (label != null) {
        final normalized = state.normalizer.normalize(label).value;
        if (labels.containsKey(normalized)) {
          state.error(
            'portion.duplicate_normalized_label',
            '$portionPath.label',
            'Portion label duplicates ${labels[normalized]} after normalization.',
          );
        } else {
          labels[normalized] = '$portionPath.label';
        }
      }
    }
    if (defaultApplicable == true && activeDefaults != 1) {
      state.error(
        'portion.default_cardinality',
        path,
        'Applicable items require exactly one active default portion; found $activeDefaults.',
      );
    }
    if (defaultApplicable == false && activeDefaults != 0) {
      state.error(
        'portion.unexpected_default',
        path,
        'Items marked not applicable cannot have an active default portion.',
      );
    }
  }

  _RecipeRecord? _validateRecipe(
    Object? value,
    String itemPath,
    String? sourceType,
    bool? mixedDish,
    _ValidationState state,
  ) {
    final path = '$itemPath.recipe';
    if (sourceType == 'noura_recipe' && value == null) {
      state.error(
        'recipe.required',
        path,
        'noura_recipe items require a reproducible recipe.',
      );
      return null;
    }
    if (sourceType != null && sourceType != 'noura_recipe' && value != null) {
      state.error(
        'recipe.forbidden_for_source',
        path,
        'Only noura_recipe items may define a recipe.',
      );
    }
    if (mixedDish == true && value == null) {
      state.error(
        'recipe.mixed_dish_required',
        path,
        'Mixed dishes require recipe version and rationale.',
      );
    }
    if (value == null) return null;
    final recipe = _object(value, path, state);
    if (recipe == null) return null;
    _keys(
      recipe,
      path: path,
      required: const {
        'id',
        'version',
        'rationale',
        'calculation_method',
        'final_yield_grams',
        'ingredients',
      },
      optional: const {},
      state: state,
    );
    final id = _dbText(recipe['id'], '$path.id', state, rawMaximum: 240);
    final version = _dbText(
      recipe['version'],
      '$path.version',
      state,
      rawMaximum: 120,
    );
    _exactString(
      recipe['calculation_method'],
      'mass_weighted_no_retention',
      '$path.calculation_method',
      state,
    );
    final yieldGrams = _boundedNumber(
      recipe['final_yield_grams'],
      '0.0001',
      '99999.9999',
      '$path.final_yield_grams',
      state,
      databaseScale: 4,
    );
    final rationale = _nonEmptyString(
      recipe['rationale'],
      '$path.rationale',
      state,
    );
    if (mixedDish == true && rationale == null) {
      state.error(
        'recipe.mixed_dish_rationale_required',
        '$path.rationale',
        'Mixed dishes require a curator rationale.',
      );
    }
    final ingredients = _list(
      recipe['ingredients'],
      '$path.ingredients',
      state,
    );
    final references = <String>{};
    final records = <_RecipeIngredientRecord>[];
    if (ingredients == null) return null;
    if (ingredients.isEmpty) {
      state.error(
        'recipe.ingredients_empty',
        '$path.ingredients',
        'A recipe must contain at least one ingredient.',
      );
    }
    for (var index = 0; index < ingredients.length; index += 1) {
      final ingredientPath = '$path.ingredients[$index]';
      final ingredient = _object(ingredients[index], ingredientPath, state);
      if (ingredient == null) continue;
      _keys(
        ingredient,
        path: ingredientPath,
        required: const {
          'catalog_key',
          'item_version',
          'nutrition_digest',
          'grams',
        },
        optional: const {},
        state: state,
      );
      final key = _nonEmptyString(
        ingredient['catalog_key'],
        '$ingredientPath.catalog_key',
        state,
      );
      final itemVersion = _dbText(
        ingredient['item_version'],
        '$ingredientPath.item_version',
        state,
        rawMaximum: 120,
      );
      final digest = _sha256Text(
        ingredient['nutrition_digest'],
        '$ingredientPath.nutrition_digest',
        state,
      );
      final grams = _positiveNumber(
        ingredient['grams'],
        '$ingredientPath.grams',
        state,
        maximumScale: 4,
      );
      if (key != null && !references.add(key)) {
        state.error(
          'recipe.duplicate_ingredient',
          '$ingredientPath.catalog_key',
          'Recipe ingredient is duplicated.',
        );
      }
      if (key != null &&
          itemVersion != null &&
          digest != null &&
          grams != null) {
        records.add(_RecipeIngredientRecord(key, itemVersion, digest, grams));
      }
    }
    if (id == null || version == null || yieldGrams == null) return null;
    return _RecipeRecord(id, version, yieldGrams, records);
  }

  String _validateReview(
    Object? value,
    String itemPath,
    _ValidationState state,
  ) {
    final path = '$itemPath.review';
    final review = _object(value, path, state);
    if (review == null) return '';
    _keys(
      review,
      path: path,
      required: const {
        'status',
        'reviewed_at',
        'published_at',
        'retired_at',
        'reviewer_role',
        'curator_note',
      },
      optional: const {},
      state: state,
    );
    final status = _enumString(
      review['status'],
      const {'draft', 'reviewed', 'published', 'retired'},
      '$path.status',
      state,
    );
    final reviewed = _nullableTimestamp(
      review['reviewed_at'],
      '$path.reviewed_at',
      state,
    );
    final published = _nullableTimestamp(
      review['published_at'],
      '$path.published_at',
      state,
    );
    final retired = _nullableTimestamp(
      review['retired_at'],
      '$path.retired_at',
      state,
    );
    final reviewerRole = _nullableDbText(
      review['reviewer_role'],
      '$path.reviewer_role',
      state,
      rawMaximum: 80,
    );
    _dbText(
      review['curator_note'],
      '$path.curator_note',
      state,
      rawMaximum: 500,
    );

    for (final entry in <String, DateTime?>{
      'reviewed_at': reviewed,
      'published_at': published,
      'retired_at': retired,
    }.entries) {
      if (entry.value != null &&
          !entry.value!.isBefore(validationDate.add(const Duration(days: 1)))) {
        state.error(
          'review.future_timestamp',
          '$path.${entry.key}',
          'Future review timestamps are forbidden.',
        );
      }
    }

    final valid = switch (status) {
      'draft' =>
        reviewed == null &&
            published == null &&
            retired == null &&
            reviewerRole == null,
      'reviewed' =>
        reviewed != null &&
            published == null &&
            retired == null &&
            reviewerRole != null,
      'published' =>
        reviewed != null &&
            published != null &&
            retired == null &&
            reviewerRole != null &&
            !published.isBefore(reviewed),
      'retired' =>
        reviewed != null &&
            published != null &&
            retired != null &&
            reviewerRole != null &&
            !published.isBefore(reviewed) &&
            !retired.isBefore(published),
      _ => false,
    };
    if (!valid) {
      state.error(
        'review.inconsistent_lifecycle',
        path,
        'Review timestamps and reviewer role do not match the lifecycle status.',
      );
    }
    return status ?? '';
  }

  void _validateIdentityCollisions(
    List<_ItemRecord> items,
    _ValidationState state,
  ) {
    final keys = <String, int>{};
    final identities = <String, ({String key, String path})>{};
    for (final item in items) {
      final itemPath = '${r'$.items'}[${item.index}]';
      final priorKeyIndex = keys[item.key];
      if (priorKeyIndex != null) {
        state.error(
          'identity.duplicate_catalog_key',
          '$itemPath.catalog_key',
          'catalog_key duplicates ${r'$.items['}$priorKeyIndex].catalog_key.',
        );
      } else {
        keys[item.key] = item.index;
      }

      void register(String normalized, String path) {
        if (normalized.isEmpty) return;
        final prior = identities[normalized];
        if (prior != null && prior.key != item.key) {
          state.error(
            'identity.normalized_collision',
            path,
            'Normalized identity collides with another catalog item at ${prior.path}.',
          );
        } else if (prior == null) {
          identities[normalized] = (key: item.key, path: path);
        }
      }

      register(item.normalizedName, '$itemPath.display_name');
      for (final alias in item.normalizedAliases.entries) {
        register(alias.key, alias.value);
      }
    }
  }

  void _validateRecipeGraph(List<_ItemRecord> items, _ValidationState state) {
    final byKey = {for (final item in items) item.key: item};
    for (final item in items) {
      final path = '${r'$.items'}[${item.index}].recipe.ingredients';
      for (final reference in item.recipeReferences) {
        if (!byKey.containsKey(reference)) {
          state.error(
            'recipe.unknown_ingredient',
            path,
            'Recipe references an unknown catalog item.',
          );
        }
      }
    }

    final visiting = <String>{};
    final visited = <String>{};
    void visit(String key, List<String> trail) {
      if (visiting.contains(key)) {
        final item = byKey[key];
        state.error(
          'recipe.cycle',
          item == null ? r'$.items' : '${r'$.items'}[${item.index}].recipe',
          'Recipe cycle detected.',
        );
        return;
      }
      if (!visited.add(key)) return;
      visiting.add(key);
      final item = byKey[key];
      if (item != null) {
        for (final next in item.recipeReferences.toList()..sort()) {
          if (byKey.containsKey(next)) visit(next, [...trail, key]);
        }
      }
      visiting.remove(key);
    }

    for (final key in byKey.keys.toList()..sort()) {
      visit(key, const []);
    }
  }

  void _validateRecipes(List<_ItemRecord> items, _ValidationState state) {
    final byKey = {for (final item in items) item.key: item};
    for (final item in items) {
      final recipe = item.recipe;
      if (recipe == null) continue;
      final totals = <String, ExactDecimal>{
        for (final nutrient in const [
          'calories',
          'carbohydrate',
          'protein',
          'fat',
        ])
          nutrient: ExactDecimal.fromInt(0),
      };
      var complete = true;
      for (var index = 0; index < recipe.ingredients.length; index += 1) {
        final ingredient = recipe.ingredients[index];
        final target = byKey[ingredient.catalogKey];
        final path = '${r'$.items'}[${item.index}].recipe.ingredients[$index]';
        if (target == null) {
          complete = false;
          continue;
        }
        if (ingredient.itemVersion != target.itemVersion) {
          state.error(
            'recipe.ingredient_version_mismatch',
            '$path.item_version',
            'Ingredient version does not match the referenced item.',
          );
          complete = false;
        }
        if (ingredient.nutritionDigest != target.nutritionDigest) {
          state.error(
            'recipe.ingredient_digest_mismatch',
            '$path.nutrition_digest',
            'Ingredient digest does not match the referenced item.',
          );
          complete = false;
        }
        for (final nutrient in totals.keys) {
          final value = target.nutrition[nutrient];
          if (value == null) {
            complete = false;
          } else {
            totals[nutrient] = totals[nutrient]! + value * ingredient.grams;
          }
        }
      }
      if (!complete) continue;
      for (final entry in totals.entries) {
        final expected = entry.value.divideToScale(
          recipe.finalYieldGrams,
          resultScale: 4,
        );
        final declared = item.nutrition[entry.key];
        if (declared != null && declared.compareTo(expected) != 0) {
          state.error(
            'recipe.nutrition_mismatch',
            '${r'$.items'}[${item.index}].nutrition.${entry.key}_per_100g',
            'Declared nutrition does not match the deterministic recipe calculation.',
          );
        }
      }
    }
  }

  void _scanSensitiveData(Object? value, String path, _ValidationState state) {
    if (value is Map) {
      for (final entry in value.entries) {
        final key = entry.key.toString();
        final normalizedKey = _normalizeSensitiveName(key);
        final sensitiveKey = _isSensitiveName(normalizedKey);
        final childPath = sensitiveKey
            ? '$path.<field>'
            : '$path.${_safeSegment(key)}';
        if (sensitiveKey) {
          state.error(
            'sensitive.forbidden_field',
            childPath,
            'Credential or personal-data fields are forbidden.',
          );
        }
        _scanSensitiveData(entry.value, childPath, state);
      }
      return;
    }
    if (value is List) {
      for (var index = 0; index < value.length; index += 1) {
        _scanSensitiveData(value[index], '$path[$index]', state);
      }
      return;
    }
    if (value is! String) return;
    final normalizedValue = _normalizeSensitiveName(value);
    if (!allowTestFixtures && normalizedValue.contains('testonly')) {
      state.error(
        'fixture.production_marker_forbidden',
        path,
        'Production validation rejects test-only markers.',
      );
    }
    if (RegExp(
      r"\b[\w.!#$%&'*+/=?^`{|}~-]+@[\w-]+(?:\.[\w-]+)+\b",
    ).hasMatch(value)) {
      state.error('sensitive.email', path, 'Email addresses are forbidden.');
    }
    if (RegExp(
      r'\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b',
    ).hasMatch(value)) {
      state.error('sensitive.jwt', path, 'JWT-like values are forbidden.');
    }
    if (_uuidSensitiveContext(path) &&
        RegExp(
          r'\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[1-5][0-9a-fA-F]{3}-[89abAB][0-9a-fA-F]{3}-[0-9a-fA-F]{12}\b',
        ).hasMatch(value)) {
      state.error(
        'sensitive.uuid',
        path,
        'UUID literals are forbidden in the manifest.',
      );
    }
    final uri = Uri.tryParse(value);
    if (uri != null && uri.hasScheme) {
      final names = <String>{
        ...uri.queryParametersAll.keys,
        if (uri.fragment.isNotEmpty)
          ...uri.fragment.split('&').map((part) => part.split('=').first),
      };
      if (names.any(
        (name) => _isSensitiveName(_normalizeSensitiveName(name)),
      )) {
        state.error(
          'sensitive.url_parameter',
          path,
          'Credential-like URL parameters are forbidden.',
        );
      }
    }
    if (RegExp(
      r'https://[a-z0-9-]+\.supabase\.co',
      caseSensitive: false,
    ).hasMatch(value)) {
      state.error(
        'sensitive.supabase_host',
        path,
        'Supabase project hosts are forbidden.',
      );
    }
  }
}

Map<String, int> _emptyCoverage() => {
  for (final group in FoodCatalogValidator.coverageGroups) group: 0,
};

DateTime _utcCalendarDate(DateTime value) {
  final utc = value.toUtc();
  return DateTime.utc(utc.year, utc.month, utc.day);
}

Map<String, Object?>? _object(
  Object? value,
  String path,
  _ValidationState state,
) {
  if (value is Map<String, Object?>) return value;
  if (value is Map) {
    if (value.keys.every((key) => key is String)) {
      return value.cast<String, Object?>();
    }
  }
  state.error('type.object_required', path, 'Expected an object.');
  return null;
}

List<Object?>? _list(Object? value, String path, _ValidationState state) {
  if (value is List) return value.cast<Object?>();
  state.error('type.array_required', path, 'Expected an array.');
  return null;
}

void _keys(
  Map<String, Object?> object, {
  required String path,
  required Set<String> required,
  required Set<String> optional,
  required _ValidationState state,
}) {
  for (final key in required.toList()..sort()) {
    if (!object.containsKey(key)) {
      state.error('field.required', '$path.$key', 'Required field is missing.');
    }
  }
  final allowed = {...required, ...optional};
  for (final key in object.keys.toList()..sort()) {
    if (!allowed.contains(key)) {
      state.error(
        'field.unknown',
        '$path.<unknown>',
        'Unknown field is not allowed.',
      );
    }
  }
}

String? _nonEmptyString(Object? value, String path, _ValidationState state) {
  if (value is! String) {
    state.error('type.string_required', path, 'Expected a string.');
    return null;
  }
  if (value.trim().isEmpty || value != value.trim()) {
    state.error(
      'string.nonempty_trimmed',
      path,
      'Expected non-empty trimmed text.',
    );
    return null;
  }
  return value;
}

String? _nullableString(Object? value, String path, _ValidationState state) {
  if (value == null) return null;
  return _nonEmptyString(value, path, state);
}

String? _enumString(
  Object? value,
  Set<String> allowed,
  String path,
  _ValidationState state,
) {
  final text = _nonEmptyString(value, path, state);
  if (text != null && !allowed.contains(text)) {
    state.error(
      'value.unsupported',
      path,
      'Expected one of: ${(allowed.toList()..sort()).join(', ')}.',
    );
    return null;
  }
  return text;
}

void _exactString(
  Object? value,
  String expected,
  String path,
  _ValidationState state,
) {
  final actual = _nonEmptyString(value, path, state);
  if (actual != null && actual != expected) {
    state.error('value.unexpected', path, 'Expected $expected.');
  }
}

int? _integer(Object? value, String path, _ValidationState state) {
  if (value is int) return value;
  state.error('type.integer_required', path, 'Expected an integer.');
  return null;
}

void _exactInteger(
  Object? value,
  int expected,
  String path,
  _ValidationState state,
) {
  final actual = _integer(value, path, state);
  if (actual != null && actual != expected) {
    state.error('value.unexpected', path, 'Expected $expected.');
  }
}

bool? _boolean(Object? value, String path, _ValidationState state) {
  if (value is bool) return value;
  state.error('type.boolean_required', path, 'Expected a boolean.');
  return null;
}

(List<String>, bool) _scanSourceNumberTokens(String source) {
  final tokens = <String>[];
  var hasNonFiniteToken = false;
  var index = 0;
  while (index < source.length) {
    final unit = source.codeUnitAt(index);
    if (unit == 0x22) {
      index += 1;
      while (index < source.length) {
        final current = source.codeUnitAt(index++);
        if (current == 0x5c) {
          index += 1;
        } else if (current == 0x22) {
          break;
        }
      }
      continue;
    }
    final before =
        index == 0 || _jsonTokenBoundary(source.codeUnitAt(index - 1));
    var matchedNonFinite = false;
    if (before) {
      for (final literal in const ['-Infinity', 'Infinity', 'NaN']) {
        final afterIndex = index + literal.length;
        if (source.startsWith(literal, index) &&
            (afterIndex == source.length ||
                _jsonTokenBoundary(source.codeUnitAt(afterIndex)))) {
          hasNonFiniteToken = true;
          matchedNonFinite = true;
          index = afterIndex;
          break;
        }
      }
      if (matchedNonFinite) continue;
    }
    if (unit != 0x2d && (unit < 0x30 || unit > 0x39)) {
      index += 1;
      continue;
    }
    final start = index++;
    while (index < source.length &&
        RegExp(r'[0-9.eE+\-]').hasMatch(source[index])) {
      index += 1;
    }
    tokens.add(source.substring(start, index));
  }
  return (tokens, hasNonFiniteToken);
}

bool _jsonTokenBoundary(int code) =>
    code == 0x20 ||
    code == 0x09 ||
    code == 0x0a ||
    code == 0x0d ||
    code == 0x3a ||
    code == 0x2c ||
    code == 0x5b ||
    code == 0x5d ||
    code == 0x7b ||
    code == 0x7d;

ExactDecimal? _exactNumber(
  Object? value,
  String path,
  _ValidationState state, {
  bool reportTypeError = true,
}) {
  if (value is! num) {
    if (reportTypeError) {
      state.error('type.number_required', path, 'Expected a JSON number.');
    }
    return null;
  }
  final lexeme = state.numericLexemes[path];
  if (lexeme == null) {
    state.error(
      'json.numeric_lexeme_invalid',
      path,
      'JSON number has no matching source lexeme.',
    );
    return null;
  }
  if (lexeme.length > 80) {
    state.error(
      'number.precision_overflow',
      path,
      'Numeric lexeme exceeds the supported exact-decimal limit.',
    );
    return null;
  }
  if (lexeme.contains('e') || lexeme.contains('E')) {
    state.error(
      'number.exponent_forbidden',
      path,
      'Exponent notation is forbidden.',
    );
    return null;
  }
  try {
    final number = ExactDecimal.parse(lexeme);
    if (number.negativeZero) {
      state.error('number.negative_zero', path, 'Negative zero is forbidden.');
      return null;
    }
    return number;
  } on FormatException {
    state.error('number.non_finite', path, 'Number must be finite.');
    return null;
  }
}

ExactDecimal? _nonNegativeNumber(
  Object? value,
  String path,
  _ValidationState state,
) {
  final number = _exactNumber(value, path, state);
  if (number != null && number.isNegative) {
    state.error('number.negative', path, 'Number cannot be negative.');
    return null;
  }
  return number;
}

ExactDecimal? _positiveNumber(
  Object? value,
  String path,
  _ValidationState state, {
  int? maximumScale,
}) {
  final number = _exactNumber(value, path, state);
  if (number != null && !number.isPositive) {
    state.error('number.not_positive', path, 'Number must be positive.');
    return null;
  }
  if (number != null &&
      maximumScale != null &&
      number.fractionalDigits > maximumScale) {
    state.error(
      'number.scale_exceeded',
      path,
      'Number has too many fractional digits.',
    );
    return null;
  }
  return number;
}

ExactDecimal? _boundedNumber(
  Object? value,
  String minimum,
  String maximum,
  String path,
  _ValidationState state, {
  int? databaseScale,
}) {
  final number = _exactNumber(value, path, state);
  if (number != null &&
      (number.compareTo(ExactDecimal.parse(minimum)) < 0 ||
          number.compareTo(ExactDecimal.parse(maximum)) > 0)) {
    state.error(
      'number.out_of_range',
      path,
      'Number must be between $minimum and $maximum.',
    );
    return null;
  }
  if (number != null &&
      databaseScale != null &&
      number.fractionalDigits > databaseScale) {
    state.error(
      'number.scale_exceeded',
      path,
      'Number has too many fractional digits for the database column.',
    );
    return null;
  }
  return number;
}

String? _dbText(
  Object? value,
  String path,
  _ValidationState state, {
  required int rawMaximum,
}) {
  final text = _nonEmptyString(value, path, state);
  if (text != null && text.runes.length > rawMaximum) {
    state.error('string.too_long', path, 'Text exceeds the database limit.');
    return null;
  }
  return text;
}

String? _nullableDbText(
  Object? value,
  String path,
  _ValidationState state, {
  required int rawMaximum,
}) =>
    value == null ? null : _dbText(value, path, state, rawMaximum: rawMaximum);

String? _dbIdentityText(
  Object? value,
  String path,
  _ValidationState state, {
  required int rawMaximum,
  required int normalizedMaximum,
}) {
  final text = _dbText(value, path, state, rawMaximum: rawMaximum);
  if (text == null) return null;
  final result = state.normalizer.normalize(text);
  if (result.value.isEmpty) {
    state.error(
      'identity.normalizes_empty',
      path,
      'Identity text must not normalize to empty.',
    );
  }
  if (result.value.runes.length > normalizedMaximum) {
    state.error(
      'identity.normalized_too_long',
      path,
      'Normalized identity exceeds the database limit.',
    );
  }
  if (!result.releaseSafe) {
    if (result.reasonCode == 'identity.unproven_unicode') {
      state.warning(
        result.reasonCode!,
        path,
        'Identity contains Unicode whose database parity is not proven.',
      );
    } else {
      state.error(
        result.reasonCode!,
        path,
        'Identity contains forbidden control or whitespace characters.',
      );
    }
  }
  return text;
}

String? _nullableDbIdentityText(
  Object? value,
  String path,
  _ValidationState state, {
  required int rawMaximum,
  required int normalizedMaximum,
}) => value == null
    ? null
    : _dbIdentityText(
        value,
        path,
        state,
        rawMaximum: rawMaximum,
        normalizedMaximum: normalizedMaximum,
      );

String? _sha256Text(Object? value, String path, _ValidationState state) {
  final text = _nonEmptyString(value, path, state);
  if (text != null && !RegExp(r'^[0-9a-f]{64}$').hasMatch(text)) {
    state.error('digest.invalid', path, 'Expected a lowercase SHA-256 digest.');
    return null;
  }
  return text;
}

DateTime? _nullableDate(Object? value, String path, _ValidationState state) {
  if (value == null) return null;
  final text = _nonEmptyString(value, path, state);
  if (text == null || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) {
    state.error('date.invalid', path, 'Expected an ISO 8601 calendar date.');
    return null;
  }
  final parsed = DateTime.tryParse(text);
  if (parsed == null || parsed.toIso8601String().substring(0, 10) != text) {
    state.error(
      'date.invalid',
      path,
      'Expected a real ISO 8601 calendar date.',
    );
    return null;
  }
  return parsed;
}

DateTime? _requiredDate(Object? value, String path, _ValidationState state) {
  if (value == null) {
    state.error('date.required', path, 'A calendar date is required.');
    return null;
  }
  return _nullableDate(value, path, state);
}

DateTime? _nullableTimestamp(
  Object? value,
  String path,
  _ValidationState state,
) {
  if (value == null) return null;
  final text = _nonEmptyString(value, path, state);
  if (text == null || !text.endsWith('Z')) {
    state.error(
      'timestamp.invalid',
      path,
      'Expected an RFC 3339 UTC timestamp.',
    );
    return null;
  }
  final parsed = DateTime.tryParse(text);
  if (parsed == null || !parsed.isUtc) {
    state.error(
      'timestamp.invalid',
      path,
      'Expected an RFC 3339 UTC timestamp.',
    );
    return null;
  }
  return parsed;
}

final class _ItemRecord {
  const _ItemRecord({
    required this.index,
    required this.key,
    required this.itemVersion,
    required this.nutritionDigest,
    required this.normalizedName,
    required this.normalizedAliases,
    required this.coverageGroup,
    required this.nutrition,
    required this.recipe,
    required this.reviewStatus,
  });

  final int index;
  final String key;
  final String itemVersion;
  final String nutritionDigest;
  final String normalizedName;
  final Map<String, String> normalizedAliases;
  final String coverageGroup;
  final Map<String, ExactDecimal> nutrition;
  final _RecipeRecord? recipe;
  Set<String> get recipeReferences =>
      recipe?.ingredients.map((ingredient) => ingredient.catalogKey).toSet() ??
      const {};
  final String reviewStatus;
}

final class _NutritionResult {
  const _NutritionResult(this.estimated, this.values);
  final bool? estimated;
  final Map<String, ExactDecimal> values;
}

final class _RecipeRecord {
  const _RecipeRecord(
    this.id,
    this.version,
    this.finalYieldGrams,
    this.ingredients,
  );
  final String id;
  final String version;
  final ExactDecimal finalYieldGrams;
  final List<_RecipeIngredientRecord> ingredients;
}

final class _RecipeIngredientRecord {
  const _RecipeIngredientRecord(
    this.catalogKey,
    this.itemVersion,
    this.nutritionDigest,
    this.grams,
  );
  final String catalogKey;
  final String itemVersion;
  final String nutritionDigest;
  final ExactDecimal grams;
}

final class _ValidationState {
  _ValidationState({required this.numericLexemes, required this.normalizer});

  final diagnostics = <CatalogDiagnostic>[];
  final Map<String, String> numericLexemes;
  final PostgresFoodNormalizer normalizer;

  void error(String code, String path, String internalMessage) {
    assert(internalMessage.isNotEmpty);
    diagnostics.add(
      CatalogDiagnostic(
        severity: CatalogDiagnosticSeverity.error,
        code: code,
        path: path,
      ),
    );
  }

  void warning(String code, String path, String internalMessage) {
    assert(internalMessage.isNotEmpty);
    diagnostics.add(
      CatalogDiagnostic(
        severity: CatalogDiagnosticSeverity.warning,
        code: code,
        path: path,
      ),
    );
  }
}

const _releaseBlockingWarningCodes = <String>{
  'nutrition.macro_energy_plausibility',
  'identity.unproven_unicode',
};

const _waivableWarningCodes = <String>{'nutrition.macro_energy_plausibility'};

String _safeSchemaPath(List<String> segments) => segments.isEmpty
    ? r'$'
    : segments.fold<String>(r'$', (path, segment) {
        final index = int.tryParse(segment);
        return index == null
            ? '$path.${_safeSegment(segment)}'
            : '$path[$index]';
      });

String _safeSegment(String value) =>
    RegExp(r'^[a-z][a-z0-9_]{0,63}$').hasMatch(value) ? value : '<field>';

String _normalizeSensitiveName(String value) {
  const homoglyphs = <String, String>{
    'а': 'a',
    'е': 'e',
    'о': 'o',
    'р': 'p',
    'с': 'c',
    'і': 'i',
  };
  var normalized = value.toLowerCase().replaceAll(
    RegExp(r'[\u200b-\u200f\u2060\ufeff]'),
    '',
  );
  for (final entry in homoglyphs.entries) {
    normalized = normalized.replaceAll(entry.key, entry.value);
  }
  return normalized.replaceAll(RegExp(r'[^a-z0-9]'), '');
}

bool _isSensitiveName(String value) => const {
  'password',
  'passwd',
  'jwt',
  'apikey',
  'anonkey',
  'servicerolekey',
  'accesstoken',
  'refreshtoken',
  'token',
  'secret',
  'credential',
  'signature',
  'email',
}.any(value.contains);

bool _uuidSensitiveContext(String path) {
  final normalized = _normalizeSensitiveName(path);
  return const {
    'user',
    'runtime',
    'registry',
    'request',
    'idempotency',
    'auth',
  }.any(normalized.contains);
}

String? canonicalNutritionDigest(
  String key,
  String itemVersion,
  Map<String, ExactDecimal> values,
) {
  if (values.length != 4) return null;
  final canonical = [
    key,
    itemVersion,
    for (final nutrient in const ['calories', 'carbohydrate', 'protein', 'fat'])
      '$nutrient=${values[nutrient]!.normalized()}',
  ].join('|');
  return sha256.convert(utf8.encode(canonical)).toString();
}

bool _schemaUsesOnlyApprovedKeywords(Map<String, Object?> root) {
  const allowed = <String>{
    r'$schema',
    r'$id',
    r'$defs',
    r'$ref',
    'title',
    'description',
    'type',
    'const',
    'enum',
    'properties',
    'required',
    'additionalProperties',
    'items',
    'oneOf',
    'anyOf',
    'allOf',
    'not',
    'if',
    'then',
    'else',
    'minimum',
    'maximum',
    'exclusiveMinimum',
    'exclusiveMaximum',
    'multipleOf',
    'minLength',
    'maxLength',
    'pattern',
    'format',
    'minItems',
    'maxItems',
    'uniqueItems',
  };

  bool visit(Object? value, {bool namedSchemas = false}) {
    if (value is List) return value.every((entry) => visit(entry));
    if (value is! Map) return true;
    for (final entry in value.entries) {
      final key = entry.key.toString();
      if (!namedSchemas && !allowed.contains(key)) return false;
      final childNamed = key == 'properties' || key == r'$defs';
      if (childNamed) {
        if (entry.value is! Map ||
            !(entry.value as Map).values.every((child) => visit(child))) {
          return false;
        }
      } else if (!visit(entry.value, namedSchemas: false)) {
        return false;
      }
    }
    return true;
  }

  return visit(root);
}
