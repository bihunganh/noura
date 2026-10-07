import 'dart:convert';
import 'dart:io';

import 'package:noura_food_catalog/food_catalog.dart';

const _requiredFlags = {
  '--candidate',
  '--source-selection',
  '--candidate-schema',
  '--source-schema',
  '--recipe-schema',
  '--manufacturer-schema',
};
const _optionalFlags = {
  '--recipe',
  '--manufacturer',
  '--survey-approval-artifact',
  '--survey-approval-repository-path',
};

void main(List<String> arguments) {
  final allowed = {..._requiredFlags, ..._optionalFlags};
  final values = <String, String>{};
  for (var i = 0; i < arguments.length; i += 2) {
    if (i + 1 >= arguments.length ||
        !allowed.contains(arguments[i]) ||
        values.containsKey(arguments[i]) ||
        arguments[i + 1].isEmpty ||
        arguments[i + 1].startsWith('--')) {
      _usage();
      exitCode = 64;
      return;
    }
    values[arguments[i]] = arguments[i + 1];
  }
  if (!_requiredFlags.every(values.containsKey) ||
      values.containsKey('--survey-approval-artifact') !=
          values.containsKey('--survey-approval-repository-path')) {
    _usage();
    exitCode = 64;
    return;
  }

  String read(String flag) => File(values[flag]!).readAsStringSync();
  try {
    final candidate = read('--candidate');
    final selection = read('--source-selection');
    final schemas = {
      'candidate': read('--candidate-schema'),
      'source': read('--source-schema'),
      'recipe': read('--recipe-schema'),
      'manufacturer': read('--manufacturer-schema'),
    };
    String? family;
    try {
      final decoded = jsonDecode(selection);
      if (decoded is Map && decoded['source'] is Map) {
        family = (decoded['source'] as Map)['family'] as String?;
      }
    } on FormatException {
      // The reusable validator reports malformed JSON as a validation error.
    } on TypeError {
      // A malformed source shape is likewise handled by schema validation.
    }
    if ((family == 'noura_recipe' && !values.containsKey('--recipe')) ||
        (family == 'manufacturer_label' &&
            !values.containsKey('--manufacturer')) ||
        (family == 'usda_survey_fndds' &&
            !values.containsKey('--survey-approval-artifact'))) {
      _usage();
      exitCode = 64;
      return;
    }
    final artifactPath = values['--survey-approval-repository-path'];
    final report = const ExpansionResearchContractValidator().validate(
      candidateDocuments: [candidate],
      sourceSelectionDocuments: [selection],
      schemaDocuments: schemas,
      recipeEvidenceDocuments: values.containsKey('--recipe')
          ? [read('--recipe')]
          : const [],
      manufacturerLabelDocuments: values.containsKey('--manufacturer')
          ? [read('--manufacturer')]
          : const [],
      surveyApprovalArtifacts: artifactPath == null
          ? const {}
          : {
              artifactPath: File(
                values['--survey-approval-artifact']!,
              ).readAsBytesSync(),
            },
    );
    for (final diagnostic in report.diagnostics) {
      stdout.writeln('ERROR ${diagnostic.code} ${diagnostic.path}');
    }
    stdout.writeln(report.isValid ? 'CONTRACT VALID' : 'CONTRACT INVALID');
    if (!report.isValid) exitCode = 1;
  } on FileSystemException {
    stderr.writeln('ERROR input.unreadable');
    exitCode = 1;
  }
}

void _usage() {
  stderr.writeln(
    'Usage: validate_expansion_research_contract '
    '--candidate PATH --source-selection PATH '
    '--candidate-schema PATH --source-schema PATH '
    '--recipe-schema PATH --manufacturer-schema PATH '
    '[--recipe PATH] [--manufacturer PATH] '
    '[--survey-approval-artifact PATH '
    '--survey-approval-repository-path REPO_RELATIVE_PATH]',
  );
}
