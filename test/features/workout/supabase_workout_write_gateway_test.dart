import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/workout/application/workout_server_preview.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/data/supabase_workout_read_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_write_gateway.dart';
import 'package:noura/features/workout/data/supabase_workout_session_source.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/domain/workout_summary.dart';
import 'package:noura/features/workout/application/workout_history_controller.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'supabase_workout_session_source_test.dart' as sdk;
import 'supabase_workout_host_context_loader_test.dart' as context_fixtures;
import 'workout_server_preview_test.dart' as protocol;

const owner = context_fixtures.owner;
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late SupabaseWorkoutSessionSource source;
  late SupabaseWorkoutReadGateway reader;
  late SupabaseWorkoutWriteGateway writer;
  late SupabaseConfig config;
  late WorkoutSaveCommand command;
  late WorkoutServerConfirmation proof;
  late List<Map<String, dynamic>> requests;
  late FutureOr<Object?> Function(Map<String, dynamic>, HttpRequest) respond;
  Map<String, dynamic> bound(
    Map<String, dynamic> p,
    Map<String, dynamic> extra,
  ) => {
    'protocol_version': 'noura-workout-write-v1',
    'owner_id': owner,
    'command_key': command.key,
    'canonical_envelope': command.canonicalJson,
    'request_nonce': p['p_request_nonce'],
    ...extra,
  };
  Map<String, dynamic> applied(
    Map<String, dynamic> p, {
    bool replayed = false,
  }) => bound(p, {
    'outcome': 'applied',
    'replayed': replayed,
    'receipt_format': command.contractVersion == workoutContractVersion
        ? 'noura-workout-receipt-v1'
        : 'noura-workout-receipt-v2',
    'receipt_contract_version': command.contractVersion,
    'saved': {
      'owner_id': owner,
      'version': 1,
      'status': 'completed',
      'created_at': '2026-12-04T00:00:00Z',
      'draft': command.draft.toJson(),
    },
  });
  WorkoutServerConfirmation confirmation({String? envelope, DateTime? issued}) {
    final at = issued ?? DateTime.now().toUtc();
    return WorkoutServerConfirmation(
      token: newWorkoutUuid(),
      ownerId: owner,
      commandKey: command.key,
      canonicalEnvelope: envelope ?? command.canonicalJson,
      warningSignature: workoutWarningSignature(
        command.draft
            .validate(
              completing: true,
              today: command.draft.date,
              retainedDate: command.draft.date,
              ownerId: owner,
            )
            .warnings,
      ),
      issuedAt: at,
      expiresAt: at.add(const Duration(minutes: 5)),
    );
  }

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
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    config = SupabaseConfig(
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
    final d = protocol.versionedDraft(kg: '80');
    final e = d.exercises.single, s = e.sets.single;
    command = WorkoutSaveCommand.restore(
      key: newWorkoutUuid(),
      expectedVersion: 0,
      status: WorkoutStatus.completed,
      contractVersion: workoutServerContractVersion,
      draft: WorkoutSessionDraft(
        id: newWorkoutUuid(),
        date: d.date,
        timezoneIana: d.timezoneIana,
        createdAt: d.createdAt,
        exercises: [
          WorkoutExerciseDraft(
            entryId: newWorkoutUuid(),
            exerciseId: e.exerciseId,
            displayName: e.displayName,
            basisId: e.basisId,
            side: e.side,
            mode: e.mode,
            catalogVersion: e.catalogVersion,
            sets: [
              WorkoutSetInput(
                id: newWorkoutUuid(),
                mode: s.mode,
                kind: s.kind,
                performed: s.performed,
                loadText: s.loadText,
                repsText: s.repsText,
              ),
            ],
          ),
        ],
      ),
    );
    proof = confirmation();
    requests = [];
    respond = (p, r) => applied(p);
    server.listen((r) async {
      final p =
          jsonDecode(await utf8.decoder.bind(r).join()) as Map<String, dynamic>;
      requests.add(p);
      final value = await respond(p, r);
      r.response.headers.contentType = ContentType.json;
      r.response.write(jsonEncode(value));
      await r.response.close();
    });
  });
  tearDown(() async {
    writer.dispose();
    reader.dispose();
    source.dispose();
    await client.dispose();
    await server.close(force: true);
  });
  Future<WorkoutSaveResult> execute() =>
      writer.saveConfirmed(source.identity!, command, proof);
  test(
    'exact confirmation sends one request, no owner/audit or legacy save',
    () async {
      final result = await execute();
      expect(result.saved.version, 1);
      expect(result.saved.draft.toJson(), command.draft.toJson());
      expect(
        requests.single.keys,
        unorderedEquals([
          'p_command_key',
          'p_canonical_envelope',
          'p_confirmation',
          'p_request_nonce',
        ]),
      );
      expect(requests.single['p_confirmation'], proof.toJson());
      await expectLater(
        writer.save(source.identity!, command),
        throwsA(isA<WorkoutWriteFailure>()),
      );
      expect(requests, hasLength(1));
    },
  );
  test(
    'server preview clean proof binding and static warning display',
    () async {
      respond = (p, r) => bound(p, {
        'outcome': 'preview',
        'confirmation': proof.toJson(),
        'warnings': [],
      });
      final p = await writer.preview(source.identity!, command);
      expect(p.confirmation.canonicalEnvelope, command.canonicalJson);
      expect(p.warnings, isEmpty);
    },
  );
  test(
    'expired proof is sent unchanged for applied receipt reconciliation',
    () async {
      proof = confirmation(issued: DateTime.utc(2020));
      respond = (p, r) => applied(p, replayed: true);
      expect((await execute()).replayed, isTrue);
      expect(requests.single['p_confirmation'], proof.toJson());
    },
  );
  for (final stale in [false, true]) {
    test(
      'only exact typed rejection clears pending capability (stale=$stale)',
      () async {
        respond = (p, r) => bound(p, {
          'outcome': 'rejected',
          'known_not_applied': true,
          'stale': stale,
        });
        await expectLater(
          execute(),
          throwsA(
            isA<WorkoutSaveRejected>().having((e) => e.stale, 'stale', stale),
          ),
        );
      },
    );
  }
  for (final mismatch in [
    'owner',
    'key',
    'envelope',
    'nonce',
    'version',
    'saved',
    'boolean',
    'contradiction',
    'extras',
    'receipt-format',
    'receipt-contract',
    'saved-field',
    'entry-field',
    'set-field',
  ]) {
    test(
      'malformed $mismatch remains ambiguous, never known rejected',
      () async {
        respond = (p, r) {
          final value = applied(p);
          switch (mismatch) {
            case 'owner':
              value['owner_id'] = 'foreign';
            case 'key':
              value['command_key'] = newWorkoutUuid();
            case 'envelope':
              value['canonical_envelope'] = '{}';
            case 'nonce':
              value['request_nonce'] = newWorkoutUuid();
            case 'version':
              (value['saved'] as Map)['version'] = 2;
            case 'saved':
              (value['saved'] as Map)['draft'] = {};
            case 'boolean':
              value['replayed'] = 'true';
            case 'contradiction':
              value['known_not_applied'] = true;
            case 'extras':
              value['unexpected'] = 'private';
            case 'receipt-format':
              value['receipt_format'] = 'unknown-future-v99';
            case 'receipt-contract':
              value['receipt_contract_version'] = workoutContractVersion;
            case 'saved-field':
              (value['saved'] as Map)['receipt_format'] = 'unknown-future-v99';
            case 'entry-field':
              (((value['saved'] as Map)['draft'] as Map)['exercises'] as List)
                      .single['future_unit'] =
                  'unknown';
            case 'set-field':
              ((((value['saved'] as Map)['draft'] as Map)['exercises'] as List)
                              .single['sets']
                          as List)
                      .single['future_unit'] =
                  'unknown';
          }
          return value;
        };
        await expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
        expect(requests, hasLength(1));
      },
    );
  }
  test('unbound rejection cannot be promoted to known not applied', () async {
    respond = (p, r) => bound(p, {
      'outcome': 'rejected',
      'known_not_applied': true,
      'stale': false,
    })..['owner_id'] = 'foreign';
    await expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
  });
  test('generic SQL/server failure never retries or leaks error', () async {
    respond = (p, r) {
      r.response.statusCode = 409;
      return {'code': '23505', 'message': 'PRIVATE_TOKEN'};
    };
    try {
      await execute();
      fail('must reject');
    } catch (e) {
      expect(e, isA<WorkoutWriteFailure>());
      expect(e.toString(), isNot(contains('PRIVATE')));
    }
    expect(requests, hasLength(1));
  });
  test('lease change masks late applied response', () async {
    final gate = Completer<void>(), entered = Completer<void>();
    respond = (p, r) async {
      entered.complete();
      await gate.future;
      return applied(p);
    };
    final waiting = expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
    await entered.future;
    await install('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', sdk.sidB);
    gate.complete();
    await waiting;
  });
  test('absent receipt lookup is read only and never retries a save', () async {
    respond = (p, r) => bound(p, {'outcome': 'absent'});
    expect(
      (await writer.lookupReceipt(source.identity!, command)).applied,
      isNull,
    );
    expect(requests, hasLength(1));
  });
  test('applied receipt lookup validates original saved result', () async {
    respond = (p, r) => applied(p, replayed: true);
    expect(
      (await writer.lookupReceipt(source.identity!, command)).applied!.replayed,
      isTrue,
    );
  });

  test(
    'legacy receipt decodes missing revision only for explicit lookup, never resubmits',
    () async {
      final d = command.draft, e = d.exercises.single;
      command = WorkoutSaveCommand.restore(
        key: command.key,
        expectedVersion: 0,
        status: command.status,
        contractVersion: workoutContractVersion,
        draft: WorkoutSessionDraft(
          id: d.id,
          date: d.date,
          timezoneIana: d.timezoneIana,
          createdAt: d.createdAt,
          exercises: [
            WorkoutExerciseDraft(
              entryId: e.entryId,
              exerciseId: e.exerciseId,
              displayName: e.displayName,
              basisId: e.basisId,
              side: e.side,
              mode: e.mode,
              sets: e.sets,
            ),
          ],
        ),
      );
      respond = (p, r) => applied(p, replayed: true);
      expect(
        (await writer.lookupAppliedReceipt(
          source.identity!,
          command,
        ))!.saved.draft.exercises.single.catalogVersion,
        isNull,
      );
      proof = confirmation();
      await expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
      expect(requests, hasLength(1));
    },
  );
  test(
    'mismatched proof and non-UUID test identities never dispatch',
    () async {
      proof = confirmation(envelope: '{}');
      await expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
      expect(requests, isEmpty);
    },
  );
  test('production URL and public key restrictions', () {
    expect(
      () => SupabaseWorkoutWriteGateway(
        config: config,
        source: source,
        reader: reader,
      ),
      throwsA(isA<WorkoutWriteFailure>()),
    );
    expect(
      () => SupabaseWorkoutWriteGateway.forTesting(
        config: SupabaseConfig(
          url: config.url,
          publishableKey: 'sb_secret_bad',
        ),
        source: source,
        reader: reader,
      ),
      throwsA(isA<WorkoutWriteFailure>()),
    );
  });
  test('dispose sends nothing and leaves shared reader alive', () async {
    writer.dispose();
    await expectLater(execute(), throwsA(isA<WorkoutWriteFailure>()));
    expect(requests, isEmpty);
  });
  test(
    'controller plus SDK preserves committed-but-lost response and explicitly retries exact pending',
    () async {
      final store = protocol.CodecStore();
      final controller = WorkoutSessionController(
        gateway: writer,
        store: store,
        newId: () => command.key,
        todayForTimezone: (_) => command.draft.date,
      );
      addTearDown(controller.dispose);
      var executions = 0;
      respond = (p, r) {
        if (r.uri.path.endsWith('preview_workout_session')) {
          return bound(p, {
            'outcome': 'preview',
            'confirmation': proof.toJson(),
            'warnings': [],
          });
        }
        executions++;
        if (executions == 1) {
          r.response.statusCode = 500;
          return {'message': 'Synthetic lost response after server commit'};
        }
        return applied(p, replayed: true);
      };
      await controller.activate(source.identity);
      expect(controller.edit(command.draft), isTrue);
      final local = controller.preview(target: WorkoutStatus.completed)!;
      final reviewed = (await controller.requestServerPreview(local))!;
      expect(store.rows, isEmpty);
      expect(executions, 0);
      expect(await controller.confirm(reviewed), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      expect(store.rows, hasLength(1));
      expect(executions, 1);
      expect(await controller.retryPending(), isTrue);
      expect(controller.state.phase, WorkoutSessionPhase.saved);
      expect(controller.state.result!.replayed, isTrue);
      expect(store.rows, isEmpty);
      expect(requests[1]['p_command_key'], requests[2]['p_command_key']);
      expect(
        requests[1]['p_canonical_envelope'],
        requests[2]['p_canonical_envelope'],
      );
      expect(requests[1]['p_confirmation'], requests[2]['p_confirmation']);
    },
  );

  test(
    'F2: unversioned receipt cannot clear a legacy pending command',
    () async {
      final d = command.draft, e = d.exercises.single;
      command = WorkoutSaveCommand.restore(
        key: command.key,
        expectedVersion: 0,
        status: command.status,
        contractVersion: workoutContractVersion,
        draft: WorkoutSessionDraft(
          id: d.id,
          date: d.date,
          timezoneIana: d.timezoneIana,
          createdAt: d.createdAt,
          exercises: [
            WorkoutExerciseDraft(
              entryId: e.entryId,
              exerciseId: e.exerciseId,
              displayName: e.displayName,
              basisId: e.basisId,
              side: e.side,
              mode: e.mode,
              sets: e.sets,
            ),
          ],
        ),
      );
      respond = (p, r) => applied(p, replayed: true)
        ..remove('receipt_format')
        ..remove('receipt_contract_version');
      final store = protocol.CodecStore();
      await store.save(WorkoutPendingCommand(owner, command));
      final before = store.rows[owner];
      final controller = WorkoutSessionController(
        gateway: writer,
        store: store,
        newId: () => throw StateError('No new key'),
        todayForTimezone: (_) => command.draft.date,
      );
      addTearDown(controller.dispose);
      await controller.activate(source.identity);
      expect(await controller.reconcileLegacyPending(), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.legacyPending);
      expect(store.rows[owner], before);
      expect(requests, hasLength(1));
    },
  );

  final fixture = Platform.environment['NOURA_WORKOUT_SQL_FIXTURE'];
  test(
    'AC-W1 SQL write/read fixture produces complete Dart 2265 volume and PR85x5',
    () async {
      final f =
          jsonDecode(await File(fixture!).readAsString())
              as Map<String, dynamic>;
      respond = (p, r) =>
          Map<String, dynamic>.from(f['ac_read'] as Map)
            ..['request_nonce'] = p['p_request_nonce'];
      final page = await reader.readPage(
        identity: source.identity!,
        scope: WorkoutHistoryScope(exerciseId: 'fixture-1'),
        limit: 50,
        cursor: null,
        snapshotId: null,
      );
      final summary = WorkoutSummary.calculate(
        ownerId: owner,
        sessions: page.sessions,
      );
      expect(summary.workingSets, 5);
      expect(summary.externalVolumeDecimal, '2265.00');
      final first = summary.perExercise.entries
          .singleWhere((e) => e.key.exerciseId == 'fixture-1')
          .value
          .best;
      expect(first.set.load!.decimal, '85.00');
      expect(first.set.reps, 5);
    },
    skip: fixture == null ? 'Run local SQL fixture first.' : false,
  );
  test(
    'actual PostgreSQL wire fixture binds to Dart canonical envelope and receipt',
    () async {
      if (fixture == null) {
        throw StateError(
          'Set NOURA_WORKOUT_SQL_FIXTURE to the source-bound local PostgreSQL fixture.',
        );
      }
      final f =
          jsonDecode(await File(fixture).readAsString())
              as Map<String, dynamic>;
      final saved = SupabaseWorkoutReadGateway.decodeSavedSession(
        (f['saved'] as Map)['saved'],
        owner,
      );
      command = WorkoutSaveCommand.restore(
        key: (f['preview'] as Map)['command_key'] as String,
        draft: saved.draft,
        expectedVersion: 0,
        status: saved.status,
        contractVersion: workoutServerContractVersion,
      );
      proof = WorkoutServerConfirmation.fromJson(
        (f['preview'] as Map)['confirmation'],
      );
      expect(proof.canonicalEnvelope, command.canonicalJson);
      respond = (p, r) =>
          Map<String, dynamic>.from(f['saved'] as Map)
            ..['request_nonce'] = p['p_request_nonce'];
      expect((await execute()).saved.draft.toJson(), saved.draft.toJson());
    },
    skip: fixture == null
        ? 'Run local PostgreSQL writer fixture and set NOURA_WORKOUT_SQL_FIXTURE.'
        : false,
  );
}
