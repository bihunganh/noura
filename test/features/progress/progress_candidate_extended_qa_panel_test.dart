import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/progress_candidate_qa_targets.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/progress_candidate_extended_qa_panel.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'extended candidate panel is inert on mount; cancelling sends nothing or consumes no attempt',
    (tester) async {
      var requests = 0;
      final client = (await tester.runAsync(
        () async => SupabaseClient(
          'http://127.0.0.1:19999',
          'sb_publishable_SYNTHETIC',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
          httpClient: MockClient((r) async {
            requests++;
            return http.Response('{}', 500, request: r);
          }),
        ),
      ))!;
      final s = ProgressExtendedQaSession()..controlVerified = true;
      addTearDown(s.dispose);
      addTearDown(() => tester.runAsync(client.dispose));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(client),
            progressReadEnabledProvider.overrideWithValue(true),
            progressRuntimeConfigProvider.overrideWithValue(
              const SupabaseConfig(
                url: 'http://127.0.0.1:19999',
                publishableKey: 'sb_publishable_SYNTHETIC',
              ),
            ),
          ],
          child: MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProgressCandidateExtendedQaPanel(
                  session: s,
                  actor: 'anon',
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);
      if (!progressCandidateExtendedQaEnabled) {
        expect(find.text('C9 · SDK cố định; chưa tự tính PASS'), findsNothing);
        return;
      }
      final sign = find.text('anon · SDK sign ảnh 04/12');
      await tester.ensureVisible(sign);
      await tester.tap(sign);
      await tester.pumpAndSettle();
      expect(find.text('Xác nhận QA C9'), findsOneWidget);
      expect(requests, 0);
      expect(s.attempted, isEmpty);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(s.attempted, isEmpty);
      await tester.tap(sign);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xác nhận'));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(s.attempted, {'anon:sign:04'});
      expect(s.reports.single, contains('no backend PASS'));
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'anon · SDK sign ảnh 04/12'),
            )
            .onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
