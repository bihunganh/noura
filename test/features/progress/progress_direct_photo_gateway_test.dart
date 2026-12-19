import 'package:noura/dev/progress_candidate_qa_probes.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_delete_journal.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_native_photo_picker_test.dart' show entryTestJpeg;
import 'progress_photo_journal_test.dart'
    show photoTestId, photoTestBackend, photoTestIntent;

class DirectPhotoFakeIo implements ProgressDirectPhotoIo {
  Map<String, dynamic>? row;
  int uploads = 0, removes = 0, reserves = 0, begins = 0, inspects = 0;
  bool beginAckLost = false,
      beginRace = false,
      uploadAckLost = false,
      removeAckLost = false,
      unknownWriter = false,
      removeDoesNothing = false;
  Future<void> Function()? waitUpload;
  final jpeg = entryTestJpeg();
  @override
  Future<Map<String, dynamic>?> rpc(
    ProgressSessionScope s,
    String name,
    Map<String, dynamic> fields,
  ) async {
    final id = fields['p_photo'];
    if (name == 'sdk_photo_reserve') {
      reserves++;
      row ??= {
        'photo_id': id,
        'owner_id': s.ownerId,
        'date': fields['p_day'],
        'state': 'reserved',
        'version': 1,
        'object_present': false,
        'writer_settled': false,
        'dispatched': false,
        'delete_command': null,
        'delete_base': null,
        'absence_verified': false,
        'proof_scope':
            'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE',
        'stored_bytes': fields['p_bytes'],
        'content_sha256': fields['p_sha256'],
      };
    } else if (name == 'sdk_photo_begin') {
      begins++;
      final allowed = row?['dispatched'] == false;
      row?['dispatched'] = true;
      row?['state'] = 'uploading';
      row?['version'] = 2;
      if (beginAckLost) throw StateError('ACK lost');
      return {'photo_id': id, 'dispatch_allowed': allowed && !beginRace};
    } else if (name == 'sdk_photo_delete') {
      row?['state'] = 'delete_pending';
      row?['version'] = (fields['p_expected'] as int) + 1;
      row?['delete_command'] = fields['p_command'];
      row?['delete_base'] = fields['p_expected'];
    } else if (name == 'sdk_photo_inspect') {
      inspects++;
    }
    if (row?['state'] == 'uploading' && row?['object_present'] == true) {
      row?['state'] = 'ready';
      row?['version'] = 3;
    }
    if (row?['state'] == 'delete_pending' &&
        row?['object_present'] == false &&
        row?['writer_settled'] == true) {
      row?['state'] = 'deleted';
      row?['version'] = (row!['delete_base'] as int) + 2;
      row?['absence_verified'] = true;
    }
    if (row != null) {
      row!['object_verified'] =
          row!['object_present'] == true && row!['writer_settled'] == true;
    }
    return row == null ? null : Map<String, dynamic>.from(row!);
  }

  @override
  Future<void> upload(
    ProgressSessionScope s,
    String path,
    Uint8List bytes,
  ) async {
    uploads++;
    expect(path.endsWith('${row!['photo_id']}.jpg'), isTrue);
    expect(bytes, orderedEquals(jpeg));
    await waitUpload?.call();
    if (!unknownWriter) {
      row?['object_present'] = true;
      row?['writer_settled'] = true;
    }
    if (uploadAckLost || unknownWriter) {
      throw StateError('SYNTHETIC_ACK_UNKNOWN');
    }
  }

  @override
  Future<void> remove(ProgressSessionScope s, String path) async {
    removes++;
    expect(row?['state'], 'delete_pending');
    if (!removeDoesNothing) row?['object_present'] = false;
    if (removeAckLost) throw StateError('SYNTHETIC_REMOVE_ACK_UNKNOWN');
  }

  @override
  Future<Uint8List> download(ProgressSessionScope s, String path) async =>
      Uint8List.fromList(jpeg);
  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  late Directory dir;
  late SqliteProgressPhotoJournal uploadJournal;
  late SqliteProgressPhotoDeleteJournal deleteJournal;
  late DirectPhotoFakeIo io;
  late ProgressSessionScope scope;
  ProgressSessionScope? current;
  late ProgressDirectPhotoGateway gateway;
  late ProgressPhotoSubmission upload;
  Future<Database> openUpload() => databaseFactoryFfi.openDatabase(
    '${dir.path}/upload.db',
    options: OpenDatabaseOptions(
      singleInstance: false,
      version: 1,
      onConfigure: SqliteProgressPhotoJournal.configure,
      onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
    ),
  );
  Future<Database> openDelete() => databaseFactoryFfi.openDatabase(
    '${dir.path}/delete.db',
    options: OpenDatabaseOptions(
      singleInstance: false,
      version: 1,
      onConfigure: SqliteProgressPhotoDeleteJournal.configure,
      onCreate: (db, _) => SqliteProgressPhotoDeleteJournal.createSchema(db),
    ),
  );
  ProgressPhotoSubmission newUpload() => ProgressPhotoSubmission(
    policy: ProgressRuntimePolicy.forSyntheticTests(photoTestBackend),
    gateway: gateway,
    journal: uploadJournal,
    currentScope: () => current,
    newPhotoId: () => photoTestId(3),
  );
  void bindLostAck({bool uploadAck = false, bool removeAck = false}) {
    upload.dispose();
    gateway.dispose();
    gateway = ProgressDirectPhotoGateway(
      policy: ProgressRuntimePolicy.forSyntheticTests(photoTestBackend),
      backend: photoTestBackend,
      currentScope: () => current,
      io: ProgressQaLostAckIo.forSyntheticTests(
        backend: photoTestBackend,
        inner: io,
        afterUpload: uploadAck,
        afterRemove: removeAck,
      ),
    );
    upload = newUpload();
  }

  setUp(() async {
    dir = await Directory.systemTemp.createTemp(
      'noura-direct-photo-SYNTHETIC-',
    );
    uploadJournal = SqliteProgressPhotoJournal(open: openUpload);
    deleteJournal = SqliteProgressPhotoDeleteJournal(open: openDelete);
    io = DirectPhotoFakeIo();
    scope = ProgressSessionScope(
      ownerId: photoTestId(1),
      isCurrent: () => true,
    );
    current = scope;
    gateway = ProgressDirectPhotoGateway(
      policy: ProgressRuntimePolicy.forSyntheticTests(photoTestBackend),
      backend: photoTestBackend,
      io: io,
      currentScope: () => current,
    );
    upload = newUpload();
  });
  tearDown(() async {
    upload.dispose();
    gateway.dispose();
    await uploadJournal.close();
    await deleteJournal.close();
  });
  Future<ProgressPhotoUploadResult> submit({bool confirmed = true}) =>
      upload.submitConfirmed(
        scope,
        userConfirmed: confirmed,
        date: photoTestIntent().date,
        timezone: 'UTC',
        preferenceVersion: 1,
        original: Uint8List.fromList(io.jpeg),
      );
  group('M6 explicitly confirmed first upload of an existing reservation', () {
    late ProgressPhotoReservation proof;
    late bool deleteFree;
    late int preference;
    Future<ProgressPhotoUploadResult> resume({
      Uint8List? bytes,
      bool confirmed = true,
    }) => upload.continueFirstUpload(
      proof,
      jpeg: bytes ?? io.jpeg,
      userConfirmed: confirmed,
      isCurrent: () => identical(scope, current),
      readCalendar: () async => ProgressCalendar(
        scope: scope,
        today: ProgressDate.parse('2026-12-15'),
        timezone: 'UTC',
        preferenceVersion: preference,
        observedAtUtc: DateTime.utc(2026, 12, 15),
        expiresAtUtc: DateTime.utc(2026, 12, 15, 0, 1),
      ),
    );
    setUp(() async {
      deleteFree = true;
      preference = 1;
      upload.dispose();
      gateway.dispose();
      gateway = ProgressDirectPhotoGateway.forTesting(
        backend: photoTestBackend,
        io: io,
        currentScope: () => current,
      );
      upload = ProgressPhotoSubmission.forTesting(
        gateway: gateway,
        journal: uploadJournal,
        currentScope: () => current,
        noPendingDelete: (s) async => deleteFree,
        newPhotoId: () => throw StateError('no new ID'),
      );
      final intent = photoTestIntent();
      await uploadJournal.stageOnce(intent, isCurrent: () => true);
      final desc = progressClientJpegDescriptor(io.jpeg);
      io.row = {
        'photo_id': intent.photoId,
        'owner_id': intent.ownerId,
        'date': intent.date.value,
        'state': 'reserved',
        'version': 1,
        'object_present': false,
        'writer_settled': false,
        'dispatched': false,
        'delete_command': null,
        'delete_base': null,
        'absence_verified': false,
        'proof_scope':
            'STORAGE_CATALOG_AND_ACCESS_REVOCATION_NOT_PROVIDER_BYTE_ERASURE',
        'content_sha256': desc['p_sha256'],
        'stored_bytes': desc['p_bytes'],
      };
      proof = (await upload.reconcile(
        scope,
        userConfirmed: true,
      ))!.reservation!;
      expect(io.inspects, 1);
      expect(io.begins, 0);
      expect(io.uploads, 0);
    });
    test('exact JPEG, same intent and fresh inspect, once only', () async {
      await expectLater(
        resume(confirmed: false),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(io.begins, 0);
      expect((await resume()).outcome, ProgressPhotoUploadOutcome.applied);
      await expectLater(
        resume(),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(io.reserves, 0);
      expect(io.begins, 1);
      expect(io.uploads, 1);
      expect(io.inspects, 3);
      expect(await uploadJournal.load(photoTestBackend, scope.ownerId), isNull);
    });
    for (final field in [
      'dispatched',
      'writer_settled',
      'object_present',
      'delete_command',
      'delete_base',
      'date',
      'version',
      'stored_bytes',
      'content_sha256',
      'owner_id',
      'photo_id',
      'state',
      'missing',
      'journal',
      'scope',
      'preference',
      'delete-pending',
      'wrong-jpeg',
    ]) {
      test('stale or unverified $field cannot begin', () async {
        final bytes = Uint8List.fromList(io.jpeg);
        switch (field) {
          case 'missing':
            io.row!.remove('delete_command');
          case 'journal':
            final db = await openUpload();
            try {
              await db.update('pending_progress_photos', {
                'photo_id': photoTestId(99),
              });
            } finally {
              await db.close();
            }
          case 'scope':
            current = ProgressSessionScope(
              ownerId: scope.ownerId,
              isCurrent: () => true,
            );
          case 'preference':
            preference++;
          case 'delete-pending':
            deleteFree = false;
          case 'wrong-jpeg':
            bytes[30] ^= 1;
          case 'stored_bytes':
            io.row![field] = bytes.length + 1;
          case 'content_sha256':
            io.row![field] = '0' * 64;
          case 'dispatched' || 'writer_settled' || 'object_present':
            io.row![field] = true;
          default:
            io.row![field] = 'changed';
        }
        await expectLater(
          resume(bytes: bytes),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        expect(io.reserves, 0);
        expect(io.begins, 0);
        expect(io.uploads, 0);
        expect(
          await uploadJournal.load(photoTestBackend, scope.ownerId),
          isNotNull,
        );
      });
    }
    for (final lost in [true, false]) {
      test(
        'lost or refused begin, no bytes and no next offer (lost=$lost)',
        () async {
          io.beginAckLost = lost;
          io.beginRace = !lost;
          await expectLater(
            resume(),
            throwsA(isA<ProgressPhotoSubmissionFailure>()),
          );
          final check = await upload.reconcile(scope, userConfirmed: true);
          expect(check!.reservation, isNull);
          expect(io.begins, 1);
          expect(io.uploads, 0);
          expect(io.reserves, 0);
          expect(
            await uploadJournal.load(photoTestBackend, scope.ownerId),
            isNotNull,
          );
        },
      );
    }
  });

  test('preview/cancel creates no journal, ID dispatch or reserve', () async {
    await expectLater(
      submit(confirmed: false),
      throwsA(isA<ProgressPhotoSubmissionFailure>()),
    );
    expect(await uploadJournal.load(photoTestBackend, scope.ownerId), isNull);
    expect(io.reserves, 0);
    expect(io.uploads, 0);
  });
  test(
    'lost upload/finalize ACK resolves same ID and retires journal without resend',
    () async {
      bindLostAck(uploadAck: true);
      final result = await submit();
      expect(result.outcome, ProgressPhotoUploadOutcome.applied);
      expect(result.photoId, photoTestId(3));
      expect(io.uploads, 1);
      expect(await uploadJournal.load(photoTestBackend, scope.ownerId), isNull);
      expect(
        (await gateway.reconcile(scope, photoTestIntent())).outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect(io.uploads, 1);
    },
  );
  test(
    'unknown upload and SQLite restart retain original intent/slot, never resend',
    () async {
      io.unknownWriter = true;
      expect((await submit()).outcome, ProgressPhotoUploadOutcome.unresolved);
      final before = await uploadJournal.load(photoTestBackend, scope.ownerId);
      expect(before, isNotNull);
      upload.dispose();
      await uploadJournal.close();
      uploadJournal = SqliteProgressPhotoJournal(open: openUpload);
      upload = newUpload();
      expect(
        (await upload.reconcile(scope, userConfirmed: true))!.outcome,
        ProgressPhotoUploadOutcome.unresolved,
      );
      expect(io.uploads, 1);
      expect(
        (await uploadJournal.load(
          photoTestBackend,
          scope.ownerId,
        ))!.sameAs(before!),
        isTrue,
      );
      io.row?['object_present'] = true;
      io.row?['writer_settled'] = true;
      expect(
        (await upload.reconcile(scope, userConfirmed: true))!.outcome,
        ProgressPhotoUploadOutcome.applied,
      );
      expect(io.uploads, 1);
    },
  );
  test(
    'double tap cannot create second upload while first callback pending',
    () async {
      final entered = Completer<void>(), done = Completer<void>();
      io.waitUpload = () async {
        entered.complete();
        await done.future;
      };
      final first = submit();
      await entered.future;
      await expectLater(
        submit(),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      done.complete();
      expect((await first).outcome, ProgressPhotoUploadOutcome.applied);
      expect(io.uploads, 1);
    },
  );
  test(
    'session changes during upload discard callback and preserve original journal',
    () async {
      final entered = Completer<void>(), done = Completer<void>();
      io.waitUpload = () async {
        entered.complete();
        await done.future;
      };
      final first = submit();
      await entered.future;
      current = ProgressSessionScope(
        ownerId: photoTestId(2),
        isCurrent: () => true,
      );
      done.complete();
      await expectLater(first, throwsA(isA<ProgressPhotoSubmissionFailure>()));
      expect(io.inspects, 0);
      expect(
        await uploadJournal.load(photoTestBackend, scope.ownerId),
        isNotNull,
      );
    },
  );
  test(
    'remove lost ACK and durable delete restart use exact command and catalog proof',
    () async {
      await submit();
      final intent = ProgressPhotoDeleteIntent(
        backend: photoTestBackend,
        ownerId: scope.ownerId,
        photoId: photoTestId(3),
        expectedVersion: 3,
        commandId: photoTestId(50),
      );
      await deleteJournal.stageOnce(intent, isCurrent: () => true);
      bindLostAck(removeAck: true);
      final result = await gateway.request(scope, intent);
      expect(result.outcome, ProgressPhotoDeleteOutcome.deleted);
      expect(result.absenceVerified, isTrue);
      expect(result.version, 5);
      expect(io.removes, 1);
      await deleteJournal.close();
      deleteJournal = SqliteProgressPhotoDeleteJournal(open: openDelete);
      final recovered = await deleteJournal.load(
        photoTestBackend,
        scope.ownerId,
      );
      expect(recovered!.sameAs(intent), isTrue);
      final checked = await gateway.lookup(scope, recovered);
      expect(checked.completes(intent), isTrue);
      expect(io.removes, 1);
      await deleteJournal.retireVerified(
        intent,
        checked,
        isCurrent: () => true,
      );
      expect(await deleteJournal.load(photoTestBackend, scope.ownerId), isNull);
    },
  );
  test(
    'empty remove reply or error is not absence; still-present object stays pending',
    () async {
      await submit();
      io.removeDoesNothing = true;
      io.removeAckLost = true;
      final i = ProgressPhotoDeleteIntent(
        backend: photoTestBackend,
        ownerId: scope.ownerId,
        photoId: photoTestId(3),
        expectedVersion: 3,
        commandId: photoTestId(51),
      );
      final result = await gateway.request(scope, i);
      expect(result.outcome, ProgressPhotoDeleteOutcome.pending);
      expect(result.absenceVerified, isFalse);
      expect(result.version, 4);
    },
  );
  test(
    'unsettled upload plus empty catalog does not remove or release pending',
    () async {
      io.unknownWriter = true;
      await submit();
      final i = ProgressPhotoDeleteIntent(
        backend: photoTestBackend,
        ownerId: scope.ownerId,
        photoId: photoTestId(3),
        expectedVersion: 2,
        commandId: photoTestId(52),
      );
      final result = await gateway.request(scope, i);
      expect(result.outcome, ProgressPhotoDeleteOutcome.pending);
      expect(result.absenceVerified, isFalse);
      expect(io.removes, 0);
      expect(
        (await gateway.lookup(scope, i)).outcome,
        ProgressPhotoDeleteOutcome.pending,
      );
    },
  );
  test(
    'verified deletion retires old upload journal without reporting a save',
    () async {
      io.unknownWriter = true;
      await submit();
      expect(
        await uploadJournal.load(photoTestBackend, scope.ownerId),
        isNotNull,
      );
      io.row!.addAll({
        'state': 'deleted',
        'version': 4,
        'delete_base': 2,
        'delete_command': photoTestId(70),
        'writer_settled': true,
        'object_present': false,
        'absence_verified': true,
      });
      final result = await upload.reconcile(scope, userConfirmed: true);
      expect(result!.outcome, ProgressPhotoUploadOutcome.rejected);
      expect(result.cancelledByVerifiedDeletion, isTrue);
      expect(result.appliesTo(photoTestIntent()), isFalse);
      expect(await uploadJournal.load(photoTestBackend, scope.ownerId), isNull);
      expect(io.uploads, 1);
    },
  );
  test(
    'metadata-ready alone cannot clear pending when downloaded bytes mismatch',
    () async {
      io.unknownWriter = true;
      await submit();
      io.row!.addAll({
        'state': 'ready',
        'version': 3,
        'writer_settled': true,
        'object_present': true,
        'content_sha256': '0' * 64,
      });
      await expectLater(
        upload.reconcile(scope, userConfirmed: true),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(
        await uploadJournal.load(photoTestBackend, scope.ownerId),
        isNotNull,
      );
      expect(io.uploads, 1);
    },
  );
  test(
    'production gateway is inert even with otherwise valid injected IO',
    () async {
      final closed = ProgressDirectPhotoGateway(
        backend: photoTestBackend,
        io: io,
        currentScope: () => scope,
      );
      await expectLater(
        closed.submit(scope, photoTestIntent(), io.jpeg),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(io.reserves, 0);
      closed.dispose();
    },
  );
}
