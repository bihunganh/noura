import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/sqlite_progress_pending_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_sdk_fixtures.dart';

final class PendingFakeGateway implements ProgressMutationGateway {
  @override
  String get backend => 'https://synthetic.invalid';
  int executes = 0, lookups = 0;
  bool loseResponse = false;
  bool previewEligible = true;
  @override
  void validatePreview(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) {
    if (!previewEligible) throw const ProgressPendingFailure();
  }

  Future<void> Function()? beforeExecute;
  Future<void> Function()? beforeLookup;
  ProgressOutcome lookupOutcome = ProgressOutcome.applied;
  Map<String, dynamic> saved = sdkTarget();
  @override
  Future<ProgressReply> preview(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async => throw UnimplementedError();
  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope scope,
    ProgressCommand command,
    ProgressServerPreview preview,
  ) async {
    executes++;
    await beforeExecute?.call();
    if (loseResponse) throw StateError('synthetic lost response');
    return ProgressMutationResult(ProgressOutcome.applied, saved: saved);
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope scope,
    ProgressCommand command,
  ) async {
    lookups++;
    await beforeLookup?.call();
    return ProgressMutationResult(
      lookupOutcome,
      replayed: true,
      saved: lookupOutcome == ProgressOutcome.applied ? saved : null,
    );
  }
}

void main() {
  late Directory dir;
  late String path;
  late SqliteProgressPendingStore store;
  late PendingFakeGateway gateway;
  late ProgressPendingCoordinator coordinator;
  late ProgressSessionScope scope;
  late bool current;
  Future<Database> open() => databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: SqliteProgressPendingStore.configure,
      onCreate: (db, _) => SqliteProgressPendingStore.createSchema(db),
    ),
  );
  ProgressPendingCommand pending({
    String owner = sdkOwner,
    String backend = 'https://synthetic.invalid',
    ProgressCommand? command,
  }) => ProgressPendingCommand(
    backend: backend,
    ownerId: owner,
    command: command ?? sdkCommand(),
    expectedTarget: sdkTarget(owner: owner),
  );
  Future<void> stage(ProgressPendingCommand p) =>
      store.stage(p, isCurrent: () => true);
  Future<ProgressMutationResult> submit({
    bool confirmed = true,
    List<String> warnings = const [],
  }) => coordinator.submitConfirmed(
    scope,
    sdkPreview(),
    userConfirmed: confirmed,
    acknowledgedWarnings: warnings,
  );
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('noura-progress-pending-');
    path = '${dir.path}/progress.db';
    store = SqliteProgressPendingStore(open: open);
    gateway = PendingFakeGateway();
    coordinator = ProgressPendingCoordinator(gateway: gateway, store: store);
    current = true;
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => current);
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });
  test(
    'confirmed command is on disk before dispatch and retires only exact applied',
    () async {
      gateway.beforeExecute = () async {
        expect(
          (await store.load(gateway.backend, sdkOwner))!.command.key,
          sdkKey,
        );
      };
      expect((await submit()).outcome, ProgressOutcome.applied);
      expect(gateway.executes, 1);
      expect(await store.load(gateway.backend, sdkOwner), null);
    },
  );
  test(
    'lost response survives close/reopen and recovery only looks up same key',
    () async {
      gateway.loseResponse = true;
      await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
      await store.close();
      store = SqliteProgressPendingStore(open: open);
      final row = (await store.load(gateway.backend, sdkOwner))!;
      expect(row.command.canonicalEnvelope, sdkCommand().canonicalEnvelope);
      coordinator = ProgressPendingCoordinator(gateway: gateway, store: store);
      expect(
        (await coordinator.reconcile(scope))!.outcome,
        ProgressOutcome.applied,
      );
      expect(gateway.executes, 1);
      expect(gateway.lookups, 1);
      expect(await store.load(gateway.backend, sdkOwner), null);
    },
  );
  test(
    'crash after staging but before any dispatch remains pending after restart',
    () async {
      await stage(pending());
      await store.close();
      store = SqliteProgressPendingStore(open: open);
      coordinator = ProgressPendingCoordinator(gateway: gateway, store: store);
      gateway.lookupOutcome = ProgressOutcome.notFound;
      await coordinator.reconcile(scope);
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
    },
  );
  for (final outcome in [
    ProgressOutcome.notFound,
    ProgressOutcome.unknown,
    ProgressOutcome.rejected,
  ]) {
    test(
      'recovery $outcome never clears or resends ambiguous pending',
      () async {
        await stage(pending());
        gateway.lookupOutcome = outcome;
        await coordinator.reconcile(scope);
        await coordinator.reconcile(scope);
        expect(gateway.executes, 0);
        expect(gateway.lookups, 2);
        expect(await store.load(gateway.backend, sdkOwner), isNotNull);
      },
    );
  }
  test(
    'no explicit confirmation or wrong warning acknowledgement never stages',
    () async {
      await expectLater(
        submit(confirmed: false),
        throwsA(isA<ProgressPendingFailure>()),
      );
      await expectLater(
        submit(warnings: ['weight_check']),
        throwsA(isA<ProgressPendingFailure>()),
      );
      gateway.previewEligible = false;
      await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), null);
    },
  );
  test(
    'one unresolved command per backend/owner, no changed-key overwrite',
    () async {
      await stage(pending());
      await stage(pending());
      await expectLater(
        stage(
          pending(
            command: sdkCommand(key: '20000000-0000-0000-0000-000000000002'),
          ),
        ),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(
        (await store.load(gateway.backend, sdkOwner))!.command.key,
        sdkKey,
      );
    },
  );
  test(
    'changed envelope and different preview target cannot overwrite same key',
    () async {
      final patch = sdkCommand(
        operation: 'metric_patch',
        version: 1,
        data: {'id': sdkRow, 'date': '2026-12-06', 'weight_kg': '70.00'},
      );
      final original = ProgressPendingCommand(
        backend: gateway.backend,
        ownerId: sdkOwner,
        command: patch,
        expectedTarget: sdkTarget(version: 2),
      );
      await stage(original);
      final changed = ProgressPendingCommand(
        backend: gateway.backend,
        ownerId: sdkOwner,
        command: patch,
        expectedTarget: {...sdkTarget(version: 2), 'waist_cm': '80.00'},
      );
      await expectLater(stage(changed), throwsA(isA<ProgressPendingFailure>()));
    },
  );
  test('owner and backend are separate durable partitions', () async {
    await stage(pending());
    await stage(pending(owner: sdkOther));
    await stage(pending(backend: 'https://other.invalid'));
    expect((await store.load(gateway.backend, sdkOther))!.ownerId, sdkOther);
    expect(
      (await store.load('https://other.invalid', sdkOwner))!.backend,
      'https://other.invalid',
    );
  });
  test('stored rows contain no proof, session or credentials', () async {
    gateway.loseResponse = true;
    await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
    final db = await open();
    final rows = await db.query('pending_progress_commands');
    final text = jsonEncode(rows);
    expect(text, isNot(contains(sdkSecret)));
    expect(text, isNot(contains(sdkPreviewId)));
    for (final word in [
      'access_token',
      'refresh_token',
      'confirmation',
      'session_id',
    ]) {
      expect(text, isNot(contains(word)));
    }
  });
  test(
    'corrupt durable payload blocks load and overwrite without deleting it',
    () async {
      await stage(pending());
      final db = await open();
      await db.update('pending_progress_commands', {'envelope': 'corrupt'});
      await expectLater(
        store.load(gateway.backend, sdkOwner),
        throwsA(isA<FormatException>()),
      );
      await expectLater(stage(pending()), throwsA(isA<FormatException>()));
      expect((await db.query('pending_progress_commands')).length, 1);
    },
  );
  test('receipt for changed target does not retire pending', () async {
    await stage(pending());
    gateway.saved = sdkTarget(weight: '71.00');
    await expectLater(
      coordinator.reconcile(scope),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(await store.load(gateway.backend, sdkOwner), isNotNull);
  });
  test(
    'session invalidation during receipt lookup retains durable row',
    () async {
      await stage(pending());
      gateway.beforeLookup = () async {
        current = false;
      };
      await expectLater(
        coordinator.reconcile(scope),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
    },
  );
  test(
    'session invalidation before dispatch leaves staged row without sending',
    () async {
      await stage(pending());
      current = false;
      await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
    },
  );
  test('stale local transaction cannot retire and rolls back delete', () async {
    final row = pending();
    await stage(row);
    var calls = 0;
    await expectLater(
      store.retireApplied(
        row,
        row.expectedTarget,
        isCurrent: () => ++calls < 3,
      ),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(await store.load(gateway.backend, sdkOwner), isNotNull);
  });
  test('stale local transaction cannot commit staging', () async {
    var calls = 0;
    await expectLater(
      store.stage(pending(), isCurrent: () => ++calls < 3),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(await store.load(gateway.backend, sdkOwner), null);
  });
  test(
    'concurrent receipt recovery cannot overlap inside coordinator',
    () async {
      await stage(pending());
      final entered = Completer<void>(), release = Completer<void>();
      gateway.beforeLookup = () async {
        entered.complete();
        await release.future;
      };
      final first = coordinator.reconcile(scope);
      await entered.future;
      await expectLater(
        coordinator.reconcile(scope),
        throwsA(isA<ProgressPendingFailure>()),
      );
      release.complete();
      await first;
      expect(gateway.lookups, 1);
    },
  );
  test('disk open failure prevents any execute dispatch', () async {
    final broken = SqliteProgressPendingStore(
      open: () async =>
          throw const FileSystemException('synthetic disk failure'),
    );
    final runner = ProgressPendingCoordinator(gateway: gateway, store: broken);
    await expectLater(
      runner.submitConfirmed(
        scope,
        sdkPreview(),
        userConfirmed: true,
        acknowledgedWarnings: [],
      ),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect(gateway.executes, 0);
    await broken.close();
  });
  test(
    'lost response blocks a new-key submit and new-session recovery is lookup-only',
    () async {
      gateway.loseResponse = true;
      await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
      final other = sdkPreview(
        command: sdkCommand(key: '20000000-0000-0000-0000-000000000002'),
      );
      await expectLater(
        coordinator.submitConfirmed(
          scope,
          other,
          userConfirmed: true,
          acknowledgedWarnings: [],
        ),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 1);
      current = false;
      final replacement = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => true,
      );
      await coordinator.reconcile(replacement);
      expect(gateway.executes, 1);
      expect(gateway.lookups, 1);
    },
  );
  test(
    'applied result arriving after invalidation stays pending until fresh lookup',
    () async {
      gateway.beforeExecute = () async {
        current = false;
      };
      await expectLater(submit(), throwsA(isA<ProgressPendingFailure>()));
      expect(await store.load(gateway.backend, sdkOwner), isNotNull);
      await coordinator.reconcile(
        ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => true),
      );
      expect(await store.load(gateway.backend, sdkOwner), null);
    },
  );
  test('stale receipt cannot retire a row with another command key', () async {
    await stage(pending());
    final stale = pending(
      command: sdkCommand(key: '20000000-0000-0000-0000-000000000002'),
    );
    await expectLater(
      store.retireApplied(stale, stale.expectedTarget, isCurrent: () => true),
      throwsA(isA<ProgressPendingFailure>()),
    );
    expect((await store.load(gateway.backend, sdkOwner))!.command.key, sdkKey);
  });
  test('in-memory injection is not accepted as durable persistence', () async {
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    final memory = SqliteProgressPendingStore(open: () async => db);
    await expectLater(
      memory.load(gateway.backend, sdkOwner),
      throwsA(isA<ProgressPendingFailure>()),
    );
    await memory.close();
    await db.close();
  });
  test('unknown future SQLite schema fails closed without downgrade', () async {
    await store.close();
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.setVersion(2);
    await db.close();
    await expectLater(store.load(gateway.backend, sdkOwner), throwsA(anything));
    final check = await databaseFactoryFfi.openDatabase(path);
    expect(await check.getVersion(), 2);
    await check.close();
  });
  test('unversioned nonempty SQLite is never adopted', () async {
    final db = await databaseFactoryFfi.openDatabase(path);
    await db.execute('CREATE TABLE unrelated(id TEXT)');
    await db.close();
    await expectLater(store.load(gateway.backend, sdkOwner), throwsA(anything));
  });
}
