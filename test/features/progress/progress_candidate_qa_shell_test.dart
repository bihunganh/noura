import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/dev/progress_candidate_qa_shell.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/progress/application/progress_host_providers.dart';
import 'package:noura/features/progress/data/progress_candidate_faults.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'QA launcher defaults inert; enabled candidate UI mounts without requests and bounds repeated probe attempts',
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
          child: const ProgressCandidateQaShell(
            child: MaterialApp(home: Scaffold(body: Text('original app'))),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('original app'), findsOneWidget);
      expect(requests, 0);
      if (!progressCandidateQaLauncherEnabled) {
        expect(find.text('M3 QA'), findsNothing);
        return;
      }
      await tester.tap(find.text('M3 QA'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Phiên: anon'), findsOneWidget);
      expect(requests, 0);
      await tester.tap(find.text('Anon đọc trực tiếp ảnh A'));
      await tester.pumpAndSettle();
      expect(requests, 0); // Synthetic config must never admit a DEV probe.
      expect(find.textContaining('local_or_scope_failure'), findsOneWidget);
      await tester.tap(find.text('Về app'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('M3 QA'));
      await tester.pumpAndSettle();
      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Anon đọc trực tiếp ảnh A'),
      );
      expect(button.onPressed, isNull);
      expect(requests, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
