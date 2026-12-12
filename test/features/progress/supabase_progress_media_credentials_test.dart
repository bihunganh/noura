import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/data/progress_media_http.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/data/supabase_progress_media_credentials.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../workout/supabase_workout_session_source_test.dart' as sdk;

const owner = '618d36e7-fbef-4ae2-91f4-48f05e3e9a1e';
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseProgressSessionSource source;
  late SupabaseProgressMediaCredentials credentials;
  var requests = 0;
  Future<void> install({
    String issuer = '$progressMediaOrigin/auth/v1',
    int revision = 0,
    String sid = sdk.sidA,
  }) async {
    final token = sdk.jwt(
      owner,
      sid,
      DateTime.now().toUtc().add(const Duration(hours: 1)),
      claims: {
        'sub': owner,
        'session_id': sid,
        'exp':
            DateTime.now()
                .toUtc()
                .add(const Duration(hours: 1))
                .millisecondsSinceEpoch ~/
            1000,
        'iss': issuer,
        'aud': 'authenticated',
        'role': 'authenticated',
        'is_anonymous': false,
        'revision': revision,
      },
    );
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': token,
        'refresh_token': 'synthetic',
        'token_type': 'bearer',
        'user': {'id': owner},
      }),
    );
    await sdk.drain();
  }

  setUp(() async {
    requests = 0;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      request.response.statusCode = 500;
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'sb_publishable_synthetic',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install();
    source = SupabaseProgressSessionSource(client);
    await sdk.drain();
    credentials = SupabaseProgressMediaCredentials(
      client: client,
      source: source,
    );
  });
  tearDown(() async {
    source.dispose();
    await client.dispose();
    await server.close(force: true);
    expect(requests, 0);
  });
  test(
    'capture existing SDK scope without Auth/refresh; token replacement invalidates lease',
    () async {
      final scope = source.scope!;
      final lease = credentials.capture(scope);
      expect(lease.isCurrent(), isTrue);
      expect(lease.toString(), 'ProgressMediaLease(redacted)');
      await install(revision: 1);
      expect(lease.isCurrent(), isFalse);
      expect(credentials.capture(source.scope!).isCurrent(), isTrue);
      await install(sid: sdk.sidB, revision: 2);
      expect(
        () => credentials.capture(scope),
        throwsA(isA<ProgressMediaFailure>()),
      );
      expect(credentials.capture(source.scope!).isCurrent(), isTrue);
    },
  );
  test(
    'forged lifecycle scope and wrong project issuer cannot capture bearer',
    () async {
      expect(
        () => credentials.capture(
          ProgressSessionScope(ownerId: owner, isCurrent: () => true),
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
      await install(issuer: 'https://evil.invalid/auth/v1');
      expect(
        () => credentials.capture(source.scope!),
        throwsA(isA<ProgressMediaFailure>()),
      );
    },
  );
  test(
    'native HTTP port rejects alternate origin and canceled request before network',
    () async {
      final http = createProgressMediaHttp();
      final cancel = ProgressMediaCancellation();
      await expectLater(
        http.post(
          uri: Uri.parse('https://evil.invalid'),
          headers: {},
          body: '{}',
          cancellation: cancel,
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
      cancel.cancel();
      await expectLater(
        http.post(
          uri: Uri.parse(
            '$progressMediaOrigin/functions/v1/progress-media/read',
          ),
          headers: {},
          body: '{}',
          cancellation: cancel,
        ),
        throwsA(isA<ProgressMediaFailure>()),
      );
    },
  );
}
