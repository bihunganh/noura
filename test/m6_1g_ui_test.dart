import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/application/progress_photo_entry_controller.dart';
import 'package:noura/features/progress/application/progress_photo_submission.dart';
import 'package:noura/features/progress/application/progress_private_media_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_display.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';
import 'package:noura/features/progress/presentation/widgets/progress_photo_entry_section.dart';
import 'package:noura/features/progress/presentation/widgets/progress_private_photo_panel.dart';
import 'package:noura/features/shell/presentation/account_page.dart';

import 'features/progress/progress_draft_submission_test.dart'
    show ProductGateway;
import 'features/progress/progress_native_photo_picker_test.dart'
    show entryTestSelection;
import 'features/progress/progress_photo_entry_controller_test.dart'
    show EntryTestPicker;
import 'features/progress/progress_sdk_fixtures.dart';
import 'helpers/auth_fakes.dart';

const _capturePhase = String.fromEnvironment('NOURA_UI_1G_CAPTURE');
bool _fontsLoaded = false;

Future<void> _loadLocalFonts() async {
  if (_capturePhase.isEmpty || _fontsLoaded) return;
  await TestWidgetsFlutterBinding.instance.runAsync(() async {
    final fontFiles = [
      for (final name in ['segoeui', 'seguisb', 'segoeuib'])
        File('C:/Windows/Fonts/$name.ttf'),
    ].where((file) => file.existsSync()).toList();
    if (fontFiles.isNotEmpty) {
      final bytes = [
        for (final file in fontFiles)
          file.readAsBytesSync().buffer.asByteData(),
      ];
      for (final alias in ['Roboto', 'Ahem', 'Segoe UI']) {
        final loader = FontLoader(alias);
        for (final data in bytes) {
          loader.addFont(Future.value(data));
        }
        await loader.load();
      }
    }
    final iconCandidates = [
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
      ),
      File(
        'C:/flutter/bin/cache/artifacts/material_fonts/materialicons-regular.otf',
      ),
    ];
    for (final iconFile in iconCandidates) {
      if (iconFile.existsSync()) {
        final loader = FontLoader('MaterialIcons')
          ..addFont(
            Future.value(iconFile.readAsBytesSync().buffer.asByteData()),
          );
        await loader.load();
        break;
      }
    }
    _fontsLoaded = true;
  });
}

Future<void> _saveShot(WidgetTester tester, String suffix) async {
  if (_capturePhase.isEmpty) return;
  final view = tester.binding.renderViews.single;
  final layer = view.debugLayer! as OffsetLayer;
  final area =
      Offset.zero & (tester.view.physicalSize / tester.view.devicePixelRatio);
  await tester.runAsync(() async {
    final image = await layer.toImage(area, pixelRatio: 2);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = Directory('build/ui-1g')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _configureSurface(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
  bool disableAnimations = false,
}) async {
  await _loadLocalFonts();
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  if (textScale != 1.0) {
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (disableAnimations) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  }
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

final class _FakeUpload implements ProgressPhotoEntryUpload {
  @override
  String get backend => 'http://127.0.0.1:8137';

  @override
  bool get isEnabled => true;

  @override
  Future<ProgressPhotoUploadResult> submit(
    ProgressSessionScope scope, {
    required ProgressDate date,
    required String timezone,
    required int preferenceVersion,
    required Uint8List original,
  }) async => ProgressPhotoUploadResult(
    backend: backend,
    ownerId: scope.ownerId,
    photoId: sdkRow,
    outcome: ProgressPhotoUploadOutcome.applied,
    version: 1,
  );

  @override
  Future<ProgressPhotoUploadResult?> reconcile(
    ProgressSessionScope scope,
  ) async => null;
}

final class _FakeReadGateway implements ProgressReadGateway {
  _FakeReadGateway(this.result);
  final ProgressReadResult result;

  @override
  Future<ProgressReadResult> read(
    ProgressSessionScope scope,
    ProgressRange range,
  ) async => result;
}

final class _FakeMediaGateway implements ProgressPrivateMediaGateway {
  @override
  Future<ProgressMediaPayload> read(
    ProgressSessionScope scope,
    ProgressPhoto photo,
  ) async => throw UnimplementedError();
}

ProgressDate _d(String iso) => ProgressDate.parse(iso);

ProgressController _makeBoundProgress(
  ProgressSessionScope scope, {
  String timezone = 'Asia/Ho_Chi_Minh',
  List<ProgressPhoto> photos = const [],
}) {
  final range = ProgressRange(_d('2026-12-01'), _d('2026-12-31'));
  final now = DateTime.utc(2026, 12, 16, 2);
  final result = ProgressReadResult(
    scope: scope,
    calendar: ProgressCalendar(
      scope: scope,
      today: _d('2026-12-16'),
      timezone: timezone,
      preferenceVersion: 1,
      observedAtUtc: now,
      expiresAtUtc: now.add(const Duration(minutes: 5)),
    ),
    snapshot: ProgressSnapshot(
      ownerId: scope.ownerId,
      range: range,
      revision: 'rev-1g',
      phases: const [],
      metrics: [
        ProgressDailyMetric(
          id: 'm-1',
          ownerId: scope.ownerId,
          date: _d('2026-12-10'),
          timezoneSnapshot: timezone,
          version: 1,
          weight: ProgressValue.parse('68.5'),
          waist: ProgressValue.parse('78.0'),
        ),
      ],
      photos: photos,
    ),
  );
  return ProgressController(
    gateway: _FakeReadGateway(result),
    initialRange: range,
    idFactory: () => sdkRow,
    clock: () => now,
  );
}

void main() {
  test('progressTimezoneDisplay maps only exact Asia/Ho_Chi_Minh', () {
    expect(progressTimezoneDisplay('Asia/Ho_Chi_Minh'), 'Giờ Việt Nam');
    expect(progressTimezoneDisplay('UTC'), 'UTC');
    expect(progressTimezoneDisplay('Asia/Bangkok'), 'Asia/Bangkok');
    expect(progressTimezoneDisplay('America/New_York'), 'America/New_York');
    expect(progressTimezoneDisplay(null), '—');
    expect(progressTimezoneDisplay('  '), '—');
  });

  group('NOURA-UI-1G visual capture', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('captures Photo Entry Preview at ${width.toInt()} px', (
        tester,
      ) async {
        await _configureSurface(tester, size: Size(width, 844));
        final reader = ProductGateway();
        final scope = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => true,
        );
        final progress = _makeBoundProgress(
          scope,
          timezone: 'Asia/Ho_Chi_Minh',
        );
        final picker = EntryTestPicker();
        final photo = (await tester.runAsync(entryTestSelection))!;
        picker.next = () async => photo;
        final entry = ProgressPhotoEntryController.forTesting(
          progress: progress,
          picker: picker,
          upload: _FakeUpload(),
          currentScope: () => scope,
          calendarFor: (s) async => ProgressCalendar(
            scope: s,
            today: _d('2026-12-16'),
            timezone: 'Asia/Ho_Chi_Minh',
            preferenceVersion: 1,
            observedAtUtc: reader.now,
            expiresAtUtc: reader.now.add(const Duration(minutes: 5)),
          ),
          clock: () => reader.now,
        );
        try {
          await progress.bind(scope);
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: NouraTheme.light,
              home: Scaffold(
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ProgressPhotoEntrySection(controller: entry),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _saveShot(tester, 'photo_preview_${width.toInt()}');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          picker.dispose();
          if (!photo.isDisposed) photo.dispose();
          progress.dispose();
        }
      });

      testWidgets('captures Weight & Metric form at ${width.toInt()} px', (
        tester,
      ) async {
        await _configureSurface(tester, size: Size(width, 844));
        final scope = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => true,
        );
        final progress = _makeBoundProgress(
          scope,
          timezone: 'Asia/Ho_Chi_Minh',
        );
        try {
          await progress.bind(scope);
          await tester.pumpWidget(
            MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: NouraTheme.light,
              home: Scaffold(
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: ProgressLocalPanel(
                      section: ProgressSection.daily,
                      controller: progress,
                      serverConfirmationAvailable: true,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const Key('progress-add-measurement')));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          await _saveShot(tester, 'weight_form_${width.toInt()}');
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          progress.dispose();
        }
      });
    }

    testWidgets('captures Photo Preview at 320 px and 150% text', (
      tester,
    ) async {
      await _configureSurface(
        tester,
        size: const Size(320, 844),
        textScale: 1.5,
      );
      final reader = ProductGateway();
      final scope = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => true,
      );
      final progress = _makeBoundProgress(scope, timezone: 'Asia/Ho_Chi_Minh');
      final picker = EntryTestPicker();
      final photo = (await tester.runAsync(entryTestSelection))!;
      picker.next = () async => photo;
      final entry = ProgressPhotoEntryController.forTesting(
        progress: progress,
        picker: picker,
        upload: _FakeUpload(),
        currentScope: () => scope,
        calendarFor: (s) async => ProgressCalendar(
          scope: s,
          today: _d('2026-12-16'),
          timezone: 'Asia/Ho_Chi_Minh',
          preferenceVersion: 1,
          observedAtUtc: reader.now,
          expiresAtUtc: reader.now.add(const Duration(minutes: 5)),
        ),
        clock: () => reader.now,
      );
      try {
        await progress.bind(scope);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: Scaffold(
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ProgressPhotoEntrySection(controller: entry),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'photo_preview_large_320');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        entry.dispose();
        picker.dispose();
        if (!photo.isDisposed) photo.dispose();
        progress.dispose();
      }
    });

    testWidgets('captures Photo Compare at 390 px', (tester) async {
      await _configureSurface(tester, size: const Size(390, 844));
      final scope = ProgressSessionScope(
        ownerId: sdkOwner,
        isCurrent: () => true,
      );
      final media = ProgressPrivateMediaController(
        gateway: _FakeMediaGateway(),
      );
      try {
        media.bind(
          scope,
          ProgressSnapshot(
            ownerId: sdkOwner,
            range: ProgressRange(_d('2026-12-01'), _d('2026-12-31')),
            revision: 'rev-photo-1g',
            phases: const [],
            metrics: const [],
            photos: [
              ProgressPhoto(
                id: 'p-1',
                ownerId: sdkOwner,
                date: _d('2026-12-01'),
                version: 1,
                state: ProgressPhotoState.ready,
              ),
              ProgressPhoto(
                id: 'p-2',
                ownerId: sdkOwner,
                date: _d('2026-12-16'),
                version: 1,
                state: ProgressPhotoState.ready,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: Scaffold(
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ProgressPrivatePhotoPanel(controller: media),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'photo_compare_390');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        media.dispose();
      }
    });

    testWidgets('captures Account page at 390 px', (tester) async {
      await _configureSurface(tester, size: const Size(390, 844));
      final auth = FakeAuthenticationGateway(
        session: const AuthUserSession(userId: 'synth-1g'),
        onboardingComplete: true,
      );
      final container = ProviderContainer(
        overrides: [authenticationGatewayProvider.overrideWithValue(auth)],
      );
      try {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: NouraTheme.light,
              home: const AccountPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'account_390');
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await auth.dispose();
      }
    });
  });

  group('NOURA-UI-1G behavior, plain copy & accessibility', () {
    testWidgets(
      'Photo Entry shows Giờ Việt Nam, distinguishes save vs capture date, tucks EXIF behind 48dp info, and respects reduced motion',
      (tester) async {
        await _configureSurface(
          tester,
          size: const Size(390, 844),
          disableAnimations: true,
        );
        final reader = ProductGateway();
        final scope = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => true,
        );
        final progress = _makeBoundProgress(
          scope,
          timezone: 'Asia/Ho_Chi_Minh',
        );
        final picker = EntryTestPicker();
        final photo = (await tester.runAsync(entryTestSelection))!;
        picker.next = () async => photo;
        final entry = ProgressPhotoEntryController.forTesting(
          progress: progress,
          picker: picker,
          upload: _FakeUpload(),
          currentScope: () => scope,
          calendarFor: (s) async => ProgressCalendar(
            scope: s,
            today: _d('2026-12-16'),
            timezone: 'Asia/Ho_Chi_Minh',
            preferenceVersion: 1,
            observedAtUtc: reader.now,
            expiresAtUtc: reader.now.add(const Duration(minutes: 5)),
          ),
          clock: () => reader.now,
        );
        try {
          await progress.bind(scope);
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ProgressPhotoEntrySection(controller: entry),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.tap(find.byKey(ProgressPhotoEntrySection.pickButtonKey));
          await tester.pumpAndSettle();

          expect(find.text('Ngày lưu vào nhật ký: 16/12/2026'), findsOneWidget);
          expect(find.textContaining('Giờ Việt Nam'), findsOneWidget);
          expect(find.textContaining('Asia/Ho_Chi_Minh'), findsNothing);
          expect(find.text('Chưa lưu'), findsOneWidget);
          expect(find.textContaining('EXIF'), findsNothing);

          final infoButton = find.byKey(
            ProgressPhotoEntrySection.techInfoButtonKey,
          );
          final size = tester.getSize(infoButton);
          expect(size.width, greaterThanOrEqualTo(48));
          expect(size.height, greaterThanOrEqualTo(48));

          await tester.ensureVisible(infoButton);
          await tester.tap(infoButton);
          await tester.pump();

          expect(find.textContaining('EXIF'), findsOneWidget);
          expect(find.textContaining('JPEG ≤ 5 MiB'), findsOneWidget);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          entry.dispose();
          picker.dispose();
          if (!photo.isDisposed) photo.dispose();
          progress.dispose();
        }
      },
    );

    testWidgets(
      'ProgressLocalPanel formats Asia/Ho_Chi_Minh as Giờ Việt Nam and aligns weight/waist cleanly',
      (tester) async {
        await _configureSurface(tester, size: const Size(390, 844));
        final scope = ProgressSessionScope(
          ownerId: sdkOwner,
          isCurrent: () => true,
        );
        final progress = _makeBoundProgress(
          scope,
          timezone: 'Asia/Ho_Chi_Minh',
        );
        try {
          await progress.bind(scope);
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ProgressLocalPanel(
                    controller: progress,
                    serverConfirmationAvailable: true,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('Múi giờ · Giờ Việt Nam'), findsOneWidget);
          expect(find.textContaining('Asia/Ho_Chi_Minh'), findsNothing);
          expect(tester.takeException(), isNull);
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          progress.dispose();
        }
      },
    );
  });
}
