import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

String photoTestId(int n) =>
    '00000000-0000-0000-0000-${n.toString().padLeft(12, '0')}';
const photoTestBackend = 'http://127.0.0.1:48761';
ProgressPhotoIntent photoTestIntent({int owner = 1, int photo = 3}) =>
    ProgressPhotoIntent(
      backend: photoTestBackend,
      ownerId: photoTestId(owner),
      photoId: photoTestId(photo),
      date: ProgressDate.parse('2026-12-09'),
      timezone: 'UTC',
      preferenceVersion: 1,
    );
ProgressPhotoUploadResult photoTestReply(
  ProgressPhotoIntent intent, {
  ProgressPhotoUploadOutcome outcome = ProgressPhotoUploadOutcome.applied,
}) => ProgressPhotoUploadResult(
  backend: intent.backend,
  ownerId: intent.ownerId,
  photoId: intent.photoId,
  outcome: outcome,
  version: outcome == ProgressPhotoUploadOutcome.applied ? 3 : null,
);

class PhotoTestGateway implements ProgressPhotoUploadGateway {
  @override
  String get backend => photoTestBackend;
  @override
  bool isEnabled = true;
  int submits = 0, lookups = 0;
  Future<ProgressPhotoUploadResult> Function(ProgressPhotoIntent)? onSubmit,
      onLookup;
  Uint8List? borrowed;
  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
    Uint8List original,
  ) async {
    submits++;
    borrowed = original;
    return onSubmit == null ? photoTestReply(intent) : await onSubmit!(intent);
  }

  @override
  Future<ProgressPhotoUploadResult> reconcile(
    ProgressSessionScope scope,
    ProgressPhotoIntent intent,
  ) async {
    lookups++;
    return onLookup == null ? photoTestReply(intent) : await onLookup!(intent);
  }
}

void main() {
  late Directory dir;
  late String path;
  late SqliteProgressPhotoJournal journal;
  late PhotoTestGateway gateway;
  late ProgressPhotoSubmission flow;
  late ProgressSessionScope scope;
  ProgressSessionScope? currentScope;
  var ids = 0, opens = 0;
  Future<Database> open() {
    opens++;
    return databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: 1,
        onConfigure: SqliteProgressPhotoJournal.configure,
        onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
      ),
    );
  }

  ProgressPhotoSubmission make({bool production = false}) => production
      ? ProgressPhotoSubmission(
          gateway: gateway,
          journal: journal,
          currentScope: () => currentScope,
          newPhotoId: () {
            ids++;
            return photoTestId(ids + 10);
          },
        )
      : ProgressPhotoSubmission.forTesting(
          gateway: gateway,
          journal: journal,
          currentScope: () => currentScope,
          newPhotoId: () {
            ids++;
            return photoTestId(ids + 10);
          },
        );
  Future<ProgressPhotoUploadResult> submit({
    ProgressSessionScope? forScope,
    bool confirmed = true,
    Uint8List? bytes,
  }) => flow.submitConfirmed(
    forScope ?? scope,
    userConfirmed: confirmed,
    date: ProgressDate.parse('2026-12-09'),
    timezone: 'UTC',
    preferenceVersion: 1,
    original: bytes ?? Uint8List.fromList([137, 80, 78, 71]),
  );
  setUp(() async {
    sqfliteFfiInit();
    dir = await Directory.systemTemp.createTemp(
      'noura-photo-journal-SYNTHETIC-',
    );
    path = '${dir.path}/journal.db';
    journal = SqliteProgressPhotoJournal(open: open);
    gateway = PhotoTestGateway();
    scope = ProgressSessionScope(
      ownerId: photoTestId(1),
      isCurrent: () => true,
    );
    currentScope = scope;
    ids = opens = 0;
    flow = make();
  });
  tearDown(() async {
    flow.dispose();
    await journal.close();
  }); // Synthetic evidence retained.

  test(
    'production gate closes before DB, ID, gateway submit or recovery',
    () async {
      flow = make(production: true);
      await expectLater(
        submit(),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await expectLater(
        flow.reconcile(scope, userConfirmed: true),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect([opens, ids, gateway.submits, gateway.lookups], [0, 0, 0, 0]);
      expect(File(path).existsSync(), isFalse);
    },
  );
  test('unconfirmed and oversized input have zero journal/ID/I-O', () async {
    await expectLater(
      submit(confirmed: false),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    await expectLater(
      submit(bytes: Uint8List(10485761)),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    expect([opens, ids, gateway.submits], [0, 0, 0]);
  });
  test(
    'file-backed journal commits minimal metadata before dispatch; applied retires exact row',
    () async {
      gateway.onSubmit = (intent) async {
        expect(
          (await journal.load(intent.backend, intent.ownerId))!.sameAs(intent),
          isTrue,
        );
        final db = await open();
        final rows = await db.query('pending_progress_photos');
        expect(rows.single.keys.toSet(), {
          'backend',
          'owner_id',
          'photo_id',
          'logical_date',
          'timezone',
          'preference_version',
        });
        await db.close();
        return photoTestReply(intent);
      };
      final original = Uint8List.fromList([137, 80, 78, 71]);
      expect(
        (await submit(bytes: original)).outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect(await journal.load(photoTestBackend, scope.ownerId), isNull);
      expect(gateway.borrowed, everyElement(0));
      expect(original, [137, 80, 78, 71]);
    },
  );
  test(
    'lost response survives close/reopen and same-ID recovery without image/new ID/upload',
    () async {
      gateway.onSubmit = (_) async =>
          throw StateError('SYNTHETIC_LOST_AFTER_SERVER_COMMIT');
      await expectLater(
        submit(),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      final pending = await journal.load(photoTestBackend, scope.ownerId);
      expect(pending, isNotNull);
      flow.dispose();
      await journal.close();
      journal = SqliteProgressPhotoJournal(open: open);
      flow = make();
      gateway.onLookup = (intent) async {
        expect(intent.sameAs(pending!), isTrue);
        return photoTestReply(intent);
      };
      expect(
        (await flow.reconcile(scope, userConfirmed: true))!.outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect([ids, gateway.submits, gateway.lookups], [1, 1, 1]);
      expect(await journal.load(photoTestBackend, scope.ownerId), isNull);
    },
  );
  for (final outcome in [
    ProgressPhotoUploadOutcome.unresolved,
    ProgressPhotoUploadOutcome.rejected,
  ]) {
    test(
      '$outcome retains same journal row; new confirm cannot generate another ID or upload',
      () async {
        gateway.onSubmit = (intent) async =>
            photoTestReply(intent, outcome: outcome);
        expect((await submit()).outcome, outcome);
        final first = await journal.load(photoTestBackend, scope.ownerId);
        await expectLater(
          submit(),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect([ids, gateway.submits], [1, 1]);
        gateway.onLookup = (intent) async =>
            photoTestReply(intent, outcome: outcome);
        await flow.reconcile(scope, userConfirmed: true);
        expect(
          (await journal.load(photoTestBackend, scope.ownerId))!.sameAs(first!),
          isTrue,
        );
      },
    );
  }
  test(
    'stage crash boundary remains pending with zero upload, only lookup on replacement',
    () async {
      final intent = photoTestIntent();
      await journal.stageOnce(intent, isCurrent: () => true);
      await journal.close();
      journal = SqliteProgressPhotoJournal(open: open);
      flow = make();
      gateway.onLookup = (p) async =>
          photoTestReply(p, outcome: ProgressPhotoUploadOutcome.unresolved);
      await flow.reconcile(scope, userConfirmed: true);
      expect([gateway.submits, gateway.lookups, ids], [0, 1, 0]);
      expect(
        (await journal.load(photoTestBackend, scope.ownerId))!.photoId,
        intent.photoId,
      );
    },
  );
  test(
    'journal duplicate stage is denied even when identical, across two stores',
    () async {
      final intent = photoTestIntent();
      final other = SqliteProgressPhotoJournal(open: open);
      try {
        await journal.stageOnce(intent, isCurrent: () => true);
        await expectLater(
          other.stageOnce(intent, isCurrent: () => true),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(
          (await other.load(intent.backend, intent.ownerId))!.sameAs(intent),
          isTrue,
        );
      } finally {
        await other.close();
      }
    },
  );
  test(
    'two coordinators cannot dispatch while one durable account slot is unresolved',
    () async {
      final entered = Completer<void>(), done = Completer<void>();
      gateway.onSubmit = (intent) async {
        entered.complete();
        await done.future;
        return photoTestReply(
          intent,
          outcome: ProgressPhotoUploadOutcome.unresolved,
        );
      };
      final first = submit();
      await entered.future;
      final other = make();
      try {
        await expectLater(
          other.submitConfirmed(
            scope,
            userConfirmed: true,
            date: ProgressDate.parse('2026-12-09'),
            timezone: 'UTC',
            preferenceVersion: 1,
            original: Uint8List.fromList([1]),
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect([ids, gateway.submits], [1, 1]);
      } finally {
        done.complete();
        await first;
        other.dispose();
      }
    },
  );
  test(
    'stage/retire scope invalidation inside SQL transaction rolls back',
    () async {
      final intent = photoTestIntent();
      var ticks = 0;
      await expectLater(
        journal.stageOnce(intent, isCurrent: () => ++ticks < 2),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(await journal.load(intent.backend, intent.ownerId), isNull);
      await journal.stageOnce(intent, isCurrent: () => true);
      ticks = 0;
      await expectLater(
        journal.retireApplied(
          intent,
          photoTestReply(intent),
          isCurrent: () => ++ticks < 2,
        ),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(await journal.load(intent.backend, intent.ownerId), isNotNull);
    },
  );
  test('wrong receipt owner/photo and mismatched row never retire', () async {
    final intent = photoTestIntent();
    await journal.stageOnce(intent, isCurrent: () => true);
    await expectLater(
      journal.retireApplied(
        intent,
        photoTestReply(photoTestIntent(owner: 2)),
        isCurrent: () => true,
      ),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    final other = photoTestIntent(photo: 4);
    await expectLater(
      journal.retireApplied(
        other,
        photoTestReply(other),
        isCurrent: () => true,
      ),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    expect(await journal.load(intent.backend, intent.ownerId), isNotNull);
  });
  for (final replacementOwner in [1, 2]) {
    test(
      'same-owner/new-owner replacement suppresses stale completion and preserves original pending ($replacementOwner)',
      () async {
        final entered = Completer<void>(), done = Completer<void>();
        gateway.onSubmit = (intent) async {
          entered.complete();
          await done.future;
          return photoTestReply(intent);
        };
        final first = submit();
        final checked = expectLater(
          first,
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        await entered.future;
        currentScope = ProgressSessionScope(
          ownerId: photoTestId(replacementOwner),
          isCurrent: () => true,
        );
        done.complete();
        await checked;
        expect(await journal.load(photoTestBackend, scope.ownerId), isNotNull);
        if (replacementOwner == 2) {
          expect(
            await flow.reconcile(currentScope!, userConfirmed: true),
            isNull,
          );
          expect(gateway.lookups, 0);
        } else {
          expect(
            (await flow.reconcile(currentScope!, userConfirmed: true))!.outcome,
            ProgressPhotoUploadOutcome.applied,
          );
        }
      },
    );
  }
  test(
    'old finally cannot unlock replacement same-owner reconciliation busy operation',
    () async {
      final entered = Completer<void>(),
          done = Completer<void>(),
          enteredLookup = Completer<void>(),
          doneLookup = Completer<void>();
      gateway.onSubmit = (intent) async {
        entered.complete();
        await done.future;
        return photoTestReply(intent);
      };
      final old = submit();
      final oldCheck = expectLater(
        old,
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await entered.future;
      final next = ProgressSessionScope(
        ownerId: scope.ownerId,
        isCurrent: () => true,
      );
      currentScope = next;
      gateway.onLookup = (intent) async {
        enteredLookup.complete();
        await doneLookup.future;
        return photoTestReply(intent);
      };
      final recovery = flow.reconcile(next, userConfirmed: true);
      await enteredLookup.future;
      done.complete();
      await oldCheck;
      await expectLater(
        flow.reconcile(next, userConfirmed: true),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(gateway.lookups, 1);
      doneLookup.complete();
      await recovery;
    },
  );
  test('disposed submission cannot retire a late applied result', () async {
    final entered = Completer<void>(), done = Completer<void>();
    gateway.onSubmit = (intent) async {
      entered.complete();
      await done.future;
      return photoTestReply(intent);
    };
    final result = submit();
    final checked = expectLater(
      result,
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    await entered.future;
    flow.dispose();
    done.complete();
    await checked;
    expect(await journal.load(photoTestBackend, scope.ownerId), isNotNull);
  });
  test(
    'memory/URI databases and incompatible schema are rejected without migration',
    () async {
      final memory = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
        ),
      );
      final bad = SqliteProgressPhotoJournal(open: () async => memory);
      await expectLater(
        bad.load(photoTestBackend, scope.ownerId),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(memory.isOpen, isFalse);
      final db = await databaseFactoryFfi.openDatabase(path);
      await db.execute('CREATE TABLE retained_marker (v TEXT)');
      await db.close();
      await expectLater(
        journal.load(photoTestBackend, scope.ownerId),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      final reopened = await databaseFactoryFfi.openDatabase(path);
      expect(await reopened.query('retained_marker'), isEmpty);
      await reopened.close();
    },
  );

  test(
    'independent SQLite connections race: exactly one durable admission; closing another owner does not close this journal',
    () async {
      final other = SqliteProgressPhotoJournal(open: open),
          intent = photoTestIntent();
      try {
        await journal.load(intent.backend, intent.ownerId);
        await other.load(intent.backend, intent.ownerId);
        Future<bool> stage(SqliteProgressPhotoJournal j) async {
          try {
            await j.stageOnce(intent, isCurrent: () => true);
            return true;
          } catch (_) {
            return false;
          }
        }

        final results = await Future.wait([stage(journal), stage(other)]);
        expect(results.where((v) => v).length, 1);
        await other.close();
        expect(
          (await journal.load(intent.backend, intent.ownerId))!.sameAs(intent),
          isTrue,
        );
        final inspection = await open();
        try {
          expect(
            (await inspection.rawQuery(
              'PRAGMA synchronous',
            )).single.values.single,
            2,
          );
        } finally {
          await inspection.close();
        }
      } finally {
        await other.close();
      }
    },
  );
}
