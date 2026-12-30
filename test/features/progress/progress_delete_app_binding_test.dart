import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_providers.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/data/progress_photo_delete_runtime.dart';
import 'package:noura/features/progress/data/sqlite_progress_photo_delete_journal.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_confirmation_section.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'progress_controller_test.dart' as fixtures;
import 'progress_host_providers_test.dart' show AppAuth;
import 'progress_photo_journal_test.dart' show photoTestId, photoTestBackend;
import 'progress_photo_upload_gateway_test.dart'
    show PhotoHttp, PhotoCredentials;
import 'progress_photo_delete_gateway_test.dart'
    show deleteResponse, deleteEnvelope;
import 'progress_photo_deletion_controller_test.dart' show DeletionMedia;
import 'progress_photo_delete_journal_test.dart' show DeleteTestGateway;

class _MetadataOnlyJournal implements ProgressPhotoDeleteJournal {
  @override
  bool get isDurable => true;
  int reads = 0;
  Future<ProgressPhotoDeleteIntent?> Function()? work;
  @override
  Future<ProgressPhotoDeleteIntent?> load(String backend, String owner) async {
    reads++;
    return work == null ? null : await work!();
  }

  @override
  Future<void> stageOnce(
    ProgressPhotoDeleteIntent i, {
    required bool Function() isCurrent,
  }) => throw StateError('Metadata read cannot dispatch/admit');
  @override
  Future<void> retireVerified(
    ProgressPhotoDeleteIntent i,
    ProgressPhotoDeleteResult r, {
    required bool Function() isCurrent,
  }) => throw StateError('Metadata read cannot retire');
}

void main() {
  test(
    'new metadata accessor gate/current-scope guards before and after await; no request/status/retire',
    () async {
      final journal = _MetadataOnlyJournal(), gateway = DeleteTestGateway();
      ProgressSessionScope? current;
      final a = ProgressSessionScope(
        ownerId: photoTestId(1),
        isCurrent: () => true,
      );
      current = a;
      final closed = ProgressPhotoDeletion(
        gateway: gateway,
        journal: journal,
        currentScope: () => current,
        newCommandId: () => throw StateError('No key'),
      );
      await expectLater(
        closed.pendingIntent(a),
        throwsA(isA<ProgressPhotoDeleteFailure>()),
      );
      expect(journal.reads, 0);
      closed.dispose();
      final flow = ProgressPhotoDeletion.forTesting(
        gateway: gateway,
        journal: journal,
        currentScope: () => current,
        newCommandId: () => throw StateError('No key'),
      );
      try {
        final done = Completer<ProgressPhotoDeleteIntent?>(),
            started = Completer<void>();
        journal.work = () {
          started.complete();
          return done.future;
        };
        final read = flow.pendingIntent(a);
        final rejected = expectLater(
          read,
          throwsA(isA<ProgressPhotoDeleteFailure>()),
        );
        await started.future;
        current = ProgressSessionScope(
          ownerId: a.ownerId,
          isCurrent: () => true,
        );
        done.complete(null);
        await rejected;
        expect(gateway.requests + gateway.lookups, 0);
        expect(journal.reads, 1);
      } finally {
        flow.dispose();
      }
    },
  );
  testWidgets(
    'mounted Page confirmation/deletion defaults gate closed, zero SDK/native/pending-store reads across auth changes',
    (tester) async {
      var calls = 0;
      final auth = AppAuth();
      const channel = MethodChannel('noura.progress.photo.picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        throw StateError('No native');
      });
      final container = ProviderContainer(
        overrides: [
          authControllerProvider.overrideWith(() => auth),
          supabaseClientProvider.overrideWith((ref) {
            calls++;
            throw StateError('No SDK');
          }),
          progressDurablePendingStoreProvider.overrideWith((ref) {
            calls++;
            throw StateError('No DB');
          }),
        ],
      );
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(home: ProgressPage()),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(ProgressConfirmationSection), findsOneWidget);
        expect(
          container.read(progressDraftSubmissionProvider).isEnabled,
          isFalse,
        );
        expect(container.read(progressPhotoDeleteRuntimeProvider), isNull);
        final c = container.read(progressPhotoDeletionControllerProvider);
        expect(c.state.phase, ProgressPhotoDeletionPhase.locked);
        await c.inspectPending();
        await c.confirm(userConfirmed: true);
        await c.reconcile(userConfirmed: true);
        for (final session in [
          const AuthSessionState(status: AuthStatus.signedOut),
          const AuthSessionState(
            status: AuthStatus.signedInComplete,
            userId: 'B',
          ),
        ]) {
          auth.session(session);
          await tester.pumpAndSettle();
          expect(c.state.phase, ProgressPhotoDeletionPhase.locked);
        }
        expect(calls, 0);
        expect(progressWritesEnabled, isFalse);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      }
    },
  );
  test(
    'real pending metadata accessor/reopen quarantines stale images before status; then verified completion retires',
    () async {
      sqfliteFfiInit();
      final dir = await Directory.systemTemp.createTemp(
        'noura-delete-binding-SYNTHETIC-',
      );
      final path = '${dir.path}/pending.db';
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
      late ProgressSessionScope scope;
      ProgressSessionScope? active;
      ProgressSessionScope newscope() {
        late ProgressSessionScope s;
        s = ProgressSessionScope(
          ownerId: photoTestId(1),
          isCurrent: () => identical(active, s),
        );
        return s;
      }

      scope = newscope();
      active = scope;
      final bindings = ProgressMediaSnapshotBindings();
      final reader = fixtures.Gateway((s, r) async {
        final x = fixtures.result(s, r);
        return ProgressReadResult(
          scope: s,
          calendar: x.calendar,
          snapshot: ProgressSnapshot(
            ownerId: s.ownerId,
            range: r,
            revision: x.snapshot.revision,
            phases: x.snapshot.phases,
            metrics: x.snapshot.metrics,
            photos: [
              for (final p in [(3, '2026-12-01'), (5, '2026-12-06')])
                ProgressPhoto(
                  id: photoTestId(p.$1),
                  ownerId: s.ownerId,
                  date: ProgressDate.parse(p.$2),
                  version: 3,
                  state: ProgressPhotoState.ready,
                ),
            ],
          ),
        );
      });
      final progress = ProgressController(
        gateway: bindings.track(reader),
        initialRange: fixtures.range,
        idFactory: () => photoTestId(80),
        clock: () => fixtures.now,
      );
      await progress.bind(scope);
      final media = ProgressPrivateMediaController(gateway: DeletionMedia());
      media.bind(scope, progress.state.snapshot);
      final http = PhotoHttp(), credentials = PhotoCredentials();
      var ids = 0, deleted = false;
      http.callback = (u, h, b, c) async {
        if (u.path.endsWith('/delete')) {
          throw StateError('SYNTHETIC_UNKNOWN_REQUEST');
        }
        final v = deleteEnvelope(
          outcome: deleted ? 'DELETED' : 'DELETE_PENDING',
        );
        v['request_id'] = h['x-noura-request-id']!;
        return deleteResponse(value: v);
      };
      ProgressPhotoDeleteRuntime create() =>
          ProgressPhotoDeleteRuntime.forTesting(
            backend: photoTestBackend,
            credentials: credentials,
            bearerFor: (_) => 'e30.e30.c2ln',
            http: http,
            open: open,
            currentScope: () => active,
            newCommandId: () {
              ids++;
              return photoTestId(4);
            },
          );
      var runtime = create();
      ProgressPhotoDeletionController controller =
          ProgressPhotoDeletionController.forTesting(
            progress: progress,
            media: media,
            bindings: bindings,
            port: SdkProgressPhotoDeletionPort(
              runtime: runtime,
              backend: photoTestBackend,
            ),
            currentScope: () => active,
          );
      try {
        await controller.inspectPending();
        expect(http.calls, 0);
        expect(controller.selectPhoto(photoTestId(3), 3), isTrue);
        await controller.confirm(userConfirmed: true);
        expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
        expect(http.calls, 1);
        expect(ids, 1);
        controller.dispose();
        await runtime.close();
        runtime = create();
        scope = newscope();
        active = scope;
        await progress.bind(scope);
        media.bind(scope, progress.state.snapshot);
        controller = ProgressPhotoDeletionController.forTesting(
          progress: progress,
          media: media,
          bindings: bindings,
          port: SdkProgressPhotoDeletionPort(
            runtime: runtime,
            backend: photoTestBackend,
          ),
          currentScope: () => active,
        );
        expect(media.state.phase, ProgressPrivateMediaPhase.locked);
        await controller.inspectPending();
        expect(controller.state.pending!.commandId, photoTestId(4));
        expect(http.calls, 1);
        expect(
          media.state.choices.map((p) => p.id),
          isNot(contains(photoTestId(3))),
        );
        await controller.reconcile(userConfirmed: true);
        expect(controller.state.phase, ProgressPhotoDeletionPhase.pending);
        deleted = true;
        await controller.reconcile(userConfirmed: true);
        expect(controller.state.phase, ProgressPhotoDeletionPhase.deleted);
        expect(ids, 1);
        expect(http.calls, 3);
        expect(await runtime.pendingIntent(scope), isNull);
        media.bind(scope, progress.state.snapshot);
        expect(
          media.state.choices.map((p) => p.id),
          isNot(contains(photoTestId(3))),
        );
      } finally {
        controller.dispose();
        await runtime.close();
        media.dispose();
        progress.dispose();
        await dir.delete(recursive: true);
      }
    },
  );
}
