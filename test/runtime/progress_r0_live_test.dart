import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/progress_r0_runner.dart';

/// Opt-in only. The approved scope is frozen; the normal full suite SKIPS this.
/// No Auth test is attempted by simply importing this file or running --check.
void main() {
  test(
    'M3 R0 BASIC real JWT read-only diagnostic',
    () async {
      final env = Platform.environment;
      final started = DateTime.now().toUtc();
      final output = Directory(env['NOURA_R0_OUTPUT']!);
      Map<String, dynamic> result = {
        'status': 'PREAUTH_STOPPED_NOT_PASS_R0',
        'evidence_scope': 'LIVE_JWT_POSTGREST_R0_BASIC',
      };
      var succeeded = false;
      var entryClaimed = false;
      try {
        if (env['NOURA_R0_M2_IDLE'] != 'confirmed') throw const R0Failure();
        final manifestFile = env['NOURA_R0_MANIFEST']!;
        final manifest =
            jsonDecode(await File(manifestFile).readAsString())
                as Map<String, dynamic>;
        if (env['NOURA_R0_RUN_ID'] != manifest['run_id']) {
          throw const R0Failure();
        }
        if (await File('${output.path}/result.json').exists()) {
          throw const R0Failure();
        }
        // Revalidate package hashes, metadata freshness and one-shot marker before
        // creating any SDK client. This process never fetches an admin credential.
        final check = await Process.run('python', [
          '-B',
          'tools/progress_runtime/r0_runner.py',
          '--check',
          '--manifest',
          manifestFile,
          '--preflight',
          env['NOURA_R0_PREFLIGHT']!,
          '--claim',
          '${output.path}/claim.json',
        ]);
        if (check.exitCode != 0) throw const R0Failure();
        final expected = Directory(
          '${env['LOCALAPPDATA']}/NouraAI/validation/m3-r0-live/${manifest['run_id']}',
        );
        if (await output.resolveSymbolicLinks() !=
            await expected.resolveSymbolicLinks()) {
          throw const R0Failure();
        }
        await claimR0Entry(output, manifest['run_id'] as String);
        entryClaimed = true;
        final scope = R0Scope(
          jsonDecode(
                await File(manifest['scope_file'] as String).readAsString(),
              )
              as Map<String, dynamic>,
        );
        final runner = ProgressR0Runner(
          scope: scope,
          publishableKey: env['NOURA_R0_PUBLIC_KEY']!,
        );
        result = await runner.run({
          for (final role in ['A', 'B'])
            role: R0Credential(
              env['NOURA_R0_${role}_EMAIL']!,
              env['NOURA_R0_${role}_PASSWORD']!,
            ),
        });
        succeeded = result['status'] == 'AWAITING_ADMIN_POSTFLIGHT';
      } catch (_) {
        /* No raw SDK/HTTP/parser exception, email or secret in output. */
      } finally {
        result = {
          ...result,
          'started_at': started.toIso8601String(),
          'finished_at': DateTime.now().toUtc().toIso8601String(),
        };
        if (entryClaimed) {
          final file = File('${output.path}/result.json');
          // Never overwrite earlier evidence or repeat a claim after a failure.
          await file.create(exclusive: true);
          final handle = await file.open(mode: FileMode.writeOnly);
          try {
            await handle.writeString('${jsonEncode(result)}\n');
            await handle.flush();
          } finally {
            await handle.close();
          }
        }
      }
      expect(
        succeeded,
        true,
        reason:
            'R0 stopped; see sanitized result and retain claim. No automatic retry.',
      );
    },
    skip: Platform.environment['NOURA_PROGRESS_R0_LIVE'] != 'approved',
    timeout: const Timeout(Duration(minutes: 21)),
  );
}
