import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/auth/domain/auth_models.dart';
import 'package:noura/features/nutrition_diary/application/daily_goal_provider.dart';
import 'package:noura/features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'package:noura/features/nutrition_diary/data/nutrition_diary_reader.dart';
import 'package:noura/features/nutrition_diary/presentation/m6_1b_energy_card.dart';
import 'package:noura/features/progress_review/domain/nutrition_adherence.dart';

import '../../helpers/auth_fakes.dart';
import '../../helpers/m6_capture.dart';
import 'nutrition_diary_controller_test.dart'
    show ControlledDiarySource, diaryRow, owner;

GoalHistory _history(
  Map<int, int> targets, {
  String user = owner,
  int? nextDay,
}) => GoalHistory(user, DateTime.utc(2026, 12, 20, 13), [
  for (final entry in targets.entries)
    {
      'user_id': user,
      'effective_on': '2026-12-${entry.key}',
      'recorded_at': DateTime.utc(
        2026,
        12,
        entry.key == nextDay ? entry.key - 1 : entry.key,
      ).toIso8601String(),
      'daily_calories': entry.value,
      'protein_grams': 90,
      'immediate': entry.key != nextDay,
    },
]);

class _Diary {
  _Diary({
    required this.read,
    this.today = 18,
    this.input = const ['1450', '1980', '1750', '1620', '1034'],
  });
  final WeeklyGoalReader read;
  final int today;
  final List<String> input;
  final auth = FakeAuthenticationGateway(
    session: const AuthUserSession(userId: owner),
    onboardingComplete: true,
  );
  final requests = <(String, String)>[];
  final opened = <String>[];

  Future<void> open(
    WidgetTester tester, {
    bool dark = false,
    bool reduced = false,
    double scale = 1,
    double width = 390,
  }) async {
    await loadM6Fonts();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 740);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(auth.dispose);
    if (reduced) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
    }
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final source = ControlledDiarySource((q) {
      final i = int.parse(q.date.substring(8)) - 14;
      return NutritionDiaryPage(
        rows: [
          if (i >= 0 && i < input.length)
            {
              ...diaryRow(date: q.date, user: q.user),
              'calories_snapshot': input[i],
            },
        ],
        isComplete: true,
      );
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          nutritionDiaryClockProvider.overrideWithValue(
            () => DateTime.utc(2026, 12, today),
          ),
          nutritionDiarySourceProvider.overrideWithValue(() => source),
          weeklyGoalReaderProvider.overrideWithValue((who, end) {
            requests.add((who, end));
            return read(who, end);
          }),
          dailyGoalReaderProvider.overrideWithValue(
            (_, _) => throw StateError('No per-day goal requests'),
          ),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? NouraTheme.dark : NouraTheme.light,
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
              child: Consumer(
                builder: (context, ref, _) {
                  final state = ref.watch(nutritionDiaryControllerProvider);
                  if (state.phase != NutritionDiaryPhase.ready) {
                    return const SizedBox.shrink();
                  }
                  return M61bEnergyCard(
                    day: state.day!,
                    goal: null,
                    notice: null,
                    onDay: opened.add,
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    final toggle = find.byKey(const Key('energy-week'));
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    await tester.pump();
  }
}

final _ratio = find.byKey(const Key('energy-week-ratio'));
final _fill = find.byKey(const Key('energy-week-progress-fill'));
String _label(WidgetTester tester) =>
    tester.widget<Text>(_ratio).textSpan!.toPlainText();
double _fraction(WidgetTester tester) =>
    tester.widget<FractionallySizedBox>(_fill).widthFactor!;

Finder _dayFill(int day) =>
    find.byKey(Key('energy-day-2026-12-$day-progress-fill'));
double _dailyFraction(WidgetTester tester, int day) =>
    tester.widget<FractionallySizedBox>(_dayFill(day)).widthFactor!;

String _color(WidgetTester tester, Finder fill) {
  final box = tester.widget<DecoratedBox>(
    find.descendant(of: fill, matching: find.byType(DecoratedBox)),
  );
  final gradient =
      (box.decoration as BoxDecoration).gradient! as LinearGradient;
  expect(gradient.colors, hasLength(2));
  final color = gradient.colors.first;
  if (color.b > color.r && color.b > color.g) return 'blue';
  if (color.g > color.r && color.g > color.b) return 'green';
  if (color.r > color.g && color.r > color.b) return 'red';
  return 'neutral';
}

void main() {
  testWidgets(
    'one read for Monday through Sunday, preceding goal, midweek and next-day revision, no future logs',
    (tester) async {
      final diary = _Diary(
        read: (_, _) async =>
            _history({19: 2100, 16: 2000, 11: 1900}, nextDay: 19),
      );
      await diary.open(tester);
      await tester.pumpAndSettle();
      expect(diary.requests, [(owner, '2026-12-20')]);
      expect(_label(tester), '7.834 kcal / 14.000 kcal');
      expect(_fraction(tester), closeTo(7834 / 14000, 0.0001));
      expect(find.text('56%'), findsOneWidget);
      expect(_dayFill(19), findsNothing);
      expect(_dayFill(20), findsNothing);
      await captureM6(tester, 'weekly-goal-current');
      expect(find.text('Đã ghi món trong 5/7 ngày'), findsOneWidget);
      await tester.tap(find.byKey(const Key('energy-day-2026-12-19')));
      await tester.pumpAndSettle();
      expect(diary.opened, isEmpty);
      await tester.tap(find.byKey(const Key('energy-day-2026-12-16')));
      await tester.pumpAndSettle();
      expect(diary.opened, ['2026-12-16']);
      expect(diary.requests, hasLength(1));
    },
  );

  testWidgets('zero intake has an empty track and an accessible percentage', (
    tester,
  ) async {
    final diary = _Diary(
      input: const [],
      read: (_, _) async => _history({13: 2000}),
    );
    await diary.open(tester);
    await tester.pumpAndSettle();
    expect(_label(tester), '0 kcal / 14.000 kcal');
    expect(_fraction(tester), 0);
    expect(_dayFill(18), findsNothing);
    expect(
      find.bySemanticsLabel('Đã nạp 0 trên 14.000 kcal. Mục tiêu, 0%.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'a failed goal read only retries on tap and animates the confirmed value',
    (tester) async {
      var attempts = 0;
      final diary = _Diary(
        read: (_, _) async {
          if (++attempts == 1) throw StateError('offline');
          return _history({14: 2000});
        },
      );
      await diary.open(tester);
      await tester.pumpAndSettle();
      expect(attempts, 1);
      await tester.tap(find.byKey(const Key('energy-week-goal-retry')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_fraction(tester), inExclusiveRange(0, 7834 / 14000));
      expect(_dailyFraction(tester, 18), inExclusiveRange(0, 1034 / 2000));
      await tester.pumpAndSettle();
      expect(_fraction(tester), closeTo(7834 / 14000, 0.0001));
      expect(attempts, 2);
    },
  );

  testWidgets('partial week never compares earlier food with later goals', (
    tester,
  ) async {
    final diary = _Diary(
      today: 20,
      input: const ['1500', '2000', '2000', '2000', '2000', '2000', '1034'],
      read: (_, _) async => _history({20: 2067}),
    );
    await diary.open(tester);
    await tester.pumpAndSettle();
    expect(find.text('12.534 kcal'), findsOneWidget);
    expect(find.text('Mục tiêu ngày 20/12'), findsOneWidget);
    expect(_label(tester), '1.034 kcal / 2.067 kcal');
    expect(find.text('50%'), findsOneWidget);
    expect(_dayFill(19), findsNothing);
    expect(_dailyFraction(tester, 20), closeTo(1034 / 2067, 1e-8));
    expect(
      find.bySemanticsLabel('19/12/2026, đã nạp 2.000 kcal'),
      findsOneWidget,
    );
    await captureM6(tester, 'weekly-goal-partial');
  });

  for (final scenario in ['empty', 'future', 'wrong owner', 'error']) {
    testWidgets('$scenario history keeps daily bars, no invented percentage', (
      tester,
    ) async {
      final diary = _Diary(
        read: (_, _) async => switch (scenario) {
          'empty' => _history({}),
          'future' => _history({19: 2000}, nextDay: 19),
          'wrong owner' => _history({14: 2000}, user: 'synthetic-b'),
          _ => throw StateError('offline'),
        },
      );
      await diary.open(tester);
      await tester.pumpAndSettle();
      expect(_fill, findsNothing);
      expect(_ratio, findsNothing);
      expect(find.text('7.834 kcal'), findsOneWidget);
      expect(_dayFill(14), findsNothing);
      expect(_dayFill(18), findsNothing);
      expect(find.byKey(const Key('energy-day-2026-12-14')), findsOneWidget);
      if (scenario == 'error' || scenario == 'wrong owner') {
        expect(find.text('Tải lại mục tiêu tuần'), findsOneWidget);
      }
      expect(diary.requests, hasLength(1));
    });
  }
  testWidgets('owner replacement drops late goal', (tester) async {
    final delayed = Completer<GoalHistory>();
    final diary = _Diary(read: (_, _) => delayed.future);
    await diary.open(tester);
    expect(diary.requests, hasLength(1));
    diary.auth.emit(const AuthUserSession(userId: 'synthetic-b'));
    await tester.pump();
    delayed.complete(_history({14: 2000}));
    await tester.pumpAndSettle();
    expect(_ratio, findsNothing);
    expect(_fill, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('mixed daily targets, selected overage, dark $dark', (
      tester,
    ) async {
      final diary = _Diary(
        today: 20,
        input: const ['1260', '1800', '1800', '2140', '2000', '1034.5', '2240'],
        read: (_, _) async => _history({16: 2000, 11: 1800}),
      );
      await diary.open(tester, dark: dark);
      await tester.pumpAndSettle();
      expect(diary.requests, [(owner, '2026-12-20')]);
      expect(_label(tester), '12.274,5 kcal / 13.600 kcal');
      for (final (day, fraction, color) in [
        (14, .7, 'blue'),
        (15, 1.0, 'green'),
        (16, .9, 'blue'),
        (17, 1.0, 'red'),
        (18, 1.0, 'green'),
        (19, 1034.5 / 2000, 'blue'),
        (20, 1.0, 'red'),
      ]) {
        expect(_dailyFraction(tester, day), closeTo(fraction, 1e-8));
        expect(_color(tester, _dayFill(day)), color);
      }
      expect(find.text('1.034,5'), findsOneWidget);
      expect(find.text('1.800'), findsNWidgets(2));
      expect(
        find.bySemanticsLabel(
          '15/12/2026, đã nạp 1.800 kcal, mục tiêu 1.800 kcal, 100%',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          '16/12/2026, đã nạp 1.800 kcal, mục tiêu 2.000 kcal, 90%',
        ),
        findsOneWidget,
      );
      final selected = find.bySemanticsLabel(
        '20/12/2026, đã nạp 2.240 kcal, mục tiêu 2.000 kcal, 112%',
      );
      expect(
        tester.getSemantics(selected),
        isSemantics(isSelected: true, isButton: true, hasTapAction: true),
      );
      expect(tester.takeException(), isNull);
      await captureM6(tester, 'weekly-bars-mixed-${dark ? "dark" : "light"}');
    });

    for (final (level, finalDay, percent) in [
      ('blue', '1034', '93%'),
      ('green', '2000', '100%'),
      ('red', '2980', '107%'),
    ]) {
      testWidgets('$level progress, dark $dark', (tester) async {
        final diary = _Diary(
          today: 20,
          input: ['1800', '2200', '2100', '1700', '1980', '2220', finalDay],
          read: (_, _) async => _history({14: 2000}),
        );
        await diary.open(tester, dark: dark);
        await tester.pumpAndSettle();
        expect(find.text(percent), findsOneWidget);
        expect(_color(tester, _fill), level);
        expect(_color(tester, _dayFill(20)), level);
        expect(
          _fraction(tester),
          level == 'blue' ? closeTo(13034 / 14000, 0.0001) : 1.0,
        );
        expect(tester.takeException(), isNull);
        await captureM6(
          tester,
          'weekly-goal-$level-${dark ? 'dark' : 'light'}',
        );
      });
    }
  }
  for (final (amount, percentage) in [
    ('1999.9999', '<100%'),
    ('2000.0001', '>100%'),
  ]) {
    testWidgets(
      'unrounded boundary $percentage at 320px, large type, reduced motion',
      (tester) async {
        final diary = _Diary(
          today: 20,
          input: ['2000', '2000', '2000', '2000', '2000', '2000', amount],
          read: (_, _) async => _history({14: 2000}),
        );
        await diary.open(tester, reduced: true, width: 320, scale: 1.8);
        await tester.pumpAndSettle();
        expect(find.text(percentage), findsOneWidget);
        expect(_label(tester), isNot('14.000 kcal / 14.000 kcal'));
        final over = percentage == '>100%';
        expect(find.text(over ? '2.000,0001' : '1.999,9999'), findsOneWidget);
        expect(_color(tester, _dayFill(20)), over ? 'red' : 'blue');
        expect(_dailyFraction(tester, 20), over ? 1.0 : lessThan(1.0));
        expect(
          find.ancestor(
            of: _dayFill(20),
            matching: find.byType(TweenAnimationBuilder<double>),
          ),
          findsNothing,
        );
        expect(
          find.ancestor(
            of: _fill,
            matching: find.byType(TweenAnimationBuilder<double>),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}
