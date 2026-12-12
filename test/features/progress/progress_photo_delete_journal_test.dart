import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_delete_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;

ProgressPhotoDeleteIntent deleteIntent({
  int owner = 1,
  int photo = 3,
  int command = 4,
  int version = 3,
}) => ProgressPhotoDeleteIntent(
  backend: photoTestBackend,
  ownerId: photoTestId(owner),
  photoId: photoTestId(photo),
  expectedVersion: version,
  commandId: photoTestId(command),
);
ProgressPhotoDeleteResult deleteReply(
  ProgressPhotoDeleteIntent intent, {
  ProgressPhotoDeleteOutcome outcome = ProgressPhotoDeleteOutcome.pending,
}) => ProgressPhotoDeleteResult(
  intent: intent,
  outcome: outcome,
  absenceVerified: outcome == ProgressPhotoDeleteOutcome.deleted,
  version: outcome == ProgressPhotoDeleteOutcome.unresolved
      ? null
      : intent.expectedVersion +
            (outcome == ProgressPhotoDeleteOutcome.deleted ? 2 : 1),
);

class DeleteTestGateway implements ProgressPhotoDeleteGateway {
  @override
  String get backend => photoTestBackend;
  @override
  bool isEnabled = true;
  int requests = 0, lookups = 0;
  Future<ProgressPhotoDeleteResult> Function(
    ProgressSessionScope,
    ProgressPhotoDeleteIntent,
  )? onRequest,
      onLookup;
  ProgressPhotoDeleteIntent? last;
  @override
  Future<ProgressPhotoDeleteResult> request(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
  ) async {
    requests++;
    last = i;
    return onRequest == null ? deleteReply(i) : await onRequest!(s, i);
  }

  @override
  Future<ProgressPhotoDeleteResult> lookup(
    ProgressSessionScope s,
    ProgressPhotoDeleteIntent i,
  ) async {
    lookups++;
    last = i;
    return onLookup == null ? deleteReply(i) : await onLookup!(s, i);
  }
}

void main() {
  late Directory dir;
  late String path;
  late SqliteProgressPhotoDeleteJournal journal;
  late DeleteTestGateway gateway;
  late ProgressPhotoDeletion flow;
  late ProgressSessionScope scope;
  ProgressSessionScope? current;
  var ids = 0, opens = 0;
  Future<Database> open() {
    opens++;
    return databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: 1,
        onConfigure: SqliteProgressPhotoDeleteJournal.configure,
        onCreate: (db, _) => SqliteProgressPhotoDeleteJournal.createSchema(db),
      ),
    );
  }

  ProgressPhotoDeletion make({bool production = false}) => production
      ? ProgressPhotoDeletion(
          gateway: gateway,
          journal: journal,
          currentScope: () => current,
          newCommandId: () {
            ids++;
            return photoTestId(10 + ids);
          },
        )
      : ProgressPhotoDeletion.forTesting(
          gateway: gateway,
          journal: journal,
          currentScope: () => current,
          newCommandId: () {
            ids++;
            return photoTestId(10 + ids);
          },
        );
  ProgressPhoto photo({
    int owner = 1,
    int id = 3,
    int version = 3,
    ProgressPhotoState state = ProgressPhotoState.ready,
  }) => ProgressPhoto(
    id: photoTestId(id),
    ownerId: photoTestId(owner),
    date: ProgressDate.parse('2026-12-10'),
    version: version,
    state: state,
  );
  Future<ProgressPhotoDeleteResult> submit({
    bool confirmed = true,
    ProgressPhoto? target,
    ProgressSessionScope? s,
  }) => flow.submitConfirmed(
    s ?? scope,
    userConfirmed: confirmed,
    photo: target ?? photo(),
  );
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp('noura-delete-SYNTHETIC-');
    path = '${dir.path}/delete.db';
    ids = opens = 0;
    journal = SqliteProgressPhotoDeleteJournal(open: open);
    gateway = DeleteTestGateway();
    scope = ProgressSessionScope(
      ownerId: photoTestId(1),
      isCurrent: () => true,
    );
    current = scope;
    flow = make();
  });
  tearDown(() async {
    flow.dispose();
    await journal.close();
    await dir.delete(recursive: true);
  });

  test(
    'closed production gate and unconfirmed intent do no file/ID/HTTP work',
    () async {
      flow.dispose();
      flow = make(production: true);
      await expectLater(submit(), throwsA(isA<ProgressPhotoDeleteFailure>()));
      expect(opens, 0);
      expect(ids, 0);
      expect(gateway.requests, 0);
      flow.dispose();
      flow = make();
      await expectLater(
        submit(confirmed: false),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(opens, 0);
      expect(ids, 0);
    },
  );
  test(
    'foreign owner, tombstone, nonUUID and exhausted version fail before staging',
    () async {
      for (final p in [
        photo(owner: 2),
        photo(state: ProgressPhotoState.deletePending),
        photo(state: ProgressPhotoState.deleted),
        photo(version: 2147483646),
      ]) {
        await expectLater(
          submit(target: p),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
      }
      expect(opens, 0);
      expect(ids, 0);
      expect(gateway.requests, 0);
    },
  );
  test(
    'commit durable intent before one HTTP; pending ACK never retires',
    () async {
      gateway.onRequest = (s, i) async {
        expect((await journal.load(i.backend, i.ownerId))!.sameAs(i), isTrue);
        return deleteReply(i);
      };
      final r = await submit();
      expect(r.outcome, ProgressPhotoDeleteOutcome.pending);
      expect(
        (await journal.load(photoTestBackend, scope.ownerId))!.sameAs(r.intent),
        isTrue,
      );
      await expectLater(
        submit(target: photo(id: 9)),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(ids, 1);
      expect(gateway.requests, 1);
    },
  );
  for (final name in ['throw', 'unresolved', 'pending']) {
    test(
      'restart after $name: original command/status only until verified deletion',
      () async {
        gateway.onRequest = (s, i) async {
          if (name == 'throw') throw StateError('SYNTHETIC_LOST_REPLY');
          return deleteReply(
            i,
            outcome: name == 'unresolved'
                ? ProgressPhotoDeleteOutcome.unresolved
                : ProgressPhotoDeleteOutcome.pending,
          );
        };
        try {
          await submit();
        } on ProgressPhotoDeleteFailure {
          /* preserved */
        }
        final saved = (await journal.load(photoTestBackend, scope.ownerId))!;
        flow.dispose();
        await journal.close();
        journal = SqliteProgressPhotoDeleteJournal(open: open);
        flow = make();
        gateway.onLookup = (s, i) async {
          expect(i.sameAs(saved), isTrue);
          return deleteReply(i, outcome: ProgressPhotoDeleteOutcome.unresolved);
        };
        expect(
          (await flow.reconcile(scope, userConfirmed: true))!.outcome,
          ProgressPhotoDeleteOutcome.unresolved,
        );
        expect(
          (await journal.load(photoTestBackend, scope.ownerId))!.sameAs(saved),
          isTrue,
        );
        expect(gateway.requests, 1);
        expect(ids, 1);
        gateway.onLookup = (s, i) async =>
            deleteReply(i, outcome: ProgressPhotoDeleteOutcome.deleted);
        expect(
          (await flow.reconcile(scope, userConfirmed: true))!.outcome,
          ProgressPhotoDeleteOutcome.deleted,
        );
        expect(await journal.load(photoTestBackend, scope.ownerId), isNull);
        expect(ids, 1);
        expect(gateway.requests, 1);
      },
    );
  }
  test(
    'crash after journal commit before dispatch cannot automatically recreate request',
    () async {
      final i = deleteIntent();
      await journal.stageOnce(i, isCurrent: () => true);
      await journal.close();
      journal = SqliteProgressPhotoDeleteJournal(open: open);
      flow.dispose();
      flow = make();
      gateway.onLookup = (s, i) async =>
          deleteReply(i, outcome: ProgressPhotoDeleteOutcome.unresolved);
      await flow.reconcile(scope, userConfirmed: true);
      await expectLater(submit(), throwsA(isA<ProgressPhotoDeleteFailure>()));
      expect(ids, 0);
      expect(gateway.requests, 0);
      expect(gateway.lookups, 1);
      expect((await journal.load(i.backend, i.ownerId))!.sameAs(i), isTrue);
    },
  );
  test(
    'empty journal recovery and explicit confirmation never manufacture a key',
    () async {
      await expectLater(
        flow.reconcile(scope, userConfirmed: false),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(opens, 0);
      expect(await flow.reconcile(scope, userConfirmed: true), isNull);
      expect(gateway.lookups, 0);
      expect(ids, 0);
    },
  );
  test(
    'five metadata fields, FULL sync, no images/token/session fields',
    () async {
      await submit();
      final db = await open();
      try {
        final names = (await db.rawQuery(
          'PRAGMA table_info(pending_progress_photo_deletions)',
        )).map((x) => x['name']).toList();
        expect(names, [
          'backend',
          'owner_id',
          'photo_id',
          'expected_version',
          'command_id',
        ]);
        expect(
          (await db.rawQuery('PRAGMA synchronous')).single.values.single,
          2,
        );
      } finally {
        await db.close();
      }
    },
  );
  test(
    'independent connections admit only one command, including identical replay',
    () async {
      final other = SqliteProgressPhotoDeleteJournal(open: open),
          i = deleteIntent();
      try {
        final all = await Future.wait([
          journal
              .stageOnce(i, isCurrent: () => true)
              .then((_) => true, onError: (_) => false),
          other
              .stageOnce(deleteIntent(command: 8), isCurrent: () => true)
              .then((_) => true, onError: (_) => false),
        ]);
        expect(all.where((x) => x).length, 1);
        await expectLater(
          other.stageOnce(
            (await journal.load(i.backend, i.ownerId))!,
            isCurrent: () => true,
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
      } finally {
        await other.close();
      }
    },
  );
  test(
    'retirement binds every field; mismatching result or target cannot remove pending',
    () async {
      final i = deleteIntent();
      await journal.stageOnce(i, isCurrent: () => true);
      for (final wrong in [
        deleteIntent(photo: 9),
        deleteIntent(command: 9),
        deleteIntent(version: 2),
        deleteIntent(owner: 2),
      ]) {
        await expectLater(
          journal.retireVerified(
            i,
            deleteReply(wrong, outcome: ProgressPhotoDeleteOutcome.deleted),
            isCurrent: () => true,
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        if (wrong.ownerId == i.ownerId) {
          await expectLater(
            journal.retireVerified(
              wrong,
              deleteReply(wrong, outcome: ProgressPhotoDeleteOutcome.deleted),
              isCurrent: () => true,
            ),
            throwsA(isA<ProgressPhotoDeleteFailure>()),
          );
        }
        expect((await journal.load(i.backend, i.ownerId))!.sameAs(i), isTrue);
      }
    },
  );
  test(
    'scope loss inside admission/retirement rolls transaction back',
    () async {
      final i = deleteIntent();
      var calls = 0;
      await expectLater(
        journal.stageOnce(i, isCurrent: () => ++calls == 1),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(await journal.load(i.backend, i.ownerId), isNull);
      await journal.stageOnce(i, isCurrent: () => true);
      calls = 0;
      await expectLater(
        journal.retireVerified(
          i,
          deleteReply(i, outcome: ProgressPhotoDeleteOutcome.deleted),
          isCurrent: () => ++calls == 1,
        ),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect((await journal.load(i.backend, i.ownerId))!.sameAs(i), isTrue);
    },
  );
  for (final sameOwner in [false, true]) {
    test(
      'stale completion cannot clear/return success or unlock new scope busy sameOwner=$sameOwner',
      () async {
        final oldReply = Completer<ProgressPhotoDeleteResult>();
        final oldStarted = Completer<void>();
        gateway.onRequest = (s, i) {
          oldStarted.complete();
          return oldReply.future;
        };
        final oldWork = submit();
        await oldStarted.future;
        final oldIntent = gateway.last!;
        final replacement = ProgressSessionScope(
          ownerId: photoTestId(sameOwner ? 1 : 2),
          isCurrent: () => true,
        );
        current = replacement;
        final nextReply = Completer<ProgressPhotoDeleteResult>();
        final nextStarted = Completer<void>();
        gateway.onLookup = (s, i) {
          nextStarted.complete();
          return nextReply.future;
        };
        gateway.onRequest = (s, i) {
          nextStarted.complete();
          return nextReply.future;
        };
        final next = sameOwner
            ? flow.reconcile(replacement, userConfirmed: true)
            : submit(s: replacement, target: photo(owner: 2));
        await nextStarted.future;
        final nextIntent = gateway.last!;
        oldReply.complete(
          deleteReply(oldIntent, outcome: ProgressPhotoDeleteOutcome.deleted),
        );
        await expectLater(oldWork, throwsA(isA<ProgressPhotoDeleteFailure>()));
        await expectLater(
          flow.reconcile(replacement, userConfirmed: true),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        nextReply.complete(deleteReply(nextIntent));
        expect((await next)!.outcome, ProgressPhotoDeleteOutcome.pending);
        expect(
          (await journal.load(
            oldIntent.backend,
            oldIntent.ownerId,
          ))!.sameAs(oldIntent),
          isTrue,
        );
      },
    );
  }
  test(
    'forged completion never retires; genuine deleted retires once idempotently',
    () async {
      await submit();
      final i = (await journal.load(photoTestBackend, scope.ownerId))!;
      gateway.onLookup = (s, x) async => deleteReply(
        deleteIntent(command: 99),
        outcome: ProgressPhotoDeleteOutcome.deleted,
      );
      await expectLater(
        flow.reconcile(scope, userConfirmed: true),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect((await journal.load(i.backend, i.ownerId))!.sameAs(i), isTrue);
      await journal.retireVerified(
        i,
        deleteReply(i, outcome: ProgressPhotoDeleteOutcome.deleted),
        isCurrent: () => true,
      );
      await journal.retireVerified(
        i,
        deleteReply(i, outcome: ProgressPhotoDeleteOutcome.deleted),
        isCurrent: () => true,
      );
      expect(await journal.load(i.backend, i.ownerId), isNull);
    },
  );
  test(
    'invalid result cannot equate tombstone version/false proof with deletion',
    () {
      final i = deleteIntent();
      expect(
        () => ProgressPhotoDeleteResult(
          intent: i,
          outcome: ProgressPhotoDeleteOutcome.deleted,
          absenceVerified: false,
          version: 5,
        ),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(
        () => ProgressPhotoDeleteResult(
          intent: i,
          outcome: ProgressPhotoDeleteOutcome.deleted,
          absenceVerified: true,
          version: 4,
        ),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
    },
  );
  test(
    'in-memory/foreign schema is rejected without deleting original data',
    () async {
      final memory = SqliteProgressPhotoDeleteJournal(
        open: () => databaseFactoryFfi.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: 1,
            onConfigure: SqliteProgressPhotoDeleteJournal.configure,
            onCreate: (db, _) =>
                SqliteProgressPhotoDeleteJournal.createSchema(db),
          ),
        ),
      );
      await expectLater(
        memory.load(photoTestBackend, scope.ownerId),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      await memory.close();
      final foreignPath = '${dir.path}/foreign.db';
      final foreign = await databaseFactoryFfi.openDatabase(foreignPath);
      await foreign.execute('CREATE TABLE keep_me(value TEXT)');
      await foreign.insert('keep_me', {'value': 'SYNTHETIC'});
      await foreign.setVersion(1);
      await foreign.close();
      final store = SqliteProgressPhotoDeleteJournal(
        open: () => databaseFactoryFfi.openDatabase(foreignPath),
      );
      await expectLater(
        store.load(photoTestBackend, scope.ownerId),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      await store.close();
      final preserved = await databaseFactoryFfi.openDatabase(foreignPath);
      expect((await preserved.query('keep_me')).single['value'], 'SYNTHETIC');
      await preserved.close();
    },
  );
}
