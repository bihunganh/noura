import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/app_colors.dart';
import 'package:noura/core/theme/app_tokens.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_buttons.dart';
import 'package:noura/core/widgets/noura_branded_page.dart';
import 'package:noura/core/widgets/noura_empty_state.dart';
import 'package:noura/core/widgets/noura_inline_message.dart';
import 'package:noura/core/widgets/noura_mascot_stage.dart';
import 'package:noura/core/widgets/noura_metric_summary.dart';
import 'package:noura/core/widgets/noura_progress_header.dart';
import 'package:noura/core/widgets/noura_scene_background.dart';
import 'package:noura/features/onboarding/presentation/widgets/onboarding_step_scaffold.dart';

void main() {
  Widget app(Widget child) => MaterialApp(
    theme: NouraTheme.light,
    home: Scaffold(body: SafeArea(child: child)),
  );

  test('light theme pins semantic colors and component states', () {
    final theme = NouraTheme.light;

    expect(theme.brightness, Brightness.light);
    expect(theme.scaffoldBackgroundColor, AppColors.background);
    expect(theme.colorScheme.primary, AppColors.primary);
    expect(theme.colorScheme.error, AppColors.error);
    expect(theme.textTheme.displayLarge?.color, AppColors.textPrimary);
    expect(
      theme.navigationBarTheme.indicatorColor,
      AppColors.secondaryContainer,
    );
    expect(theme.inputDecorationTheme.focusedBorder, isA<OutlineInputBorder>());
    expect(theme.dialogTheme.backgroundColor, AppColors.surfacePrimary);
    expect(AppColors.primary, const Color(0xFF1648D8));
    final filledBackground = theme.filledButtonTheme.style!.backgroundColor!;
    expect(filledBackground.resolve(<WidgetState>{}), AppColors.primary);
    expect(
      filledBackground.resolve(<WidgetState>{WidgetState.pressed}),
      AppColors.primaryPressed,
    );
  });

  testWidgets('primary and outlined buttons expose stable loading states', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      app(
        Column(
          children: [
            NouraPrimaryButton(label: 'Continue', onPressed: () => taps++),
            NouraOutlinedButton(
              label: 'Try again',
              onPressed: () => taps++,
              isLoading: true,
            ),
          ],
        ),
      ),
    );

    await tester.tap(find.text('Continue'));
    expect(taps, 1);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(find.byType(OutlinedButton)).onPressed,
      isNull,
    );
    expect(tester.getSize(find.byType(FilledButton)).height, 52);
    expect(tester.getSize(find.byType(OutlinedButton)).height, 52);
  });

  testWidgets('input theme distinguishes focus error and disabled borders', (
    tester,
  ) async {
    final input = NouraTheme.light.inputDecorationTheme;
    final focused = input.focusedBorder! as OutlineInputBorder;
    final error = input.errorBorder! as OutlineInputBorder;
    final disabled = input.disabledBorder! as OutlineInputBorder;

    expect(focused.borderSide.color, AppColors.focus);
    expect(focused.borderSide.width, 2);
    expect(error.borderSide.color, AppColors.error);
    expect(disabled.borderSide.color, AppColors.divider);

    await tester.pumpWidget(
      app(
        const Padding(
          padding: EdgeInsets.all(AppSpacing.md),
          child: TextField(
            enabled: false,
            decoration: InputDecoration(labelText: 'Disabled input'),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('metric summary stacks safely for narrow scaled text', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(AppSpacing.sm),
              child: NouraMetricSummary(
                first: NouraMetricItem(
                  label: 'Daily protein target',
                  value: '145 g',
                  color: AppColors.metricProtein,
                ),
                second: NouraMetricItem(
                  label: 'Daily carbohydrate target',
                  value: '220 g',
                  color: AppColors.metricCarbohydrate,
                ),
                third: NouraMetricItem(
                  label: 'Daily fat target',
                  value: '65 g',
                  color: AppColors.metricFat,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.byType(VerticalDivider), findsNothing);
    expect(find.byType(Divider), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('long empty and inline error states remain readable at 360 px', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 760);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(AppSpacing.lg),
              child: Column(
                children: [
                  NouraEmptyState(
                    icon: Icons.cloud_off_rounded,
                    title: 'We could not prepare this screen yet',
                    message:
                        'Your information is safe. Check the configuration and try again when the required service is available.',
                    tone: NouraFeedbackTone.error,
                  ),
                  NouraInlineMessage(
                    message:
                        'Review the highlighted information before continuing.',
                    tone: NouraMessageTone.error,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Your information is safe'), findsOneWidget);
    expect(find.byType(NouraInlineMessage), findsOneWidget);
  });

  testWidgets('mascot placement variants render with deliberate clipping', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      app(
        ListView(
          children: const [
            NouraMascotStage(
              asset: NouraMascotAssets.pointingUp,
              placement: NouraMascotPlacement.fullBodyTrailing,
            ),
            NouraMascotStage(
              asset: NouraMascotAssets.curious,
              placement: NouraMascotPlacement.bustLeading,
            ),
            NouraMascotStage(
              asset: NouraMascotAssets.encouraging,
              placement: NouraMascotPlacement.bottomCrop,
            ),
            NouraMascotStage(
              asset: NouraMascotAssets.thumbsUp,
              placement: NouraMascotPlacement.cameo,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NouraMascotStage), findsNWidgets(4));
    expect(find.byType(ClipRect), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('layered branded scene remains reachable with scaled copy', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
          child: const NouraBrandedPage(
            sceneVariant: NouraSceneVariant.auth,
            mascotAsset: NouraMascotAssets.encouraging,
            mascotPlacement: NouraMascotPlacement.bustTrailing,
            cardKey: Key('scaled-scene-card'),
            child: Column(
              children: [
                Text('A long but readable form heading for accessibility'),
                SizedBox(height: 420),
                NouraPrimaryButton(label: 'Continue', onPressed: null),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('scaled-scene-card')), findsOneWidget);
    expect(find.byKey(const ValueKey('noura-scene-auth')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onboarding progress animates to the exact step value', (
    tester,
  ) async {
    await tester.pumpWidget(
      app(
        const NouraProgressHeader(
          step: 3,
          totalSteps: 4,
          label: 'Activity',
          onBack: null,
        ),
      ),
    );

    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('onboarding-progress-indicator')),
          )
          .value,
      0.5,
    );
    await tester.pump(AppDurations.screen);
    expect(
      tester
          .widget<LinearProgressIndicator>(
            find.byKey(const Key('onboarding-progress-indicator')),
          )
          .value,
      0.75,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('selection card animates its complete selected treatment', (
    tester,
  ) async {
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => OnboardingSelectionCard(
              key: const Key('animated-choice'),
              title: 'Build muscle',
              description: 'Support muscle growth with a clear target.',
              icon: Icons.fitness_center_rounded,
              selected: selected,
              onTap: () => setState(() => selected = true),
            ),
          ),
        ),
      ),
    );

    Material card() => tester.widget<Material>(
      find
          .descendant(
            of: find.byKey(const Key('animated-choice')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(card().animationDuration, AppDurations.selection);
    expect(card().color, AppColors.surfacePrimary);
    expect((card().shape! as RoundedRectangleBorder).side.width, 1);
    await tester.tap(find.text('Build muscle'));
    await tester.pump();
    final selectedBorder = (card().shape! as RoundedRectangleBorder).side;
    expect(card().color, AppColors.surfaceSelected);
    expect(selectedBorder.color, AppColors.primary);
    expect(selectedBorder.width, 2);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
