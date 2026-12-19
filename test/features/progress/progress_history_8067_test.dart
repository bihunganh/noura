import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/measurement_sentence_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

import 'progress_draft_submission_test.dart' show ProductGateway;
import 'progress_sdk_fixtures.dart';

String _id(int i) =>
    '30000000-0000-4000-8000-${(i + 1).toString().padLeft(12, '0')}';

Future<void> _withPanel(
  WidgetTester tester,
  Future<void> Function(ProductGateway) check, {
  int count = 0,
  double scale = 1,
}) async {
  tester.view.physicalSize = const Size(320, 760);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final gateway = ProductGateway();
  for (int i = count - 1; i >= 0; i--) {
    gateway.rows[_id(i)] = {
      'id': _id(i),
      'owner_id': sdkOwner,
      'date': DateTime.utc(2026, 12, 6 - i).toIso8601String().split('T').first,
      'timezone_snapshot': 'UTC',
      'version': 1,
      'deleted': false,
      'weight_kg': '70.50',
      'waist_cm': i.isEven ? '79.25' : null,
    };
  }
  final controller = ProgressController(
    gateway: gateway,
    initialRange: ProgressRange(
      ProgressDate.parse('2026-07-01'),
      ProgressDate.parse('2026-12-06'),
    ),
    clock: () => gateway.now,
    idFactory: () => throw StateError('unexpected change'),
  );
  try {
    await controller.bind(
      ProgressSessionScope(ownerId: sdkOwner, isCurrent: () => true),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: NouraTheme.light,
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: ProgressLocalPanel(
                controller: controller,
                section: ProgressSection.daily,
                serverConfirmationAvailable: true,
                onSaveManual: (_) async => fail('unexpected save'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await check(gateway);
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  }
}

void main() {
  testWidgets('Only a five-row window opens but all 100 days are editable', (
    tester,
  ) async {
    await _withPanel(tester, (gateway) async {
      await tester.tap(find.text('Lịch sử số đo'));
      await tester.pumpAndSettle();
      final history = find.byKey(const Key('progress-measurement-history'));
      Finder row(int i) => find.byKey(ProgressLocalPanel.metricRowKey(_id(i)));
      expect(tester.getSize(history).height, 5 * tester.getSize(row(0)).height);
      expect(row(4).hitTestable(), findsOneWidget);
      expect(row(5).hitTestable(), findsNothing);
      expect(row(99), findsNothing);
      final list = find.descendant(
        of: history,
        matching: find.byType(Scrollable),
      );
      final scroll = tester.state<ScrollableState>(list).position;
      for (var i = 0; i < 5 && row(99).hitTestable().evaluate().isEmpty; i++) {
        scroll.jumpTo(scroll.maxScrollExtent);
        await tester.pumpAndSettle();
      }
      expect(row(0), findsNothing);
      expect(row(99).hitTestable(), findsOneWidget);
      final edit = find.byKey(ProgressLocalPanel.metricEditButtonKey(_id(99)));
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.text('Sửa số đo ngày 29/08/2026'), findsOneWidget);
      expect(gateway.rows, hasLength(100));
      expect(gateway.executes, 0);
      expect(tester.takeException(), isNull);
    }, count: 100);
  });

  testWidgets('Quick entry and manual date fit at 320px and 180% text', (
    tester,
  ) async {
    await _withPanel(tester, (_) async {
      const full = 'Hôm nay · 06/12/2026';
      void expectDate(Finder parent) {
        final text = find.descendant(of: parent, matching: find.text(full));
        final paragraph = tester.renderObject<RenderParagraph>(text);
        expect(paragraph.didExceedMaxLines, isFalse);
        expect(tester.getRect(text).left, greaterThanOrEqualTo(0));
        expect(tester.getRect(text).right, lessThanOrEqualTo(320));
      }

      final date = find.byKey(ProgressLocalPanel.metricCreateDateFieldKey);
      expectDate(date);
      final field = tester.widget<TextField>(date);
      field.controller!.text = '30/11/2026';
      await tester.pumpAndSettle();
      final editable = tester
          .state<EditableTextState>(
            find.descendant(of: date, matching: find.byType(EditableText)),
          )
          .renderEditable;
      expect(editable.maxScrollExtent, 0);
      if (!const bool.fromEnvironment('NOURA_M5_MODULE_TEXT')) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: MeasurementSentencePanel(
                    today: ProgressDate.parse('2026-12-06'),
                    fill: (_) => null,
                  ),
                ),
              ),
            ),
          ),
        );
      }
      final toggle = find.byKey(const Key('measurement-sentence-toggle'));
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expectDate(toggle);
      expect(tester.takeException(), isNull);
    }, scale: 1.8);
  });
}
