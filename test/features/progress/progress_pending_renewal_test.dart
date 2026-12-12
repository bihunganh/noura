import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/application/progress_protocol.dart';
import 'package:noura/features/progress/data/sqlite_progress_pending_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_sdk_fixtures.dart';

class RenewalGateway implements ProgressMutationGateway {
  @override
  String get backend => 'http://127.0.0.1:8187';
  int executes = 0, lookups = 0, previews = 0, mutations = 0;
  bool valid = true, loseBeforeCommit = false, loseAfterCommit = false;
  ProgressOutcome lookupOutcome = ProgressOutcome.notFound;
  ProgressReply? previewReply;
  Future<void> Function()? beforePreview, beforeExecute;
  final commands = <ProgressCommand>[];
  final receipts = <String, Map<String, dynamic>>{};
  Map<String, dynamic> target = sdkTarget();
  @override
  void validatePreview(
    ProgressSessionScope s,
    ProgressCommand c,
    ProgressServerPreview p,
  ) {
    if (!valid || !s.isCurrent()) throw const ProgressPendingFailure();
  }

  @override
  Future<ProgressMutationResult> lookup(
    ProgressSessionScope s,
    ProgressCommand c,
  ) async {
    lookups++;
    final saved = receipts[c.key];
    return ProgressMutationResult(
      saved != null ? ProgressOutcome.applied : lookupOutcome,
      saved:
          saved ?? (lookupOutcome == ProgressOutcome.applied ? target : null),
    );
  }

  @override
  Future<ProgressReply> preview(
    ProgressSessionScope s,
    ProgressCommand c,
  ) async {
    previews++;
    commands.add(c);
    await beforePreview?.call();
    return previewReply ??
        sdkPreview(
          command: c,
          target: target,
          warnings: progressTargetWarnings(target, c),
        );
  }

  @override
  Future<ProgressMutationResult> execute(
    ProgressSessionScope s,
    ProgressCommand c,
    ProgressServerPreview p,
  ) async {
    executes++;
    commands.add(c);
    await beforeExecute?.call();
    if (loseBeforeCommit) {
      throw StateError('synthetic request outcome unavailable');
    }
    if (!receipts.containsKey(c.key)) {
      mutations++;
      receipts[c.key] = target;
    }
    if (loseAfterCommit) throw StateError('synthetic ACK lost after commit');
    return ProgressMutationResult(
      ProgressOutcome.applied,
      saved: receipts[c.key],
    );
  }
}

void main() {
  late Directory dir;
  late String path;
  late SqliteProgressPendingStore store;
  late RenewalGateway gateway;
  late ProgressPendingCoordinator coordinator;
  late ProgressSessionScope scope;
  late bool current;
  late ProgressCommand command;
  Future<Database> open() => databaseFactoryFfi.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: SqliteProgressPendingStore.configure,
      onCreate: (db, _) => SqliteProgressPendingStore.createSchema(db),
    ),
  );
  Future<void> stage() => store.stage(
    ProgressPendingCommand(
      backend: gateway.backend,
      ownerId: sdkOwner,
      command: command,
      expectedTarget: gateway.target,
    ),
    isCurrent: () => true,
  );
  Future<ProgressPendingRenewal> prepare() async =>
      (await coordinator.prepareRenewal(scope)).renewal!;
  Future<ProgressMutationResult> confirm(
    ProgressPendingRenewal ticket, {
    bool accepted = true,
    List<String> warnings = const [],
  }) => coordinator.confirmRenewal(
    scope,
    ticket,
    userConfirmed: accepted,
    acknowledgedWarnings: warnings,
  );
  Future<void> retained() async {
    final row = (await store.load(gateway.backend, sdkOwner))!;
    expect(row.command.key, command.key);
    expect(row.command.canonicalEnvelope, command.canonicalEnvelope);
    expect(
      progressCanonicalJson(row.expectedTarget),
      progressCanonicalJson(gateway.target),
    );
  }

  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('noura-renewal-');
    path = '${dir.path}/pending.db';
    store = SqliteProgressPendingStore(open: open);
    gateway = RenewalGateway();
    coordinator = ProgressPendingCoordinator(gateway: gateway, store: store);
    current = true;
    scope = ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => current);
    command = sdkCommand();
    await stage();
  });
  tearDown(() async {
    await store.close();
    await dir.delete(recursive: true);
  });

  test(
    'restart -> lookup+matching preview performs no write; explicit confirmation reuses original durable command',
    () async {
      await store.close();
      store = SqliteProgressPendingStore(open: open);
      coordinator = ProgressPendingCoordinator(gateway: gateway, store: store);
      final ticket = await prepare();
      expect(gateway.executes, 0);
      expect(gateway.lookups, 1);
      expect(gateway.previews, 1);
      await retained();
      gateway.beforeExecute = () async {
        await retained();
      };
      expect((await confirm(ticket)).outcome, ProgressOutcome.applied);
      expect(gateway.executes, 1);
      expect(gateway.mutations, 1);
      expect(
        gateway.commands.every(
          (c) =>
              c.key == command.key &&
              c.canonicalEnvelope == command.canonicalEnvelope,
        ),
        isTrue,
      );
      expect(await store.load(gateway.backend, sdkOwner), isNull);
      await expectLater(
        confirm(ticket),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 1);
    },
  );
  test('cancelled renewal does not execute, retire or allow reuse', () async {
    final ticket = await prepare();
    await expectLater(
      confirm(ticket, accepted: false),
      throwsA(isA<ProgressPendingFailure>()),
    );
    await expectLater(confirm(ticket), throwsA(isA<ProgressPendingFailure>()));
    await retained();
    expect(gateway.executes, 0);
  });
  test(
    'expired lease/proof is revalidated immediately before a renewed dispatch',
    () async {
      final ticket = await prepare();
      gateway.valid = false;
      await expectLater(
        confirm(ticket),
        throwsA(isA<ProgressPendingFailure>()),
      );
      await retained();
      expect(gateway.executes, 0);
    },
  );
  for (final variant in ['target', 'key', 'envelope']) {
    test(
      'fresh preview with changed $variant cannot renew original pending',
      () async {
        final c = variant == 'key'
            ? sdkCommand(key: '20000000-0000-0000-0000-000000000099')
            : variant == 'envelope'
            ? sdkCommand(
                data: {
                  'id': sdkRow,
                  'date': '2026-12-06',
                  'weight_kg': '71.00',
                },
              )
            : command;
        gateway.previewReply = sdkPreview(
          command: c,
          target: variant == 'target'
              ? {...sdkTarget(), 'waist_cm': '79.00'}
              : variant == 'envelope'
              ? sdkTarget(weight: '71.00')
              : gateway.target,
        );
        await expectLater(
          coordinator.prepareRenewal(scope),
          throwsA(isA<ProgressPendingFailure>()),
        );
        await retained();
        expect(gateway.executes, 0);
      },
    );
  }
  test(
    'already-applied lookup retires only exact receipt without preview or dispatch',
    () async {
      gateway.lookupOutcome = ProgressOutcome.applied;
      final check = await coordinator.prepareRenewal(scope);
      expect(check.result!.outcome, ProgressOutcome.applied);
      expect(check.renewal, isNull);
      expect(gateway.previews, 0);
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test(
    'receipt arriving between lookup and preview is reconciled without dispatch',
    () async {
      gateway.previewReply = ProgressMutationResult(
        ProgressOutcome.applied,
        saved: gateway.target,
      );
      final check = await coordinator.prepareRenewal(scope);
      expect(check.result!.outcome, ProgressOutcome.applied);
      expect(gateway.executes, 0);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  for (final outcome in [ProgressOutcome.unknown, ProgressOutcome.rejected]) {
    test('$outcome lookup never becomes authority to resend', () async {
      gateway.lookupOutcome = outcome;
      final check = await coordinator.prepareRenewal(scope);
      expect(check.renewal, isNull);
      expect(gateway.previews, 0);
      expect(gateway.executes, 0);
      await retained();
    });
  }
  test(
    'session replaced while awaiting preview cannot unlock or execute old owner',
    () async {
      gateway.beforePreview = () async {
        current = false;
      };
      await expectLater(
        coordinator.prepareRenewal(scope),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 0);
      await retained();
    },
  );
  test('prepare, reconcile and confirm share one owner busy fence', () async {
    final entered = Completer<void>(), release = Completer<void>();
    gateway.beforePreview = () async {
      entered.complete();
      await release.future;
    };
    final first = prepare();
    await entered.future;
    await expectLater(
      coordinator.prepareRenewal(scope),
      throwsA(isA<ProgressPendingFailure>()),
    );
    await expectLater(
      coordinator.reconcile(scope),
      throwsA(isA<ProgressPendingFailure>()),
    );
    release.complete();
    final ticket = await first;
    final executing = Completer<void>(), finish = Completer<void>();
    gateway.beforeExecute = () async {
      executing.complete();
      await finish.future;
    };
    final sent = confirm(ticket);
    await executing.future;
    await expectLater(confirm(ticket), throwsA(isA<ProgressPendingFailure>()));
    finish.complete();
    await sent;
    expect(gateway.executes, 1);
  });
  test(
    'lost renewed ACK after commit preserves row, next read retires without a second execute',
    () async {
      gateway.loseAfterCommit = true;
      final ticket = await prepare();
      await expectLater(
        confirm(ticket),
        throwsA(isA<ProgressPendingFailure>()),
      );
      await retained();
      final check = await coordinator.prepareRenewal(scope);
      expect(check.renewal, isNull);
      expect(check.result!.outcome, ProgressOutcome.applied);
      expect(gateway.executes, 1);
      expect(gateway.mutations, 1);
      expect(await store.load(gateway.backend, sdkOwner), isNull);
    },
  );
  test(
    'lost request before commit needs another explicit confirmation of the SAME key',
    () async {
      gateway.loseBeforeCommit = true;
      await expectLater(
        confirm(await prepare()),
        throwsA(isA<ProgressPendingFailure>()),
      );
      await retained();
      expect(gateway.executes, 1);
      gateway.loseBeforeCommit = false;
      final next = await prepare();
      expect(gateway.executes, 1);
      await confirm(next);
      expect(gateway.executes, 2);
      expect(gateway.mutations, 1);
      expect(gateway.commands.map((c) => c.key).toSet(), {command.key});
    },
  );
  test(
    'durable row changed after preview prevents execute and is not purged',
    () async {
      final ticket = await prepare();
      final db = await open();
      await db.rawUpdate('UPDATE pending_progress_commands SET command_key=?', [
        '20000000-0000-0000-0000-000000000099',
      ]);
      await expectLater(
        confirm(ticket),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(gateway.executes, 0);
      expect(
        (await store.load(gateway.backend, sdkOwner))!.command.key,
        isNot(command.key),
      );
    },
  );
}
