import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/app_colors.dart';
import 'package:noura/core/theme/appearance.dart';
import 'package:noura/core/theme/noura_theme.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final palette in [NouraPalette.day, NouraPalette.night]) {
    test('AA contrast / ${palette.isDark ? 'night' : 'day'}', () {
      void check(Color a, Color b, [double target = 4.5]) {
        final x = a.computeLuminance() + 0.05;
        final y = b.computeLuminance() + 0.05;
        expect(
          x > y ? x / y : y / x,
          greaterThanOrEqualTo(target),
          reason: '$a on $b',
        );
      }

      for (final bg in [
        palette.background,
        palette.surfacePrimary,
        palette.surfaceElevated,
      ]) {
        for (final ink in [
          palette.textPrimary,
          palette.textSecondary,
          palette.primary,
          palette.error,
          palette.fitnessSuccess,
        ]) {
          check(ink, bg);
        }
      }
      for (final shade in [
        palette.mint,
        palette.peach,
        palette.lilac,
        palette.yellow,
        palette.lime,
      ]) {
        check(palette.onAccent, shade);
      }
      for (final chart in [
        palette.kg,
        palette.reps,
        palette.metricCarbohydrate,
        palette.metricProtein,
        palette.metricFat,
        palette.borderStrong,
      ]) {
        check(chart, palette.surfacePrimary, 3);
      }
      check(palette.textDisabled, palette.primaryDisabled);
      check(palette.onHero, palette.hero);
      check(palette.onPrimary, palette.primary);
      check(palette.onPrimary, palette.primaryPressed);
    });
  }
  testWidgets(
    'Theme follows system, keeps draft and remembers explicit choice',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      Widget mount(Key key) => ProviderScope(
        key: key,
        child: Consumer(
          builder: (context, ref, child) {
            return MaterialApp(
              theme: NouraTheme.light,
              darkTheme: NouraTheme.dark,
              themeAnimationDuration: Duration.zero,
              themeMode: ref.watch(appearanceProvider),
              home: Scaffold(
                body: Builder(
                  builder: (sheet) => Column(
                    children: [
                      const TextField(),
                      TextButton(
                        onPressed: () => chooseAppearance(sheet, ref),
                        child: const Text('Giao diện'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
      Brightness current() =>
          Theme.of(tester.element(find.byType(TextField))).brightness;
      Future<void> choose(String id) async {
        await tester.tap(find.text('Giao diện'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(ValueKey('appearance-$id')));
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(mount(UniqueKey()));
      await tester.pumpAndSettle();
      expect(current(), Brightness.dark);
      await tester.enterText(find.byType(TextField), '150 g');
      await choose('light');
      expect(current(), Brightness.light);
      expect(find.text('150 g'), findsOneWidget);
      await tester.pumpWidget(mount(UniqueKey()));
      await tester.pumpAndSettle();
      expect(current(), Brightness.light);
      await choose('system');
      expect(current(), Brightness.dark);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      await tester.pumpAndSettle();
      expect(current(), Brightness.light);
      await choose('dark');
      expect(current(), Brightness.dark);
    },
  );
}
