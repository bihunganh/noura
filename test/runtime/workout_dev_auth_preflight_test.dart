import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/workout_runtime_binding.dart';
import 'package:noura/features/profile/domain/nickname_validator.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Opt-in real Auth preflight. Credentials arrive only in process memory;
/// this test never logs them, invokes Workout writes, or creates profiles.
void main() {
  test(
    'D2 real SDK verifies dedicated A/B profiles before any Workout write',
    () async {
      final env = Platform.environment;
      final directory = Directory(env['NOURA_M2_RUN_DIR']!);
      final configJson =
          jsonDecode(
                await File(
                  '${directory.path}/client-config.json',
                ).readAsString(),
              )
              as Map<String, dynamic>;
      final config = SupabaseConfig(
        url: configJson['SUPABASE_URL'] as String,
        publishableKey: configJson['SUPABASE_PUBLISHABLE_KEY'] as String,
      );
      if (config.normalizedUrl != WorkoutRuntimeBinding.projectUrl ||
          !config.isValid) {
        throw StateError('Unapproved runtime target');
      }
      final results = <String, Object?>{};
      final clients = <SupabaseClient>[];
      var phase = 'initialization';
      try {
        for (final role in ['A', 'B']) {
          phase = 'sign_in_$role';
          final client = SupabaseClient(
            config.normalizedUrl,
            config.normalizedPublishableKey,
            authOptions: const AuthClientOptions(autoRefreshToken: false),
          );
          clients.add(client);
          try {
            await client.auth.signInWithPassword(
              email: env['NOURA_M2_${role}_EMAIL']!,
              password: env['NOURA_M2_${role}_PASSWORD']!,
            );
            phase = 'verify_profile_$role';
            final owner = (await client.auth.getUser()).user!.id;
            final row = await client
                .from('profiles')
                .select('id,nickname,onboarding_completed_at')
                .eq('id', owner)
                .single();
            final complete =
                row['id'] == owner &&
                row['onboarding_completed_at'] != null &&
                row['nickname'] is String &&
                NicknameValidator.isValid(row['nickname'] as String);
            final ownRows = await client
                .from('workout_sessions')
                .select('id')
                .limit(1);
            results[role] = {
              'owner_id': owner,
              'server_get_user_verified': true,
              'profile_complete': complete,
              'own_workout_empty': ownRows.isEmpty,
            };
          } catch (error) {
            results[role] = {
              'server_get_user_verified': false,
              'phase': phase,
              'failure_type': error.runtimeType.toString(),
              if (error is AuthException &&
                  RegExp(r'^[a-z_]{1,80}$').hasMatch(error.code ?? ''))
                'auth_code': error.code,
              if (error is AuthException &&
                  RegExp(r'^[0-9]{3}$').hasMatch(error.statusCode ?? ''))
                'http_status': error.statusCode,
            };
          }
        }
        final a = results['A'] as Map<String, Object?>;
        final b = results['B'] as Map<String, Object?>;
        if (env['NOURA_M2_AUTH_READONLY_ONLY'] == 'yes') {
          final authenticated = [
            a,
            b,
          ].every((r) => r['server_get_user_verified'] == true);
          await File('${directory.path}/auth-preflight.json').writeAsString(
            jsonEncode({
              'status': authenticated
                  ? 'PASS_READONLY_LOGIN_PROBE'
                  : 'BLOCKED_READONLY_LOGIN_PROBE',
              'accounts': results,
              'workout_mutations': 0,
              'binding_created': false,
            }),
          );
          if (!authenticated) {
            throw StateError(
              'One or more explicit candidate logins did not pass.',
            );
          }
          return;
        }
        phase = 'account_scope';
        final binding = WorkoutRuntimeBinding(
          config: config,
          runId: configJson['NOURA_WORKOUT_RUN_ID'] as String,
          ownerA: a['owner_id'] as String,
          ownerB: b['owner_id'] as String,
          timezoneIana: 'Asia/Ho_Chi_Minh',
          testUseConfirmed: true,
        );
        final ready = [a, b].every(
          (r) =>
              r['profile_complete'] == true && r['own_workout_empty'] == true,
        );
        await File('${directory.path}/auth-preflight.json').writeAsString(
          jsonEncode({
            'target_project': WorkoutRuntimeBinding.projectId,
            'observed_at': DateTime.now().toUtc().toIso8601String(),
            'status': ready
                ? 'PASS_AUTH_PREFLIGHT'
                : 'BLOCKED_PROFILE_OR_EXISTING_WORKOUT',
            'accounts': results,
            'workout_mutations': 0,
          }),
        );
        if (!ready) {
          throw StateError('Account profile/scope needs owner resolution');
        }
        final http = HttpClient();
        try {
          final request = await http.postUrl(
            Uri.parse('http://127.0.0.1:8895/binding'),
          );
          request.headers.contentType = ContentType.json;
          request.headers.set('Origin', 'http://127.0.0.1:8894');
          final bindingBytes = utf8.encode(jsonEncode(binding.toJson()));
          request.contentLength = bindingBytes.length;
          request.add(bindingBytes);
          final response = await request.close();
          await response.drain<void>();
          if (response.statusCode != 200 && response.statusCode != 201) {
            throw StateError('Immutable binding not acknowledged');
          }
        } finally {
          http.close(force: true);
        }
      } catch (error) {
        await File('${directory.path}/auth-preflight.json').writeAsString(
          jsonEncode({
            'status': 'BLOCKED_AUTH_PREFLIGHT',
            'phase': phase,
            'accounts': results,
            'workout_mutations': 0,
            'failure_type': error.runtimeType.toString(),
            if (error is AuthException &&
                RegExp(r'^[a-z_]{1,80}$').hasMatch(error.code ?? ''))
              'auth_code': error.code,
            if (error is AuthException &&
                RegExp(r'^[0-9]{3}$').hasMatch(error.statusCode ?? ''))
              'http_status': error.statusCode,
          }),
        );
        throw StateError(
          'D2 auth preflight did not pass; see sanitized result phase.',
        );
      } finally {
        for (final client in clients) {
          try {
            await client.auth.signOut(scope: SignOutScope.local);
          } catch (_) {
            // Do not replace safe evidence with a credential-bearing SDK error.
          }
          await client.dispose();
        }
      }
    },
    skip: Platform.environment['NOURA_M2_REAL_AUTH_PREFLIGHT'] != 'approved',
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
