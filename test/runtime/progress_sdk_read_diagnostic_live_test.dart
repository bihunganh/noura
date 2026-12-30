import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/progress_r0_runner.dart' show R0Credential;
import 'support/progress_sdk_read_runner.dart' show SrScope, srCases, srCheck;
import 'support/progress_sdk_read_diagnostic_runner.dart';

void main() {
  test(
    'M3 separate SDK context diagnostic guarded18 opt-in',
    () async {
      final env = Platform.environment, started = DateTime.now().toUtc();
      var claimed = false, success = false;
      final root = Directory(env['NOURA_SRD_OUTPUT']!);
      final wrapper = env['NOURA_SRD_WRAPPER']!;
      Map<String, dynamic> result = {};
      try {
        srCheck(env['NOURA_SRD_M2_IDLE'] == 'confirmed');
        // Parent checks permit/pins/fresh metadata/claim before any marker or secret read.
        final args = [
          '-B',
          'tools/progress_runtime/sdk_read_diagnostic_runner.py',
          '--wrapper',
          wrapper,
          '--preflight',
          env['NOURA_SRD_PREFLIGHT']!,
          '--claim',
          '${root.path}/claim.json',
        ];
        final preauth = await Process.run('C:/Python314/python.exe', [
          ...args,
          '--preauth-check',
        ]);
        srCheck(preauth.exitCode == 0);
        final w = jsonDecode(await File(wrapper).readAsString()) as Map;
        final expected = Directory(
          '${env['LOCALAPPDATA']}/NouraAI/validation/m3-sdk-read-diagnostic-live/${w['run_id']}',
        );
        srCheck(
          await root.resolveSymbolicLinks() ==
              await expected.resolveSymbolicLinks(),
        );
        final claim = jsonDecode(
          await File('${root.path}/claim.json').readAsString(),
        );
        result = {
          'status': 'STOPPED_NOT_PASS_SDK_READ',
          'evidence_kind': 'LIVE_SDK_READ_DIAGNOSTIC_HTTP',
          'cases': {for (final c in srCases) c: 'NOT_RUN'},
          'request_trace': <Map<String, dynamic>>[],
          'context_diagnostics': <Map<String, dynamic>>[],
          'cleanup': {
            for (final role in ['A', 'B']) role: 'NOT_ATTEMPTED_UNVERIFIED',
          },
          'stage': 'ENTRY',
          'reason': 'STOPPED_REDACTED',
          'flutter_write_gate': false,
          'pending_writes': 0,
          'storage_operations': 0,
          'old_expired_attempt_retired': false,
          'run_id': w['run_id'],
          'wrapper_sha256': claim['wrapper_sha256'],
        };
        final marker = File('${root.path}/started.json');
        await marker.create(exclusive: true);
        final handle = await marker.open(mode: FileMode.writeOnly);
        try {
          await handle.writeString(
            jsonEncode({
              'run_id': w['run_id'],
              'pid': pid,
              'status': 'ENTRY_STARTED_DO_NOT_REPEAT',
            }),
          );
          await handle.flush();
        } finally {
          await handle.close();
        }
        claimed = true;
        final check = await Process.run('C:/Python314/python.exe', [
          ...args,
          '--child-check',
          '--child-pid',
          '$pid',
        ]);
        srCheck(check.exitCode == 0);
        final scope = SrScope(
          jsonDecode(
                await File(
                  'docs/m3/PROGRESS_M3_SDK_READ_DIAGNOSTIC_SCOPE_20261207.json',
                ).readAsString(),
              )
              as Map<String, dynamic>,
        );
        result = {
          ...await ProgressSdkReadDiagnosticRunner(
            scope: scope,
            publicKey: env['NOURA_SRD_PUBLIC_KEY']!,
          ).run({
            for (final role in ['A', 'B'])
              role: R0Credential(
                env['NOURA_SRD_${role}_EMAIL']!,
                env['NOURA_SRD_${role}_PASSWORD']!,
              ),
          }),
          'run_id': w['run_id'],
          'wrapper_sha256': claim['wrapper_sha256'],
        };
        success = result['status'] == 'AWAITING_ADMIN_POSTFLIGHT';
      } catch (_) {
        /* No raw exception/type/stack or credential-bearing text. */
      } finally {
        if (claimed) {
          final file = File('${root.path}/result.json');
          await file.create(exclusive: true);
          final handle = await file.open(mode: FileMode.writeOnly);
          try {
            await handle.writeString(
              jsonEncode({
                ...result,
                'started_at': started.toIso8601String(),
                'finished_at': DateTime.now().toUtc().toIso8601String(),
              }),
            );
            await handle.flush();
          } finally {
            await handle.close();
          }
        }
      }
      expect(
        success,
        true,
        reason:
            'SDK diagnostic stopped; preserve claim/result. Admin postflight required. Do NOT rerun.',
      );
    },
    skip: Platform.environment['NOURA_SDK_READ_DIAGNOSTIC_LIVE'] != 'approved',
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
