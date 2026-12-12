import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/data/progress_photo_delete_http.dart';
import 'package:noura/features/progress/data/progress_photo_delete_runtime.dart';
import 'package:noura/features/progress/data/progress_media_transport.dart';
import 'package:noura/features/progress/data/supabase_progress_gateway.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_delete_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoCredentials, PhotoHttp;
import 'progress_photo_delete_gateway_test.dart' show deleteResponse;

void main() {
  test(
    'SDK factory stays closed; never owns caller SDK/source or opens journal',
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
        final runtime = ProgressPhotoDeleteRuntime.fromSdk(
          config: const SupabaseConfig(
            url: progressMediaOrigin,
            publishableKey: 'sb_publishable_SYNTHETIC',
          ),
          client: client,
          source: source,
        );
        expect(runtime.isEnabled, isFalse);
        await expectLater(
          runtime.reconcile(
            ProgressSessionScope(
              ownerId: photoTestId(1),
              isCurrent: () => true,
            ),
            userConfirmed: true,
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        await runtime.close();
        await runtime.close();
        source.recheck();
        expect(source.scope, isNull);
        expect(client.auth.currentSession, isNull);
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        expect(
          () => ProgressPhotoDeleteRuntime.fromSdk(
            config: const SupabaseConfig(
              url: progressMediaOrigin,
              publishableKey: 'sb_publishable_SYNTHETIC',
            ),
            client: client,
            source: source,
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
      } finally {
        debugDefaultTargetPlatformOverride = old;
        source.dispose();
        await client.dispose();
      }
    },
  );
  test(
    'owned close cancels dispatch, settles work, preserves pending before SQLite close',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'noura-delete-SYNTHETIC-close-',
      );
      final path = '${dir.path}/delete.db';
      Future<Database> open() => databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(
          singleInstance: false,
          version: 1,
          onConfigure: SqliteProgressPhotoDeleteJournal.configure,
          onCreate: (db, _) =>
              SqliteProgressPhotoDeleteJournal.createSchema(db),
        ),
      );
      final entered = Completer<void>(),
          late = Completer<ProgressMediaHttpResponse>(),
          http = PhotoHttp(),
          credentials = PhotoCredentials();
      http.callback = (u, h, b, c) {
        entered.complete();
        return late.future;
      };
      final scope = ProgressSessionScope(
        ownerId: photoTestId(1),
        isCurrent: () => true,
      );
      final runtime = ProgressPhotoDeleteRuntime.forTesting(
        backend: photoTestBackend,
        credentials: credentials,
        bearerFor: (_) => 'e30.e30.c2ln',
        http: http,
        open: open,
        currentScope: () => scope,
        newCommandId: () => photoTestId(4),
      );
      try {
        final pending = runtime.submitConfirmed(
          scope,
          userConfirmed: true,
          photo: ProgressPhoto(
            id: photoTestId(3),
            ownerId: scope.ownerId,
            date: ProgressDate.parse('2026-12-10'),
            version: 3,
            state: ProgressPhotoState.ready,
          ),
        );
        final checked = expectLater(
          pending,
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        await entered.future;
        await runtime.close();
        await checked;
        late.complete(deleteResponse());
        final saved = SqliteProgressPhotoDeleteJournal(open: open);
        try {
          final i = (await saved.load(photoTestBackend, scope.ownerId))!;
          expect(i.commandId, photoTestId(4));
          expect(i.photoId, photoTestId(3));
        } finally {
          await saved.close();
        }
        expect(http.calls, 1);
        expect(credentials.active, isTrue);
        expect(runtime.isEnabled, isFalse);
      } finally {
        await runtime.close();
        if (!late.isCompleted) late.complete(deleteResponse());
        await dir.delete(recursive: true);
      }
    },
  );
  test(
    'real Dart HTTP -> candidate Node ports -> SQLite reopen, lookup only, same command',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'noura-delete-SYNTHETIC-wire-',
      );
      final path = '${dir.path}/delete.db';
      final process = await Process.start('node', [
        'tools/progress_runtime/photo_delete_loopback_fixture.mjs',
        '--synthetic-local',
      ]);
      final lines = StreamIterator(
        process.stdout.transform(utf8.decoder).transform(const LineSplitter()),
      );
      final errors = <String>[];
      final stderr = process.stderr.transform(utf8.decoder).listen(errors.add);
      Future<Map<String, dynamic>> next() async {
        if (!await lines.moveNext().timeout(const Duration(seconds: 15))) {
          throw StateError('synthetic fixture ended');
        }
        return jsonDecode(lines.current) as Map<String, dynamic>;
      }

      ProgressPhotoDeleteRuntime? runtime;
      try {
        final ready = await next();
        expect(ready['kind'], 'SYNTHETIC_READY');
        final backend = 'http://127.0.0.1:${ready['port']}';
        var ids = 0;
        ProgressSessionScope current = ProgressSessionScope(
          ownerId: photoTestId(1),
          isCurrent: () => true,
        );
        final credentials = PhotoCredentials();
        Future<Database> open() => databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(
            singleInstance: false,
            version: 1,
            onConfigure: SqliteProgressPhotoDeleteJournal.configure,
            onCreate: (db, _) =>
                SqliteProgressPhotoDeleteJournal.createSchema(db),
          ),
        );
        ProgressPhotoDeleteRuntime make() =>
            ProgressPhotoDeleteRuntime.forTesting(
              backend: backend,
              credentials: credentials,
              bearerFor: (_) => 'e30.e30.c2ln',
              http: createProgressPhotoDeleteHttpForLoopback(
                Uri.parse(backend),
              ),
              open: open,
              currentScope: () => current,
              newCommandId: () {
                ids++;
                return photoTestId(4);
              },
            );
        runtime = make();
        await expectLater(
          runtime.submitConfirmed(
            current,
            userConfirmed: true,
            photo: ProgressPhoto(
              id: photoTestId(3),
              ownerId: current.ownerId,
              date: ProgressDate.parse('2026-12-10'),
              version: 3,
              state: ProgressPhotoState.ready,
            ),
          ),
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        expect(ids, 1);
        final closing = runtime.close();
        expect(identical(closing, runtime.close()), isTrue);
        await closing;
        runtime = make();
        expect(
          (await runtime.reconcile(current, userConfirmed: true))!.outcome,
          ProgressPhotoDeleteOutcome.pending,
        );
        expect(ids, 1);
        current = ProgressSessionScope(
          ownerId: photoTestId(2),
          isCurrent: () => true,
        );
        expect(await runtime.reconcile(current, userConfirmed: true), isNull);
        current = ProgressSessionScope(
          ownerId: photoTestId(1),
          isCurrent: () => true,
        );
        process.stdin.writeln('complete');
        expect((await next())['kind'], 'SYNTHETIC_COMPLETED');
        expect(
          (await runtime.reconcile(current, userConfirmed: true))!.outcome,
          ProgressPhotoDeleteOutcome.deleted,
        );
        expect(await runtime.reconcile(current, userConfirmed: true), isNull);
        expect(ids, 1);
        process.stdin.writeln('stats');
        final stats = await next();
        expect(stats['requests'], 1);
        expect(stats['lookups'], 3);
        expect(stats['command'], photoTestId(4));
        expect(stats['worker_calls'], 0);
        expect(stats['DEV_Auth_Storage_calls'], 0);
        await runtime.close();
        expect(runtime.isEnabled, isFalse);
        expect(credentials.active, isTrue);
        expect(errors, isEmpty);
      } finally {
        await runtime?.close();
        try {
          process.stdin.writeln('stop');
          await process.stdin.flush();
          await process.stdin.close();
        } catch (_) {
          /* Preserve the primary test failure if fixture already exited. */
        }
        await process.exitCode.timeout(
          const Duration(seconds: 10),
          onTimeout: () {
            process.kill();
            return -1;
          },
        );
        await lines.cancel();
        await stderr.cancel();
        await dir.delete(recursive: true);
      }
    },
  );
}
