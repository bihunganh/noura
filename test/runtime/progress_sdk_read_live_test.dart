import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/progress_r0_runner.dart' show R0Credential;
import 'support/progress_sdk_read_runner.dart';

void main() {
  test(
    'M3 SR guarded real SDK read-only18 opt-in',
    () async {
      final env = Platform.environment, started = DateTime.now().toUtc();
      var claimed = false, success = false;
      Map<String, dynamic> result = {'status': 'PREAUTH_STOPPED_NOT_PASS'};
      final root = Directory(env['NOURA_SR_OUTPUT']!);
      final wrapper = env['NOURA_SR_WRAPPER']!;
      try {
        srCheck(env['NOURA_SR_M2_IDLE'] == 'confirmed');
        final w =
            jsonDecode(await File(wrapper).readAsString())
                as Map<String, dynamic>;
        final expected = Directory(
          '${env['LOCALAPPDATA']}/NouraAI/validation/m3-sdk-read-live/${w['run_id']}',
        );
        srCheck(
          await root.resolveSymbolicLinks() ==
              await expected.resolveSymbolicLinks(),
        );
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
          '-B',
          'tools/progress_runtime/sdk_read_runner.py',
          '--wrapper',
          wrapper,
          '--child-check',
          '--preflight',
          env['NOURA_SR_PREFLIGHT']!,
          '--claim',
          '${root.path}/claim.json',
          '--child-pid',
          '$pid',
        ]);
        srCheck(check.exitCode == 0);
        final scope = SrScope(
          jsonDecode(
                await File(
                  'docs/m3/PROGRESS_M3_SDK_READ_SCOPE_20261207.json',
                ).readAsString(),
              )
              as Map<String, dynamic>,
        );
        result =
            await ProgressSdkReadRunner(
              scope: scope,
              publicKey: env['NOURA_SR_PUBLIC_KEY']!,
            ).run({
              for (final role in ['A', 'B'])
                role: R0Credential(
                  env['NOURA_SR_${role}_EMAIL']!,
                  env['NOURA_SR_${role}_PASSWORD']!,
                ),
            });
        result.addAll({
          'run_id': w['run_id'],
          'wrapper_sha256': jsonDecode(
            await File('${root.path}/claim.json').readAsString(),
          )['wrapper_sha256'],
        });
        success = result['status'] == 'AWAITING_ADMIN_POSTFLIGHT';
      } catch (_) {
        /* Never format credential-bearing errors. */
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
            'SDK reader stopped; preserve claim/result. Admin postflight required. Do NOT rerun.',
      );
    },
    skip: Platform.environment['NOURA_SDK_READ_LIVE'] != 'approved',
    timeout: const Timeout(Duration(minutes: 12)),
  );
}
