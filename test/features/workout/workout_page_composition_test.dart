import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/config/supabase_config.dart';
import 'package:noura/features/auth/application/auth_controller.dart';
import 'package:noura/features/workout/application/workout_host_providers.dart';
import 'package:noura/features/workout/presentation/workout_page.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'connected page initializes auth host before attaching workspace listeners',
    (tester) async {
      late SupabaseClient client;
      await tester.runAsync(() async {
        client = SupabaseClient(
          'https://example.supabase.co',
          'sb_publishable_synthetic',
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
      });
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            supabaseClientProvider.overrideWithValue(client),
            workoutRuntimeConfigProvider.overrideWithValue(
              const SupabaseConfig(
                url: 'https://example.supabase.co',
                publishableKey: 'sb_publishable_synthetic',
              ),
            ),
          ],
          child: const MaterialApp(home: WorkoutPage()),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.text('Tập luyện đang tạm khóa'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    },
  );
}
