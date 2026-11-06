import 'dart:convert';
import 'dart:io';

import 'package:noura_food_catalog/food_catalog.dart';
import 'package:noura_food_catalog/src/expansion_nutrient_draft.dart';

const _required = {
  '--source',
  '--candidate',
  '--source-schema',
  '--candidate-schema',
  '--recipe-schema',
  '--manufacturer-schema',
  '--out-dir',
};

Future<void> main(List<String> arguments) async {
  final values = <String, String>{};
  final archives = <String>[];
  for (var i = 0; i < arguments.length; i += 2) {
    if (i + 1 >= arguments.length ||
        !arguments[i].startsWith('--') ||
        arguments[i + 1].isEmpty ||
        arguments[i + 1].startsWith('--')) {
      _usage();
      return;
    }
    if (arguments[i] == '--archive') {
      archives.add(arguments[i + 1]);
    } else if ((_required.contains(arguments[i]) ||
            arguments[i] == '--compare-ledger') &&
        !values.containsKey(arguments[i])) {
      values[arguments[i]] = arguments[i + 1];
    } else {
      _usage();
      return;
    }
  }
  if (!_required.every(values.containsKey) || archives.isEmpty) {
    _usage();
    return;
  }

  File? exceptionOutput;
  try {
    final output = Directory(values['--out-dir']!).absolute;
    if (!output.existsSync()) {
      throw const DraftEvidenceException(
        'output.missing',
        'Output directory must exist.',
      );
    }
    final resolved = output
        .resolveSymbolicLinksSync()
        .replaceAll('\\', '/')
        .toLowerCase();
    if (resolved.contains('/data/food_catalog/') ||
        resolved.endsWith('/data/food_catalog')) {
      throw const DraftEvidenceException(
        'output.governed_path',
        'Use an existing directory outside governed catalog evidence.',
      );
    }
    final draftFile = File(
      '${output.path}${Platform.pathSeparator}nutrient_draft.json',
    );
    final exceptionFile = File(
      '${output.path}${Platform.pathSeparator}exceptions.json',
    );
    if (draftFile.existsSync() || exceptionFile.existsSync()) {
      throw const DraftEvidenceException(
        'output.exists',
        'Refusing to overwrite a draft or exception report.',
      );
    }
    exceptionOutput = exceptionFile;
    String read(String flag) => File(values[flag]!).readAsStringSync();
    final candidateText = read('--candidate');
    final sourceText = read('--source');
    final validated = const ExpansionResearchContractValidator().validate(
      candidateDocuments: [candidateText],
      sourceSelectionDocuments: [sourceText],
      schemaDocuments: {
        'candidate': read('--candidate-schema'),
        'source': read('--source-schema'),
        'recipe': read('--recipe-schema'),
        'manufacturer': read('--manufacturer-schema'),
      },
    );
    if (!validated.isValid) {
      throw DraftEvidenceException(
        'input.contract_invalid',
        validated.diagnostics.map((d) => '${d.code} ${d.path}').join('; '),
      );
    }
    final source = (jsonDecode(sourceText) as Map).cast<String, Object?>();
    final candidates = (jsonDecode(candidateText) as List).cast<Object?>();
    final archiveMap = <String, File>{};
    for (final path in archives) {
      final file = File(path).absolute;
      final name = file.uri.pathSegments.last;
      if (archiveMap.containsKey(name)) {
        throw DraftEvidenceException('archive.duplicate_path', name);
      }
      archiveMap[name] = file;
    }
    final compare = values['--compare-ledger'] == null
        ? null
        : (jsonDecode(read('--compare-ledger')) as Map).cast<String, Object?>();
    final result = await const ExpansionNutrientDraftGenerator().generate(
      source: source,
      candidates: candidates,
      archives: archiveMap,
      compareLedger: compare,
    );
    final encoder = const JsonEncoder.withIndent('  ');
    draftFile.writeAsStringSync(
      '${encoder.convert(result.draft)}\n',
      flush: true,
    );
    exceptionFile.writeAsStringSync(
      '${encoder.convert(result.exceptions)}\n',
      flush: true,
    );
    final issueCount = (result.exceptions['items'] as List).length;
    stdout.writeln(
      'DRAFT pending_human_review entries=${candidates.length} '
      'exceptions=$issueCount blocking=${result.hasBlocking}',
    );
    stdout.writeln('DRAFT ${draftFile.path}');
    stdout.writeln('EXCEPTIONS ${exceptionFile.path}');
    if (result.hasBlocking) exitCode = 1;
  } on DraftEvidenceException catch (error) {
    _writeFatal(exceptionOutput, error.code, error.detail);
    stderr.writeln('ERROR ${error.code}: ${error.detail}');
    exitCode = 1;
  } on ProcessException catch (error) {
    _writeFatal(
      exceptionOutput,
      'archive.extractor_unavailable',
      error.message,
    );
    stderr.writeln('ERROR archive.extractor_unavailable: ${error.message}');
    exitCode = 1;
  } on FileSystemException catch (error) {
    _writeFatal(exceptionOutput, 'file.unavailable', error.path ?? '');
    stderr.writeln('ERROR file.unavailable: ${error.path}');
    exitCode = 1;
  } on FormatException catch (error) {
    _writeFatal(exceptionOutput, 'input.invalid_json', error.message);
    stderr.writeln('ERROR input.invalid_json: ${error.message}');
    exitCode = 1;
  }
}

void _writeFatal(File? destination, String code, String detail) {
  if (destination == null || destination.existsSync()) return;
  final candidate =
      RegExp(r'\bc[0-9]+\b').firstMatch(detail)?.group(0) ?? 'batch';
  destination.writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert({
      'format': 'noura.expansion_nutrient_draft.exceptions.v1',
      'status': 'blocked',
      'items': [
        {'candidate_id': candidate, 'code': code, 'severity': 'blocking', 'detail': detail},
      ],
    })}\n',
    flush: true,
  );
  stderr.writeln('EXCEPTIONS ${destination.path}');
}

void _usage() {
  stderr.writeln(
    'Usage: dart bin/draft_expansion_nutrients.dart '
    '--candidate FILE --source FILE --candidate-schema FILE '
    '--source-schema FILE --recipe-schema FILE --manufacturer-schema FILE '
    '--archive PINNED_ZIP [--archive PINNED_ZIP ...] '
    '--out-dir EXISTING_NON_GOVERNED_DIR [--compare-ledger FILE]',
  );
  exitCode = 64;
}
