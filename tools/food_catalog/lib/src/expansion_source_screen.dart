import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// Research-only archive inspection. It never constructs a source-v2 entry.
final class SourceScreenError implements Exception {
  const SourceScreenError(this.code, this.detail);

  final String code;
  final String detail;

  @override
  String toString() => '$code: $detail';
}

final class ExpansionSourceScreen {
  const ExpansionSourceScreen();

  Future<Map<String, Object?>> inspect({
    required List<Object?> candidates,
    required Map<String, Object?> plan,
    required Map<String, Object?> pinLedger,
    required Map<String, File> archives,
  }) async {
    if (plan['format'] != 'noura.source_screen_plan.research_only.v1' ||
        plan['status'] != 'research_only_unselected' ||
        plan['batch_id'] != 'batch_02' ||
        _map(pinLedger['document_review'])['status'] != 'accepted') {
      throw const SourceScreenError(
        'input.state_invalid',
        'plan or pin ledger',
      );
    }
    final candidateById = <String, Map<String, Object?>>{};
    for (final value in candidates) {
      final candidate = _map(value);
      final id = _text(candidate['candidate_id']);
      if (candidateById.containsKey(id) ||
          candidate['batch_id'] != plan['batch_id'] ||
          _map(candidate['independent_review'])['status'] != 'accepted') {
        throw SourceScreenError('candidate.binding_invalid', id);
      }
      candidateById[id] = candidate;
    }
    final plans = _list(plan['entries']).map(_map).toList();
    if (plans.length != candidates.length ||
        plans.map((e) => e['candidate_id']).toSet().length != plans.length ||
        plans
            .map((e) => e['candidate_id'])
            .toSet()
            .difference(candidateById.keys.toSet())
            .isNotEmpty) {
      throw const SourceScreenError('input.candidate_set_invalid', 'entries');
    }

    final pins = <String, Map<String, Object?>>{};
    for (final value in _list(pinLedger['entries'])) {
      final source = _map(_map(_map(value)['selected'])['source']);
      final name = _text(source['archive_filename']);
      final pin = <String, Object?>{
        'filename': name,
        'bytes': source['archive_bytes'],
        'sha256': source['archive_sha256'],
        'json_root': source['json_root'],
        'family': source['family'],
      };
      if (pins.containsKey(name) && jsonEncode(pins[name]) != jsonEncode(pin)) {
        throw SourceScreenError('archive.conflicting_pins', name);
      }
      pins[name] = pin;
    }
    if (pins.isEmpty ||
        archives.keys.toSet().difference(pins.keys.toSet()).isNotEmpty ||
        pins.keys.toSet().difference(archives.keys.toSet()).isNotEmpty) {
      throw const SourceScreenError('archive.path_set_invalid', 'archives');
    }

    final requested = <String, Map<String, Map<String, Object?>>>{};
    final requestedIds = <String>{};
    final exceptions = <Map<String, Object?>>[];
    var recipeCount = 0;
    var genericCount = 0;
    for (final item in plans) {
      final id = _text(item['candidate_id']);
      final route = item['route'];
      if (route == 'governed_recipe') {
        recipeCount++;
        final recipe = _map(item['recipe']);
        if (_list(recipe['exact_ingredient_pins']).isNotEmpty ||
            recipe['measured_cooked_yield_grams'] != null ||
            _text(recipe['reference_uri']).isEmpty ||
            _list(recipe['verified_ingredients']).isEmpty) {
          throw SourceScreenError('recipe.plan_invalid', id);
        }
        _issue(exceptions, id, 'recipe.ingredient_pins_missing', 'blocking');
        _issue(exceptions, id, 'recipe.measured_yield_missing', 'blocking');
      } else if (route == 'generic_archive_research') {
        genericCount++;
        if (item['recipe'] != null) {
          throw SourceScreenError('recipe.plan_invalid', id);
        }
      } else {
        throw SourceScreenError('input.route_invalid', id);
      }
      final candidate = candidateById[id]!;
      final rationale = _text(
        _map(candidate['independent_review'])['rationale'],
      );
      if (!RegExp('\\bProspective key starter-v1-$id;').hasMatch(rationale)) {
        _issue(
          exceptions,
          id,
          'contract.candidate_key_text_missing',
          'blocking',
        );
      }
      for (final gap in _list(item['qualifier_gaps'])) {
        _issue(exceptions, id, 'qualifier.unproven', 'blocking', _text(gap));
      }
      var leads = 0;
      for (final value in _list(item['records'])) {
        final record = _map(value);
        final name = _text(record['archive_filename']);
        final fdcId = _text(record['fdc_id']);
        final role = record['role'];
        if (!pins.containsKey(name) ||
            pins[name]!['family'] != 'usda_sr_legacy' ||
            (role != 'generic_lead' && role != 'alternative') ||
            _text(record['reason']).isEmpty ||
            !requestedIds.add(fdcId) ||
            requested.putIfAbsent(name, () => {}).containsKey(fdcId)) {
          throw SourceScreenError('record.plan_invalid', '$id:$fdcId');
        }
        requested[name]![fdcId] = {...record, 'candidate_id': id};
        if (role == 'generic_lead') {
          leads++;
        } else {
          _issue(
            exceptions,
            id,
            'record.alternative_excluded',
            'informational',
            '$fdcId: ${record['reason']}',
          );
        }
      }
      if (route == 'generic_archive_research' && leads != 1 ||
          route == 'governed_recipe' && leads != 0) {
        throw SourceScreenError('record.lead_count_invalid', id);
      }
    }

    final checks = <Map<String, Object?>>[];
    final found = <String, Map<String, Object?>>{};
    for (final name in pins.keys.toList()..sort()) {
      final pin = pins[name]!;
      final file = archives[name]!;
      await _verifyArchive(file, pin);
      final targets = requested[name] ?? {};
      final records = await _scanArchive(
        file,
        _text(pin['json_root']),
        targets,
      );
      found.addAll(records);
      checks.add({
        'filename': name,
        'bytes': pin['bytes'],
        'sha256': pin['sha256'],
        'json_root': pin['json_root'],
        'zip_integrity': 'verified',
        'requested_records': targets.length,
        'found_records': records.length,
      });
    }

    final output = <Map<String, Object?>>[];
    for (final item in plans) {
      final id = _text(item['candidate_id']);
      final candidate = candidateById[id]!;
      final records = <Map<String, Object?>>[];
      for (final value in _list(item['records'])) {
        final request = _map(value);
        final key = _text(request['fdc_id']);
        final record = found[key];
        if (record == null) {
          _issue(exceptions, id, 'record.missing', 'blocking', key);
          continue;
        }
        if (request['expected_description'] != null &&
            request['expected_description'] != record['exact_description']) {
          _issue(
            exceptions,
            id,
            'record.description_mismatch',
            'blocking',
            key,
          );
        }
        if (record['food_class'] != 'FinalFood' ||
            record['data_type'] != 'SR Legacy') {
          _issue(exceptions, id, 'record.type_mismatch', 'blocking', key);
        }
        final descriptionQualifiers = request['description_qualifiers'] == null
            ? <String>[]
            : _list(request['description_qualifiers']).map(_text).toList();
        for (final qualifier in descriptionQualifiers) {
          if (!_text(
            record['exact_description'],
          ).toLowerCase().contains(qualifier.toLowerCase())) {
            _issue(
              exceptions,
              id,
              'record.qualifier_text_missing',
              'blocking',
              '$key: $qualifier',
            );
          }
        }
        records.add({
          'role': request['role'],
          'research_reason': request['reason'],
          'description_qualifiers': descriptionQualifiers,
          ...record,
        });
      }
      output.add({
        'candidate_id': id,
        'owner_accepted_identity': candidate['proposed_identity'],
        'candidate_preparation': candidate['preparation_requirement'],
        'candidate_edible_basis': candidate['edible_basis_requirement'],
        'route': item['route'],
        'recipe_research': item['recipe'],
        'archive_records': records,
        'source_review': 'not_started',
      });
    }
    exceptions.sort((a, b) {
      final byId = _text(a['candidate_id']).compareTo(_text(b['candidate_id']));
      return byId != 0 ? byId : _text(a['code']).compareTo(_text(b['code']));
    });
    return {
      'format': 'noura.expansion_source_screen.research_only.v1',
      'batch_id': plan['batch_id'],
      'source_v2_proposals': 0,
      'source_reviews_accepted': 0,
      'routes': {
        'governed_recipe': recipeCount,
        'generic_archive_research': genericCount,
      },
      'archive_checks': checks,
      'entries': output,
      'exceptions': exceptions,
    };
  }
}

Future<void> _verifyArchive(File file, Map<String, Object?> pin) async {
  final name = _text(pin['filename']);
  if (!await file.exists() || file.uri.pathSegments.last != name) {
    throw SourceScreenError('archive.path_mismatch', name);
  }
  if (await file.length() != pin['bytes']) {
    throw SourceScreenError('archive.size_mismatch', name);
  }
  final digest = (await sha256.bind(file.openRead()).first).toString();
  if (digest != pin['sha256']) {
    throw SourceScreenError('archive.hash_mismatch', name);
  }
  final listing = await Process.run('tar', ['-tf', file.path]);
  final member = name.replaceFirst(RegExp(r'\.zip$'), '.json');
  if (listing.exitCode != 0 ||
      (listing.stdout as String).trim().replaceAll('\\', '/') != member) {
    throw SourceScreenError('archive.zip_structure_invalid', name);
  }
}

Future<Map<String, Map<String, Object?>>> _scanArchive(
  File file,
  String root,
  Map<String, Map<String, Object?>> targets,
) async {
  final member = file.uri.pathSegments.last.replaceFirst(
    RegExp(r'\.zip$'),
    '.json',
  );
  final process = await Process.start('tar', ['-xOf', file.path, member]);
  final stderr = process.stderr.transform(utf8.decoder).join();
  final found = <String, Map<String, Object?>>{};
  final scanner = _ArrayScanner(root, (index, record) {
    final id = record['fdcId']?.toString();
    if (id == null || !targets.containsKey(id)) return;
    if (found.containsKey(id)) {
      throw SourceScreenError('record.duplicate_fdc', id);
    }
    if (record['description'] is! String ||
        (record['description'] as String).isEmpty ||
        record['publicationDate'] is! String ||
        (record['publicationDate'] as String).isEmpty) {
      throw SourceScreenError('record.identity_incomplete', id);
    }
    final rows = <Map<String, Object?>>[];
    final nutrients = record['foodNutrients'];
    if (nutrients is! List) {
      throw SourceScreenError('record.nutrients_missing', id);
    }
    for (var i = 0; i < nutrients.length; i++) {
      final row = _map(nutrients[i]);
      final nutrient = _map(row['nutrient']);
      if (row['id'] is! num ||
          nutrient['id'] is! num ||
          nutrient['unitName'] is! String) {
        throw SourceScreenError('record.nutrient_identity_incomplete', id);
      }
      rows.add({
        'nutrient_id': nutrient['id']?.toString(),
        'food_nutrient_row_id': row['id']?.toString(),
        'unit': nutrient['unitName'],
        'record_locator': '/$root/$index/foodNutrients/$i',
      });
    }
    found[id] = {
      'fdc_id': id,
      'record_pointer': '/$root/$index',
      'exact_description': record['description'],
      'food_class': record['foodClass'],
      'data_type': record['dataType'],
      'publication_date': record['publicationDate'],
      'nutrient_rows': rows,
    };
  });
  try {
    await for (final chunk in process.stdout.transform(utf8.decoder)) {
      scanner.add(chunk);
    }
    final code = await process.exitCode;
    final errorText = await stderr;
    if (code != 0) {
      throw SourceScreenError(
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
  return found;
}

final class _ArrayScanner {
  _ArrayScanner(this.root, this.onRecord);
  final String root;
  final void Function(int, Map<String, Object?>) onRecord;
  final prefix = StringBuffer();
  StringBuffer? record;
  StringBuffer? scalar;
  var phase = 0;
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
          if (!RegExp(
            '^\\s*\\{\\s*"${RegExp.escape(root)}"\\s*:\\s*\\[\$',
          ).hasMatch(prefix.toString())) {
            throw const SourceScreenError(
              'archive.json_root_invalid',
              'prefix',
            );
          }
          phase = 1;
        } else if (prefix.length > 256) {
          throw const SourceScreenError('archive.json_root_invalid', 'prefix');
        }
        continue;
      }
      if (phase == 2) {
        suffix += char;
        if (suffix.length > 256 || !RegExp(r'^\s*\}?\s*$').hasMatch(suffix)) {
          throw const SourceScreenError(
            'archive.json_suffix_invalid',
            'suffix',
          );
        }
        continue;
      }
      if (scalar != null) {
        scalar!.write(char);
        if (scalar!.length == 4) {
          if (scalar.toString() != 'null') {
            throw const SourceScreenError(
              'archive.json_structure_invalid',
              'null',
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
          throw SourceScreenError(
            'archive.json_structure_invalid',
            'index=$index',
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
      }
      if (depth == 0) {
        final decoded = jsonDecode(record.toString());
        onRecord(index, _map(decoded));
        index++;
        record = null;
        needComma = true;
      }
    }
  }

  void finish() {
    if (phase != 2 ||
        scalar != null ||
        record != null ||
        !RegExp(r'^\s*\}\s*$').hasMatch(suffix)) {
      throw const SourceScreenError(
        'archive.json_structure_invalid',
        'incomplete',
      );
    }
  }
}

void _issue(
  List<Map<String, Object?>> out,
  String id,
  String code,
  String severity, [
  String detail = '',
]) {
  out.add({
    'candidate_id': id,
    'code': code,
    'severity': severity,
    'detail': detail,
  });
}

Map<String, Object?> _map(Object? value) {
  if (value is Map) return value.cast<String, Object?>();
  throw const SourceScreenError('input.shape_invalid', 'object');
}

List<Object?> _list(Object? value) {
  if (value is List) return value.cast<Object?>();
  throw const SourceScreenError('input.shape_invalid', 'array');
}

String _text(Object? value) {
  if (value is String && value.isNotEmpty) return value;
  throw const SourceScreenError('input.shape_invalid', 'string');
}
