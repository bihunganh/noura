import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/data/supabase_authentication_gateway.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const sidA = '10000000-0000-0000-0000-000000000001';
const sidB = '10000000-0000-0000-0000-000000000002';
String jwt(
  String owner,
  String sid,
  DateTime expiry, {
  int revision = 0,
  Map<String, Object?>? claims,
}) {
  String encode(Object value) =>
      base64Url.encode(utf8.encode(jsonEncode(value))).replaceAll('=', '');
  return '${encode({'alg': 'HS256', 'typ': 'JWT'})}.${encode(claims ?? {'sub': owner, 'session_id': sid, 'exp': expiry.millisecondsSinceEpoch ~/ 1000, 'revision': revision})}.synthetic-signature';
}

Future<void> drain() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late DateTime now;
  SupabaseWorkoutSessionSource? source;
  Map<String, Object?>? refreshResponse;
  var requests = 0;
  var clientDisposed = false;

  Future<void> install(
    String owner,
    String sid, {
    String? token,
    DateTime? expiry,
    int revision = 0,
  }) => client.auth.setInitialSession(
    jsonEncode({
      'access_token':
          token ??
          jwt(
            owner,
            sid,
            expiry ?? now.add(const Duration(hours: 1)),
            revision: revision,
          ),
      'refresh_token': 'synthetic-refresh',
      'token_type': 'bearer',
      'user': {'id': owner},
    }),
  );

  setUp(() async {
    now = DateTime.now().toUtc();
    source = null;
    requests = 0;
    clientDisposed = false;
    refreshResponse = null;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      requests++;
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path.endsWith('/logout')) {
        request.response.statusCode = 204;
      } else if (request.uri.path.endsWith('/token')) {
        request.response.write(
          jsonEncode(refreshResponse ?? {'invalid': 'synthetic auth response'}),
        );
      } else if (request.uri.path.endsWith('/user')) {
        request.response.write(jsonEncode({'id': 'A'}));
      } else {
        request.response.statusCode = 404;
      }
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'synthetic-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
  });
  tearDown(() async {
    source?.dispose();
    if (!clientDisposed) await client.dispose();
    await server.close(force: true);
  });

  test(
    'late SDK mount gets current binding without replay resetting it',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final identity = source!.identity!;
      var changes = 0;
      source!.addListener(() => changes++);
      await drain();
      expect(identical(source!.identity, identity), isTrue);
      expect(source!.phase, WorkoutSdkSessionPhase.ready);
      expect(changes, 0);
      expect(requests, 0);
    },
  );

  test(
    'real SDK refresh preserves binding but captured request keeps original token',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final identity = source!.identity!;
      final old = source!.capture(identity);
      final originalToken = old.accessToken;
      final refreshed = jwt(
        'A',
        sidA,
        now.add(const Duration(hours: 2)),
        revision: 1,
      );
      refreshResponse = {
        'access_token': refreshed,
        'token_type': 'bearer',
        'refresh_token': 'synthetic-new-refresh',
        'user': {'id': 'A'},
      };
      await client.auth.refreshSession();
      await drain();
      expect(identical(source!.identity, identity), isTrue);
      expect(old.isCurrent, isTrue);
      expect(old.accessToken, originalToken);
      expect(source!.capture(identity).accessToken, refreshed);
      expect(requests, 1);
    },
  );

  test(
    'old request expires independently after refreshed SDK token extends session',
    () async {
      await install('A', sidA, expiry: now.add(const Duration(minutes: 5)));
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final identity = source!.identity!;
      final old = source!.capture(identity);
      await install(
        'A',
        sidA,
        expiry: now.add(const Duration(hours: 1)),
        revision: 1,
      );
      await drain();
      now = now.add(const Duration(minutes: 6));
      expect(old.isCurrent, isFalse);
      expect(() => old.accessToken, throwsStateError);
      expect(identical(source!.identity, identity), isTrue);
      expect(source!.capture(identity).isCurrent, isTrue);
    },
  );

  test('same owner with new session ID invalidates old binding', () async {
    await install('A', sidA);
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await drain();
    final old = source!.identity!;
    final lease = source!.capture(old);
    await install('A', sidB);
    // Capture rechecks SDK state even before its asynchronous event is delivered.
    expect(() => source!.capture(old), throwsStateError);
    await drain();
    expect(identical(source!.identity, old), isFalse);
    expect(lease.isCurrent, isFalse);
  });

  test(
    'A-B-A and queued SDK events cannot restore old request identity',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final old = source!.identity!;
      await install('B', sidB);
      await drain();
      expect(source!.identity!.ownerId, 'B');
      await install('A', sidA);
      await drain();
      expect(source!.identity!.ownerId, 'A');
      expect(identical(old, source!.identity), isFalse);
      expect(() => source!.capture(old), throwsStateError);
    },
  );

  test(
    'rapid queued sessions use current SDK snapshot rather than obsolete event payload',
    () async {
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final a = install('A', sidA);
      final b = install('B', sidB);
      await Future.wait([a, b]);
      await drain();
      expect(source!.identity!.ownerId, 'B');
    },
  );

  test(
    'explicit SDK signout clears identity and never resurrects an old lease',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final old = source!.identity!;
      final lease = source!.capture(old);
      await client.auth.signOut();
      await drain();
      expect(source!.identity, isNull);
      expect(source!.phase, WorkoutSdkSessionPhase.locked);
      expect(lease.isCurrent, isFalse);
      await install('A', sidA);
      await drain();
      expect(identical(source!.identity, old), isFalse);
    },
  );

  test('expiry without an SDK event blocks the lease and source', () async {
    await install('A', sidA);
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await drain();
    final lease = source!.capture(source!.identity!);
    now = now.add(const Duration(hours: 2));
    expect(lease.isCurrent, isFalse);
    expect(source!.identity, isNull);
    expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
  });

  final invalid = <String, Map<String, Object?>>{
    'missing session ID': {'sub': 'A', 'exp': 4102444800},
    'bad session ID': {
      'sub': 'A',
      'session_id': 'not-a-uuid',
      'exp': 4102444800,
    },
    'different subject': {'sub': 'B', 'session_id': sidA, 'exp': 4102444800},
    'noninteger expiry': {'sub': 'A', 'session_id': sidA, 'exp': 4102444800.5},
    'expired': {'sub': 'A', 'session_id': sidA, 'exp': 1},
    'expiry overflow': {'sub': 'A', 'session_id': sidA, 'exp': 999999999999999},
  };
  for (final entry in invalid.entries) {
    test('malformed claims fail closed: ${entry.key}', () async {
      await install('A', sidA, token: jwt('A', sidA, now, claims: entry.value));
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      expect(source!.identity, isNull);
      expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
      expect(
        () => source!.capture(const WorkoutIdentity('A', 'caller-selected')),
        throwsStateError,
      );
    });
  }

  test(
    'opaque/malformed credentials are not accepted or printed by adapter errors',
    () async {
      for (final token in [
        'PRIVATE_SYNTHETIC',
        'a.bad.signature',
        '${'a' * 16385}.b.c',
      ]) {
        await install('A', sidA, token: token);
        source = SupabaseWorkoutSessionSource(client, clock: () => now);
        await drain();
        expect(source!.identity, isNull);
        try {
          source!.capture(const WorkoutIdentity('A', 'wrong'));
          fail('must reject');
        } on StateError catch (error) {
          expect(error.toString(), isNot(contains('PRIVATE')));
        }
        source!.dispose();
        source = null;
      }
    },
  );

  test(
    'SDK stream error locks binding until explicit recheck and keeps old lease invalid',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final lease = source!.capture(source!.identity!);
      refreshResponse = {
        'access_token': 'synthetic-bad-response',
        'token_type': 'bearer',
        'user': false,
      };
      await expectLater(client.auth.refreshSession(), throwsA(anything));
      await drain();
      expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
      expect(lease.isCurrent, isFalse);
      source!.recheck();
      expect(source!.phase, WorkoutSdkSessionPhase.ready);
      expect(lease.isCurrent, isFalse);
    },
  );

  test('SDK password-recovery flow stays blocked across recheck', () async {
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await drain();
    final token = jwt('A', sidA, now.add(const Duration(hours: 1)));
    await client.auth.getSessionFromUrl(
      Uri.parse(
        'http://localhost/#access_token=$token&refresh_token=synthetic-refresh&expires_in=3600&token_type=bearer&type=recovery',
      ),
    );
    await drain();
    expect(source!.identity, isNull);
    expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
    source!.recheck();
    expect(source!.identity, isNull);
    await install('A', sidB);
    await drain();
    expect(source!.identity, isNotNull);
  });

  test(
    'mounting source never re-emits existing shared authentication gateway event',
    () async {
      await install('A', sidA);
      final gateway = SupabaseAuthenticationGateway(client);
      var events = 0;
      final subscription = gateway.sessionChanges.listen((_) {
        events++;
      });
      await drain();
      final before = events;
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      await drain();
      expect(events, before);
      expect(requests, 0);
      await subscription.cancel();
    },
  );

  test('closed SDK stream cannot be reopened by local recheck', () async {
    await install('A', sidA);
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    await drain();
    final lease = source!.capture(source!.identity!);
    await client.dispose();
    clientDisposed = true;
    await drain();
    expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
    source!.recheck();
    expect(source!.identity, isNull);
    expect(lease.isCurrent, isFalse);
  });

  test(
    'identity key contains no credentials; foreign bindings and disposal invalidate captures',
    () async {
      await install('A', sidA);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      final identity = source!.identity!,
          lease = source!.capture(source!.identity!);
      expect(identity.sessionKey, hasLength(32));
      expect(identity.sessionKey, isNot(contains('synthetic')));
      expect(identity.sessionKey, isNot(contains(sidA)));
      expect(
        () => source!.capture(
          WorkoutIdentity(identity.ownerId, identity.sessionKey),
        ),
        throwsStateError,
      );
      source!.dispose();
      source = null;
      expect(lease.isCurrent, isFalse);
      expect(() => lease.accessToken, throwsStateError);
      expect(client.auth.currentSession, isNotNull);
    },
  );

  test('cold source never grants binding before matching SDK replay', () async {
    await install('A', sidA);
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    expect(source!.identity, isNull);
    source!.recheck();
    expect(source!.identity, isNull);
    await drain();
    expect(source!.phase, WorkoutSdkSessionPhase.ready);
  });

  test('late mount during password recovery has no ready-state flash', () async {
    final token = jwt('A', sidA, now.add(const Duration(hours: 1)));
    await client.auth.getSessionFromUrl(
      Uri.parse(
        'http://localhost/#access_token=$token&refresh_token=synthetic-refresh&expires_in=3600&token_type=bearer&type=recovery',
      ),
    );
    source = SupabaseWorkoutSessionSource(client, clock: () => now);
    final observed = <WorkoutSdkSessionPhase>[source!.phase];
    source!.addListener(() => observed.add(source!.phase));
    await drain();
    expect(source!.identity, isNull);
    expect(observed, isNot(contains(WorkoutSdkSessionPhase.ready)));
  });

  test(
    'expiry timer invalidates an idle binding without reads or new SDK events',
    () async {
      final expiry = DateTime.utc(2030, 1, 1);
      now = expiry.subtract(const Duration(milliseconds: 10));
      await install('A', sidA, expiry: expiry);
      source = SupabaseWorkoutSessionSource(client, clock: () => now);
      await drain();
      expect(source!.identity, isNotNull);
      now = expiry;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(source!.identity, isNull);
      expect(source!.phase, WorkoutSdkSessionPhase.unavailable);
    },
  );
}
