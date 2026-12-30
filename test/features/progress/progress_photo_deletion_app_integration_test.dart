import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_binding.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_photo_deletion.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_providers.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_deletion_section.dart';
import 'progress_controller_test.dart' as fixtures;
import 'progress_host_providers_test.dart' show AppAuth;
import 'progress_photo_deletion_controller_test.dart' show DeletionPort;
import 'progress_photo_journal_test.dart' show photoTestId;

class _ScopeSource extends ChangeNotifier implements ProgressHostSessionSource {
  @override
  ProgressSessionScope? scope;
  void bind(int owner) {
    late ProgressSessionScope next;
    next = ProgressSessionScope(
      ownerId: photoTestId(owner),
      isCurrent: () => identical(scope, next),
    );
    scope = next;
    notifyListeners();
  }
}

Widget _page(ProviderContainer container) => UncontrolledProviderScope(
  container: container,
  child: const MaterialApp(home: ProgressPage()),
);

void main() {
  testWidgets(
    'mounted deletion section defaults closed with zero SDK/native/pending IO across profile changes',
    (tester) async {
      final auth = AppAuth();
      var calls = 0;
      const channel = MethodChannel('noura.progress.photo.picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async {
        calls++;
        throw StateError('No native IO');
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
            throw StateError('No pending DB');
          }),
        ],
      );
      try {
        await tester.pumpWidget(_page(container));
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const Key('progress-tab-photos')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('progress-tab-photos')));
        await tester.pumpAndSettle();
        final c = container.read(progressPhotoDeletionControllerProvider);
        expect(
          tester
              .widget<ProgressPhotoDeletionSection>(
                find.byType(ProgressPhotoDeletionSection),
              )
              .controller,
          same(c),
        );
        for (final session in [
          const AuthSessionState(status: AuthStatus.signedOut),
          const AuthSessionState(
            status: AuthStatus.signedInComplete,
            userId: 'B',
          ),
          const AuthSessionState(
            status: AuthStatus.signedInIncomplete,
            userId: 'B',
          ),
        ]) {
          auth.session(session);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPhotoDeletionSection.closedGateKey),
            findsOneWidget,
          );
          for (final key in [
            ProgressPhotoDeletionSection.checkPendingButtonKey,
            ProgressPhotoDeletionSection.confirmButtonKey,
            ProgressPhotoDeletionSection.reconcileButtonKey,
            ProgressPhotoDeletionSection.selectorFieldKey,
          ]) {
            expect(find.byKey(key), findsNothing);
          }
          expect(c.state.phase, ProgressPhotoDeletionPhase.locked);
          expect(container.read(progressPhotoDeleteRuntimeProvider), isNull);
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

  for (final sameOwner in [false, true]) {
    testWidgets(
      'mounted Page preserves metric draft on confirm and rejects stale completion after rebind sameOwner=$sameOwner',
      (tester) async {
        final source = _ScopeSource()..bind(1),
            auth = AppAuth(),
            port = DeletionPort();
        final entered = Completer<ProgressPhotoDeleteIntent>(),
            reply = Completer<ProgressPhotoDeleteResult>();
        port.submitWork = (s, i) {
          entered.complete(i);
          return reply.future;
        };
        final reader = fixtures.Gateway((s, r) async {
          final base = fixtures.result(s, r);
          return ProgressReadResult(
            scope: s,
            calendar: base.calendar,
            snapshot: ProgressSnapshot(
              ownerId: s.ownerId,
              range: r,
              revision: base.snapshot.revision,
              phases: base.snapshot.phases,
              metrics: base.snapshot.metrics,
              photos: [
                for (final n in [3, 4])
                  ProgressPhoto(
                    id: photoTestId(s.ownerId == photoTestId(1) ? n : n + 10),
                    ownerId: s.ownerId,
                    date: ProgressDate.parse('2026-12-06'),
                    version: 3,
                    state: ProgressPhotoState.ready,
                  ),
              ],
            ),
          );
        });
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(() => auth),
            progressHostSessionSourceProvider.overrideWithValue(source),
            progressReadGatewayProvider.overrideWith(
              (ref) => ref
                  .watch(progressMediaSnapshotBindingsProvider)
                  .track(reader),
            ),
            progressControllerProvider.overrideWith((ref) {
              final c = ProgressController(
                gateway: ref.watch(progressReadGatewayProvider),
                initialRange: fixtures.range,
                idFactory: () => photoTestId(90),
                clock: () => fixtures.now,
              );
              ref.onDispose(c.dispose);
              return c;
            }),
            progressPhotoDeletionControllerProvider.overrideWith((ref) {
              ref.watch(progressMediaHostBindingProvider);
              final c = ProgressPhotoDeletionController.forTesting(
                progress: ref.watch(progressControllerProvider),
                media: ref.watch(progressPrivateMediaControllerProvider),
                bindings: ref.watch(progressMediaSnapshotBindingsProvider),
                port: port,
                currentScope: () => source.scope,
              );
              source.addListener(c.refreshBinding);
              ref.onDispose(() {
                source.removeListener(c.refreshBinding);
                c.dispose();
              });
              return c;
            }),
            supabaseClientProvider.overrideWith(
              (ref) => throw StateError('No real SDK'),
            ),
          ],
        );
        try {
          container.read(authControllerProvider);
          auth.session(
            AuthSessionState(
              status: AuthStatus.signedInComplete,
              userId: photoTestId(1),
            ),
          );
          await tester.pumpWidget(_page(container));
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('progress-tab-photos')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('progress-tab-photos')));
          await tester.pumpAndSettle();
          final progress = container.read(progressControllerProvider),
              c = container.read(progressPhotoDeletionControllerProvider);
          expect(progress.state.phase, ProgressViewPhase.ready);
          expect(port.inspections, 0);
          expect(
            tester
                .widget<ProgressPhotoDeletionSection>(
                  find.byType(ProgressPhotoDeletionSection),
                )
                .controller,
            same(c),
          );
          expect(
            progress.prepareMetric(
              date: fixtures.d('2026-12-06'),
              operation: ProgressMetricOperation.patch,
              expectedVersion: 1,
              weight: const ProgressFieldInput.set('75'),
            ),
            isTrue,
          );
          final draft = progress.state.preview;
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.pumpAndSettle();
          expect(port.inspections, 1);
          expect(port.submits, 0);
          c.selectPhoto(photoTestId(3), 3);
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.confirmButtonKey),
          );
          final intent = await entered.future;
          await tester.pump();
          expect(port.submits, 1);
          expect(progress.state.preview, same(draft));
          expect(c.state.isBusy, isTrue);
          final nextOwner = sameOwner ? 1 : 2;
          auth.session(
            AuthSessionState(
              status: AuthStatus.signedInComplete,
              userId: photoTestId(nextOwner),
            ),
          );
          source.bind(nextOwner);
          await tester.pumpAndSettle();
          expect(c.state.isBusy, isFalse);
          expect(c.state.phase, ProgressPhotoDeletionPhase.needsCheck);
          reply.complete(port.reply(intent, deleted: true));
          await tester.pumpAndSettle();
          expect(c.state.phase, isNot(ProgressPhotoDeletionPhase.deleted));
          expect(port.submits, 1);
          expect(port.lookups, 0);
          await tester.ensureVisible(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.checkPendingButtonKey),
          );
          await tester.pumpAndSettle();
          if (sameOwner) {
            expect(c.state.phase, ProgressPhotoDeletionPhase.pending);
            expect(c.state.pending?.sameAs(intent), isTrue);
            port.lookupWork = (s, i) async => port.reply(i, deleted: true);
            await tester.ensureVisible(
              find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
            );
            await tester.tap(
              find.byKey(ProgressPhotoDeletionSection.reconcileButtonKey),
            );
            await tester.pumpAndSettle();
            expect(c.state.phase, ProgressPhotoDeletionPhase.deleted);
            expect(port.lookups, 1);
          } else {
            expect(c.state.pending, isNull);
            expect(c.state.choices.map((p) => p.ownerId).toSet(), {
              photoTestId(2),
            });
            expect(port.lookups, 0);
          }
          expect(port.submits, 1);
          expect(progressWritesEnabled, isFalse);
          expect(tester.takeException(), isNull);
        } finally {
          if (!reply.isCompleted && entered.isCompleted) {
            reply.complete(port.reply(await entered.future));
          }
          await tester.pumpWidget(const SizedBox.shrink());
          container.dispose();
          source.dispose();
        }
      },
    );
  }
}
