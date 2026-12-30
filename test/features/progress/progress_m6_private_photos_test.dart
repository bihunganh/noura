import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/progress/application/progress_android_photo_providers.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/application/progress_media_providers.dart';
import 'package:noura/features/progress/application/progress_media_host_binding.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_controller.dart';
import 'package:noura/features/progress/application/progress_photo_deletion_providers.dart';
import 'package:noura/features/progress/application/progress_photo_entry_providers.dart';
import 'package:noura/features/progress/application/progress_runtime_policy.dart';
import 'package:noura/features/progress/application/progress_submission_providers.dart';
import 'package:noura/features/progress/data/progress_direct_photo_gateway.dart';
import 'package:noura/features/progress/data/progress_native_photo_picker.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_deletion_section.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_milestone_comparison.dart';
import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_controller_test.dart' as fixtures;
import 'progress_photo_deletion_controller_test.dart'
    show DeletionPort, DeletionMedia;
import 'progress_photo_journal_test.dart' show photoTestId;
import 'progress_photo_entry_controller_test.dart'
    show EntryTestPicker, EntryTestUpload;

class _LocalUpload extends EntryTestUpload {
  @override
  String get backend => progressMediaOrigin;
}

class _LocalDelete extends DeletionPort {
  @override
  String get backend => progressMediaOrigin;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const config = SupabaseConfig(
    url: progressMediaOrigin,
    publishableKey: 'sb_publishable_SYNTHETIC',
  );
  const owner = '00000000-0000-0000-0000-000000000001';
  const other = '00000000-0000-0000-0000-000000000002';
  const optIn =
      bool.fromEnvironment('NOURA_M6_PRIVATE_PHOTOS') &&
      bool.fromEnvironment('NOURA_M6_MANUAL_LOG') &&
      bool.fromEnvironment('NOURA_M5_RECORDS');
  setUp(() => debugDefaultTargetPlatformOverride = TargetPlatform.android);
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  if (optIn) {
    testWidgets(
      'M6 three occupied slots reject new picks, menu ordinals match the album and confirmation targets only the selected ID',
      (tester) async {
        final scope = ProgressSessionScope(
          ownerId: owner,
          isCurrent: () => true,
        );
        final policy = ProgressRuntimePolicy.forM6PrivatePhotos(config, owner);
        final bindings = ProgressMediaSnapshotBindings();
        final reader = fixtures.Gateway((s, r) async {
          final base = fixtures.result(s, r);
          return ProgressReadResult(
            scope: s,
            calendar: base.calendar,
            snapshot: ProgressSnapshot(
              ownerId: owner,
              range: r,
              revision: 'photos',
              metrics: [],
              phases: [],
              photos: [
                for (final i in [9, 3, 5])
                  ProgressPhoto(
                    id: photoTestId(i),
                    ownerId: owner,
                    date: fixtures.d('2026-12-06'),
                    version: i == 3 ? 1 : 3,
                    state: i == 3
                        ? ProgressPhotoState.reserved
                        : ProgressPhotoState.ready,
                  ),
              ],
            ),
          );
        });
        final progress = ProgressController(
          gateway: bindings.track(reader),
          initialRange: fixtures.range,
          idFactory: () => throw StateError('Unexpected mutation'),
          clock: () => fixtures.now,
        );
        await progress.bind(scope);
        final media = ProgressPrivateMediaController(gateway: DeletionMedia())
          ..bind(scope, progress.state.snapshot);
        final port = _LocalDelete();
        final control = ProgressPhotoDeletionController(
          progress: progress,
          media: media,
          bindings: bindings,
          currentScope: () => scope,
          port: port,
          policy: policy,
        );
        final picker = EntryTestPicker();
        final entry = ProgressPhotoEntryController(
          progress: progress,
          picker: picker,
          upload: _LocalUpload(),
          policy: policy,
          currentScope: () => scope,
          clock: () => fixtures.now,
          calendarFor: (s) async => fixtures.result(s, fixtures.range).calendar,
        );
        try {
          await entry.pick();
          expect(picker.picks, 0);
          expect(entry.state.message, contains('3 ảnh'));
          await control.inspectPending();
          expect(media.state.choices.map((p) => p.id), [
            photoTestId(5),
            photoTestId(9),
          ]);
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: ProgressPhotoDeletionSection(controller: control),
                ),
              ),
            ),
          );
          await tester.tap(
            find.byKey(ProgressPhotoDeletionSection.selectorFieldKey),
          );
          await tester.pumpAndSettle();
          expect(find.text('06/12/2026 · Ảnh 1'), findsOneWidget);
          const target = '06/12/2026 · Ảnh 2';
          await tester.tap(find.text(target));
          await tester.pumpAndSettle();
          expect(control.state.selected!.id, photoTestId(9));
          expect(control.canConfirm, isTrue);
          expect(find.textContaining('00000000-'), findsNothing);
          expect(
            find.descendant(
              of: find.byKey(ProgressPhotoDeletionSection.selectedTargetKey),
              matching: find.text(target),
            ),
            findsOneWidget,
          );
          await control.confirm(userConfirmed: false);
          expect(port.submits, 0);
          await control.confirm(userConfirmed: true);
          await control.confirm(userConfirmed: true);
          expect(port.submits, 1);
          expect(port.pending[owner]!.photoId, photoTestId(9));
          expect(media.state.choices.single.id, photoTestId(5));
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      ProgressPrivatePhotoPanel(
                        controller: media,
                        onCompare: (_) {},
                      ),
                      ProgressMilestoneComparison(
                        controller: progress,
                        media: media,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          int occupied() => progress.state.snapshot!.photos
              .where(progress.occupiesPhotoSlot)
              .length;
          expect(occupied(), 3); // pending removal still occupies its slot
          expect(find.text('Xem tất cả (1)'), findsOneWidget);
          expect(
            find.byKey(ProgressPrivatePhotoPanel.openPhotoKey(photoTestId(9))),
            findsNothing,
          );
          expect(
            find.byKey(ProgressPrivatePhotoPanel.openPhotoKey(photoTestId(5))),
            findsOneWidget,
          );
          expect(
            progress.photoTemporarilyHidden(
              progress.state.snapshot!.photos.firstWhere(
                (p) => p.id == photoTestId(9),
              ),
            ),
            isTrue,
          );
          expect(find.textContaining('Bạn có một mốc'), findsOneWidget);
          await entry.pick();
          expect(picker.picks, 0);
          port.lookupWork = (s, i) async => port.reply(i, deleted: true);
          await control.reconcile(userConfirmed: true);
          await tester.pumpAndSettle();
          expect(occupied(), 2);
          expect(progress.state.snapshot!.photos, hasLength(3));
          picker.next = () async =>
              null; // User cancels after the picker opens.
          await entry.pick();
          expect(picker.picks, 1);
          port.submitWork = (s, i) async => port.reply(i, deleted: true);
          expect(control.selectPhoto(photoTestId(5), 3), isTrue);
          await control.confirm(userConfirmed: true);
          await tester.pumpAndSettle();
          expect(occupied(), 1);
          await progress.reload(); // The fixture still returns the old list.
          await tester.pumpAndSettle();
          expect(occupied(), 1);
          await tester.pumpWidget(const SizedBox.shrink());
        } finally {
          entry.dispose();
          picker.dispose();
          control.dispose();
          media.dispose();
          progress.dispose();
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
    for (final scenario in [
      'future',
      'outside selection',
      'changed day',
      'other owner',
      'valid',
    ]) {
      test(
        'M6 private album only accepts account calendar dates · $scenario',
        () async {
          final reader = ProductGateway();
          final picker = EntryTestPicker();
          final upload = _LocalUpload();
          final scope = ProgressSessionScope(
            ownerId: scenario == 'other owner' ? other : owner,
            isCurrent: () => true,
          );
          final day = ProgressDate.parse;
          final progress = ProgressController(
            gateway: reader,
            initialRange: ProgressRange(day('2026-12-01'), day('2026-12-31')),
            idFactory: () => throw StateError('Unexpected mutation'),
            clock: () => reader.now,
          );
          addTearDown(progress.dispose);
          addTearDown(picker.dispose);
          await progress.bind(scope);
          var reads = 0;
          final entry = ProgressPhotoEntryController(
            progress: progress,
            picker: picker,
            upload: upload,
            policy: ProgressRuntimePolicy.forM6PrivatePhotos(config, owner),
            currentScope: () => scope,
            clock: () => reader.now,
            calendarFor: (s) async {
              reads++;
              if (scenario != 'changed day' || reads == 1) {
                return reader.calendar(s);
              }
              return ProgressCalendar(
                scope: s,
                today: day('2026-12-05'),
                timezone: 'UTC',
                preferenceVersion: 1,
                observedAtUtc: reader.now,
                expiresAtUtc: reader.now.add(const Duration(minutes: 1)),
              );
            },
          );
          addTearDown(entry.dispose);
          entry.setDate(
            day(switch (scenario) {
              'future' => '2026-12-07',
              'outside selection' => '2026-11-30',
              _ => '2026-12-06',
            }),
          );
          await entry.pick();
          final eligible = scenario == 'changed day' || scenario == 'valid';
          expect(picker.picks, eligible ? 1 : 0);
          expect(entry.canConfirm, eligible);
          if (scenario == 'valid') {
            final preview = entry.state.preview;
            expect(entry.setDate(day('2026-12-07')), isFalse);
            expect(entry.setDate(day('2026-11-29')), isFalse);
            expect(entry.setDate(day('2026-12-05')), isTrue);
            expect(entry.state.preview, same(preview));
            expect(entry.canConfirm, isTrue);
            expect(picker.picks, 1);
          }
          await entry.confirm(userConfirmed: true);
          await entry.confirm(userConfirmed: true);
          expect(upload.submits, scenario == 'valid' ? 1 : 0);
          expect(entry.state.preview, isNull);
          if (scenario == 'valid') {
            expect(upload.submittedDate, day('2026-12-05'));
          }
          if (scenario == 'other owner') expect(reads, 0);
        },
      );
    }
  }

  test(
    'M6 photo scope binds the verified owner without granting manual or pilot writes',
    () {
      final photo = ProgressRuntimePolicy.forM6PrivatePhotos(config, owner);
      expect(photo.native, optIn);
      expect(photo.writes, optIn);
      expect(photo.privatePhotosOnly, optIn);
      expect(photo.allowsWritesTo(progressMediaOrigin), optIn);
      expect(photo.allowsWritesTo('https://unrelated.invalid'), isFalse);
      expect(photo.allowsQaProbe, isFalse);
      expect(photo.requestBudget, isNull);
      final picker = NativeProgressPhotoPicker(policy: photo);
      addTearDown(picker.dispose);
      expect(picker.isEnabled, optIn);
      if (optIn) {
        expect(photo.allowsMutationOwner(owner), isTrue);
        expect(photo.allowsMutationOwner(other), isFalse);
        expect(photo.allowsReadOwner(other), isFalse);
        expect(photo.bindCandidateOwner(other).writes, isFalse);
        for (final command in [
          'metric_create',
          'phase_create',
          'preference_set',
        ]) {
          expect(photo.allowsCommand(command, {'weight_kg': '70.00'}), isFalse);
        }
      }
      for (final id in [null, '', 'not-a-uuid']) {
        expect(
          ProgressRuntimePolicy.forM6PrivatePhotos(config, id).writes,
          isFalse,
        );
      }
      expect(
        ProgressRuntimePolicy.forM6PrivatePhotos(
          const SupabaseConfig(
            url: 'https://unrelated.invalid',
            publishableKey: 'sb_publishable_SYNTHETIC',
          ),
          owner,
        ).writes,
        isFalse,
      );
      for (final platform in TargetPlatform.values.where(
        (p) => p != TargetPlatform.android,
      )) {
        debugDefaultTargetPlatformOverride = platform;
        expect(
          ProgressRuntimePolicy.forM6PrivatePhotos(config, owner).native,
          isFalse,
        );
      }
    },
  );

  test(
    'photo-only override wires all three direct Android providers, no transport at mount',
    () async {
      var requests = 0;
      final client = SupabaseClient(
        progressMediaOrigin,
        config.normalizedPublishableKey,
        httpClient: MockClient((_) async {
          requests++;
          throw StateError('No requests during composition');
        }),
      );
      final container = ProviderContainer(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          progressRuntimeConfigProvider.overrideWithValue(config),
          progressReadEnabledProvider.overrideWithValue(true),
          progressPhotoPolicyProvider.overrideWithValue(
            ProgressRuntimePolicy.forM6PrivatePhotos(config, owner),
          ),
          progressAndroidPrivateMediaOverride(),
        ],
      );
      try {
        expect(container.read(progressManualPolicyProvider).writes, isFalse);
        expect(container.read(progressRuntimePolicyProvider).writes, isFalse);
        expect(
          container.read(progressPrivateMediaGatewayProvider)
              is ProgressDirectPhotoGateway,
          optIn,
        );
        expect(
          container.read(progressPhotoUploadRuntimeProvider)?.isEnabled ??
              false,
          optIn,
        );
        expect(
          container.read(progressPhotoDeleteRuntimeProvider)?.isEnabled ??
              false,
          optIn,
        );
        expect(
          container.read(progressPhotoEntryControllerProvider).canPick,
          isFalse,
        );
        expect(requests, 0);
      } finally {
        container.dispose();
        await client.dispose();
      }
    },
  );
}
