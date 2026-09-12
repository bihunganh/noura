import 'dart:io';
import 'dart:convert';

import 'package:noura_food_catalog/food_catalog.dart';

void main(List<String> arguments) {
  const defaultPath = '../../data/food_catalog/manifest.v1.json';
  const schemaPath = '../../data/food_catalog/manifest.v1.schema.json';
  const rulesPath = 'vendor/postgresql/unaccent.rules';
  final allowTestFixtures = arguments.contains('--allow-test-fixtures');
  final paths = arguments
      .where((argument) => !argument.startsWith('--'))
      .toList();
  if (paths.length > 1 ||
      arguments.any(
        (argument) =>
            argument.startsWith('--') && argument != '--allow-test-fixtures',
      )) {
    stderr.writeln(
      'Usage: dart run bin/validate_food_catalog.dart '
      '[--allow-test-fixtures] [manifest.json]',
    );
    exitCode = 64;
    return;
  }

  final path = paths.singleOrNull ?? defaultPath;
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('ERROR file.not_found $path Manifest file does not exist.');
    exitCode = 66;
    return;
  }

  final schema = (jsonDecode(File(schemaPath).readAsStringSync()) as Map)
      .cast<String, Object?>();
  final normalizer = PostgresFoodNormalizer.fromPinnedRules(
    File(rulesPath).readAsStringSync(),
  );
  final report = FoodCatalogValidator(
    schema: schema,
    normalizer: normalizer,
    allowTestFixtures: allowTestFixtures,
  ).validateJson(file.readAsStringSync());

  for (final diagnostic in report.diagnostics) {
    final severity = diagnostic.severity.name.toUpperCase();
    stdout.writeln('$severity ${diagnostic.code} ${diagnostic.path}');
  }
  for (final entry in report.coverage.entries) {
    stdout.writeln('COVERAGE ${entry.key} ${entry.value}');
  }
  stdout.writeln(
    'STRUCTURE ${report.structurallyValid ? 'VALID' : 'INVALID'} '
    'errors=${report.errorCount} warnings=${report.warningCount}',
  );
  stdout.writeln('RELEASE ${report.releaseReady ? 'READY' : 'NOT_READY'}');
  if (!report.structurallyValid ||
      ((report.catalogStatus == 'approved' ||
              report.catalogStatus == 'import_ready') &&
          !report.releaseReady)) {
    exitCode = 1;
  }
}
