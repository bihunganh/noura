import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import 'expansion_nutrient_curation_validator.dart'
    show expansionSourceConstraintsDigest;

/// An intentionally intermediate artifact: archive transcription is not review.
final class ExpansionDraftResult {
  const ExpansionDraftResult(this.draft, this.exceptions);

  final Map<String, Object?> draft;
  final Map<String, Object?> exceptions;

  bool get hasBlocking => (exceptions['items']! as List).any(
    (item) => (item as Map)['severity'] == 'blocking',
  );
}

final class DraftEvidenceException implements Exception {
  const DraftEvidenceException(this.code, this.detail);

  final String code;
  final String detail;

  @override
  String toString() => '$code: $detail';
}

/// Reads only selected records from SHA-256-pinned local USDA ZIP files.
/// `tar` (bsdtar on Windows) is used only to list and CRC-check the single JSON
/// member. No unverified extracted-file cache is created.
final class ExpansionNutrientDraftGenerator {
  const ExpansionNutrientDraftGenerator();

  Future<ExpansionDraftResult> generate({
    required Map<String, Object?> source,
    required List<Object?> candidates,
    required Map<String, File> archives,
    Map<String, Object?>? compareLedger,
  }) async {
    final sourceEntries = _list(source['entries'], 'source.entries');
    if (_map(source['document_review'], 'document_review')['status'] !=
        'accepted') {
      throw const DraftEvidenceException(
        'source.unaccepted',
        'Batch source review must be accepted.',
      );
    }
    if (sourceEntries.isEmpty || sourceEntries.length != candidates.length) {
      throw const DraftEvidenceException(
        'candidate.set_mismatch',
        'Source and candidate counts differ.',
      );
    }
    final candidateById = <String, Map<String, Object?>>{};
    for (final value in candidates) {
      final candidate = _map(value, 'candidate');
      final id = _string(candidate['candidate_id'], 'candidate_id');
      if (candidateById.containsKey(id)) {
        throw DraftEvidenceException('candidate.duplicate', id);
      }
      candidateById[id] = candidate;
    }

    final grouped = <String, List<_Selection>>{};
    final ids = <String>{};
    final fdcIds = <String>{};
    final issues = <Map<String, Object?>>[];
    for (final value in sourceEntries) {
      final entry = _map(value, 'source.entry');
      final binding = _map(entry['candidate_binding'], 'candidate_binding');
      final id = _string(binding['candidate_id'], 'candidate_id');
      if (!ids.add(id)) throw DraftEvidenceException('source.duplicate', id);
      final candidate = candidateById[id];
      if (candidate == null ||
          _map(
                candidate['independent_review'],
                'independent_review',
              )['status'] !=
              'accepted' ||
          _map(binding['candidate_review'], 'candidate_review')['status'] !=
              'accepted' ||
          candidate['batch_id'] != source['batch_id'] ||
          !_identityMatches(candidate, binding)) {
        throw DraftEvidenceException('candidate.binding_mismatch', id);
      }
      final selected = _map(entry['selected'], 'selected');
      final archive = _map(selected['source'], 'selected.source');
      if (_map(entry['source_review'], 'source_review')['status'] !=
          'accepted') {
        throw DraftEvidenceException('source.unaccepted', id);
      }
      if (!{
        'usda_foundation',
        'usda_sr_legacy',
        'usda_survey_fndds',
        'usda_branded',
      }.contains(archive['family'])) {
        throw DraftEvidenceException('source.unsupported_family', id);
      }
      final record = _map(archive['record'], 'selected.source.record');
      final fdcId = _string(record['fdc_id'], 'fdc_id');
      if (!fdcIds.add(fdcId)) {
        throw DraftEvidenceException('source.duplicate_fdc', fdcId);
      }
      final filename = _string(archive['archive_filename'], 'archive_filename');
      if (!RegExp(
            r'^FoodData_Central_[A-Za-z0-9_-]+\.zip$',
          ).hasMatch(filename) ||
          archive['archive_url'] !=
              'https://fdc.nal.usda.gov/fdc-datasets/$filename') {
        throw DraftEvidenceException('archive.identity_invalid', id);
      }
      grouped
          .putIfAbsent(filename, () => [])
          .add(
            _Selection(
              id,
              entry,
              binding,
              archive,
              record,
              _map(source['approval_limits'], 'approval_limits'),
            ),
          );
      for (final field in ['preparation', 'edible_basis']) {
        final constraint = _map(entry[field], field);
        if (constraint['disposition'] == 'acceptable_unspecified') {
          _issue(
            issues,
            id,
            'source.$field.unspecified',
            'informational',
            'Accepted source records an unresolved $field boundary.',
          );
        }
      }
      final risk = _map(entry['risk_review'], 'risk_review');
      for (final item in _list(risk['risks'], 'risk_review.risks')) {
        final value = _map(item, 'risk');
        if (value['status'] == 'unresolved') {
          _issue(
            issues,
            id,
            'source.risk_unresolved',
            'informational',
            _string(value['code'], 'risk.code'),
          );
        }
      }
      _issue(
        issues,
        id,
        'source.approval_limits',
        'informational',
        'Source acceptance does not approve nutrients or manifest use.',
      );
    }
    if (candidateById.keys.toSet().difference(ids).isNotEmpty ||
        archives.keys.toSet().difference(grouped.keys.toSet()).isNotEmpty ||
        grouped.keys.toSet().difference(archives.keys.toSet()).isNotEmpty) {
      throw const DraftEvidenceException(
        'input.set_mismatch',
        'Candidates or explicit archive paths do not match selected sources.',
      );
    }

    final extracted = <String, Map<String, Object?>>{};
    for (final filename in grouped.keys.toList()..sort()) {
      final selections = grouped[filename]!;
      final pin = selections.first.archive;
      for (final selection in selections.skip(1)) {
        if (selection.archive['archive_sha256'] != pin['archive_sha256'] ||
            selection.archive['archive_bytes'] != pin['archive_bytes'] ||
            selection.archive['json_root'] != pin['json_root']) {
          throw DraftEvidenceException('archive.conflicting_pins', filename);
        }
      }
      final file = archives[filename]!;
      await _verifyArchive(file, pin);
      final root = _string(pin['json_root'], 'json_root');
      final atIndex = <int, _Selection>{};
      for (final selection in selections) {
        final pointer = _string(
          selection.record['record_pointer'],
          'record_pointer',
        );
        final match = RegExp('^/$root/([0-9]+)\$').firstMatch(pointer);
        if (match == null) {
          throw DraftEvidenceException('record.pointer_invalid', selection.id);
        }
        final index = int.parse(match.group(1)!);
        if (atIndex.containsKey(index)) {
          throw DraftEvidenceException('record.pointer_duplicate', pointer);
        }
        atIndex[index] = selection;
      }
      await _scanArchive(file, root, atIndex, fdcIds, (selection, raw) {
        extracted[selection.id] = _extractRecord(selection, raw, issues);
      });
      if (selections.any((selection) => !extracted.containsKey(selection.id))) {
        throw DraftEvidenceException('record.missing', filename);
      }
    }

    final rows = <Map<String, Object?>>[];
    for (final id
        in ids.toList()..sort(
          (a, b) =>
              int.parse(a.substring(1)).compareTo(int.parse(b.substring(1))),
        )) {
      rows.add(extracted[id]!);
    }
    if (compareLedger != null) _compare(rows, compareLedger, issues);
    _condenseMetadataIssues(issues);
    issues.sort((a, b) {
      final byId = (a['candidate_id'] as String).compareTo(
        b['candidate_id'] as String,
      );
      return byId != 0
          ? byId
          : (a['code'] as String).compareTo(b['code'] as String);
    });
    return ExpansionDraftResult(
      {
        'format': 'noura.expansion_nutrient_draft.intermediate',
        'status': 'pending_human_review',
        'batch_id': source['batch_id'],
        'policy': '4C3.v1',
        'schema_valid_nutrient_ledger': false,
        'entries': rows,
      },
      {
        'format': 'noura.expansion_nutrient_draft.exceptions.v1',
        'status': issues.any((item) => item['severity'] == 'blocking')
            ? 'blocked'
            : 'review_required',
        'items': issues,
      },
    );
  }
}

final class _Selection {
  const _Selection(
    this.id,
    this.entry,
    this.binding,
    this.archive,
    this.record,
    this.approvalLimits,
  );
  final String id;
  final Map<String, Object?> entry;
  final Map<String, Object?> binding;
  final Map<String, Object?> archive;
  final Map<String, Object?> record;
  final Map<String, Object?> approvalLimits;
}

Map<String, Object?> _map(Object? value, String name) {
  if (value is Map<String, Object?>) return value;
  throw DraftEvidenceException('input.invalid', name);
}

List<Object?> _list(Object? value, String name) {
  if (value is List<Object?>) return value;
  throw DraftEvidenceException('input.invalid', name);
}

String _string(Object? value, String name) {
  if (value is String && value.isNotEmpty) return value;
  throw DraftEvidenceException('input.invalid', name);
}

bool _identityMatches(
  Map<String, Object?> candidate,
  Map<String, Object?> binding,
) {
  final identity = _map(candidate['proposed_identity'], 'proposed_identity');
  final bound = _map(binding['candidate_identity'], 'candidate_identity');
  return binding['candidate_number'] ==
          int.tryParse((candidate['candidate_id'] as String).substring(1)) &&
      binding['proposed_key'] == 'starter-v1-${candidate['candidate_id']}' &&
      binding['coverage_group'] ==
          _map(candidate['coverage'], 'coverage')['group'] &&
      identity['vietnamese_name'] == bound['vietnamese_name'] &&
      identity['english_name'] == bound['english_name'];
}

void _issue(
  List<Map<String, Object?>> out,
  String id,
  String code,
  String severity,
  String detail,
) {
  out.add({
    'candidate_id': id,
    'code': code,
    'severity': severity,
    'detail': detail,
  });
}

void _condenseMetadataIssues(List<Map<String, Object?>> issues) {
  final grouped = <String, Map<String, int>>{};
  issues.removeWhere((issue) {
    final code = issue['code'] as String;
    if (!code.startsWith('metadata.')) return false;
    final key = '${issue['candidate_id']}|$code';
    final field = (issue['detail'] as String).split('/').last;
    grouped
        .putIfAbsent(key, () => {})
        .update(field, (count) => count + 1, ifAbsent: () => 1);
    return true;
  });
  for (final key in grouped.keys.toList()..sort()) {
    final separator = key.indexOf('|');
    final fields = grouped[key]!;
    final detail = (fields.keys.toList()..sort())
        .map((field) => '$field:${fields[field]}')
        .join(', ');
    _issue(
      issues,
      key.substring(0, separator),
      key.substring(separator + 1),
      'informational',
      detail,
    );
  }
}

Future<void> _verifyArchive(File file, Map<String, Object?> pin) async {
  final filename = _string(pin['archive_filename'], 'archive_filename');
  if (file.uri.pathSegments.last != filename || !await file.exists()) {
    throw DraftEvidenceException('archive.path_mismatch', filename);
  }
  final length = await file.length();
  if (length != pin['archive_bytes']) {
    throw DraftEvidenceException('archive.size_mismatch', filename);
  }
  final digest = (await sha256.bind(file.openRead()).first).toString();
  if (digest != pin['archive_sha256']) {
    throw DraftEvidenceException('archive.hash_mismatch', filename);
  }
  final listing = await Process.run('tar', ['-tf', file.path]);
  final expected = filename.replaceFirst(RegExp(r'\.zip$'), '.json');
  if (listing.exitCode != 0 ||
      (listing.stdout as String).trim().replaceAll('\\', '/') != expected) {
    throw DraftEvidenceException('archive.zip_structure_invalid', filename);
  }
}

Future<void> _scanArchive(
  File file,
  String root,
  Map<int, _Selection> expected,
  Set<String> allFdcIds,
  void Function(_Selection, String) onSelected,
) async {
  final member = file.uri.pathSegments.last.replaceFirst(
    RegExp(r'\.zip$'),
    '.json',
  );
  final process = await Process.start('tar', ['-xOf', file.path, member]);
  final stderr = process.stderr.transform(utf8.decoder).join();
  final scanner = _RecordScanner(root, expected, allFdcIds, onSelected);
  try {
    await for (final chunk in process.stdout.transform(utf8.decoder)) {
      scanner.add(chunk);
    }
    final code = await process.exitCode;
    final errorText = await stderr;
    if (code != 0) {
      throw DraftEvidenceException(
        'archive.zip_integrity_invalid',
        errorText.trim(),
      );
    }
    scanner.finish();
  } catch (_) {
    process.kill();
    await process.exitCode;
    rethrow;
  }
}

final class _RecordScanner {
  _RecordScanner(this.root, this.expected, this.allFdcIds, this.onSelected);
  final String root;
  final Map<int, _Selection> expected;
  final Set<String> allFdcIds;
  final void Function(_Selection, String) onSelected;
  final prefix = StringBuffer();
  StringBuffer? record;
  StringBuffer? scalar;
  var phase = 0; // 0 prefix, 1 array, 2 suffix
  var index = 0;
  var depth = 0;
  var inString = false;
  var escaped = false;
  var needComma = false;
  var commaSeen = false;
  var suffix = '';

  void add(String chunk) {
    for (var i = 0; i < chunk.length; i++) {
      final char = chunk[i];
      if (phase == 0) {
        prefix.write(char);
        if (char == '[') {
          final escapedRoot = RegExp.escape(root);
          if (!RegExp(
            '^\\s*\\{\\s*"$escapedRoot"\\s*:\\s*\\[\$',
          ).hasMatch(prefix.toString())) {
            throw const DraftEvidenceException('archive.json_root_invalid', '');
          }
          phase = 1;
        } else if (prefix.length > 256) {
          throw const DraftEvidenceException('archive.json_root_invalid', '');
        }
        continue;
      }
      if (phase == 2) {
        suffix += char;
        if (suffix.length > 256 || !RegExp(r'^\s*\}?\s*$').hasMatch(suffix)) {
          throw const DraftEvidenceException('archive.json_suffix_invalid', '');
        }
        continue;
      }
      if (scalar != null) {
        scalar!.write(char);
        if (scalar!.length == 4) {
          if (scalar.toString() != 'null' || expected.containsKey(index)) {
            throw DraftEvidenceException(
              'archive.json_structure_invalid',
              'record $index: invalid null slot',
            );
          }
          scalar = null;
          index++;
          needComma = true;
        }
        continue;
      }
      if (record == null) {
        if (RegExp(r'^\s$').hasMatch(char)) continue;
        if (char == ',' && needComma && !commaSeen) {
          commaSeen = true;
          continue;
        }
        if (char == ']' && (!commaSeen || !needComma)) {
          phase = 2;
          continue;
        }
        if (char == 'n' && (!needComma || commaSeen)) {
          scalar = StringBuffer()..write(char);
          needComma = false;
          commaSeen = false;
          continue;
        }
        if (char != '{' || (needComma && !commaSeen)) {
          throw DraftEvidenceException(
            'archive.json_structure_invalid',
            'record $index: unexpected ${jsonEncode(char)}, needComma=$needComma, commaSeen=$commaSeen',
          );
        }
        record = StringBuffer()..write(char);
        depth = 1;
        needComma = false;
        commaSeen = false;
        continue;
      }
      record!.write(char);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (char == r'\') {
          escaped = true;
        } else if (char == '"') {
          inString = false;
        }
      } else if (char == '"') {
        inString = true;
      } else if (char == '{' || char == '[') {
        depth++;
      } else if (char == '}' || char == ']') {
        depth--;
        if (depth < 0) {
          throw const DraftEvidenceException(
            'archive.json_structure_invalid',
            'depth',
          );
        }
      }
      if (depth == 0) {
        final raw = record.toString();
        final value = _map(jsonDecode(raw), 'archive.record');
        final foundId = value['fdcId']?.toString();
        final selection = expected[index];
        if (selection != null) {
          if (foundId != selection.record['fdc_id']) {
            throw DraftEvidenceException('record.fdc_mismatch', selection.id);
          }
          onSelected(selection, raw);
        } else if (allFdcIds.contains(foundId)) {
          throw DraftEvidenceException('record.duplicate_fdc', foundId!);
        }
        index++;
        record = null;
        needComma = true;
      }
    }
  }

  void finish() {
    if (phase != 2 ||
        scalar != null ||
        !RegExp(r'^\s*\}\s*$').hasMatch(suffix)) {
      throw const DraftEvidenceException(
        'archive.json_structure_invalid',
        'incomplete',
      );
    }
  }
}

Map<String, Object?> _extractRecord(
  _Selection selection,
  String raw,
  List<Map<String, Object?>> issues,
) {
  final record = _map(_LexemeJsonParser(raw).parse(), 'archive.record');
  final id = selection.id;
  if (record['fdcId'] is! _NumericLexeme ||
      (record['fdcId'] as _NumericLexeme).text != selection.record['fdc_id'] ||
      record['description'] != selection.record['exact_description'] ||
      record['foodClass'] != 'FinalFood' ||
      !_publicationDateMatches(
        record['publicationDate'],
        selection.record['publication_date'],
      )) {
    throw DraftEvidenceException(
      'record.identity_mismatch',
      '$id: fdcId=${record['fdcId'] is _NumericLexeme ? (record['fdcId'] as _NumericLexeme).text : record['fdcId']}, '
          'description=${record['description']}, foodClass=${record['foodClass']}, '
          'publicationDate=${record['publicationDate']}',
    );
  }
  final inventory = _list(
    _map(selection.entry['nutrient_presence'], 'nutrient_presence')['rows'],
    'nutrient_presence.rows',
  );
  final nutrients = _list(record['foodNutrients'], 'foodNutrients');
  final pointer = _string(selection.record['record_pointer'], 'record_pointer');
  final output = <Map<String, Object?>>[];
  final foundIndices = <int>{};
  final ids = <String>{};
  for (final item in inventory) {
    final expected = _map(item, 'nutrient_presence.row');
    final locator = _string(expected['record_locator'], 'record_locator');
    final match = RegExp(
      '^${RegExp.escape(pointer)}/foodNutrients/([0-9]+)\$',
    ).firstMatch(locator);
    if (match == null) {
      _issue(issues, id, 'nutrient.locator_invalid', 'blocking', locator);
      continue;
    }
    final index = int.parse(match.group(1)!);
    if (index >= nutrients.length || !foundIndices.add(index)) {
      _issue(issues, id, 'nutrient.row_missing', 'blocking', locator);
      continue;
    }
    final row = _map(nutrients[index], 'foodNutrient');
    final nutrient = _map(row['nutrient'], 'nutrient');
    final rowId = (row['id'] is _NumericLexeme)
        ? (row['id'] as _NumericLexeme).text
        : null;
    final nutrientId = (nutrient['id'] is _NumericLexeme)
        ? (nutrient['id'] as _NumericLexeme).text
        : null;
    if (rowId != expected['food_nutrient_row_id'] ||
        nutrientId != expected['nutrient_id'] ||
        nutrient['unitName'] != expected['unit'] ||
        !ids.add('$nutrientId:$rowId')) {
      _issue(issues, id, 'nutrient.identity_mismatch', 'blocking', locator);
      continue;
    }
    final amount = row['amount'];
    if (amount is! _NumericLexeme) {
      _issue(issues, id, 'nutrient.amount_missing', 'blocking', locator);
      continue;
    }
    final lexeme = amount.text;
    final metadata = <String, Object?>{};
    for (final field in [
      'dataPoints',
      'min',
      'max',
      'median',
      'footnote',
      'foodNutrientDerivation',
    ]) {
      metadata[field] = _metadata(row, field);
      if ((metadata[field] as Map)['presence'] == 'present_empty') {
        _issue(
          issues,
          id,
          'metadata.present_empty',
          'informational',
          '$locator/$field',
        );
      } else if ((metadata[field] as Map)['presence'] == 'absent') {
        _issue(
          issues,
          id,
          'metadata.absent',
          'informational',
          '$locator/$field',
        );
      }
    }
    final derivation = row['foodNutrientDerivation'];
    if (derivation is Map<String, Object?> &&
        derivation.isNotEmpty &&
        (!derivation.containsKey('code') ||
            !derivation.containsKey('description'))) {
      _issue(
        issues,
        id,
        'metadata.derivation_details_absent',
        'informational',
        '$locator/foodNutrientDerivation',
      );
    }
    metadata['foodNutrientSource'] = derivation is Map<String, Object?>
        ? _metadata(derivation, 'foodNutrientSource')
        : const {'presence': 'absent'};
    final sourcePresence = (metadata['foodNutrientSource'] as Map)['presence'];
    if (sourcePresence == 'present_empty' || sourcePresence == 'absent') {
      _issue(
        issues,
        id,
        'metadata.${sourcePresence == 'absent' ? 'absent' : 'present_empty'}',
        'informational',
        '$locator/foodNutrientSource',
      );
    }
    final assumedZero = derivation is Map && derivation['code'] == 'Z';
    final isZero = RegExp(r'^-?0(?:\.0+)?(?:[eE][+-]?0+)?$').hasMatch(lexeme);
    final zeroClass = !isZero
        ? 'not_zero'
        : assumedZero
        ? 'assumed_zero'
        : 'published_zero_cause_unknown';
    if (isZero) {
      _issue(
        issues,
        id,
        'nutrient.published_zero',
        'informational',
        '$locator: $zeroClass (archived token $lexeme)',
      );
    }
    output.add({
      'role': expected['role'],
      'source_fdc_id': selection.record['fdc_id'],
      'food_nutrient_row_id': rowId,
      'nutrient_id': nutrientId,
      'nutrient_number': nutrient['number'],
      'nutrient_name': nutrient['name'],
      'unit': nutrient['unitName'],
      'rank': _plain(nutrient['rank']),
      'record_locator': locator,
      'amount_lexeme': lexeme,
      'zero_classification': zeroClass,
      'metadata': metadata,
    });
  }
  final observedRelevant = <int>{};
  for (var i = 0; i < nutrients.length; i++) {
    final row = _map(nutrients[i], 'foodNutrient');
    final nutrient = _map(row['nutrient'], 'nutrient');
    final nutrientId = nutrient['id'];
    if (nutrientId is _NumericLexeme &&
        {
          '1003',
          '1004',
          '1005',
          '1008',
          '2047',
          '2048',
        }.contains(nutrientId.text)) {
      observedRelevant.add(i);
    }
  }
  if (observedRelevant.length != foundIndices.length ||
      !observedRelevant.containsAll(foundIndices)) {
    _issue(
      issues,
      id,
      'nutrient.inventory_incomplete',
      'blocking',
      'Archive required and eligible kcal rows differ from accepted source inventory.',
    );
  }
  final energyIds = output
      .where((row) => row['role'] == 'energy')
      .map((row) => row['nutrient_id'] as String)
      .toSet();
  final selectedEnergy = energyIds.length == 1 && energyIds.contains('1008')
      ? '1008'
      : energyIds.length == 2 && energyIds.containsAll({'2047', '2048'})
      ? '2048'
      : null;
  if (selectedEnergy == null) {
    _issue(issues, id, 'energy.ambiguous', 'blocking', energyIds.join(','));
  } else {
    _issue(
      issues,
      id,
      selectedEnergy == '2048' ? 'energy.dual_2048_policy' : 'energy.sole_1008',
      'informational',
      'Policy-selected $selectedEnergy; human review remains pending.',
    );
  }
  for (final row in output) {
    row['policy_selected'] =
        row['role'] != 'energy' || row['nutrient_id'] == selectedEnergy;
  }
  output.sort((a, b) {
    const order = {'protein': 0, 'carbohydrate': 1, 'fat': 2, 'energy': 3};
    final byRole = (order[a['role']] ?? 9).compareTo(order[b['role']] ?? 9);
    return byRole != 0
        ? byRole
        : (a['nutrient_id'] as String).compareTo(b['nutrient_id'] as String);
  });
  final constraints = <String, Object?>{
    'preparation': selection.entry['preparation'],
    'edible_basis': selection.entry['edible_basis'],
    'risk_review': selection.entry['risk_review'],
    'approval_limits': selection.approvalLimits,
  };
  return {
    'candidate_id': id,
    'proposed_key': selection.binding['proposed_key'],
    'candidate_identity': selection.binding['candidate_identity'],
    'selected_fdc_id': selection.record['fdc_id'],
    'source_constraints': constraints,
    'source_constraints_sha256': expansionSourceConstraintsDigest(constraints),
    'source_archive': {
      for (final key in [
        'archive_url',
        'archive_filename',
        'archive_bytes',
        'archive_sha256',
        'json_root',
      ])
        key: selection.archive[key],
      'record_pointer': pointer,
    },
    'energy_policy_selected_id': selectedEnergy,
    'nutrients': output,
    'review_status': 'pending_human_review',
  };
}

bool _publicationDateMatches(Object? archive, Object? selected) {
  if (archive == selected) return true;
  if (archive is! String || selected is! String) return false;
  final match = RegExp(
    r'^([0-9]{1,2})/([0-9]{1,2})/([0-9]{4})$',
  ).firstMatch(archive);
  if (match == null) return false;
  final month = int.parse(match.group(1)!);
  final day = int.parse(match.group(2)!);
  final year = int.parse(match.group(3)!);
  final parsed = DateTime.utc(year, month, day);
  return parsed.year == year &&
      parsed.month == month &&
      parsed.day == day &&
      selected ==
          '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

Map<String, Object?> _metadata(Map<String, Object?> row, String field) {
  if (!row.containsKey(field)) return {'presence': 'absent'};
  final value = row[field];
  if (value is Map && value.isEmpty) {
    return {'presence': 'present_empty', 'value': {}};
  }
  return {'presence': 'present', 'value': _plain(value)};
}

Object? _plain(Object? value) {
  if (value is _NumericLexeme) return value.text;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key, _plain(item)));
  }
  if (value is List) return value.map(_plain).toList();
  return value;
}

void _compare(
  List<Map<String, Object?>> rows,
  Map<String, Object?> ledger,
  List<Map<String, Object?>> issues,
) {
  final committed = <String, Map<String, Object?>>{};
  for (final item in _list(ledger['entries'], 'comparison.entries')) {
    final entry = _map(item, 'comparison.entry');
    final id = _string(
      _map(entry['candidate_binding'], 'candidate_binding')['candidate_id'],
      'candidate_id',
    );
    committed[id] = entry;
  }
  if (committed.length != rows.length) {
    _issue(
      issues,
      'batch',
      'comparison.count_mismatch',
      'blocking',
      'Committed and generated candidate counts differ.',
    );
  }
  for (final entry in rows) {
    final id = entry['candidate_id'] as String;
    final old = committed[id];
    if (old == null) {
      _issue(issues, id, 'comparison.candidate_missing', 'blocking', id);
      continue;
    }
    if (old['source_constraints_sha256'] !=
            entry['source_constraints_sha256'] ||
        _map(
              old['source_binding'],
              'comparison.source_binding',
            )['selected_fdc_id'] !=
            entry['selected_fdc_id']) {
      _issue(
        issues,
        id,
        'comparison.source_binding_mismatch',
        'blocking',
        'Source FDC ID or constraints digest differs.',
      );
    }
    final expected = _list(old['nutrients'], 'comparison.nutrients');
    final actual = _list(entry['nutrients'], 'draft.nutrients');
    final oldRows = <String, Map<String, Object?>>{};
    for (final value in expected) {
      final row = _map(value, 'comparison.row');
      oldRows[_string(row['nutrient_id'], 'nutrient_id')] = row;
    }
    if (oldRows.length != actual.length || expected.length != actual.length) {
      _issue(
        issues,
        id,
        'comparison.row_count_mismatch',
        'blocking',
        'Committed ${expected.length}, generated ${actual.length}.',
      );
    }
    for (final value in actual) {
      final row = _map(value, 'draft.row');
      final nutrientId = _string(row['nutrient_id'], 'nutrient_id');
      final oldRow = oldRows[nutrientId];
      if (oldRow == null ||
          oldRow['food_nutrient_row_id'] != row['food_nutrient_row_id'] ||
          oldRow['amount_lexeme'] != row['amount_lexeme']) {
        _issue(
          issues,
          id,
          'comparison.row_or_token_mismatch',
          'blocking',
          'nutrient $nutrientId',
        );
      }
    }
  }
}

final class _NumericLexeme {
  const _NumericLexeme(this.text);
  final String text;
}

/// Small JSON parser used only on selected records to retain number spelling.
final class _LexemeJsonParser {
  _LexemeJsonParser(this.source);
  final String source;
  int offset = 0;

  Object? parse() {
    final value = _value();
    _space();
    if (offset != source.length) throw const FormatException('Trailing JSON.');
    return value;
  }

  Object? _value() {
    _space();
    if (offset >= source.length) {
      throw const FormatException('Incomplete JSON.');
    }
    final char = source[offset];
    if (char == '"') return _stringValue();
    if (char == '{') {
      offset++;
      final result = <String, Object?>{};
      _space();
      if (_take('}')) return result;
      do {
        _space();
        final key = _stringValue();
        _space();
        if (!_take(':') || result.containsKey(key)) {
          throw const FormatException('Invalid or duplicate JSON key.');
        }
        result[key] = _value();
        _space();
        if (_take('}')) return result;
      } while (_take(','));
      throw const FormatException('Invalid JSON object.');
    }
    if (char == '[') {
      offset++;
      final result = <Object?>[];
      _space();
      if (_take(']')) return result;
      do {
        result.add(_value());
        _space();
        if (_take(']')) return result;
      } while (_take(','));
      throw const FormatException('Invalid JSON array.');
    }
    for (final literal in ['true', 'false', 'null']) {
      if (source.startsWith(literal, offset)) {
        offset += literal.length;
        return literal == 'null' ? null : literal == 'true';
      }
    }
    final match = RegExp(
      r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?',
    ).matchAsPrefix(source, offset);
    if (match == null) throw const FormatException('Invalid JSON value.');
    offset = match.end;
    return _NumericLexeme(match.group(0)!);
  }

  String _stringValue() {
    if (!_take('"')) throw const FormatException('Expected JSON string.');
    final start = offset - 1;
    var escaped = false;
    while (offset < source.length) {
      final char = source[offset++];
      if (escaped) {
        escaped = false;
      } else if (char == r'\') {
        escaped = true;
      } else if (char == '"') {
        return jsonDecode(source.substring(start, offset)) as String;
      }
    }
    throw const FormatException('Unterminated JSON string.');
  }

  bool _take(String char) {
    if (offset < source.length && source[offset] == char) {
      offset++;
      return true;
    }
    return false;
  }

  void _space() {
    while (offset < source.length &&
        (source[offset] == ' ' ||
            source[offset] == '\n' ||
            source[offset] == '\r' ||
            source[offset] == '\t')) {
      offset++;
    }
  }
}
