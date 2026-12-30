import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_write_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_workout_session_source_test.dart' as sdk;
import 'workout_server_preview_test.dart' as protocol;

// SQL outcomes come from a newly stopped synthetic PostgreSQL cluster. The HTTP
// server only adapts its nonce/SQL-error boundary; it does not validate JWTs.
void main() {
  const owner = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
  final sqlFile = Platform.environment['NOURA_WORKOUT_SQL_FIXTURE'];
  final formatFile = sqlFile == null
      ? null
      : File('${File(sqlFile).parent.path}/receipt-format-fixtures.json');
  final available = formatFile?.existsSync() ?? false;
  final fixtures = available
      ? (jsonDecode(formatFile!.readAsStringSync()) as List)
            .cast<Map<String, dynamic>>()
      : <Map<String, dynamic>>[];
  const names = [
    'known-v1',
    'known-v2',
    'unknown-v1-root',
    'unknown-v2-root',
    'contract-mismatch',
    'unknown-saved-field',
    'unknown-draft-field',
    'unknown-entry-field',
    'unknown-set-field',
    'bad-digest',
    'malformed-saved',
    'foreign',
    'absent',
  ];
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late SupabaseWorkoutReadGateway reader;
  late SupabaseWorkoutWriteGateway writer;
  late WorkoutSessionController controller;
  late protocol.CodecStore store;
  late List<String> paths;
  Completer<void>? gate;
  Completer<void>? entered;
  late Map<String, dynamic> selected;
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

  setUp(() async {
    if (!available) return;
    gate = null;
    entered = null;
    paths = [];
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final config = SupabaseConfig(
      url: 'http://127.0.0.1:${server.port}',
      publishableKey: 'sb_publishable_synthetic',
    );
    client = SupabaseClient(
      config.url,
      config.publishableKey,
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    await install(owner, sdk.sidA);
    source = SupabaseWorkoutSessionSource(client);
    await sdk.drain();
    reader = SupabaseWorkoutReadGateway.forTesting(
      config: config,
      source: source,
    );
    writer = SupabaseWorkoutWriteGateway.forTesting(
      config: config,
      source: source,
      reader: reader,
    );
    server.listen((request) async {
      paths.add(request.uri.path);
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map;
      entered?.complete();
      await gate?.future;
      request.response.headers.contentType = ContentType.json;
      if (selected['wire'] == null) {
        request.response.statusCode = 403;
        request.response.write(
          jsonEncode({
            'code': selected['sqlstate'],
            'message': 'Synthetic SQL receipt rejection',
          }),
        );
      } else {
        request.response.write(
          jsonEncode(
            Map<String, dynamic>.from(selected['wire'] as Map)
              ..['request_nonce'] = body['p_request_nonce'],
          ),
        );
      }
      await request.response.close();
    });
    store = protocol.CodecStore();
    controller = WorkoutSessionController(
      gateway: writer,
      store: store,
      newId: () => throw StateError('No new key'),
      todayForTimezone: (_) => WorkoutDate.parse('2026-12-04'),
    );
  });
  tearDown(() async {
    if (!available) return;
    if (gate != null && !gate!.isCompleted) gate!.complete();
    controller.dispose();
    writer.dispose();
    reader.dispose();
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });
  Future<void> load(String name) async {
    selected = fixtures.singleWhere((f) => f['name'] == name);
    final version = (selected['command'] as Map)['contract_version'] as String;
    final saved = SupabaseWorkoutReadGateway.decodeSavedSession(
      selected['expected_saved'],
      owner,
      allowLegacy: version == workoutContractVersion,
    );
    final command = WorkoutSaveCommand.restore(
      key: selected['key'] as String,
      draft: saved.draft,
      expectedVersion: 0,
      status: saved.status,
      contractVersion: version,
    );
    expect(command.canonicalJson, jsonEncode(selected['command']));
    await store.save(WorkoutPendingCommand(owner, command));
    await controller.activate(source.identity);
    expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
  }

  for (final name in names) {
    test(
      'F2 SQL -> SDK -> controller: $name',
      () async {
        await load(name);
        final before = store.rows[owner];
        final cleared = await controller.reconcileLegacyPending();
        expect(cleared, selected['clear_expected']);
        expect(paths, hasLength(1));
        expect(paths.single, endsWith('/lookup_workout_receipt'));
        if (selected['clear_expected'] == true) {
          expect(store.rows.containsKey(owner), isFalse);
          expect(controller.state.phase, WorkoutSessionPhase.saved);
        } else {
          expect(store.rows[owner], before);
          expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
        }
      },
      skip: available
          ? false
          : 'Run PostgreSQL writer fixture and set NOURA_WORKOUT_SQL_FIXTURE.',
    );
  }
  test(
    'F2 SQL known receipt arriving after account switch cannot clear A pending',
    () async {
      await load('known-v1');
      final before = store.rows[owner];
      gate = Completer<void>();
      entered = Completer<void>();
      final waiting = controller.reconcileLegacyPending();
      await entered!.future;
      await install('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', sdk.sidB);
      await controller.activate(source.identity);
      gate!.complete();
      expect(await waiting, isFalse);
      expect(store.rows[owner], before);
      expect(controller.state.draft, isNull);
      expect(paths, hasLength(1));
    },
    skip: available ? false : 'SQL fixture unavailable.',
  );
  test(
    'F2 SQL known receipt double-click performs one lookup and one cleanup',
    () async {
      await load('known-v1');
      gate = Completer<void>();
      entered = Completer<void>();
      final waiting = controller.reconcileLegacyPending();
      await entered!.future;
      expect(await controller.reconcileLegacyPending(), isFalse);
      gate!.complete();
      expect(await waiting, isTrue);
      expect(store.rows.containsKey(owner), isFalse);
      expect(paths, hasLength(1));
    },
    skip: available ? false : 'SQL fixture unavailable.',
  );
}
