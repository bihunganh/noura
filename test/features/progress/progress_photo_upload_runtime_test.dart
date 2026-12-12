import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/progress_photo_upload_runtime.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_journal.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoCredentials, PhotoHttp, response;

void main() {
  test(
    'Android SDK factory constructs closed runtime, owns no caller SDK/source lifecycle',
    () async {
      final client = SupabaseClient(
        progressMediaOrigin,
        'sb_publishable_SYNTHETIC',
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final source = SupabaseProgressSessionSource(client);
      final old = debugDefaultTargetPlatformOverride;
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final runtime = ProgressPhotoUploadRuntime.fromSdk(
          config: const SupabaseConfig(
            url: progressMediaOrigin,
            publishableKey: 'sb_publishable_SYNTHETIC',
          ),
          client: client,
          source: source,
        );
        expect(runtime.isEnabled, isFalse);
        final scope = ProgressSessionScope(
          ownerId: photoTestId(1),
          isCurrent: () => true,
        );
        await expectLater(
          runtime.reconcile(scope, userConfirmed: true),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
        await runtime.close();
        await runtime.close();
        expect(source.scope, isNull);
        source.recheck();
        expect(client.auth.currentSession, isNull);
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        expect(
          () => ProgressPhotoUploadRuntime.fromSdk(
            config: const SupabaseConfig(
              url: progressMediaOrigin,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
            client: client,
            source: source,
          ),
          throwsA(isA<ProgressPhotoSubmissionFailure>()),
        );
      } finally {
        debugDefaultTargetPlatformOverride = old;
        source.dispose();
        await client.dispose();
      }
    },
  );
  test(
    'close cancels pending upload, waits before journal close, preserves durable metadata and caller input',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'noura-photo-runtime-SYNTHETIC-',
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
      final http = PhotoHttp(),
          credentials = PhotoCredentials(),
          entered = Completer<void>(),
          late = Completer<ProgressMediaHttpResponse>();
      http.callback = (_, _, _, cancel) {
        entered.complete();
        return late.future;
      };
      final scope = ProgressSessionScope(
        ownerId: photoTestId(1),
        isCurrent: () => true,
      );
      final runtime = ProgressPhotoUploadRuntime.forTesting(
        backend: photoTestBackend,
        credentials: credentials,
        bearerFor: (_) => 'e30.e30.c2ln',
        http: http,
        open: open,
        currentScope: () => scope,
        newPhotoId: () => photoTestId(3),
      );
      final original = Uint8List.fromList([1, 2, 3]);
      final pending = runtime.submitConfirmed(
        scope,
        userConfirmed: true,
        date: ProgressDate.parse('2026-12-09'),
        timezone: 'UTC',
        preferenceVersion: 1,
        original: original,
      );
      final checked = expectLater(
        pending,
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      await entered.future;
      await runtime.close();
      await checked;
      expect(runtime.isEnabled, isFalse);
      late.complete(response());
      expect(original, [1, 2, 3]);
      final journal = SqliteProgressPhotoJournal(open: open);
      try {
        expect(
          (await journal.load(photoTestBackend, scope.ownerId))!.photoId,
          photoTestId(3),
        );
      } finally {
        await journal.close();
      }
      await expectLater(
        runtime.reconcile(scope, userConfirmed: true),
        throwsA(isA<ProgressPhotoSubmissionFailure>()),
      );
      expect(http.calls, 1);
    },
  );
}
