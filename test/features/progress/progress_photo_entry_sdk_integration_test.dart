import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/progress_photo_upload_runtime.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_native_photo_picker_test.dart' show entryTestJpeg;
import 'progress_photo_entry_controller_test.dart' show EntryTestPicker;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoCredentials, PhotoHttp;
import 'progress_sdk_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'local preview -> real SDK/journal stage -> unknown -> close/reopen -> reconcile same photo once',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'noura-photo-entry-SYNTHETIC-',
      );
      final path = '${dir.path}/journal.db';
      Future<Database> open() => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onConfigure: SqliteProgressPhotoJournal.configure,
          onCreate: (db, _) => SqliteProgressPhotoJournal.createSchema(db),
        ),
      );
      final reader = ProductGateway(),
          scope = ProgressSessionScope(
            ownerId: sdkOwner,
            isCurrent: () => true,
          ),
          picker = EntryTestPicker(),
          http = PhotoHttp();
      final progress = ProgressController(
        gateway: reader,
        initialRange: ProgressRange(
          ProgressDate.parse('2026-12-01'),
          ProgressDate.parse('2026-12-31'),
        ),
        idFactory: () => sdkRow,
        clock: () => reader.now,
      );
      await progress.bind(scope);
      var uploads = 0, lookups = 0, ids = 0;
      String? samePhoto;
      http.callback = (uri, headers, body, cancel) async {
        final inspect = await open();
        try {
          final rows = await inspect.query('pending_progress_photos');
          expect(rows, hasLength(1));
          expect(rows.single['photo_id'], headers['x-noura-photo-id']);
        } finally {
          await inspect.close();
        }
        if (uri.path.endsWith('/upload')) {
          uploads++;
          expect(uploads, 1);
          expect(body, entryTestJpeg());
          expect(headers['x-noura-photo-date'], '2026-12-08');
          samePhoto = headers['x-noura-photo-id'];
        } else {
          lookups++;
          expect(body, isEmpty);
          expect(headers['x-noura-photo-id'], samePhoto);
        }
        return ProgressMediaHttpResponse(
          status: 200,
          headers: {
            'content-type': 'application/json',
            'cache-control': 'no-store',
          },
          body: Stream.value(
            utf8.encode(
              jsonEncode({
                'protocol': progressPhotoUploadProtocol,
                'owner_id': sdkOwner,
                'photo_id': headers['x-noura-photo-id'],
                'request_id': headers['x-noura-request-id'],
                'outcome': uri.path.endsWith('/upload')
                    ? 'UNRESOLVED'
                    : 'APPLIED',
                if (!uri.path.endsWith('/upload')) 'version': 3,
              }),
            ),
          ),
        );
      };
      ProgressPhotoUploadRuntime make() =>
          ProgressPhotoUploadRuntime.forTesting(
            backend: reader.backend,
            credentials: PhotoCredentials(),
            bearerFor: (_) => 'e30.e30.c2ln',
            http: http,
            open: open,
            currentScope: () => scope,
            newPhotoId: () {
              ids++;
              return sdkRow;
            },
          );
      var runtime = make();
      ProgressPhotoEntryController create() =>
          ProgressPhotoEntryController.forTesting(
            progress: progress,
            picker: picker,
            upload: SdkProgressPhotoEntryUpload(
              runtime: runtime,
              backend: reader.backend,
            ),
            currentScope: () => scope,
            calendarFor: (s) async => reader.calendar(s),
            clock: () => reader.now,
          );
      var entry = create();
      try {
        entry.setDate(ProgressDate.parse('2026-12-08'));
        await entry.pick();
        expect(uploads, 0);
        final original = entry.state.preview!.original;
        await entry.confirm(userConfirmed: true);
        expect(entry.state.phase, ProgressPhotoEntryPhase.pending);
        expect(original, everyElement(0));
        expect([ids, uploads, lookups], [1, 1, 0]);
        entry.dispose();
        await runtime.close();
        runtime = make();
        entry = create();
        expect(lookups, 0);
        await entry.reconcile(userConfirmed: true);
        expect(entry.state.phase, ProgressPhotoEntryPhase.saved);
        expect([ids, uploads, lookups], [1, 1, 1]);
        final journal = SqliteProgressPhotoJournal(open: open);
        try {
          expect(await journal.load(reader.backend, sdkOwner), isNull);
        } finally {
          await journal.close();
        }
      } finally {
        entry.dispose();
        await runtime.close();
        picker.dispose();
        progress.dispose();
      }
    },
  );
}
