import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/dev/progress_native_diag.dart';
import 'package:noura/features/progress/application/progress_pending.dart';
import 'package:noura/features/progress/data/sqlite_progress_pending_store.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory temp;
  late SqliteProgressPendingStore store;
  final events = <Map<String, dynamic>>[];
  Future<Database> open() => databaseFactoryFfi.openDatabase(
    '${temp.path}/pending.db',
    options: OpenDatabaseOptions(
      version: 1,
      onConfigure: SqliteProgressPendingStore.configure,
      onCreate: (db, _) => SqliteProgressPendingStore.createSchema(db),
    ),
  );
  ProgressNativeDiag harness() => ProgressNativeDiag(
    store: store,
    emit: (event) async {
      events.add(event);
    },
  );
  setUp(() async {
    sqfliteFfiInit();
    temp = await Directory.systemTemp.createTemp('np-host-only-');
    store = SqliteProgressPendingStore(open: open);
    events.clear();
  });
  tearDown(() async {
    await store.close();
    await temp.delete(recursive: true);
  });
  test(
    'idle harness constructor makes no DB and rejects arbitrary command',
    () async {
      final h = harness();
      expect(await File('${temp.path}/pending.db').exists(), false);
      await expectLater(
        h.command('clear-all'),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(await File('${temp.path}/pending.db').exists(), false);
    },
  );
  test(
    'committed stage survives host close/reopen with exact bytes (not native proof)',
    () async {
      await harness().command('NP01.stage');
      final original = events.single['canonical_synthetic_row'];
      await store.close();
      store = SqliteProgressPendingStore(open: open);
      await harness().command('NP01.inspect');
      expect(events.last['canonical_synthetic_row'], original);
      expect(events.last['executes'], 0);
    },
  );
  test(
    'barrier fires only after durable stage and blocks overlapping command',
    () async {
      final h = harness(), reached = Completer<void>();
      final barrier = ProgressNativeDiag(
        store: store,
        emit: (e) async {
          events.add(e);
          reached.complete();
        },
      );
      unawaited(barrier.command('NP02.begin'));
      await reached.future;
      expect(events.last['checkpoint'], 'BEFORE_SYNTHETIC_EXECUTE');
      expect(events.last['executes'], 0);
      expect(await store.load(npBackend, npPending(2).ownerId), isNotNull);
      await expectLater(
        barrier.command('NP02.resume'),
        throwsA(isA<ProgressPendingFailure>()),
      );
      expect(h.busy, false);
    },
  );
  test(
    'withheld synthetic applied result then replacement coordinator lookup retires only applied',
    () async {
      final reached = Completer<void>();
      final old = ProgressNativeDiag(
        store: store,
        emit: (e) async {
          events.add(e);
          reached.complete();
        },
      );
      unawaited(old.command('NP03.begin'));
      await reached.future;
      expect(events.last['executes'], 1);
      expect(await store.load(npBackend, npPending(3).ownerId), isNotNull);
      await harness().command('NP03.resume');
      expect(await store.load(npBackend, npPending(3).ownerId), isNull);
      expect(events.last['checkpoint'], 'RETIRED_APPLIED_SYNTHETIC');
      expect(events.last['executes'], 0);
      expect(events.last['lookups'], 1);
    },
  );
  for (final mode in ['notFound', 'unknown', 'rejected', 'error']) {
    test('recovery $mode retains exact row and blocks another key', () async {
      final p = npPending(npSlot('NP04.$mode.begin'));
      await store.stage(p, isCurrent: () => true);
      await harness().command('NP04.$mode.resume');
      expect(await store.load(p.backend, p.ownerId), isNotNull);
      expect(events.last['checkpoint'], 'RETAINED_NO_RESEND');
      expect(events.last['executes'], 0);
    });
  }
  test(
    'real SQLite partition overwrite guard and invalidation rollback',
    () async {
      await harness().command('NP05.probe');
      expect(events.length, 3);
      expect(await store.load(npBackend, npPending(17).ownerId), isNull);
    },
  );
  test(
    'native ordinary SDK gate probe sends no Auth (host structural check only)',
    () async {
      await harness().command('NP08.probe');
      expect(events.last['checkpoint'], 'ORDINARY_GATE_BLOCKED');
    },
  );
}
