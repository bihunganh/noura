import 'dart:convert';
import 'dart:io';

import 'package:noura_food_catalog/src/expansion_source_screen.dart';

const _required = {'--candidate', '--pin-ledger', '--plan'};

Future<void> main(List<String> arguments) async {
  final values = <String, String>{};
  final archivePaths = <String>[];
  for (var i = 0; i < arguments.length; i += 2) {
    if (i + 1 >= arguments.length ||
        !arguments[i].startsWith('--') ||
        arguments[i + 1].isEmpty ||
        arguments[i + 1].startsWith('--')) {
      _usage();
      return;
    }
    final flag = arguments[i];
    if (flag == '--archive') {
      archivePaths.add(arguments[i + 1]);
    } else if (_required.contains(flag) && !values.containsKey(flag)) {
      values[flag] = arguments[i + 1];
    } else {
      _usage();
      return;
    }
  }
  if (!_required.every(values.containsKey) || archivePaths.isEmpty) {
    _usage();
    return;
  }
  try {
    Object? read(String flag) =>
        jsonDecode(File(values[flag]!).readAsStringSync());
    final archives = <String, File>{};
    for (final path in archivePaths) {
      final file = File(path).absolute;
      final name = file.uri.pathSegments.last;
      if (archives.containsKey(name)) {
        throw SourceScreenError('archive.duplicate_path', name);
      }
      archives[name] = file;
    }
    final report = await const ExpansionSourceScreen().inspect(
      candidates: (read('--candidate') as List).cast<Object?>(),
      plan: (read('--plan') as Map).cast<String, Object?>(),
      pinLedger: (read('--pin-ledger') as Map).cast<String, Object?>(),
      archives: archives,
    );
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
  } on SourceScreenError catch (error) {
    stderr.writeln('ERROR ${error.code}: ${error.detail}');
    exitCode = 1;
  } on FileSystemException catch (error) {
    stderr.writeln('ERROR file.unavailable: ${error.path ?? ''}');
    exitCode = 1;
  } on FormatException catch (error) {
    stderr.writeln('ERROR input.invalid_json: ${error.message}');
    exitCode = 1;
  } on ProcessException catch (error) {
    stderr.writeln('ERROR archive.extractor_unavailable: ${error.message}');
    exitCode = 1;
  }
}

void _usage() {
  stderr.writeln(
    'Usage: dart bin/screen_expansion_sources.dart '
    '--candidate FILE --pin-ledger FILE --plan FILE '
    '--archive PINNED_ZIP [--archive PINNED_ZIP ...]',
  );
  exitCode = 64;
}
