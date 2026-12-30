import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'supabase_workout_session_source_test.dart' as sdk;
import 'supabase_workout_host_context_loader_test.dart' as context_fixtures;
import 'workout_server_preview_test.dart' as protocol;
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';

const owner = context_fixtures.owner;
Map<String, dynamic> saved({String id = 'session', String user = owner}) => {
  'owner_id': user,
  'version': 1,
  'status': 'completed',
  'created_at': '2026-12-02T00:00:00Z',
  'draft': protocol.versionedDraft(kg: '80').toJson()..['id'] = id,
};

void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late SupabaseWorkoutReadGateway gateway;
  late SupabaseConfig config;
  late FutureOr<Object?> Function(Map<String, dynamic>, HttpRequest) respond;
  late List<Map<String, dynamic>> requests;
  late List<String?> tokens;
  Future<void> install(String user, String sid) async {
    await client.auth.setInitialSession(
      jsonEncode({
        'access_token': sdk.jwt(
          user,
          sid,
          DateTime.now().toUtc().add(const Duration(hours: 1)),
        ),
        'token_type': 'bearer',
        'refresh_token': 'synthetic',
        'user': {'id': user},
      }),
    );
    await sdk.drain();
  }

  Map<String, dynamic> snapshot(
    Map<String, dynamic> p, {
    List<Map<String, dynamic>>? rows,
  }) {
    final sessions = rows ?? [saved()];
    return {
      'protocol_version': 'noura-workout-read-v1',
      'owner_id': owner,
      'request_nonce': p['p_request_nonce'],
      'session_id': p['p_session_id'],
      'scope': {
        'status': 'completed',
        'from': p['p_from'],
        'to': p['p_to'],
        'exercise_id': p['p_exercise_id'],
      },
      'total_sessions': sessions.length,
      'sessions': sessions,
    };
  }

  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: 'sb_publishable_synthetic',
    );
    requests = [];
    tokens = [];
    respond = (p, r) => snapshot(p);
    server.listen((r) async {
      final p =
          jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>;
      requests.add(p);
      tokens.add(r.headers.value('authorization'));
      final result = await respond(p, r);
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(result));
      await r.response.close();
    });
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install(owner, sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    gateway = SupabaseWorkoutReadGateway.forTesting(
      config: config,
      source: source,
    );
  });
  tearDown(() async {
    gateway.dispose();
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });
  Future<WorkoutHistoryPage> page({
    String? cursor,
    String? snapshotId,
    int limit = 1,
  }) => gateway.readPage(
    identity: source.identity!,
    scope: WorkoutHistoryScope(),
    limit: limit,
    cursor: cursor,
    snapshotId: snapshotId,
  );

  test(
    'load retains server audit/revision and sends no caller owner',
    () async {
      final result = await gateway.load(source.identity!, 'session');
      expect(result.ownerId, owner);
      expect(result.draft.exercises.single.catalogVersion, 'catalog-1');
      expect(result.draft.createdAt, DateTime.utc(2026, 12, 2));
      expect(
        requests.single.keys,
        unorderedEquals([
          'p_session_id',
          'p_from',
          'p_to',
          'p_exercise_id',
          'p_request_nonce',
        ]),
      );
      expect(tokens.single, startsWith('Bearer '));
    },
  );
  test(
    'one complete snapshot supplies all pages despite backend changes',
    () async {
      respond = (p, r) => snapshot(
        p,
        rows: [
          saved(id: 'a'),
          saved(id: 'b'),
          saved(id: 'c'),
        ],
      );
      final first = await page();
      respond = (p, r) => snapshot(p, rows: []);
      final second = await page(
        cursor: first.nextCursor,
        snapshotId: first.snapshotId,
      );
      final third = await page(
        cursor: second.nextCursor,
        snapshotId: first.snapshotId,
      );
      expect(
        [
          first.sessions.single.id,
          second.sessions.single.id,
          third.sessions.single.id,
        ],
        ['a', 'b', 'c'],
      );
      expect(third.nextCursor, isNull);
      expect(third.totalSessions, 3);
      expect(requests, hasLength(1));
    },
  );
  test(
    'empty snapshot is complete zero, not an unavailable estimate',
    () async {
      respond = (p, r) => snapshot(p, rows: []);
      final result = await page();
      expect(result.totalSessions, 0);
      expect(result.sessions, isEmpty);
    },
  );
  for (final field in [
    'owner',
    'nonce',
    'count',
    'scope',
    'duplicate',
    'order',
    'partial',
    'mode',
    'kg',
    'revision',
    'audit',
    'retained',
    'status',
  ]) {
    test('rejects malformed or inconsistent $field atomically', () async {
      respond = (p, r) {
        final data = snapshot(p),
            row = (data['sessions'] as List).single as Map<String, dynamic>;
        final draft = row['draft'] as Map<String, dynamic>,
            exercise =
                (draft['exercises'] as List).single as Map<String, dynamic>;
        final set = (exercise['sets'] as List).single as Map<String, dynamic>;
        switch (field) {
          case 'owner':
            row['owner_id'] = 'foreign';
          case 'nonce':
            data['request_nonce'] = 'foreign';
          case 'count':
            data['total_sessions'] = 2;
          case 'scope':
            (data['scope'] as Map)['from'] = '2026-01-01';
          case 'duplicate':
            data['sessions'] = [row, row];
            data['total_sessions'] = 2;
          case 'order':
            data['sessions'] = [saved(id: 'b'), saved(id: 'a')];
            data['total_sessions'] = 2;
          case 'partial':
            set['reps'] = null;
          case 'mode':
            exercise['mode'] = 'unknown';
          case 'kg':
            set['load'] = 80.0;
          case 'revision':
            exercise.remove('catalog_version');
          case 'audit':
            row['created_at'] = '2026-12-02T00:00:00';
          case 'retained':
            draft['title'] = ' untrimmed ';
          case 'status':
            row['status'] = 'draft';
        }
        return data;
      };
      await expectLater(page(), throwsA(isA<WorkoutReadFailure>()));
      expect(requests, hasLength(1));
    });
  }
  test(
    'scope exercise filter retains all other exercises in matching sessions',
    () async {
      final result = await gateway.readPage(
        identity: source.identity!,
        scope: WorkoutHistoryScope(exerciseId: 'bench'),
        limit: 50,
        cursor: null,
        snapshotId: null,
      );
      expect(requests.single['p_exercise_id'], 'bench');
      expect(result.sessions.single.exercises.single.exerciseId, 'bench');
    },
  );
  test('account switch masks late result and invalidates old pages', () async {
    final gate = Completer<void>(), entered = Completer<void>();
    respond = (p, r) async {
      entered.complete();
      await gate.future;
      return snapshot(p);
    };
    final reading = page();
    final assertion = expectLater(reading, throwsA(isA<WorkoutReadFailure>()));
    await entered.future;
    await install('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', sdk.sidB);
    gate.complete();
    await assertion;
  });
  test(
    'cursor cannot cross snapshot, identity or be a noncanonical offset',
    () async {
      respond = (p, r) => snapshot(
        p,
        rows: [
          saved(id: 'a'),
          saved(id: 'b'),
        ],
      );
      final first = await page();
      for (final pair in [
        ('01', first.snapshotId),
        ('1', 'unknown'),
        ('2', first.snapshotId),
      ]) {
        await expectLater(
          page(cursor: pair.$1, snapshotId: pair.$2),
          throwsA(isA<WorkoutReadFailure>()),
        );
      }
      expect(requests, hasLength(1));
    },
  );
  test('read errors are sanitized and never retried', () async {
    respond = (p, r) {
      r.response.statusCode = 500;
      return {'message': 'private token raw error'};
    };
    try {
      await page();
      fail('must reject');
    } catch (e) {
      expect(e.toString(), isNot(contains('private')));
    }
    expect(requests, hasLength(1));
  });
  test(
    'zone choices come from server, with no default selected or offset invented',
    () async {
      respond = (p, r) => {
        'protocol_version': 'noura-workout-zones-v1',
        'owner_id': owner,
        'zones': ['Asia/Tokyo', 'UTC'],
      };
      expect(await gateway.timezoneOptions(source.identity!), {
        'Asia/Tokyo': 'Asia/Tokyo',
        'UTC': 'UTC',
      });
    },
  );
  test(
    'writer methods fail before HTTP and never claim pending was rejected remotely',
    () async {
      final cmd = WorkoutSaveCommand.restore(
        key: 'key',
        draft: protocol.versionedDraft(),
        expectedVersion: 0,
        status: WorkoutStatus.completed,
        contractVersion: workoutServerContractVersion,
      );
      await expectLater(
        gateway.preview(source.identity!, cmd),
        throwsA(isA<WorkoutReadFailure>()),
      );
      await expectLater(
        gateway.save(source.identity!, cmd),
        throwsA(isA<WorkoutReadFailure>()),
      );
      expect(requests, isEmpty);
    },
  );
  test('production adapter rejects loopback HTTP and secret keys', () {
    expect(
      () => SupabaseWorkoutReadGateway(config: config, source: source),
      throwsA(isA<WorkoutReadFailure>()),
    );
    expect(
      () => SupabaseWorkoutReadGateway.forTesting(
        config: SupabaseConfig(url: config.url, publishableKey: 'sb_secret_no'),
        source: source,
      ),
      throwsA(isA<WorkoutReadFailure>()),
    );
  });
  test('dispose invalidates retained snapshot', () async {
    final first = await page();
    gateway.dispose();
    await expectLater(
      page(cursor: '1', snapshotId: first.snapshotId),
      throwsA(isA<WorkoutReadFailure>()),
    );
  });
}
