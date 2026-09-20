import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import 'exact_decimal.dart';

enum NutrientCurationSeverity { error, warning }

final class NutrientCurationDiagnostic
    implements Comparable<NutrientCurationDiagnostic> {
  const NutrientCurationDiagnostic(this.severity, this.code, this.path);

  final NutrientCurationSeverity severity;
  final String code;
  final String path;

  @override
  int compareTo(NutrientCurationDiagnostic other) {
    final severityOrder = severity.index.compareTo(other.severity.index);
    if (severityOrder != 0) return severityOrder;
    final pathOrder = path.compareTo(other.path);
    if (pathOrder != 0) return pathOrder;
    return code.compareTo(other.code);
  }
}

final class NutrientCurationReport {
  NutrientCurationReport(List<NutrientCurationDiagnostic> diagnostics)
    : diagnostics = List.unmodifiable(diagnostics..sort());

  final List<NutrientCurationDiagnostic> diagnostics;

  int get errorCount => diagnostics
      .where((d) => d.severity == NutrientCurationSeverity.error)
      .length;
  int get warningCount => diagnostics.length - errorCount;
  bool get isValid => errorCount == 0;
}

final class NutrientCurationValidator {
  NutrientCurationValidator({
    required this.schema,
    this.allowTestFixtures = false,
  });

  static const schemaVersion = 1;
  static const policyVersion = '4D3a.v1';

  final Map<String, Object?> schema;
  final bool allowTestFixtures;

  static const _archives = <String, _PinnedArchive>{
    'Foundation Foods': _PinnedArchive(
      filename: 'FoodData_Central_foundation_food_json_2026-04-30.zip',
      bytes: 469303,
      sha256:
          '186e988ec542e913f51ef62b86a47758e8cdd0d1dc3889e7b055581f3c09c77a',
      release: 'April 2026',
      jsonRoot: 'FoundationFoods',
    ),
    'SR Legacy': _PinnedArchive(
      filename: 'FoodData_Central_sr_legacy_food_json_2018-04.zip',
      bytes: 13456312,
      sha256:
          '0fe8ae486a2c8eb42cb96413f058deb51863a46c8fb8eeb4b1fb45006dd338ef',
      release: 'April 2018',
      jsonRoot: 'SRLegacyFoods',
    ),
  };

  static const _nutrients = <int, _NutrientIdentity>{
    1003: _NutrientIdentity('protein', '203', 'Protein', 'g'),
    1004: _NutrientIdentity('fat', '204', 'Total lipid (fat)', 'g'),
    1005: _NutrientIdentity(
      'carbohydrate',
      '205',
      'Carbohydrate, by difference',
      'g',
    ),
    1008: _NutrientIdentity('energy', '208', 'Energy', 'kcal'),
    2047: _NutrientIdentity(
      'energy',
      '957',
      'Energy (Atwater General Factors)',
      'kcal',
    ),
    2048: _NutrientIdentity(
      'energy',
      '958',
      'Energy (Atwater Specific Factors)',
      'kcal',
    ),
  };

  NutrientCurationReport validateJson(
    String ledgerSource, {
    required String sourceSelectionSource,
    required String sourceSelectionPath,
  }) {
    final state = _State();
    // Capture number tokens from the submitted source before decoding it. The
    // decoded tree is used only to attach paths to these exact source tokens.
    final sourceNumberTokens = _scanSourceNumberTokens(ledgerSource);
    Object? ledger;
    Object? sourceSelection;
    try {
      ledger = jsonDecode(ledgerSource);
    } on FormatException {
      state.error('json.invalid', '/');
      return NutrientCurationReport(state.diagnostics);
    }
    state.document = ledger;
    try {
      sourceSelection = jsonDecode(sourceSelectionSource);
    } on FormatException {
      state.error('source_selection.json_invalid', '/source_selection_ledger');
      return NutrientCurationReport(state.diagnostics);
    }
    Map<String, String> lexemes;
    try {
      lexemes = scanJsonNumberLexemes(ledgerSource, ledger);
      final mappedTokens = lexemes.values.toList();
      if (mappedTokens.length != sourceNumberTokens.length ||
          Iterable<int>.generate(
            mappedTokens.length,
          ).any((index) => mappedTokens[index] != sourceNumberTokens[index])) {
        throw const FormatException('JSON numeric lexeme traversal mismatch.');
      }
    } on FormatException {
      state.error('json.numeric_lexeme_invalid', '/');
      return NutrientCurationReport(state.diagnostics);
    }
    for (final entry in lexemes.entries) {
      final pointer = _pointer(entry.key);
      final value = entry.value;
      if (value.contains(RegExp('[eE]'))) {
        state.error('decimal.exponent_forbidden', pointer);
      } else if (value.startsWith('-0') &&
          RegExp(r'^-0(?:\.0+)?$').hasMatch(value)) {
        state.error('decimal.negative_zero', pointer);
      } else if (value.startsWith('-')) {
        state.error('decimal.negative_amount', pointer);
      }
    }
    return _validateDocument(
      ledger,
      sourceSelection: sourceSelection,
      sourceSelectionPath: sourceSelectionPath,
      numericLexemes: lexemes,
      initialDiagnostics: state.diagnostics,
    );
  }

  NutrientCurationReport _validateDocument(
    Object? ledger, {
    required Object? sourceSelection,
    required String sourceSelectionPath,
    required Map<String, String> numericLexemes,
    List<NutrientCurationDiagnostic> initialDiagnostics = const [],
  }) {
    final state = _State(document: ledger)
      ..diagnostics.addAll(initialDiagnostics);
    try {
      JsonSchema.fromJson(schema).validate(ledger);
    } on JsonSchemaValidationException catch (error) {
      state.error('schema.invalid', _schemaPointer(error.path));
    } on FormatException {
      state.error('schema.definition_invalid', '/');
      return NutrientCurationReport(state.diagnostics);
    }
    final root = _map(ledger);
    final selectionRoot = _map(sourceSelection);
    if (root == null) {
      state.error('schema.root_invalid', '/');
      return NutrientCurationReport(state.diagnostics);
    }
    if (selectionRoot == null ||
        selectionRoot['format'] != 'noura.usda_source_selection' ||
        selectionRoot['format_version'] != 1) {
      state.error('source_selection.invalid', '/source_selection_ledger');
      return NutrientCurationReport(state.diagnostics);
    }

    _closed(root, '/', const {
      'schema_version',
      'policy_version',
      'batch_id',
      'candidate_numbers',
      'created_on',
      'record_type',
      'review',
      'source_selection_ledger',
      'archives',
      'entries',
      'fixture_id',
    }, state);
    if (root['schema_version'] != schemaVersion) {
      state.error('policy.version_invalid', '/schema_version');
    }
    if (root['policy_version'] != policyVersion) {
      state.error('policy.version_invalid', '/policy_version');
    }
    if (root.containsKey('fixture_id')) {
      final fixture = root['fixture_id'];
      if (fixture is! String || !fixture.startsWith('TEST_ONLY')) {
        state.error('fixture.marker_invalid', '/fixture_id');
      }
      if (!allowTestFixtures) {
        state.error('fixture.production_forbidden', '/fixture_id');
      }
    }
    _review(root['review'], '/review', state);
    _date(root['created_on'], '/created_on', state);

    final selectionRef = _map(root['source_selection_ledger']);
    if (selectionRef == null) {
      state.error(
        'source_selection.reference_missing',
        '/source_selection_ledger',
      );
    } else {
      _closed(selectionRef, '/source_selection_ledger', const {
        'path',
        'batch_id',
      }, state);
      final expectedPath = selectionRef['path'];
      final actual = sourceSelectionPath.replaceAll('\\', '/');
      if (expectedPath is! String ||
          !(actual == expectedPath || actual.endsWith('/$expectedPath')) ||
          selectionRef['batch_id'] != selectionRoot['batch_id']) {
        state.error(
          'source_selection.reference_mismatch',
          '/source_selection_ledger',
        );
      }
    }

    final selectionByCandidate = <int, Map<String, Object?>>{};
    final selections = selectionRoot['selections'];
    if (selections is List) {
      for (final raw in selections) {
        final selection = _map(raw);
        final number = selection?['candidate_number'];
        if (selection != null && number is int) {
          if (selectionByCandidate.containsKey(number)) {
            state.error(
              'source_selection.duplicate_candidate',
              '/source_selection_ledger',
            );
          }
          selectionByCandidate[number] = selection;
        }
      }
    } else {
      state.error('source_selection.invalid', '/source_selection_ledger');
    }

    final archives = <String, Map<String, Object?>>{};
    final archiveList = root['archives'];
    final selectedDatasets = selectionRoot['datasets'];
    if (archiveList is List) {
      for (var i = 0; i < archiveList.length; i++) {
        final archive = _map(archiveList[i]);
        final path = '/archives/$i';
        if (archive == null) {
          state.error('archive.invalid', path);
          continue;
        }
        _closed(archive, path, const {
          'dataset',
          'official_url',
          'filename',
          'release',
          'bytes',
          'sha256',
          'retrieved_on',
          'json_root',
          'record_type',
        }, state);
        final dataset = archive['dataset'];
        final pinned = _archives[dataset];
        if (pinned == null ||
            archive['filename'] != pinned.filename ||
            archive['bytes'] != pinned.bytes ||
            archive['sha256'] != pinned.sha256 ||
            archive['release'] != pinned.release ||
            archive['json_root'] != pinned.jsonRoot ||
            archive['record_type'] != 'FinalFood' ||
            archive['official_url'] !=
                'https://fdc.nal.usda.gov/fdc-datasets/${pinned.filename}') {
          state.error('archive.identity_unpinned', path);
        }
        final sourceDataset = selectedDatasets is List
            ? selectedDatasets
                  .map(_map)
                  .where((item) => item?['dataset_type'] == dataset)
                  .firstOrNull
            : null;
        if (sourceDataset == null ||
            archive['official_url'] != sourceDataset['official_download_url'] ||
            archive['filename'] != sourceDataset['archive_filename'] ||
            archive['bytes'] != sourceDataset['archive_bytes'] ||
            archive['sha256'] != sourceDataset['archive_sha256'] ||
            archive['release'] != sourceDataset['stated_release'] ||
            archive['json_root'] != sourceDataset['json_root']) {
          state.error('archive.source_selection_mismatch', path);
        }
        _date(archive['retrieved_on'], '$path/retrieved_on', state);
        if (dataset is String) {
          if (archives.containsKey(dataset)) {
            state.error('archive.duplicate_dataset', path);
          }
          archives[dataset] = archive;
        }
      }
    } else {
      state.error('archive.missing', '/archives');
    }

    final entries = root['entries'];
    final candidates = <int>{};
    final fdcIds = <String>{};
    if (entries is! List) {
      state.error('entry.missing', '/entries');
    } else {
      for (var i = 0; i < entries.length; i++) {
        final entry = _map(entries[i]);
        final path = '/entries/$i';
        if (entry == null) {
          state.error('entry.invalid', path);
          continue;
        }
        _closed(entry, path, const {
          'candidate_number',
          'source_selection_candidate_number',
          'selected_fdc_id',
          'dataset',
          'exact_usda_description',
          'food_publication_date',
          'archive_sha256',
          'basis',
          'transformation_mode',
          'nutrition_estimated',
          'curation_status',
          'review',
          'canonical_values',
          'energy_decision',
          'nutrients',
        }, state);
        final number = entry['candidate_number'];
        final fdcId = entry['selected_fdc_id'];
        if (number is int && !candidates.add(number)) {
          state.error('entry.duplicate_candidate', '$path/candidate_number');
        }
        if (fdcId is String && !fdcIds.add(fdcId)) {
          state.error('entry.duplicate_fdc_id', '$path/selected_fdc_id');
        }
        final selection = selectionByCandidate[number];
        _entry(entry, path, selection, archives, numericLexemes, state);
      }
      final declared = root['candidate_numbers'];
      if (declared is! List ||
          declared.any((n) => n is! int) ||
          declared.length != candidates.length ||
          declared.toSet().length != declared.length ||
          !declared.toSet().containsAll(candidates)) {
        state.error('ledger.candidate_set_mismatch', '/candidate_numbers');
      }
    }
    return NutrientCurationReport(state.diagnostics);
  }

  void _entry(
    Map<String, Object?> entry,
    String path,
    Map<String, Object?>? selection,
    Map<String, Map<String, Object?>> archives,
    Map<String, String> lexemes,
    _State state,
  ) {
    final number = entry['candidate_number'];
    if (selection == null) {
      state.error(
        'source_selection.candidate_mismatch',
        '$path/candidate_number',
      );
    } else {
      if (entry['source_selection_candidate_number'] != number) {
        state.error(
          'source_selection.candidate_mismatch',
          '$path/source_selection_candidate_number',
        );
      }
      if (entry['selected_fdc_id'] != selection['selected_fdc_id']) {
        state.error('source_selection.fdc_mismatch', '$path/selected_fdc_id');
        final alternatives = selection['rejected_alternatives'];
        if (alternatives is List &&
            alternatives.any(
              (a) => _map(a)?['fdc_id'] == entry['selected_fdc_id'],
            )) {
          state.error(
            'source_selection.rejected_alternative',
            '$path/selected_fdc_id',
          );
        }
      }
      if (entry['dataset'] != selection['selected_data_type']) {
        state.error('source_selection.dataset_mismatch', '$path/dataset');
      }
      if (entry['exact_usda_description'] !=
          selection['exact_usda_description']) {
        state.error(
          'source_selection.description_mismatch',
          '$path/exact_usda_description',
        );
      }
      final sourceDates = _map(selection['available_source_dates']);
      final recordedDate = sourceDates?['record_publication_date'];
      if (recordedDate is String &&
          entry['food_publication_date'] != recordedDate) {
        state.error(
          'source_selection.publication_date_mismatch',
          '$path/food_publication_date',
        );
      }
      if (selection['selection_status'] is! String ||
          !(selection['selection_status'] as String).startsWith('selected_')) {
        state.error('source_selection.not_selected', path);
      }
    }
    _date(entry['food_publication_date'], '$path/food_publication_date', state);
    final dataset = entry['dataset'];
    final archive = archives[dataset];
    if (archive == null || entry['archive_sha256'] != archive['sha256']) {
      state.error('archive.binding_mismatch', '$path/archive_sha256');
    }
    if (entry['basis'] != 'per_100g') {
      state.error('nutrient.basis_invalid', '$path/basis');
    }
    if (entry['transformation_mode'] != 'direct_transcription') {
      state.error('transformation.unsupported', '$path/transformation_mode');
    }
    if (entry['nutrition_estimated'] != false) {
      state.error('nutrition.estimated_invalid', '$path/nutrition_estimated');
    }
    _review(entry['review'], '$path/review', state);
    if (_map(entry['review'])?['status'] != entry['curation_status']) {
      state.error('review.status_mismatch', '$path/curation_status');
    }

    final rows = entry['nutrients'];
    final byId = <int, Map<String, Object?>>{};
    final byRole = <String, List<Map<String, Object?>>>{};
    final energyIds = <int>[];
    final foodNutrientIds = <int>{};
    if (rows is List) {
      for (var j = 0; j < rows.length; j++) {
        final row = _map(rows[j]);
        final rowPath = '$path/nutrients/$j';
        if (row == null) {
          state.error('nutrient.row_invalid', rowPath);
          continue;
        }
        _row(row, rowPath, entry, lexemes, state);
        final foodNutrientId = row['food_nutrient_id'];
        if (foodNutrientId is int && !foodNutrientIds.add(foodNutrientId)) {
          state.error('nutrient.duplicate_row_id', '$rowPath/food_nutrient_id');
        }
        final id = row['nutrient_id'];
        final role = row['role'];
        if (id is int) {
          if (byId.containsKey(id)) {
            state.error('nutrient.duplicate_id', '$rowPath/nutrient_id');
          }
          byId[id] = row;
          if (id == 1008 || id == 2047 || id == 2048) energyIds.add(id);
        }
        if (role is String) byRole.putIfAbsent(role, () => []).add(row);
      }
    } else {
      state.error('nutrient.rows_missing', '$path/nutrients');
    }
    for (final role in const ['protein', 'carbohydrate', 'fat']) {
      final roleRows = byRole[role] ?? const <Map<String, Object?>>[];
      if (roleRows.length != 1 || roleRows.singleOrNull?['selected'] != true) {
        state.error('nutrient.required_missing', '$path/nutrients');
      }
    }
    final decision = _map(entry['energy_decision']);
    _energy(
      decision,
      energyIds,
      byRole['energy'] ?? [],
      selection,
      path,
      state,
    );

    final canonical = _map(entry['canonical_values']);
    if (canonical == null) {
      state.error('canonical.missing', '$path/canonical_values');
      return;
    }
    _closed(canonical, '$path/canonical_values', const {
      'energy',
      'protein',
      'carbohydrate',
      'fat',
    }, state);
    final selected = <String, ExactDecimal>{};
    for (final role in const ['energy', 'protein', 'carbohydrate', 'fat']) {
      final roleRows = byRole[role] ?? const <Map<String, Object?>>[];
      final chosen = roleRows.where((row) => row['selected'] == true).toList();
      if (chosen.length == 1) {
        final source = chosen.single['amount_lexeme'];
        if (source is String) {
          final parsed = _decimal(source);
          if (parsed != null) selected[role] = parsed;
        }
      }
      final raw = _jsonNumber(lexemes, '$path/canonical_values/$role');
      final value = raw == null ? null : _decimal(raw);
      if (raw == null || value == null) {
        state.error('canonical.amount_invalid', '$path/canonical_values/$role');
      } else {
        if (value.fractionalDigits > 4) {
          state.error('decimal.scale_exceeded', '$path/canonical_values/$role');
        }
        if (selected[role] != null && value != selected[role]) {
          state.error(
            'canonical.source_mismatch',
            '$path/canonical_values/$role',
          );
        }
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
        state.warning(
          'nutrition.macro_energy_plausibility',
          '$path/canonical_values/energy',
        );
      }
      final canonicalEnergy = _jsonNumber(
        lexemes,
        '$path/canonical_values/energy',
      );
      if (canonicalEnergy != null &&
          _decimal(canonicalEnergy) == macro &&
          _decimal(canonicalEnergy) != e) {
        state.error('energy.macro_derived', '$path/canonical_values/energy');
      }
    }
  }

  void _row(
    Map<String, Object?> row,
    String path,
    Map<String, Object?> entry,
    Map<String, String> lexemes,
    _State state,
  ) {
    _closed(row, path, const {
      'role',
      'source_fdc_id',
      'food_nutrient_id',
      'nutrient_id',
      'nutrient_number',
      'nutrient_name',
      'unit',
      'amount_lexeme',
      'canonical_amount',
      'basis',
      'data_points',
      'min',
      'max',
      'median',
      'footnote',
      'derivation',
      'nutrient_source',
      'zero_classification',
      'selected',
      'rationale',
    }, state);
    if (row['source_fdc_id'] != entry['selected_fdc_id']) {
      state.error('nutrient.cross_record', '$path/source_fdc_id');
    }
    final identity = _nutrients[row['nutrient_id']];
    if (identity == null || row['role'] != identity.role) {
      state.error('nutrient.id_invalid', '$path/nutrient_id');
    }
    if (identity != null) {
      if (row['nutrient_number'] != identity.number) {
        state.error('nutrient.number_invalid', '$path/nutrient_number');
      }
      if (row['nutrient_name'] != identity.name) {
        state.error('nutrient.name_invalid', '$path/nutrient_name');
      }
      if (row['unit'] != identity.unit) {
        state.error('nutrient.unit_invalid', '$path/unit');
      }
    }
    if (row['basis'] != 'per_100g') {
      state.error('nutrient.basis_invalid', '$path/basis');
    }
    final source = row['amount_lexeme'];
    final sourceValue = source is String ? _decimal(source) : null;
    if (sourceValue == null) {
      state.error(
        source == null ? 'nutrient.amount_missing' : 'decimal.source_invalid',
        '$path/amount_lexeme',
      );
      if (source is String && source.contains(RegExp('[eE]'))) {
        state.error('decimal.exponent_forbidden', '$path/amount_lexeme');
      }
    } else if (sourceValue.isNegative) {
      state.error(
        sourceValue.negativeZero
            ? 'decimal.negative_zero'
            : 'decimal.negative_amount',
        '$path/amount_lexeme',
      );
    }
    final canonicalLexeme = _jsonNumber(lexemes, '$path/canonical_amount');
    final canonicalValue = canonicalLexeme == null
        ? null
        : _decimal(canonicalLexeme);
    if (canonicalValue == null) {
      state.error('canonical.amount_invalid', '$path/canonical_amount');
    } else if (sourceValue != null && canonicalValue != sourceValue) {
      state.error(
        'decimal.source_canonical_mismatch',
        '$path/canonical_amount',
      );
    }
    if (row['selected'] == true &&
        sourceValue != null &&
        sourceValue.fractionalDigits > 4) {
      state.error('decimal.scale_exceeded', '$path/amount_lexeme');
    }
    final metadata = <String, Object?>{
      for (final key in const [
        'data_points',
        'min',
        'max',
        'median',
        'footnote',
      ])
        key: row[key],
      'derivation': row['derivation'],
      'nutrient_source': row['nutrient_source'],
    };
    var absent = false;
    for (final item in metadata.entries) {
      final map = _map(item.value);
      if (map == null) {
        state.error('metadata.presence_missing', '$path/${item.key}');
        continue;
      }
      _closed(map, '$path/${item.key}', switch (item.key) {
        'derivation' => const {'presence', 'code', 'description'},
        'nutrient_source' => const {'presence', 'id', 'code', 'description'},
        'min' || 'max' || 'median' => const {'presence', 'value_lexeme'},
        _ => const {'presence', 'value'},
      }, state);
      if (map['presence'] == 'absent_from_pinned_record') absent = true;
    }
    if (absent) state.warning('metadata.optional_absent', path);
    final derivation = _map(row['derivation']);
    final nutrientSource = _map(row['nutrient_source']);
    _methodMetadata(derivation, nutrientSource, path, state);
    if (sourceValue != null) {
      final zero = row['zero_classification'];
      final assumed =
          (derivation?['presence'] == 'present' &&
              derivation?['code'] == 'Z') ||
          (nutrientSource?['presence'] == 'present' &&
              nutrientSource?['code'] == '7');
      if (!sourceValue.isZero && zero != 'not_zero') {
        state.error('zero.nonzero_misclassified', '$path/zero_classification');
      } else if (sourceValue.isZero) {
        if (assumed && zero != 'assumed_zero') {
          state.error(
            'zero.assumed_classification_required',
            '$path/zero_classification',
          );
        } else if (!assumed && zero == 'assumed_zero') {
          state.error('zero.assumed_unsupported', '$path/zero_classification');
        } else if (!assumed && zero == 'published_zero_cause_unknown') {
          state.warning(
            'zero.published_cause_unknown',
            '$path/zero_classification',
          );
        } else if (zero == 'not_zero') {
          state.error('zero.zero_misclassified', '$path/zero_classification');
        }
      }
    }
  }

  void _methodMetadata(
    Map<String, Object?>? derivation,
    Map<String, Object?>? nutrientSource,
    String path,
    _State state,
  ) {
    if (derivation == null || nutrientSource == null) return;
    final derivationState = derivation['presence'];
    final sourceState = nutrientSource['presence'];
    final derivationDetails =
        derivation.containsKey('id') ||
        derivation.containsKey('code') ||
        derivation.containsKey('description');
    final sourceDetails =
        nutrientSource.containsKey('id') ||
        nutrientSource.containsKey('code') ||
        nutrientSource.containsKey('description');

    if (!const {
      'absent_from_pinned_record',
      'not_applicable',
      'present_empty',
      'present_without_details',
      'present',
    }.contains(derivationState)) {
      state.error('metadata.presence_invalid', '$path/derivation/presence');
    } else if (derivationState == 'present') {
      if (derivation['code'] is! String ||
          (derivation['code'] as String).isEmpty ||
          derivation['description'] is! String ||
          (derivation['description'] as String).isEmpty) {
        state.error('metadata.derivation_shape_invalid', '$path/derivation');
      }
    } else if (derivationDetails) {
      state.error('metadata.derivation_shape_invalid', '$path/derivation');
    }

    if (!const {
      'absent_from_pinned_record',
      'not_applicable',
      'present_empty',
      'present',
    }.contains(sourceState)) {
      state.error(
        'metadata.presence_invalid',
        '$path/nutrient_source/presence',
      );
    } else if (sourceState == 'present') {
      if (nutrientSource['id'] is! int ||
          (nutrientSource['id'] as int) < 1 ||
          nutrientSource['code'] is! String ||
          (nutrientSource['code'] as String).isEmpty ||
          nutrientSource['description'] is! String ||
          (nutrientSource['description'] as String).isEmpty) {
        state.error('metadata.source_shape_invalid', '$path/nutrient_source');
      }
    } else if (sourceDetails) {
      state.error('metadata.source_shape_invalid', '$path/nutrient_source');
    }

    final consistent = switch (derivationState) {
      'absent_from_pinned_record' => sourceState == 'absent_from_pinned_record',
      'not_applicable' => sourceState == 'not_applicable',
      'present_empty' => sourceState == 'absent_from_pinned_record',
      'present_without_details' =>
        sourceState == 'present_empty' || sourceState == 'present',
      'present' =>
        sourceState == 'absent_from_pinned_record' ||
            sourceState == 'present_empty' ||
            sourceState == 'present',
      _ => true,
    };
    if (!consistent) {
      state.error(
        'metadata.source_state_inconsistent',
        '$path/nutrient_source/presence',
      );
    }
    if (derivationState == 'present_empty') {
      state.warning('metadata.derivation_empty', '$path/derivation');
    } else if (derivationState == 'present_without_details') {
      state.warning('metadata.derivation_details_absent', '$path/derivation');
    }
    if (sourceState == 'present_empty') {
      state.warning('metadata.nutrient_source_empty', '$path/nutrient_source');
    }
  }

  void _energy(
    Map<String, Object?>? decision,
    List<int> ids,
    List<Map<String, Object?>> rows,
    Map<String, Object?>? selection,
    String path,
    _State state,
  ) {
    final decisionPath = '$path/energy_decision';
    if (decision == null) {
      state.error('energy.decision_missing', decisionPath);
      return;
    }
    _closed(decision, decisionPath, const {
      'selected_id',
      'exposed_ids',
      'policy_rule',
      'selection_rationale',
      'manual_review_required',
    }, state);
    final counts = <int, int>{};
    for (final id in ids) {
      counts[id] = (counts[id] ?? 0) + 1;
    }
    if (counts.values.any((count) => count > 1)) {
      state.error('nutrient.duplicate_id', '$path/nutrients');
    }
    final set = counts.keys.toSet();
    int? expected;
    String? rule;
    if (set.length == 1) {
      if (set.contains(1008)) {
        expected = 1008;
        rule = 'sole_1008';
      } else if (set.contains(2047)) {
        expected = 2047;
        rule = 'sole_2047';
      } else if (set.contains(2048)) {
        expected = 2048;
        rule = 'sole_2048';
      }
    } else if (set.length == 2 && set.contains(2047) && set.contains(2048)) {
      expected = 2048;
      rule = 'dual_specific_2048';
    }
    if (set.contains(1008) && set.length > 1) {
      state.error('energy.legacy_mixed', '$path/nutrients');
    } else if (expected == null || ids.length != set.length) {
      state.error('energy.combination_invalid', '$path/nutrients');
    }
    if (decision['selected_id'] != expected) {
      state.error('energy.selected_id_incorrect', '$decisionPath/selected_id');
    }
    if (decision['policy_rule'] != rule) {
      // Retain the established decision-mismatch code; report the actual field.
      state.error('energy.selected_id_incorrect', '$decisionPath/policy_rule');
    }
    final exposed = decision['exposed_ids'];
    if (exposed is! List ||
        exposed.length != set.length ||
        !exposed.toSet().containsAll(set)) {
      state.error('energy.exposed_mismatch', '$decisionPath/exposed_ids');
    }
    final expectedIds =
        ((_map(
                  _map(selection?['required_nutrient_presence'])?['energy'],
                )?['identifiers'])
                as List?)
            ?.map((item) => int.tryParse(_map(item)?['id']?.toString() ?? ''))
            .whereType<int>()
            .toSet();
    if (expectedIds == null || expectedIds.isEmpty) {
      state.error('energy.source_selection_missing', '$path/nutrients');
    } else if ((expectedIds.length != set.length ||
        !expectedIds.containsAll(set))) {
      state.error('energy.source_selection_mismatch', '$path/nutrients');
    }
    final chosen = rows.where((row) => row['selected'] == true).toList();
    if (chosen.length != 1 || chosen.singleOrNull?['nutrient_id'] != expected) {
      state.error('energy.selection_invalid', '$path/nutrients');
    }
    if (set.length == 2 &&
        (!set.contains(2047) ||
            !rows.any(
              (r) => r['nutrient_id'] == 2047 && r['selected'] == false,
            ))) {
      state.error('energy.alternative_missing', '$path/nutrients');
    }
    if (expectedIds != null &&
        expectedIds.contains(2047) &&
        expectedIds.contains(2048) &&
        !set.contains(2047)) {
      state.error('energy.alternative_missing', '$path/nutrients');
    }
    if (set.contains(2047) && set.contains(2048) && rows.length == 2) {
      final a = _decimal(
        rows
                .firstWhere((r) => r['nutrient_id'] == 2047)['amount_lexeme']
                ?.toString() ??
            '',
      );
      final b = _decimal(
        rows
                .firstWhere((r) => r['nutrient_id'] == 2048)['amount_lexeme']
                ?.toString() ??
            '',
      );
      if (a != null && b != null && a != b) {
        state.warning('energy.dual_difference_retained', '$path/nutrients');
      }
    }
    if (decision['manual_review_required'] == true) {
      state.error(
        'energy.manual_review_pending',
        '$decisionPath/manual_review_required',
      );
    }
  }

  static Map<String, Object?>? _map(Object? value) => value is Map
      ? value.map((key, value) => MapEntry(key.toString(), value))
      : null;

  static List<String> _scanSourceNumberTokens(String source) {
    final tokens = <String>[];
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
    return tokens;
  }

  static ExactDecimal? _decimal(String lexeme) {
    try {
      return ExactDecimal.parse(lexeme);
    } on FormatException {
      return null;
    }
  }

  static String? _jsonNumber(Map<String, String> lexemes, String pointer) {
    final segments = pointer.split('/').skip(1);
    var path = r'$';
    for (final segment in segments) {
      final index = int.tryParse(segment);
      path = index == null ? '$path.$segment' : '$path[$index]';
    }
    return lexemes[path];
  }

  static String _pointer(String schemaPath) {
    if (schemaPath.isEmpty || schemaPath == r'$') return '/';
    final normalized = schemaPath.startsWith('/')
        ? schemaPath.substring(1)
        : schemaPath
              .replaceFirst(RegExp(r'^\$\.?'), '')
              .replaceAll('[', '/')
              .replaceAll(']', '')
              .replaceAll('.', '/');
    return '/${normalized.split('/').map((segment) => _knownSegments.contains(segment) || int.tryParse(segment) != null ? segment : '<field>').join('/')}';
  }

  static String _schemaPointer(List<String> segments) => segments.isEmpty
      ? '/'
      : '/${segments.map((segment) => _knownSegments.contains(segment) || int.tryParse(segment) != null ? segment : '<field>').join('/')}';

  static const _knownSegments = <String>{
    'schema_version',
    'policy_version',
    'batch_id',
    'candidate_numbers',
    'created_on',
    'record_type',
    'review',
    'source_selection_ledger',
    'archives',
    'entries',
    'fixture_id',
    'status',
    'disposition',
    'reviewer_role',
    'reviewed_at',
    'rationale',
    'path',
    'dataset',
    'official_url',
    'filename',
    'release',
    'bytes',
    'sha256',
    'retrieved_on',
    'json_root',
    'candidate_number',
    'source_selection_candidate_number',
    'selected_fdc_id',
    'exact_usda_description',
    'food_publication_date',
    'archive_sha256',
    'basis',
    'transformation_mode',
    'nutrition_estimated',
    'curation_status',
    'canonical_values',
    'energy_decision',
    'nutrients',
    'energy',
    'protein',
    'carbohydrate',
    'fat',
    'selected_id',
    'exposed_ids',
    'policy_rule',
    'selection_rationale',
    'manual_review_required',
    'role',
    'source_fdc_id',
    'food_nutrient_id',
    'nutrient_id',
    'nutrient_number',
    'nutrient_name',
    'unit',
    'amount_lexeme',
    'canonical_amount',
    'data_points',
    'min',
    'max',
    'median',
    'footnote',
    'derivation',
    'nutrient_source',
    'zero_classification',
    'selected',
    'presence',
    'value',
    'value_lexeme',
    'code',
    'description',
    'id',
  };

  static void _date(Object? value, String path, _State state) {
    if (value is! String ||
        !RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(value)) {
      state.error('date.invalid', path);
      return;
    }
    final date = DateTime.tryParse(value);
    if (date == null || date.toIso8601String().substring(0, 10) != value) {
      state.error('date.invalid', path);
    }
  }

  static void _review(Object? value, String path, _State state) {
    final review = _map(value);
    if (review == null) {
      state.error('review.missing', path);
      return;
    }
    _closed(review, path, const {
      'status',
      'disposition',
      'reviewer_role',
      'reviewed_at',
      'rationale',
    }, state);
    if (review['status'] == 'reviewed') {
      if (review['disposition'] == 'pending' ||
          review['reviewer_role'] is! String ||
          (review['reviewer_role'] as String).isEmpty ||
          review['reviewed_at'] is! String ||
          !RegExp(
            r'^\d{4}-\d{2}-\d{2}T.*Z$',
          ).hasMatch(review['reviewed_at'] as String)) {
        state.error('review.disposition_incomplete', path);
      }
    } else if (review['status'] == 'draft' &&
        review['disposition'] == 'accepted') {
      state.error('review.disposition_inconsistent', path);
    }
  }

  static void _closed(
    Map<String, Object?> map,
    String path,
    Set<String> allowed,
    _State state,
  ) {
    for (final key in map.keys) {
      if (!allowed.contains(key)) {
        state.error(
          'schema.unknown_property',
          path == '/' ? '/<field>' : '$path/<field>',
        );
      }
    }
  }
}

final class _PinnedArchive {
  const _PinnedArchive({
    required this.filename,
    required this.bytes,
    required this.sha256,
    required this.release,
    required this.jsonRoot,
  });

  final String filename;
  final int bytes;
  final String sha256;
  final String release;
  final String jsonRoot;
}

final class _NutrientIdentity {
  const _NutrientIdentity(this.role, this.number, this.name, this.unit);
  final String role;
  final String number;
  final String name;
  final String unit;
}

final class _State {
  _State({this.document});

  Object? document;
  final diagnostics = <NutrientCurationDiagnostic>[];

  void error(String code, String path) => diagnostics.add(
    NutrientCurationDiagnostic(
      NutrientCurationSeverity.error,
      code,
      _existingPointer(path),
    ),
  );

  void warning(String code, String path) => diagnostics.add(
    NutrientCurationDiagnostic(
      NutrientCurationSeverity.warning,
      code,
      _existingPointer(path),
    ),
  );

  String _existingPointer(String path) {
    if (path == '/' || !path.startsWith('/')) return '/';
    Object? node = document;
    final existing = <String>[];
    for (final encoded in path.substring(1).split('/')) {
      // Redacted unknown-property placeholders must resolve to their parent.
      if (encoded == '<field>' || RegExp(r'~(?![01])').hasMatch(encoded)) break;
      final token = encoded.replaceAll('~1', '/').replaceAll('~0', '~');
      if (node is Map) {
        if (!node.containsKey(token)) break;
        node = node[token];
      } else if (node is List) {
        final index = int.tryParse(token);
        if (index == null ||
            index < 0 ||
            index >= node.length ||
            index.toString() != token) {
          break;
        }
        node = node[index];
      } else {
        break;
      }
      existing.add(token.replaceAll('~', '~0').replaceAll('/', '~1'));
    }
    return existing.isEmpty ? '/' : '/${existing.join('/')}';
  }
}
