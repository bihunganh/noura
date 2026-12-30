import 'dart:async';
import 'package:noura/features/auth/application/auth_controller.dart';
import '../../helpers/auth_fakes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/application/review_providers.dart';
import 'package:noura/features/progress_review/presentation/review_route.dart';
import 'review_app_host_test.dart' show AppFixture;

void main() {
  if (!const bool.fromEnvironment('NOURA_M5_WAIT_FOR_ISSUE')) return;
  for (final mode in ['stable', 'refresh', 'switch', 'cancel']) {
    testWidgets('G10 DocumentsUI 64 seconds $mode', (t) async {
      final a = AppFixture(0), b = AppFixture(mode == 'switch' ? 5 : 0);
      addTearDown(a.host.dispose);
      addTearDown(b.host.dispose);
      await a.host.select(a.source.selection);
      final auth = FakeAuthenticationGateway();
      addTearDown(auth.dispose);
      final c = ProviderContainer(
        overrides: [
          authenticationGatewayProvider.overrideWithValue(auth),
          reviewAppHostProvider.overrideWithValue(a.host),
        ],
      );
      addTearDown(c.dispose);
      const channel = MethodChannel('noura/review_export');
      final chosen = Completer<bool>();
      final calls = <String>[];
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'choose') return chosen.future;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: const MaterialApp(home: ReviewRoute()),
        ),
      );
      await t.pumpAndSettle();
      final button = find.text('Lưu báo cáo vào máy');
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.text('Chọn nơi lưu'));
      await t.pumpAndSettle();
      expect(calls, ['choose']);
      await t.pump(const Duration(seconds: 64));
      if (mode != 'stable') {
        a.live = false;
        a.host.revoke();
        c.updateOverrides([
          authenticationGatewayProvider.overrideWithValue(auth),
          reviewAppHostProvider.overrideWithValue(b.host),
        ]);
        await t.pumpAndSettle();
        expect(find.text('Nhìn lại hành trình'), findsOneWidget);
      }
      chosen.complete(mode != 'cancel');
      await t.pumpAndSettle();
      expect(calls, [
        'choose',
        if (mode == 'stable') 'write',
        if (mode != 'cancel') 'release',
      ]);
      expect(
        find.textContaining('Đã lưu bản tổng kết'),
        mode == 'stable' ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('tệp trống'),
        mode == 'refresh' ? findsOneWidget : findsNothing,
      );
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
