import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/progress_issued_time_b2_retry1_runner.dart';
import 'support/progress_issued_time_observation.dart';
import 'support/progress_r0_runner.dart' show R0Credential;

void main() {
  test(
    'B2 A-only production context timing - explicit approved one-shot only',
    () async {
      final env = Platform.environment;
      issuedNeed(env['NOURA_B2R1_M2_IDLE'] == 'confirmed');
      final directory = env['NOURA_B2R1_OUTPUT']!;
      // No credential/key read and no SDK client before both authoritative checks.
      final permit = await acquireIssuedTimeB2Permit(
        capsule: env['NOURA_B2R1_CAPSULE']!,
        preflight: env['NOURA_B2R1_PREFLIGHT']!,
        directory: directory,
      );
      final runner = ProgressIssuedTimeB2Runner.production(
        permit: permit,
        publicKey: env['NOURA_B2R1_PUBLIC_KEY']!,
      );
      final credential = R0Credential(
        env['NOURA_B2R1_A_EMAIL']!,
        env['NOURA_B2R1_A_PASSWORD']!,
      );
      final result = await runner.run(credential);
      final file = File('$directory/result.json');
      await file.create(exclusive: true);
      await file.writeAsString(
        jsonEncode({
          'payload': result,
          'run_id': permit.runId,
          'packet_sha256': permit.packetSha256,
          'child_pid': pid,
        }),
        flush: true,
      );
      // Rejection is review evidence, never an implicit SDK-read or M3 PASS.
      if (result['unresolved_call'] == true || result['reason'] != 'NONE') {
        throw const IssuedTimeFailure();
      }
    },
    skip: Platform.environment['NOURA_ISSUED_B2R1_LIVE'] != 'approved',
  );
}
