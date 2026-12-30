import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/features/progress_review/presentation/review_export.dart';
import 'review_app_host_test.dart' show AppFixture;

void main() {
  const export = 'Lưu báo cáo vào máy';
  const channel = MethodChannel('noura/review_export');

  Future<AppFixture> mount(WidgetTester tester) async {
    final f = AppFixture(0);
    addTearDown(f.host.dispose);
    await f.host.select(f.source.selection);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReviewExport(
            host: f.host,
            request: f.host.controller.currentRequest!,
          ),
        ),
      ),
    );
    return f;
  }

  if (!const bool.fromEnvironment('NOURA_M5_WAIT_FOR_ISSUE')) {
    testWidgets('Export is absent without the integrated Android flag', (
      tester,
    ) async {
      final f = await mount(tester);
      expect(f.host.controller.nutrition.value, isNotNull);
      expect(find.text(export), findsNothing);
    });
    return;
  }

  for (final scenario in [
    'dialog cancel',
    'picker cancel',
    'owner unavailable',
    'revoked host',
    'clear',
    'reload same dates',
    'removed',
    'write rejected',
    'write error',
    'late success after revoke',
    'success',
    'detailed',
  ]) {
    testWidgets('Review export - $scenario', (tester) async {
      final f = await mount(tester);
      final chosen = Completer<bool>();
      final written = Completer<bool>();
      final calls = <String>[];
      final payloads = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'choose':
            return chosen.future;
          case 'write':
            payloads.add(call.arguments as String);
            if (scenario == 'write error') throw PlatformException(code: 'io');
            return written.future;
          default:
            return null;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.tap(find.text(export));
      await tester.pumpAndSettle();
      expect(find.textContaining('vẫn còn sau khi đăng xuất'), findsOneWidget);
      if (scenario == 'dialog cancel') {
        await tester.tap(find.text('Hủy'));
        await tester.pumpAndSettle();
        expect(calls, isEmpty);
        return;
      }
      final detail =
          scenario == 'detailed' ||
          scenario == 'reload same dates' ||
          scenario == 'revoked host';
      expect(
        tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
        isFalse,
      );
      if (detail) {
        await tester.tap(find.byType(CheckboxListTile));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Chọn nơi lưu'));
      await tester.pumpAndSettle();
      expect(calls, ['choose']);
      await tester.tap(find.text(export));
      await tester.pump();
      expect(calls, ['choose']);
      switch (scenario) {
        case 'owner unavailable':
          f.live = false;
        case 'revoked host':
          f.host.revoke();
        case 'clear':
          f.host.controller.clear();
        case 'reload same dates':
          await f.host.select(f.source.selection);
        case 'removed':
          await tester.pumpWidget(const SizedBox());
      }
      chosen.complete(scenario != 'picker cancel');
      await tester.pump();
      if (scenario == 'late success after revoke') {
        expect(calls, ['choose', 'write']);
        f.host.revoke();
      }
      written.complete(scenario != 'write rejected');
      await tester.pumpAndSettle();
      final failed = scenario == 'write rejected' || scenario == 'write error';
      final success = scenario == 'success' || scenario == 'detailed';
      final write =
          success || scenario == 'late success after revoke' || failed;
      expect(calls, [
        'choose',
        if (write) 'write',
        if (scenario != 'picker cancel') 'release',
      ]);
      expect(payloads, hasLength(write ? 1 : 0));
      if (write) {
        final body = jsonDecode(payloads.single);
        expect(body['from'], '2026-12-01');
        expect(body['to'], '2026-12-03');
        expect(body['nutrition']['totals_kcal_and_grams']['kcal'], '3000.0000');
        expect(payloads.single, isNot(contains(f.owner)));
        expect(body['format'], detail ? 'noura.review.v2' : 'noura.review.v1');
        if (detail) {
          final details = body['details'];
          expect(details['diary'], hasLength(2));
          expect(details['completed_workouts'], hasLength(1));
          expect(
            details['completed_workouts'][0]['exercises'][0]['sets'],
            hasLength(2),
          );
          expect(details['phases'], hasLength(1));
          expect(payloads.single, isNot(contains('object_path')));
          expect(payloads.single, isNot(contains('"id"')));
        } else {
          expect(body.containsKey('details'), isFalse);
        }
      }
      expect(
        find.textContaining('Đã lưu bản tổng kết'),
        success ? findsOneWidget : findsNothing,
      );
      expect(
        find.textContaining('Không thể lưu'),
        failed ? findsOneWidget : findsNothing,
      );
    });
  }
}
