import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/workout/application/workout_session_controller.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/data/sqlite_workout_command_store.dart';
import 'package:noura/features/workout/data/workout_pending_codec.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

WorkoutPendingCommand pending({
  String owner = 'A',
  String key = 'key',
  WorkoutStatus status = WorkoutStatus.completed,
  int version = 0,
  String kg = '80,25',
  String reps = '8',
  WorkoutLoadMode mode = WorkoutLoadMode.externalTotal,
  String name = 'Đẩy ngực',
}) => WorkoutPendingCommand(
  owner,
  WorkoutSaveCommand.restore(
    key: key,
    expectedVersion: version,
    status: status,
    contractVersion: workoutContractVersion,
    draft: WorkoutSessionDraft(
      id: 'session',
      title: 'Buổi tập',
      date: WorkoutDate.parse('2020-01-01'),
      timezoneIana: 'Asia/Ho_Chi_Minh',
      createdAt: DateTime.utc(2020, 1, 1),
      exercises: [
        WorkoutExerciseDraft(
          entryId: 'entry',
          exerciseId: 'bench',
          displayName: name,
          basisId: 'barbell-total',
          side: WorkoutSide.bilateral,
          mode: mode,
          sets: [
            WorkoutSetInput(
              id: 'set',
              mode: mode,
              kind: WorkoutSetKind.working,
              performed: true,
              loadText: kg,
              repsText: reps,
            ),
          ],
        ),
      ],
    ),
  ),
);

class ReplayGateway implements WorkoutSessionGateway {
  final applied = <String, WorkoutSaveResult>{};
  int calls = 0;
  bool loseFirstResponse = true;
  @override
  Future<WorkoutSavedSession> load(WorkoutIdentity identity, String id) =>
      throw UnimplementedError();
  @override
  Future<WorkoutSaveResult> save(
    WorkoutIdentity identity,
    WorkoutSaveCommand command,
  ) async {
    calls++;
    final key = '${identity.ownerId}/${command.key}';
    final old = applied[key];
    final result = WorkoutSaveResult(
      commandKey: command.key,
      replayed: old != null,
      saved:
          old?.saved ??
          WorkoutSavedSession(
            ownerId: identity.ownerId,
            draft: command.draft,
            version: command.expectedVersion + 1,
            status: command.status,
          ),
    );
    applied[key] = result;
    if (loseFirstResponse) {
      loseFirstResponse = false;
      throw StateError('Synthetic lost response');
    }
    return result;
  }
}

void main() {
  sqfliteFfiInit();
  late Directory dir;
  late String dbPath;
  late List<Database> connections;
  Future<Database> open() async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        singleInstance: false,
        onConfigure: SqliteWorkoutCommandStore.configure,
        onCreate: (db, _) => SqliteWorkoutCommandStore.createSchema(db),
      ),
    );
    connections.add(db);
    return db;
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('noura-workout-pending-');
    dbPath = '${dir.path}/queue.db';
    connections = [];
  });
  tearDown(() async {
    for (final db in connections) {
      if (db.isOpen) await db.close();
    }
    final expected =
        '${Directory.systemTemp.absolute.path}${Platform.pathSeparator}noura-workout-pending-';
    if (!dir.absolute.path.startsWith(expected)) {
      throw StateError('Unexpected test directory');
    }
    await dir.delete(recursive: true);
  });

  test(
    'file SQLite persists canonical command and local audit context across close/reopen',
    () async {
      var store = SqliteWorkoutCommandStore(open: open);
      final original = pending();
      await store.save(original);
      await store.close();
      store = SqliteWorkoutCommandStore(open: open);
      final restored = (await store.load('A'))!;
      expect(restored.command.canonicalJson, original.command.canonicalJson);
      expect(restored.command.key, original.command.key);
      expect(
        restored.command.draft.createdAt,
        original.command.draft.createdAt,
      );
      expect(restored.command.draft.date.value, '2020-01-01');
      expect(
        restored.command.draft.exercises.single.sets.single.loadText,
        '80.25',
      );
      expect(await store.load('B'), isNull);
      expect(await connections.last.rawQuery('PRAGMA synchronous'), [
        {'synchronous': 2},
      ]);
    },
  );
  test(
    'partial draft, reps-only and Unicode round trip without invented values',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      final partial = pending(status: WorkoutStatus.draft, kg: '', reps: '');
      await store.save(partial);
      final result = (await store.load('A'))!;
      expect(result.command.status, WorkoutStatus.draft);
      expect(result.command.draft.exercises.single.sets.single.loadText, '');
      expect(result.command.draft.exercises.single.sets.single.repsText, '');
      await store.clear('A', 'key');
      final bw = pending(
        kg: '',
        reps: '12',
        mode: WorkoutLoadMode.repsOnly,
        name: 'Chống đẩy',
      );
      await store.save(bw);
      expect(
        (await store.load('A'))!.command.canonicalJson,
        bw.command.canonicalJson,
      );
      expect(
        (await store.load('A'))!.command.draft.exercises.single.displayName,
        'Chống đẩy',
      );
    },
  );
  test(
    'same key/envelope idempotent; different key/content/status/version cannot overwrite',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      final first = pending();
      await store.save(first);
      await store.save(first);
      for (final next in [
        pending(key: 'other'),
        pending(kg: '81'),
        pending(version: 1),
        pending(status: WorkoutStatus.draft),
      ]) {
        await expectLater(store.save(next), throwsStateError);
        expect(
          (await store.load('A'))!.command.canonicalJson,
          first.command.canonicalJson,
        );
      }
      expect(
        (await connections.single.query('pending_workout_commands')).length,
        1,
      );
    },
  );
  test(
    'owner partitions and conditional clear cannot affect another pending',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      await store.save(pending());
      await store.save(pending(owner: 'B', key: 'b'));
      await expectLater(store.clear('A', 'b'), throwsStateError);
      expect(await store.load('A'), isNotNull);
      expect(await store.load('B'), isNotNull);
      await store.clear('A', 'key');
      await store.clear('A', 'key');
      expect(await store.load('A'), isNull);
      expect((await store.load('B'))!.command.key, 'b');
    },
  );
  test('bound SQL owner parameters are never interpolated', () async {
    final store = SqliteWorkoutCommandStore(open: open);
    await store.save(pending());
    expect(await store.load("' OR 1=1 --"), isNull);
    await store.clear("' OR 1=1 --", 'key');
    expect(await store.load('A'), isNotNull);
  });
  test(
    'concurrent adapter connections preserve one winner, never last-writer overwrite',
    () async {
      final a = SqliteWorkoutCommandStore(open: open),
          b = SqliteWorkoutCommandStore(open: open);
      await a.load('A');
      await b.load('A');
      final results = await Future.wait([
        a
            .save(pending(key: 'one'))
            .then<Object?>((_) => null, onError: (Object e) => e),
        b
            .save(pending(key: 'two'))
            .then<Object?>((_) => null, onError: (Object e) => e),
      ]);
      expect(results.where((r) => r == null).length, 1);
      final winner = (await a.load('A'))!;
      expect(['one', 'two'], contains(winner.command.key));
      await a.save(winner);
      expect((await b.load('A'))!.command.key, winner.command.key);
    },
  );
  test(
    'transient open failure retries without deleting persisted rows',
    () async {
      final initial = SqliteWorkoutCommandStore(open: open);
      await initial.save(pending());
      await initial.close();
      var attempts = 0;
      final retry = SqliteWorkoutCommandStore(
        open: () async {
          if (++attempts == 1) throw StateError('open failure');
          return open();
        },
      );
      await expectLater(retry.load('A'), throwsStateError);
      expect((await retry.load('A'))!.command.key, 'key');
      expect(attempts, 2);
    },
  );
  test(
    'corrupt payload is retained and blocks load/save/clear rather than reset',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      await store.save(pending());
      await connections.single.update(
        'pending_workout_commands',
        {'payload': 'not-json'},
        where: 'owner_id = ?',
        whereArgs: ['A'],
      );
      await expectLater(store.load('A'), throwsFormatException);
      await expectLater(store.save(pending()), throwsFormatException);
      await expectLater(store.clear('A', 'key'), throwsFormatException);
      expect(
        (await connections.single.query(
          'pending_workout_commands',
        )).single['payload'],
        'not-json',
      );
    },
  );
  test(
    'payload owner/key binding corruption cannot authorize cleanup',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      await store.save(pending());
      await connections.single.update(
        'pending_workout_commands',
        {'request_key': 'tampered'},
        where: 'owner_id = ?',
        whereArgs: ['A'],
      );
      await expectLater(store.load('A'), throwsFormatException);
      await expectLater(store.clear('A', 'tampered'), throwsFormatException);
      expect(
        (await connections.single.query('pending_workout_commands')).length,
        1,
      );
    },
  );
  test('unsupported SQLite schema version is not downgraded/reset', () async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 2,
        singleInstance: false,
        onCreate: (db, _) => SqliteWorkoutCommandStore.createSchema(db),
      ),
    );
    final p = pending();
    await db.insert('pending_workout_commands', {
      'owner_id': 'A',
      'request_key': 'key',
      'payload': WorkoutPendingCodec.encode(p),
    });
    await db.close();
    await expectLater(
      SqliteWorkoutCommandStore(open: open).load('A'),
      throwsA(anyOf(isA<UnsupportedError>(), isA<DatabaseException>())),
    );
    final check = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    connections.add(check);
    expect(await check.getVersion(), 2);
    expect((await check.query('pending_workout_commands')).length, 1);
  });
  test(
    'unversioned or altered database is rejected without changing schema/data',
    () async {
      final raw = await databaseFactoryFfi.openDatabase(
        dbPath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await raw.execute('CREATE TABLE keep_data (value TEXT)');
      await raw.insert('keep_data', {'value': 'synthetic sentinel'});
      connections.add(raw);
      for (final version in [0, 1]) {
        await raw.setVersion(version);
        await expectLater(
          SqliteWorkoutCommandStore(open: open).load('A'),
          throwsA(anyOf(isA<FormatException>(), isA<DatabaseException>())),
        );
        expect(await raw.getVersion(), version);
        expect(
          (await raw.query('keep_data')).single['value'],
          'synthetic sentinel',
        );
      }
    },
  );

  test('codec rejects unknown fields/versions and scalar type coercion', () {
    final original = WorkoutPendingCodec.encode(pending());
    final variants = <String>[];
    for (final mutation in [
      (Map<String, dynamic> m) => m['storage_version'] = 3,
      (Map<String, dynamic> m) => m['storage_version'] = 1.0,
      (Map<String, dynamic> m) => m['session_token'] = 'private-sentinel',
      (Map<String, dynamic> m) => m['owner_id'] = 'B',
      (Map<String, dynamic> m) => m['request_key'] = 'wrong',
      (Map<String, dynamic> m) => m['created_at_utc'] = '2020-01-01',
    ]) {
      final map = jsonDecode(original) as Map<String, dynamic>;
      mutation(map);
      variants.add(jsonEncode(map));
    }
    for (final text in variants) {
      try {
        WorkoutPendingCodec.decode(text, ownerId: 'A', requestKey: 'key');
        fail('must reject');
      } on FormatException catch (e) {
        expect(e.message, isNot(contains('private-sentinel')));
      }
    }
  });
  test(
    'codec validates full command, enums, duplicate IDs and exact canonical numbers',
    () {
      final original = WorkoutPendingCodec.encode(pending());
      for (final mutation in [
        (Map<String, dynamic> c) => c['contract_version'] = 'future',
        (Map<String, dynamic> c) => c['expected_version'] = -1,
        (Map<String, dynamic> c) => c['expected_version'] = true,
        (Map<String, dynamic> c) => c['target_status'] = 'deleted',
        (Map<String, dynamic> c) =>
            c['draft']['exercises'][0]['side'] = 'unknown',
        (Map<String, dynamic> c) =>
            c['draft']['exercises'][0]['sets'][0]['reps'] = 8.0,
        (Map<String, dynamic> c) =>
            c['draft']['exercises'][0]['sets'][0]['performed'] = 1,
        (Map<String, dynamic> c) =>
            c['draft']['exercises'][0]['sets'][0]['load'] = '80,25',
        (Map<String, dynamic> c) =>
            c['draft']['exercises'][0]['sets'][0]['load'] = '80.255',
        (Map<String, dynamic> c) => c['draft']['exercises'][0]['sets'].add(
          c['draft']['exercises'][0]['sets'][0],
        ),
        (Map<String, dynamic> c) => c['draft']['unexpected'] = 'ignored?',
      ]) {
        final root = jsonDecode(original) as Map<String, dynamic>;
        final command =
            jsonDecode(root['canonical_command'] as String)
                as Map<String, dynamic>;
        mutation(command);
        root['canonical_command'] = jsonEncode(command);
        expect(
          () => WorkoutPendingCodec.decode(
            jsonEncode(root),
            ownerId: 'A',
            requestKey: 'key',
          ),
          throwsFormatException,
        );
      }
    },
  );
  test(
    'codec rejects duplicate JSON keys, malformed text and oversized bytes',
    () {
      final original = WorkoutPendingCodec.encode(pending());
      for (final value in [
        '',
        '[]',
        '{broken',
        original.replaceFirst('{', '{"storage_version":1,'),
        ' ' * (WorkoutPendingCodec.maxBytes + 1),
      ]) {
        expect(
          () => WorkoutPendingCodec.decode(
            value,
            ownerId: 'A',
            requestKey: 'key',
          ),
          throwsFormatException,
        );
      }
      expect(
        () => WorkoutPendingCodec.encode(
          pending(name: 'x' * WorkoutPendingCodec.maxBytes),
        ),
        throwsFormatException,
      );
    },
  );
  test(
    'private queue schema contains no unrelated tables or credential columns',
    () async {
      final store = SqliteWorkoutCommandStore(open: open);
      await store.load('A');
      final db = connections.single;
      expect(
        (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
        )).map((r) => r['name']),
        ['pending_workout_commands'],
      );
      expect(
        (await db.rawQuery(
          'PRAGMA table_info(pending_workout_commands)',
        )).map((r) => r['name']),
        ['owner_id', 'request_key', 'payload'],
      );
    },
  );
  test(
    'real file store + controller restart reconciles simulated backend lost response once',
    () async {
      var store = SqliteWorkoutCommandStore(open: open);
      final gateway = ReplayGateway();
      var key = 0;
      WorkoutSessionController make(SqliteWorkoutCommandStore s) =>
          WorkoutSessionController.forTesting(
            gateway: gateway,
            store: s,
            newId: () => 'request-${++key}',
            todayForTimezone: (_) => WorkoutDate.parse('2020-01-01'),
          );
      var controller = make(store);
      await controller.activate(const WorkoutIdentity('A', 'first'));
      controller.edit(pending().command.draft);
      final preview = controller.preview(target: WorkoutStatus.completed)!;
      expect(await controller.confirm(preview), isFalse);
      expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
      expect((await store.load('A'))!.command.key, preview.command.key);
      controller.dispose();
      await store.close();
      store = SqliteWorkoutCommandStore(open: open);
      controller = make(store);
      try {
        await controller.activate(const WorkoutIdentity('B', 'b'));
        expect(controller.state.pending, isNull);
        await controller.activate(const WorkoutIdentity('A', 'again'));
        expect(controller.state.phase, WorkoutSessionPhase.ambiguous);
        expect(gateway.calls, 1);
        expect(await controller.retryPending(), isTrue);
        expect(gateway.calls, 2);
        expect(gateway.applied.length, 1);
        expect(controller.state.result!.replayed, isTrue);
        expect(await store.load('A'), isNull);
      } finally {
        controller.dispose();
      }
    },
  );
}
