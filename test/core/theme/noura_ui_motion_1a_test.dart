import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/app_colors.dart';
import 'package:noura/core/theme/app_tokens.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/core/widgets/noura_progress_ring.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

const _capturePhase = String.fromEnvironment('NOURA_UI_1A_CAPTURE');
bool _fontsLoaded = false;

ProgressViewState _syntheticProgressState() => ProgressViewState(
  phase: ProgressViewPhase.empty,
  range: ProgressRange(
    ProgressDate.parse('2026-12-01'),
    ProgressDate.parse('2026-12-15'),
  ),
);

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
      final out = Directory('build/ui-1a')..createSync(recursive: true);
      File(
        '${out.path}/${_capturePhase}_$suffix.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

int _countSemanticButtons(SemanticsNode node) {
  var count = node.flagsCollection.isButton ? 1 : 0;
  node.visitChildren((child) {
    count += _countSemanticButtons(child);
    return true;
  });
  return count;
}

class _SyntheticShowcase extends StatefulWidget {
  const _SyntheticShowcase();

  @override
  State<_SyntheticShowcase> createState() => _SyntheticShowcaseState();
}

class _SyntheticShowcaseState extends State<_SyntheticShowcase> {
  ProgressSection _section = ProgressSection.daily;
  double _ringValue = 0.68;

  @override
  Widget build(BuildContext context) {
    final state = _syntheticProgressState();
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Tiến trình · NOURA UI 1A',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.sm),
              ProgressOverview(
                state: state,
                section: _section,
                onSelect: (next) => setState(() => _section = next),
                onReview: () {},
              ),
              const SizedBox(height: AppSpacing.lg),
              Container(
                padding: const EdgeInsets.all(AppSpacing.md),
                decoration: BoxDecoration(
                  color: AppColors.surfacePrimary,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceEvenly,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.md,
                  runSpacing: AppSpacing.md,
                  children: [
                    NouraProgressRing(
                      key: const Key('showcase-ring-percent'),
                      value: _ringValue,
                      label: 'Mục tiêu ngày',
                      color: AppColors.fitnessSuccess,
                    ),
                    NouraProgressRing(
                      key: const Key('showcase-ring-custom'),
                      value: 0.45,
                      valueLabel: '840 kcal',
                      label: 'Đã ghi',
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              NouraPrimaryButton(
                key: const Key('showcase-primary'),
                label: 'Lưu thay đổi',
                leadingIcon: Icons.check_rounded,
                onPressed: () => setState(() => _ringValue = 0.85),
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraPrimaryButton(
                key: const Key('showcase-primary-loading'),
                label: 'Đang lưu dữ liệu',
                isLoading: true,
                onPressed: () {},
              ),
              const SizedBox(height: AppSpacing.sm),
              NouraOutlinedButton(
                key: const Key('showcase-outlined'),
                label: 'Xem chi tiết',
                leadingIcon: Icons.insights_rounded,
                onPressed: () {},
              ),
              const SizedBox(height: AppSpacing.sm),
              const NouraOutlinedButton(
                key: Key('showcase-outlined-disabled'),
                label: 'Tạm khóa thao tác',
                onPressed: null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

void main() {
  group('NouraPrimaryButton and NouraOutlinedButton (UI-1A)', () {
    testWidgets(
      'exposes single semantic button node (no nested buttons) in normal and loading states',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              theme: NouraTheme.light,
              home: Scaffold(
                body: Column(
                  children: [
                    NouraPrimaryButton(
                      key: const Key('btn-primary'),
                      label: 'Tiếp tục',
                      onPressed: () {},
                    ),
                    NouraOutlinedButton(
                      key: const Key('btn-loading'),
                      label: 'Đang đồng bộ',
                      isLoading: true,
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          );

          final primaryNode = tester.getSemantics(
            find.byKey(const Key('btn-primary')),
          );
          expect(_countSemanticButtons(primaryNode), 1);
          expect(primaryNode.label, contains('Tiếp tục'));

          final loadingNode = tester.getSemantics(
            find.byKey(const Key('btn-loading')),
          );
          expect(_countSemanticButtons(loadingNode), 1);
          expect(loadingNode.label, contains('Đang đồng bộ'));
          expect(loadingNode.value, 'Đang tải');

          // Total buttons in the Column is strictly 2 (no nested wrapper buttons).
          final rootNode = tester.getSemantics(find.byType(Column));
          expect(_countSemanticButtons(rootNode), 2);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'triggers once per tap/keyboard activation and blocks disabled/loading taps',
      (tester) async {
        var primaryCount = 0;
        var outlinedCount = 0;
        var loadingCount = 0;
        var disabledCount = 0;

        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: Column(
                children: [
                  NouraPrimaryButton(
                    label: 'Lưu bữa ăn',
                    onPressed: () => primaryCount++,
                  ),
                  NouraOutlinedButton(
                    label: 'Xem lịch sử',
                    onPressed: () => outlinedCount++,
                  ),
                  NouraPrimaryButton(
                    label: 'Đang lưu',
                    isLoading: true,
                    onPressed: () => loadingCount++,
                  ),
                  NouraOutlinedButton(label: 'Vô hiệu hóa', onPressed: null),
                ],
              ),
            ),
          ),
        );

        await tester.tap(find.text('Lưu bữa ăn'));
        await tester.pump(const Duration(milliseconds: 300));
        expect(primaryCount, 1);

        // Keyboard focus + Enter activates exactly once.
        final focusNode = Focus.of(tester.element(find.text('Xem lịch sử')));
        focusNode.requestFocus();
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump(const Duration(milliseconds: 300));
        expect(outlinedCount, 1);

        await tester.tap(find.byType(CircularProgressIndicator));
        await tester.tap(find.text('Vô hiệu hóa'));
        await tester.pump();
        expect(loadingCount, 0);
        expect(disabledCount, 0);
      },
    );

    testWidgets(
      'presses to 0.97 and releases cleanly, resets if disabled mid-press, and honors disableAnimations',
      (tester) async {
        var isLoading = false;
        var reduceMotion = false;
        late StateSetter rebuild;

        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: StatefulBuilder(
              builder: (context, setState) {
                rebuild = setState;
                return MediaQuery(
                  data: MediaQueryData(disableAnimations: reduceMotion),
                  child: Scaffold(
                    body: Center(
                      child: NouraPrimaryButton(
                        label: 'Xác nhận',
                        isLoading: isLoading,
                        onPressed: () {},
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        );

        ScaleTransition scaleWidget() => tester.widget<ScaleTransition>(
          find.descendant(
            of: find.byType(NouraPrimaryButton),
            matching: find.byType(ScaleTransition),
          ),
        );

        final center = tester.getCenter(find.text('Xác nhận'));
        final gesture = await tester.startGesture(center);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        expect(scaleWidget().scale.value, closeTo(0.97, 0.005));

        // Flip to loading while pointer is still down -> must not stay stuck squished.
        rebuild(() => isLoading = true);
        await tester.pump();
        expect(scaleWidget().scale.value, 1.0);
        await gesture.up();
        await tester.pump();

        // Reduced motion keeps scale at 1.0 immediately on press.
        rebuild(() {
          isLoading = false;
          reduceMotion = true;
        });
        await tester.pump();
        final gesture2 = await tester.startGesture(center);
        await tester.pump(const Duration(milliseconds: 50));
        expect(scaleWidget().scale.value, 1.0);
        await gesture2.up();
        await tester.pump();
      },
    );
  });

  group('NouraProgressRing (UI-1A)', () {
    testWidgets(
      'animates value smoothly with tabular numerals and settles immediately under disableAnimations',
      (tester) async {
        Widget buildApp(double value, {bool reduceMotion = false}) =>
            MaterialApp(
              theme: NouraTheme.light,
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: reduceMotion),
                child: Scaffold(
                  body: Center(
                    child: NouraProgressRing(
                      value: value,
                      label: 'Mục tiêu ngày',
                      color: AppColors.fitnessSuccess,
                    ),
                  ),
                ),
              ),
            );

        await tester.pumpWidget(buildApp(0.20));
        expect(find.text('20%'), findsOneWidget);
        final textWidget = tester.widget<Text>(find.text('20%'));
        expect(
          textWidget.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Animate to 84% -> mid-transition must be strictly between 20% and 84%.
        await tester.pumpWidget(buildApp(0.84));
        await tester.pump(const Duration(milliseconds: 140));
        expect(find.text('20%'), findsNothing);
        expect(find.text('84%'), findsNothing);
        expect(find.textContaining('%'), findsOneWidget);

        await tester.pumpAndSettle();
        expect(find.text('84%'), findsOneWidget);

        // Reduced motion settles immediately on the very next frame.
        await tester.pumpWidget(buildApp(0.42, reduceMotion: true));
        await tester.pump();
        expect(find.text('42%'), findsOneWidget);
      },
    );

    testWidgets(
      'adapts safely to 320px narrow viewport with 1.5x text scaling',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 480);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: const MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Scaffold(
                body: Padding(
                  padding: EdgeInsets.all(AppSpacing.md),
                  child: NouraProgressRing(
                    value: 0.72,
                    label: 'Mục tiêu calo trong ngày',
                    color: AppColors.fitnessSuccess,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('72%'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('ProgressOverview sliding tabs (UI-1A)', () {
    testWidgets(
      'slides active pill with pixel-exact ShaderMask mid-transition and no duplicate labels',
      (tester) async {
        var section = ProgressSection.daily;
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: StatefulBuilder(
                  builder: (context, setState) => ProgressOverview(
                    state: _syntheticProgressState(),
                    section: section,
                    onSelect: (next) => setState(() => section = next),
                    onReview: () {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Single text widget per tab (no duplicated labels in the tree).
        for (final item in ProgressSection.values) {
          expect(find.text(item.label), findsOneWidget);
        }
        // At rest, no ShaderMask GPU layer is needed.
        expect(find.byType(ShaderMask), findsNothing);

        final initialLeft = tester
            .widget<Positioned>(
              find.byKey(const Key('progress-tab-active-pill')),
            )
            .left!;
        expect(initialLeft, closeTo(0, 0.1));

        await tester.tap(find.byKey(const Key('progress-tab-comparison')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));

        final midLeft = tester
            .widget<Positioned>(
              find.byKey(const Key('progress-tab-active-pill')),
            )
            .left!;
        final pillWidth = tester
            .widget<Positioned>(
              find.byKey(const Key('progress-tab-active-pill')),
            )
            .width!;
        expect(midLeft, greaterThan(1));
        expect(midLeft, lessThan(pillWidth - 1));
        // Mid-transition uses ShaderMask on crossing tabs so contrast stays locked.
        expect(find.byType(ShaderMask), findsWidgets);

        await tester.pumpAndSettle();
        final finalLeft = tester
            .widget<Positioned>(
              find.byKey(const Key('progress-tab-active-pill')),
            )
            .left!;
        expect(finalLeft, closeTo(pillWidth, 0.1));
        expect(find.byType(ShaderMask), findsNothing);
      },
    );

    testWidgets(
      'jumps immediately to target tab when disableAnimations is enabled',
      (tester) async {
        var section = ProgressSection.daily;
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: StatefulBuilder(
                    builder: (context, setState) => ProgressOverview(
                      state: _syntheticProgressState(),
                      section: section,
                      onSelect: (next) => setState(() => section = next),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        await tester.tap(find.byKey(const Key('progress-tab-phases')));
        await tester.pump();
        final pill = tester.widget<Positioned>(
          find.byKey(const Key('progress-tab-active-pill')),
        );
        expect(pill.left, closeTo(pill.width! * 3, 0.1));
        expect(find.byType(ShaderMask), findsNothing);
      },
    );

    testWidgets(
      'stacks cleanly with check indicator on 320px large-text viewports',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 480);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        var section = ProgressSection.comparison;
        await tester.pumpWidget(
          MaterialApp(
            theme: NouraTheme.light,
            home: MediaQuery(
              data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
              child: Scaffold(
                body: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: StatefulBuilder(
                    builder: (context, setState) => ProgressOverview(
                      state: _syntheticProgressState(),
                      section: section,
                      onSelect: (next) => setState(() => section = next),
                      onReview: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.check_rounded), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('NOURA-UI-1A visual capture', () {
    for (final width in [320.0, 390.0, 480.0]) {
      testWidgets('renders showcase cleanly at ${width.toInt()} px', (
        tester,
      ) async {
        await _loadLocalFonts();
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 840);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);

        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: NouraTheme.light,
            home: const _SyntheticShowcase(),
          ),
        );
        await tester.pump(const Duration(milliseconds: 400));
        expect(tester.takeException(), isNull);
        await _saveShot(tester, '${width.toInt()}');
      });
    }

    testWidgets('captures ProgressOverview mid-transition frame', (
      tester,
    ) async {
      await _loadLocalFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 220);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var section = ProgressSection.daily;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: Scaffold(
            backgroundColor: AppColors.background,
            body: Padding(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: StatefulBuilder(
                builder: (context, setState) => ProgressOverview(
                  state: _syntheticProgressState(),
                  section: section,
                  onSelect: (next) => setState(() => section = next),
                  onReview: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progress-tab-comparison')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      await _saveShot(tester, 'progress_tabs_mid_transition');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('captures ProgressOverview large-text narrow layout', (
      tester,
    ) async {
      await _loadLocalFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 420);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.5)),
            child: Scaffold(
              backgroundColor: AppColors.background,
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(AppSpacing.md),
                child: ProgressOverview(
                  state: _syntheticProgressState(),
                  section: ProgressSection.comparison,
                  onSelect: (_) {},
                  onReview: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await _saveShot(tester, 'progress_tabs_large_text');
    });

    testWidgets('captures NouraProgressRing mid-transition frame', (
      tester,
    ) async {
      await _loadLocalFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 220);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      Widget buildRing(double value) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: NouraTheme.light,
        home: Scaffold(
          backgroundColor: AppColors.background,
          body: Center(
            child: NouraProgressRing(
              value: value,
              label: 'Mục tiêu ngày',
              color: AppColors.fitnessSuccess,
              size: 136,
            ),
          ),
        ),
      );

      await tester.pumpWidget(buildRing(0.20));
      await tester.pumpAndSettle();
      await tester.pumpWidget(buildRing(0.84));
      await tester.pump(const Duration(milliseconds: 140));
      await _saveShot(tester, 'ring_mid_transition');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('captures reduced-motion immediate state', (tester) async {
      await _loadLocalFonts();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 840);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);

      var section = ProgressSection.daily;
      var ringValue = 0.25;
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: NouraTheme.light,
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: StatefulBuilder(
              builder: (context, setState) => Scaffold(
                backgroundColor: AppColors.background,
                body: SafeArea(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ProgressOverview(
                          state: _syntheticProgressState(),
                          section: section,
                          onSelect: (next) => setState(() => section = next),
                          onReview: () {},
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        Center(
                          child: NouraProgressRing(
                            value: ringValue,
                            label: 'Mục tiêu ngày',
                            color: AppColors.fitnessSuccess,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        NouraPrimaryButton(
                          label: 'Cập nhật tức thì',
                          onPressed: () => setState(() => ringValue = 0.90),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('progress-tab-comparison')));
      await tester.tap(find.text('Cập nhật tức thì'));
      await tester.pump();
      await _saveShot(tester, 'reduced_motion');
      expect(tester.takeException(), isNull);
    });
  });
}
