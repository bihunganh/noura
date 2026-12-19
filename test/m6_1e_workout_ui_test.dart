import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/workout/application/workout_guide_data.dart';
import 'package:noura/features/workout/application/workout_personal.dart';
import 'package:noura/features/workout/application/workout_session_draft.dart';
import 'package:noura/features/workout/application/workout_set_input.dart';
import 'package:noura/features/workout/domain/workout.dart';
import 'package:noura/features/workout/presentation/widgets/workout_personal_form.dart';
import 'package:noura/features/workout/presentation/widgets/workout_review_warning_dialog.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_frame.dart';
import 'package:noura/features/workout/presentation/widgets/workout_workspace_view.dart';

import 'features/workout/workout_library_8007_test.dart' show catalogFixture;
import 'features/workout/workout_workspace_controller_test.dart' as harness;

const _capturePhase = String.fromEnvironment('NOURA_UI_1E_CAPTURE');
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
      final out = Directory('build/ui-1e')..createSync(recursive: true);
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

WorkoutSessionDraft _sampleDraft({String? customId, String? customName}) {
  final guide = workoutGuides.values.first;
  return WorkoutSessionDraft(
    id: 'draft-1e',
    date: WorkoutDate.parse('2026-12-15'),
    timezoneIana: 'Asia/Ho_Chi_Minh',
    createdAt: DateTime.utc(2026, 12, 15),
    exercises: [
      WorkoutExerciseDraft(
        entryId: 'ex-1',
        exerciseId: customId ?? guide.id,
        displayName: customName ?? guide.name,
        basisId: guide.basis,
        catalogVersion: guide.version,
        mode: WorkoutLoadMode.externalTotal,
        side: WorkoutSide.bilateral,
        sets: const [
          WorkoutSetInput(
            id: 'set-301',
            kind: WorkoutSetKind.working,
            mode: WorkoutLoadMode.externalTotal,
            loadText: '320',
            repsText: '10',
            performed: true,
          ),
        ],
      ),
    ],
  );
}

List<WorkoutIssue> _sampleWarnings({String? exerciseId}) {
  final guide = workoutGuides.values.first;
  return [
    const WorkoutIssue(
      'volume_high',
      WorkoutIssueScope.session,
      'session-1',
      'Tải ngoài vượt 50000 kg·rep mỗi buổi; hãy kiểm tra.',
    ),
    WorkoutIssue(
      'exercise_sets_high',
      WorkoutIssueScope.exercise,
      exerciseId ?? guide.id,
      'Vượt 10 hiệp chính mỗi bài; hãy kiểm tra.',
    ),
    const WorkoutIssue(
      'load_high',
      WorkoutIssueScope.set,
      'set-301',
      'Tải ngoài vượt 300 kg; hãy kiểm tra.',
    ),
  ];
}

void main() {
  group('NOURA-UI-1E visual capture', () {
    for (final width in [320.0, 390.0, 480.0]) {
      testWidgets('captures Personal Form at ${width.toInt()} px', (
        tester,
      ) async {
        await _configureSurface(tester, size: Size(width, 844));
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: Scaffold(
              body: SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: WorkoutPersonalForm(
                    enabled: true,
                    create: (_) async =>
                        'noura-personal-11111111-1111-4111-8111-111111111111',
                    check: (_) async =>
                        'noura-personal-11111111-1111-4111-8111-111111111111',
                    onCreated: (_) {},
                    onCancel: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('workout-personal-name')),
          'Incline Dumbbell Press (Đẩy ngực ghế dốc)',
        );
        await tester.ensureVisible(find.text('Ngực'));
        await tester.tap(find.text('Ngực'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Tạ đơn'));
        await tester.tap(find.text('Tạ đơn'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'personal_${width.toInt()}');
      });

      testWidgets('captures Workspace History & Guide at ${width.toInt()} px', (
        tester,
      ) async {
        await _configureSurface(tester, size: Size(width, 844));
        final rig = harness.Rig();
        addTearDown(rig.workspace.dispose);
        await rig.workspace.bindAuth(harness.auth('A'), harness.a);
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: NouraTheme.light,
              home: Scaffold(
                body: SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: WorkoutWorkspaceView(
                      controller: rig.workspace,
                      catalog: catalogFixture().take(4).toList(),
                      exerciseLabels: const {},
                      newSessionDefaults: () => WorkoutNewSessionDefaults(
                        date: WorkoutDate.parse('2026-12-15'),
                        timezoneIana: 'Asia/Ho_Chi_Minh',
                      ),
                      chooseDate: (_) async => WorkoutDate.parse('2026-12-15'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'workspace_${width.toInt()}');
      });

      testWidgets('captures Warning Dialog at ${width.toInt()} px', (
        tester,
      ) async {
        await _configureSurface(tester, size: Size(width, 844));
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: Scaffold(
              body: Center(
                child: WorkoutReviewWarningDialog(
                  warnings: _sampleWarnings(),
                  draft: _sampleDraft(),
                  onEdit: () {},
                  onConfirm: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await _saveShot(tester, 'warning_${width.toInt()}');
      });
    }

    testWidgets('captures Personal Form read-only Check state at 390 px', (
      tester,
    ) async {
      await _configureSurface(tester, size: const Size(390, 844));
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: WorkoutPersonalForm(
                  enabled: true,
                  create: (_) => Future<String>.error(TimeoutException('net')),
                  check: (_) async =>
                      'noura-personal-11111111-1111-4111-8111-111111111111',
                  onCreated: (_) {},
                  onCancel: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('workout-personal-name')),
        'Cable Row M6',
      );
      await tester.ensureVisible(find.text('Lưng'));
      await tester.tap(find.text('Lưng'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Thanh đòn'));
      await tester.tap(find.text('Thanh đòn'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('workout-personal-save')),
      );
      await tester.tap(find.byKey(const Key('workout-personal-save')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'personal_check_390');
    });

    testWidgets('captures Personal Form at 150% text scale and 320 px', (
      tester,
    ) async {
      await _configureSurface(
        tester,
        size: const Size(320, 844),
        textScale: 1.5,
      );
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: WorkoutPersonalForm(
                  enabled: true,
                  create: (_) async =>
                      'noura-personal-11111111-1111-4111-8111-111111111111',
                  check: (_) async =>
                      'noura-personal-11111111-1111-4111-8111-111111111111',
                  onCreated: (_) {},
                  onCancel: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ngực'));
      await tester.tap(find.text('Ngực'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tạ đơn'));
      await tester.tap(find.text('Tạ đơn'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'personal_large_320');
    });

    testWidgets('captures Editor toolbar with unsaved badge at 390 px', (
      tester,
    ) async {
      await _configureSurface(tester, size: const Size(390, 844));
      final rig = harness.Rig();
      addTearDown(rig.workspace.dispose);
      await rig.workspace.bindAuth(harness.auth('A'), harness.a);
      await rig.workspace.begin(harness.draft(id: 'edit-1e'));
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: Scaffold(
              body: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: WorkoutWorkspaceFrame(
                    controller: rig.workspace,
                    exerciseLabels: const {},
                    onNewSession: () {},
                    editorBuilder: (_, _, _) => const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Khu vực biên tập buổi tập'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'editor_bar_390');
    });
  });

  group('NOURA-UI-1E Personal form craft, read-only check & keyboard', () {
    testWidgets(
      'distinguishes per-rep load vs total volume, handles keyboard insets and keeps Kiểm tra lại strictly read-only',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await _configureSurface(tester, size: const Size(360, 740));
          var createCalls = 0;
          var checkCalls = 0;
          final checkCompleter = Completer<String>();
          final created = <String>[];

          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(360, 740),
                  viewInsets: EdgeInsets.only(bottom: 280),
                ),
                child: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: WorkoutPersonalForm(
                      enabled: true,
                      create: (_) {
                        createCalls++;
                        return Future<String>.error(TimeoutException('slow'));
                      },
                      check: (_) {
                        checkCalls++;
                        return checkCompleter.future;
                      },
                      onCreated: created.add,
                      onCancel: () {},
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(
            find.byKey(const Key('workout-personal-name')),
            'Single-Arm Cable Row (Kéo cáp một tay kiểm soát chậm)',
          );
          await tester.ensureVisible(find.text('Lưng'));
          await tester.tap(find.text('Lưng'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.text('Tạ đơn'));
          await tester.tap(find.text('Tạ đơn'));
          await tester.pumpAndSettle();

          expect(
            find.text('Ghi kg mỗi lần nâng; phân biệt một bên hay hai bên.'),
            findsOneWidget,
          );
          expect(find.textContaining('Tổng tải của hiệp'), findsNothing);
          expect(find.textContaining('kg mỗi lần'), findsWidgets);
          expect(
            tester
                .getSize(find.byKey(const Key('workout-personal-save')))
                .height,
            greaterThanOrEqualTo(48),
          );

          final firstRule = find.byKey(
            ValueKey(
              'rule-${WorkoutPersonalRequest.loadRules.values.firstWhere((r) => r.equipment == 'Tạ đơn').basis}',
            ),
          );
          await tester.ensureVisible(firstRule);
          await tester.tap(firstRule);
          await tester.pumpAndSettle();

          final saveFinder = find.byKey(const Key('workout-personal-save'));
          await tester.ensureVisible(saveFinder);
          await tester.tap(saveFinder);
          await tester.pumpAndSettle();

          expect(createCalls, 1);
          expect(find.text('Chỉ đọc · Không tạo trùng'), findsOneWidget);
          expect(find.byKey(const Key('workout-personal-save')), findsNothing);

          final checkFinder = find.byKey(const Key('workout-personal-check'));
          await tester.ensureVisible(checkFinder);
          final checkAction = tester
              .widget<FilledButton>(checkFinder)
              .onPressed!;
          checkAction();
          checkAction();
          await tester.pump();
          expect(createCalls, 1);
          expect(checkCalls, 1);
          expect(find.text('Đang kiểm tra…'), findsOneWidget);

          checkCompleter.complete(
            'noura-personal-11111111-1111-4111-8111-111111111111',
          );
          await tester.pumpAndSettle();
          expect(created, [
            'noura-personal-11111111-1111-4111-8111-111111111111',
          ]);
          expect(createCalls, 1);
          expect(tester.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('NOURA-UI-1E Warning dialog & Workspace slow-load/reduced-motion', () {
    testWidgets(
      'Warning dialog renders bilingual catalog title and keeps custom name verbatim',
      (tester) async {
        final guide = workoutGuides.values.first;
        await _configureSurface(
          tester,
          size: const Size(320, 740),
          textScale: 1.5,
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: Center(
                child: WorkoutReviewWarningDialog(
                  warnings: _sampleWarnings(),
                  draft: _sampleDraft(),
                  onEdit: () {},
                  onConfirm: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(guide.english), findsWidgets);
        expect(find.text(guide.name), findsWidgets);
        expect(find.text('3 cảnh báo'), findsOneWidget);
        expect(
          find.textContaining('Một số thông số vượt ngưỡng thông thường'),
          findsNothing,
        );
        final editRect = tester.getRect(
          find.byKey(WorkoutReviewWarningDialog.editButtonKey),
        );
        final confirmRect = tester.getRect(
          find.byKey(WorkoutReviewWarningDialog.confirmButtonKey),
        );
        expect(editRect.bottom, lessThanOrEqualTo(740));
        expect(confirmRect.bottom, lessThanOrEqualTo(740));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: Center(
                child: WorkoutReviewWarningDialog(
                  warnings: _sampleWarnings(
                    exerciseId:
                        'noura-personal-11111111-1111-4111-8111-111111111111',
                  ),
                  draft: _sampleDraft(
                    customId:
                        'noura-personal-11111111-1111-4111-8111-111111111111',
                    customName: 'Keo cap M6A',
                  ),
                  onEdit: () {},
                  onConfirm: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Keo cap M6A'), findsWidgets);
        expect(find.text(guide.english), findsNothing);
      },
    );

    testWidgets(
      'Workspace handles slow session creation, suppresses repeat taps and respects reduced motion',
      (tester) async {
        await _configureSurface(
          tester,
          size: const Size(390, 844),
          disableAnimations: true,
        );
        final rig = harness.Rig();
        addTearDown(rig.workspace.dispose);
        await rig.workspace.bindAuth(harness.auth('A'), harness.a);

        var resolveCalls = 0;
        final gate = Completer<WorkoutNewSessionDefaults>();

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: WorkoutWorkspaceView(
                  controller: rig.workspace,
                  catalog: catalogFixture().take(3).toList(),
                  exerciseLabels: const {},
                  newSessionDefaults: () => WorkoutNewSessionDefaults(
                    date: WorkoutDate.parse('2026-12-15'),
                    timezoneIana: 'Asia/Ho_Chi_Minh',
                  ),
                  resolveNewSessionDefaults: () {
                    resolveCalls++;
                    return gate.future;
                  },
                  chooseDate: (_) async => WorkoutDate.parse('2026-12-15'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Sets'), findsOneWidget);
        expect(find.textContaining('Reps'), findsOneWidget);

        final newBtn = find.byKey(WorkoutWorkspaceFrame.newSessionButtonKey);
        await tester.tap(newBtn);
        await tester.pump();
        await tester.tap(newBtn, warnIfMissed: false);
        await tester.pump();

        expect(resolveCalls, 1);
        expect(find.byKey(WorkoutWorkspaceView.creatingKey), findsOneWidget);
        final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        );
        expect(bar.value, 1);

        gate.complete(
          WorkoutNewSessionDefaults(
            date: WorkoutDate.parse('2026-12-02'),
            timezoneIana: 'Asia/Ho_Chi_Minh',
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(WorkoutWorkspaceView.creatingKey), findsNothing);
        expect(find.byKey(WorkoutWorkspaceFrame.historyTabKey), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
