import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_photo_upload_gateway.dart';
import 'package:noura/features/progress/data/progress_photo_upload_http.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_photo_journal_test.dart' show photoTestId;
import 'progress_photo_upload_gateway_test.dart' show PhotoCredentials;

void main() {
  test(
    'Dart native HTTP -> Node candidate handler; real file reopen -> same-ID recovery, no second upload',
    () async {
      sqfliteFfiInit();
      final env = Map.fromEntries(
        Platform.environment.entries.where(
          (e) => {
            'PATH',
            'SYSTEMROOT',
            'SYSTEMDRIVE',
            'WINDIR',
            'TEMP',
            'TMP',
            'USERPROFILE',
            'APPDATA',
            'LOCALAPPDATA',
          }.contains(e.key.toUpperCase()),
        ),
      )..['NOURA_PHOTO_SYNTHETIC_FIXTURE'] = '1';
      final child = await Process.start(
        'node',
        ['tools/progress_runtime/photo_upload_loopback_fixture.mjs'],
        environment: env,
        includeParentEnvironment: false,
        mode: ProcessStartMode.normal,
      );
      final stderr = child.stderr.drain<void>();
      SqliteProgressPhotoJournal? journal;
      HttpProgressPhotoUploadGateway? gateway;
      ProgressPhotoSubmission? flow;
      try {
        final metadata =
            jsonDecode(
                  await child.stdout
                      .transform(utf8.decoder)
                      .transform(const LineSplitter())
                      .first
                      .timeout(const Duration(seconds: 5)),
                )
                as Map<String, dynamic>;
        final base = 'http://127.0.0.1:${metadata['port']}';
        final dir = await Directory.systemTemp.createTemp(
          'noura-photo-interop-SYNTHETIC-',
        );
        final path = '${dir.path}/journal.db';
        Future<Database> open() => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 1,
            onConfigure: SqliteProgressPhotoJournal.configure,
            onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
          ),
        );
        final credentials = PhotoCredentials();
        final scope = ProgressSessionScope(
          ownerId: photoTestId(1),
          isCurrent: () => true,
        );
        var ids = 0;
        HttpProgressPhotoUploadGateway makeGateway() =>
            HttpProgressPhotoUploadGateway.forTesting(
              backend: base,
              credentials: credentials,
              bearerFor: (_) => 'e30.e30.c2ln',
              http: createProgressPhotoUploadHttpForLoopback(Uri.parse(base)),
            );
        journal = SqliteProgressPhotoJournal(open: open);
        gateway = makeGateway();
        flow = ProgressPhotoSubmission.forTesting(
          gateway: gateway,
          journal: journal,
          currentScope: () => scope,
          newPhotoId: () {
            ids++;
            return photoTestId(50);
          },
        );
        final first = await flow.submitConfirmed(
          scope,
          userConfirmed: true,
          date: ProgressDate.parse('2026-12-09'),
          timezone: 'UTC',
          preferenceVersion: 1,
          original: Uint8List.fromList([137, 80, 78, 71]),
        );
        expect(first.outcome, ProgressPhotoUploadOutcome.unresolved);
        final pending = await journal.load(base, scope.ownerId);
        expect(pending!.photoId, photoTestId(50));
        flow.dispose();
        gateway.dispose();
        await journal.close();
        journal = SqliteProgressPhotoJournal(open: open);
        gateway = makeGateway();
        flow = ProgressPhotoSubmission.forTesting(
          gateway: gateway,
          journal: journal,
          currentScope: () => scope,
          newPhotoId: () => throw StateError('RECOVERY_MUST_NOT_GENERATE_ID'),
        );
        final recovered = await flow.reconcile(scope, userConfirmed: true);
        expect(recovered!.outcome, ProgressPhotoUploadOutcome.applied);
        expect(recovered.photoId, pending.photoId);
        expect(ids, 1);
        expect(await journal.load(base, scope.ownerId), isNull);
      } finally {
        flow?.dispose();
        gateway?.dispose();
        await journal?.close();
        child.stdin.writeln('stop');
        await child.stdin.close();
        try {
          await child.exitCode.timeout(const Duration(seconds: 5));
        } catch (_) {
          child.kill();
          await child.exitCode;
        }
        await stderr;
      }
    },
  );
}
