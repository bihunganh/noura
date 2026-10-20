import 'dart:io';

import 'package:noura_food_catalog/food_catalog.dart';

void main(List<String> arguments) {
  const valued = {
    '--nutrient-schema',
    '--candidate-schema',
    '--candidate',
    '--source-schema',
    '--source-selection',
    '--ledger',
  };
  final options = <String, String>{};
  final baselines = <String>[];
  var allowTestFixtures = false;
  for (var i = 0; i < arguments.length; i++) {
    final flag = arguments[i];
    if (flag == '--allow-test-fixtures') {
      if (allowTestFixtures) return _usage();
      allowTestFixtures = true;
      continue;
    }
    if ((!valued.contains(flag) && flag != '--existing-nutrient-ledger') ||
        i + 1 >= arguments.length ||
        arguments[i + 1].startsWith('--') ||
        arguments[i + 1].isEmpty) {
      return _usage();
    }
    final value = arguments[++i];
    if (flag == '--existing-nutrient-ledger') {
      baselines.add(value);
    } else if (options.containsKey(flag)) {
      return _usage();
    } else {
      options[flag] = value;
    }
  }
  final normalized = baselines
      .map((path) => File(path).absolute.path.toLowerCase())
      .toSet();
  if (options.length != valued.length ||
      baselines.length != 5 ||
      normalized.length != baselines.length) {
    return _usage();
  }
  baselines.sort(
    (a, b) => File(a).absolute.path.toLowerCase().compareTo(
      File(b).absolute.path.toLowerCase(),
    ),
  );
  try {
    String readSchema(String flag) => File(options[flag]!).readAsStringSync();
    List<int> readLedger(String flag) => File(options[flag]!).readAsBytesSync();
    final report =
        ExpansionNutrientCurationValidator(
          allowTestFixtures: allowTestFixtures,
        ).validateBytes(
          nutrientBytes: readLedger('--ledger'),
          nutrientSchemaSource: readSchema('--nutrient-schema'),
          candidateBytes: readLedger('--candidate'),
          candidateSchemaSource: readSchema('--candidate-schema'),
          sourceSelectionBytes: readLedger('--source-selection'),
          sourceSelectionSchemaSource: readSchema('--source-schema'),
          existingNutrientLedgerBytes: [
            for (final path in baselines) File(path).readAsBytesSync(),
          ],
        );
    for (final pin in report.pins) {
      stdout.writeln(
        'PIN ${pin.logicalId} ${pin.representation} ${pin.sha256} bytes=${pin.byteCount}',
      );
    }
    for (final diagnostic in report.diagnostics) {
      stdout.writeln(
        '${diagnostic.severity.name.toUpperCase()} '
        '${diagnostic.code} ${diagnostic.path}',
      );
    }
    stdout.writeln(
      'EXPANSION CURATION ${report.isValid ? 'VALID' : 'INVALID'} '
      'errors=${report.errorCount} warnings=${report.warningCount}',
    );
    if (!report.isValid) exitCode = 1;
  } on FileSystemException {
    stderr.writeln('ERROR file.unavailable /');
    exitCode = 1;
  }
}

void _usage() {
  stderr.writeln('ERROR arguments.invalid /');
  stderr.writeln(
    'Usage: dart run bin/validate_expansion_nutrient_curation.dart '
    '--nutrient-schema <file> --candidate-schema <file> '
    '--candidate <file> --source-schema <file> '
    '--source-selection <file> --ledger <file> '
    '--existing-nutrient-ledger <file> (exactly five distinct paths) '
    '[--allow-test-fixtures]',
  );
  exitCode = 64;
}
