import 'dart:convert';
import 'dart:io';

import 'package:noura_food_catalog/food_catalog.dart';

void main(List<String> arguments) {
  final options = <String, String>{};
  var allowTestFixtures = false;
  for (var i = 0; i < arguments.length; i++) {
    final arg = arguments[i];
    if (arg == '--allow-test-fixtures') {
      if (allowTestFixtures) {
        _usage();
        return;
      }
      allowTestFixtures = true;
      continue;
    }
    if (!const {'--schema', '--ledger', '--source-selection'}.contains(arg) ||
        options.containsKey(arg) ||
        i + 1 >= arguments.length ||
        arguments[i + 1].startsWith('--')) {
      _usage();
      return;
    }
    options[arg] = arguments[++i];
  }
  if (options.length != 3) {
    _usage();
    return;
  }
  try {
    final schema =
        (jsonDecode(File(options['--schema']!).readAsStringSync()) as Map)
            .cast<String, Object?>();
    final ledger = File(options['--ledger']!).readAsStringSync();
    final selection = File(options['--source-selection']!).readAsStringSync();
    final report =
        NutrientCurationValidator(
          schema: schema,
          allowTestFixtures: allowTestFixtures,
        ).validateJson(
          ledger,
          sourceSelectionSource: selection,
          sourceSelectionPath: options['--source-selection']!,
        );
    for (final diagnostic in report.diagnostics) {
      stdout.writeln(
        '${diagnostic.severity.name.toUpperCase()} ${diagnostic.code} ${diagnostic.path}',
      );
    }
    stdout.writeln(
      'CURATION ${report.isValid ? 'VALID' : 'INVALID'} '
      'errors=${report.errorCount} warnings=${report.warningCount}',
    );
    if (!report.isValid) exitCode = 1;
  } on FileSystemException {
    stderr.writeln('ERROR file.unavailable /');
    exitCode = 66;
  } on FormatException {
    stderr.writeln('ERROR schema.definition_invalid /');
    exitCode = 65;
  } on TypeError {
    stderr.writeln('ERROR schema.definition_invalid /');
    exitCode = 65;
  }
}

void _usage() {
  stderr.writeln('ERROR arguments.invalid /');
  stderr.writeln(
    'Usage: dart run bin/validate_nutrient_curation.dart '
    '--schema <schema.json> --ledger <ledger.json> '
    '--source-selection <selection.json> [--allow-test-fixtures]',
  );
  exitCode = 64;
}
