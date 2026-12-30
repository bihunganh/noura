import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/core/widgets/noura_inline_message.dart';
import 'package:noura/features/progress/application/progress_controller.dart';
import 'package:noura/features/progress/presentation/widgets/progress_local_panel.dart';
import 'package:noura/features/progress/presentation/widgets/progress_overview.dart';

import 'progress_controller_test.dart' as fixture;

void main() {
  for (final scenario in [
    (section: ProgressSection.daily, scale: 1.3, dark: false, width: 320.0),
    (section: ProgressSection.photos, scale: 1.8, dark: true, width: 320.0),
    (
      section: ProgressSection.comparison,
      scale: 1.8,
      dark: false,
      width: 390.0,
    ),
    (section: ProgressSection.phases, scale: 1.3, dark: true, width: 320.0),
  ]) {
    testWidgets('One accessible reload after expiry · $scenario', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(scenario.width, 720);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      var clock = fixture.now;
      final gateway = fixture.Gateway((s, r) async => fixture.result(s, r));
      final controller = ProgressController(
        gateway: gateway,
        initialRange: fixture.range,
        clock: () => clock,
        idFactory: () => throw StateError('Unexpected write'),
      );
      try {
        await controller.bind(
          ProgressSessionScope(ownerId: 'A', isCurrent: () => true),
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: scenario.dark ? NouraTheme.dark : NouraTheme.light,
            home: Scaffold(
              body: MediaQuery(
                data: MediaQueryData(
                  size: Size(scenario.width, 720),
                  textScaler: TextScaler.linear(scenario.scale),
                  padding: const EdgeInsets.only(bottom: 34),
                ),
                child: SafeArea(
                  child: SingleChildScrollView(
                    child: ProgressLocalPanel(
                      section: scenario.section,
                      controller: controller,
                      serverConfirmationAvailable: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(controller.state.canPrepare, isTrue);
        clock = fixture.now.add(const Duration(minutes: 2));
        await tester.pump(const Duration(minutes: 2));
        await tester.pumpAndSettle();
        expect(controller.state.canPrepare, isFalse);
        expect(
          find.byKey(ProgressLocalPanel.controllerMessageKey),
          findsNothing,
        );
        final notice = find.byKey(ProgressLocalPanel.readOnlyNoticeKey);
        expect(
          tester.widget<NouraInlineMessage>(notice).message,
          contains('hết hạn'),
        );
        final button = find.byKey(ProgressLocalPanel.reloadButtonKey);
        expect(button, findsOneWidget);
        await tester.ensureVisible(button);
        await tester.pumpAndSettle();
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        final node = tester.getSemantics(button);
        expect(node.getSemanticsData().label, contains('Tải lại'));
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        clock = fixture.now;
        node.owner!.performAction(node.id, SemanticsAction.tap);
        await tester.pumpAndSettle();
        expect(gateway.calls, 2);
        expect(controller.state.canPrepare, isTrue);
        expect(notice, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      } finally {
        controller.dispose();
      }
    });
  }
}
