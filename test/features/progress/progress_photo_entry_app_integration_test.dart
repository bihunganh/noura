import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_providers.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/progress_page.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_entry_section.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_host_binding_test.dart' show Source;
import 'progress_host_providers_test.dart' show AppAuth;
import 'progress_native_photo_picker_test.dart' show entryTestSelection;
import 'progress_photo_entry_controller_test.dart' show EntryTestPicker;
import 'progress_sdk_fixtures.dart';

final class _NoImplicitUpload implements ProgressPhotoEntryUpload {
  @override
  String get backend => 'http://127.0.0.1:8137';
  @override
  bool get isEnabled => true;
  int submits = 0, lookups = 0;
  ProgressPhotoUploadResult _unresolved(ProgressSessionScope scope) =>
      ProgressPhotoUploadResult(
        backend: backend,
        ownerId: scope.ownerId,
        photoId: sdkRow,
        outcome: ProgressPhotoUploadOutcome.unresolved,
      );
  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) async {
    submits++;
    return _unresolved(scope);
  }

  @override
  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope,
  ) async {
    lookups++;
    return _unresolved(scope);
  }
}

void main() {
  testWidgets('mounted app entry stays closed with zero native/SDK calls', (
    tester,
  ) async {
    const channel = MethodChannel('noura.progress.photo.picker');
    var nativeCalls = 0, sdkReads = 0;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async {
      nativeCalls++;
      throw StateError('Native must stay unused');
    });
    final auth = AppAuth();
    final container = ProviderContainer(
      overrides: [
        authControllerProvider.overrideWith(() => auth),
        supabaseClientProvider.overrideWith((ref) {
          sdkReads++;
          throw StateError('SDK must stay unused');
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
      await tester.ensureVisible(find.byKey(const Key('progress-tab-photos')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progress-tab-photos')));
      await tester.pumpAndSettle();
      final entry = container.read(progressPhotoEntryControllerProvider);
      expect(find.byType(ProgressPhotoEntrySection), findsOneWidget);
      expect(
        find.byKey(ProgressPhotoEntrySection.closedGateKey),
        findsOneWidget,
      );
      expect(entry.state.phase, ProgressPhotoEntryPhase.locked);
      expect(container.read(progressPhotoUploadRuntimeProvider), isNull);
      expect(find.byKey(ProgressPhotoEntrySection.pickButtonKey), findsNothing);
      expect(
        find.byKey(ProgressPhotoEntrySection.confirmButtonKey),
        findsNothing,
      );
      expect(progressWritesEnabled, isFalse);
      for (final session in [
        const AuthSessionState(status: AuthStatus.signedOut),
        const AuthSessionState(
          status: AuthStatus.signedInComplete,
          userId: 'B',
        ),
      ]) {
        auth.session(session);
        await tester.pumpAndSettle();
        expect(entry.state.phase, ProgressPhotoEntryPhase.locked);
        expect(
          find.byKey(ProgressPhotoEntrySection.closedGateKey),
          findsOneWidget,
        );
      }
      expect(nativeCalls, 0);
      expect(sdkReads, 0);
      expect(tester.takeException(), isNull);
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  for (final sameOwner in [false, true]) {
    testWidgets(
      'mounted app revokes preview on scope change sameOwner=$sameOwner',
      (tester) async {
        final reader = ProductGateway(),
            source = Source(),
            picker = EntryTestPicker();
        final upload = _NoImplicitUpload();
        var generation = 1;
        final a = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => generation == 1,
        );
        source.value = a;
        final progress = ProgressController(
          gateway: reader,
          initialRange: ProgressRange(
            ProgressDate.parse('2026-12-01'),
            ProgressDate.parse('2026-12-31'),
          ),
          idFactory: () => sdkRow,
          clock: () => reader.now,
        );
        final auth = AppAuth();
        late ProgressPhotoEntryController entry;
        final container = ProviderContainer(
          overrides: [
            authControllerProvider.overrideWith(() => auth),
            progressControllerProvider.overrideWith((ref) => progress),
            progressHostSessionSourceProvider.overrideWithValue(source),
            progressPhotoEntryControllerProvider.overrideWith((ref) {
              entry = ProgressPhotoEntryController.forTesting(
                progress: ref.watch(progressControllerProvider),
                picker: picker,
                upload: upload,
                currentScope: () => source.scope,
                calendarFor: (s) async => reader.calendar(s),
                clock: () => reader.now,
              );
              source.addListener(entry.refreshBinding);
              ref.onDispose(() {
                source.removeListener(entry.refreshBinding);
                entry.dispose();
              });
              return entry;
            }),
            supabaseClientProvider.overrideWith(
              (ref) => throw StateError('No real SDK in synthetic app test'),
            ),
          ],
        );
        container.read(authControllerProvider);
        auth.session(
          const AuthSessionState(
            status: AuthStatus.signedInComplete,
            userId: sdkOwner,
          ),
        );
        final selected = (await tester.runAsync(entryTestSelection))!;
        picker.next = () async => selected;
        try {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: const MaterialApp(home: ProgressPage()),
            ),
          );
          await tester.pumpAndSettle();
          await tester.ensureVisible(
            find.byKey(const Key('progress-tab-photos')),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('progress-tab-photos')));
          await tester.pumpAndSettle();
          final choose = find.byKey(ProgressPhotoEntrySection.pickButtonKey);
          await tester.ensureVisible(choose);
          await tester.tap(choose);
          await tester.pumpAndSettle();
          expect(entry.state.phase, ProgressPhotoEntryPhase.preview);
          expect(
            find.byKey(ProgressPhotoEntrySection.previewImageKey),
            findsOneWidget,
          );
          expect(picker.picks, 1);
          generation = 2;
          final owner = sameOwner
              ? sdkOwner
              : '00000000-0000-0000-0000-000000000222';
          source.replace(
            ProgressSessionScope(
              ownerId: owner,
              isCurrent: () => generation == 2,
            ),
          );
          if (!sameOwner) {
            auth.session(
              AuthSessionState(
                status: AuthStatus.signedInComplete,
                userId: owner,
              ),
            );
          }
          expect(selected.isDisposed, isTrue);
          await tester.pumpAndSettle();
          expect(
            find.byKey(ProgressPhotoEntrySection.previewImageKey),
            findsNothing,
          );
          expect(upload.submits, 0);
          expect(upload.lookups, 0);
          expect(progress.state.snapshot?.ownerId, owner);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          container.dispose();
          progress.dispose();
          source.dispose();
          picker.dispose();
          if (!selected.isDisposed) selected.dispose();
        }
      },
    );
  }
}
