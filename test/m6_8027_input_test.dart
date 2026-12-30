import 'package:flutter/cupertino.dart' show CupertinoPicker;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/progress_value_picker.dart';
import 'package:noura/features/shell/presentation/quick_add_sheet.dart';

void main() {
  Future<void> open(
    WidgetTester t,
    VoidCallback Function(BuildContext) action, {
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 640);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) =>
                TextButton(onPressed: action(context), child: const Text('Mở')),
          ),
        ),
      ),
    );
    await t.tap(find.text('Mở'));
    await t.pumpAndSettle();
  }

  testWidgets(
    '8027 slide on narrow display with larger text, back and restriction',
    (t) async {
      QuickAction? result;
      var restricted = false;
      await open(
        t,
        (context) => () async {
          result = await showQuickAdd(
            context,
            restricted: restricted,
            android: true,
          );
        },
        scale: 1.8,
      );
      for (final action in QuickAction.values) {
        final tile = find.byKey(Key('quick-add-${action.name}'));
        expect(tile, findsOneWidget);
        expect(t.getSize(tile).height, greaterThanOrEqualTo(48));
      }
      final last = find.byKey(const Key('quick-add-review'));
      await t.ensureVisible(last);
      await t.pumpAndSettle();
      await t.tap(last);
      await t.pumpAndSettle();
      expect(result, QuickAction.review);
      restricted = true;
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      for (final action in QuickAction.values) {
        final allowed = [
          QuickAction.daily,
          QuickAction.photos,
          QuickAction.comparison,
          QuickAction.phases,
        ].contains(action);
        expect(
          find.byKey(Key('quick-add-${action.name}')),
          allowed ? findsOneWidget : findsNothing,
        );
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(result, isNull);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    '8027 wheel movement updates whole kg, retains both decimal places and waits for confirmation',
    (t) async {
      String? chosen;
      await open(
        t,
        (context) => () async {
          chosen = await pickBodyValue(
            context,
            label: 'Cân nặng',
            unit: 'kg',
            value: '70,25',
            seedHundredths: 7000,
            minHundredths: 1,
            maxHundredths: 100000,
          );
        },
      );
      expect(find.text('70,25 kg'), findsOneWidget);
      await t.drag(find.byType(CupertinoPicker).first, const Offset(0, -80));
      await t.pumpAndSettle();
      expect(chosen, isNull);
      expect(find.text('70,25 kg'), findsNothing);
      await t.tap(find.byKey(const Key('body-value-use')));
      await t.pumpAndSettle();
      expect(chosen, endsWith(',25'));
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    '8027 calendar handles leap day and returns display or storage format',
    (t) async {
      String? chosen;
      var localized = false;
      await open(
        t,
        (context) => () async {
          chosen = await pickJournalDay(
            context,
            'Ngày ghi nhận',
            '29/02/2024',
            localized: localized,
          );
        },
      );
      await t.tap(find.text('Chọn'));
      await t.pumpAndSettle();
      expect(chosen, '2024-02-29');
      localized = true;
      await t.tap(find.text('Mở'));
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn'));
      await t.pumpAndSettle();
      expect(chosen, '29/02/2024');
    },
  );
}
