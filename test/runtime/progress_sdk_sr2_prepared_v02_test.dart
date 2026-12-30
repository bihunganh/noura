import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';

import 'support/progress_r0_runner.dart' show R0Credential;
import 'support/progress_sdk_sr2_runner_v02.dart';
import 'support/progress_sr2_admission_v02.dart';
import 'support/progress_sr2_journal_v02.dart';

void main() {
  test(
    'M3 SR2v2 prepared22 owner-start-file required',
    () async {
      final package =
          jsonDecode(
                await File(
                  'docs/m3/PROGRESS_M3_SR2_ACTIVATION_PACKAGE_20261207.json',
                ).readAsString(),
              )
              as Map;
      final run = package['planned_run_id'] as String;
      final root = Directory(
        '${Platform.environment['LOCALAPPDATA']}/NouraAI/validation/m3-sdk-sr2-v2/$run',
      );
      var success = false;
      var claimed = false;
      Map<String, dynamic> result = {'status': 'PREAUTH_STOPPED_REDACTED'};
      try {
        srCheck(Platform.environment['NOURA_SR2V2_RUN'] == run);
        final marker = File('${root.path}/started.json');
        await marker.create(exclusive: true);
        final out = await marker.open(mode: FileMode.writeOnly);
        try {
          await out.writeString(
            jsonEncode({
              'kind': 'SR2V2_CHILD_STARTED',
              'run_id': run,
              'pid': pid,
            }),
          );
          await out.flush();
        } finally {
          await out.close();
        }
        claimed = true;
        // Python stdout is a private subprocess pipe. Flutter stdout/stderr are
        // discarded by parent; no credentials in arguments/environment/files.
        final private = await Process.run(
          'C:/Python314/python.exe',
          [
            '-B',
            'tools/progress_runtime/sr2_activation_v2.py',
            '--credential-feed',
          ],
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        srCheck(private.exitCode == 0);
        final frame =
            jsonDecode(private.stdout as String) as Map<String, dynamic>;
        final admission = Sr2Admission.fromBroker(
          frame['admission'] as Map<String, dynamic>,
        );
        final fields = frame['credentials'] as Map<String, dynamic>;
        srCheck(
          frame['run_id'] == run &&
              fields.keys.toSet().containsAll(['public_key', 'A', 'B']),
        );
        final scope = SrScope(
          jsonDecode(
                await File(
                  'docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json',
                ).readAsString(),
              )
              as Map<String, dynamic>,
        );
        final journal = Sr2SdkJournal.fromBroker(
          admission,
          scope.json['namespace'] as Object,
          scope.json['owners'] as Object,
        );
        result =
            await ProgressSdkSr2Runner.fromBroker(
              scope: scope,
              config: SupabaseConfig(
                url: admission.endpoint.toString(),
                publishableKey: fields['public_key'] as String,
              ),
              journal: journal,
            ).run({
              for (final role in ['A', 'B'])
                role: R0Credential(
                  fields[role]['email'] as String,
                  fields[role]['password'] as String,
                ),
            });
        result = {...result, 'run_id': run, 'journal': journal.summary};
        success = result['status'] == 'AWAITING_ADMIN_POSTFLIGHT';
        fields.clear();
        frame.clear();
      } catch (_) {
        result = {'status': 'STOPPED_REDACTED', 'run_id': run};
      } finally {
        if (claimed) {
          final file = File('${root.path}/child-result.json');
          await file.create(exclusive: true);
          final out = await file.open(mode: FileMode.writeOnly);
          try {
            await out.writeString(jsonEncode(result));
            await out.flush();
          } finally {
            await out.close();
          }
        }
      }
      expect(
        success,
        true,
        reason:
            'SR2v2 stopped. Preserve evidence; admin postflight required. No retry.',
      );
    },
    skip:
        Platform.environment['NOURA_SR2V2_ENTRY'] !=
        'owner-start-file-required',
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
