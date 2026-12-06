import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/noura_app.dart';
import 'features/workout/application/workout_host_providers.dart';
import 'core/config/configuration_required_page.dart';
import 'core/config/supabase_config.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/nutrition_diary/application/nutrition_diary_controller.dart';
import 'features/nutrition_diary/data/supabase_nutrition_diary_source.dart';
import 'features/nutrition_diary/application/nutrition_add_controller.dart';
import 'features/nutrition_diary/data/supabase_nutrition_food_gateway.dart';
import 'features/nutrition_diary/data/sqlite_nutrition_pending_store.dart';
import 'features/nutrition_diary/domain/nutrition_food.dart';
import 'features/onboarding/data/supabase_onboarding_persistence_gateway.dart';

Future<void> main() => startNouraApp();

/// The normal entry point supplies no write policy and keeps the gate closed.
Future<void> startNouraApp({
  bool Function(SupabaseConfig config, String? owner)? workoutWritePolicy,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = SupabaseConfig.fromEnvironment();
  if (!config.isValid) {
    runApp(ConfigurationRequiredPage(config: config));
    return;
  }
  try {
    await Supabase.initialize(
      url: config.normalizedUrl,
      publishableKey: config.normalizedPublishableKey,
    );
    final client = Supabase.instance.client;
    runApp(
      ProviderScope(
        overrides: [
          supabaseClientProvider.overrideWithValue(client),
          workoutRuntimeConfigProvider.overrideWithValue(config),
          if (workoutWritePolicy != null)
            workoutWriteEnabledProvider.overrideWith((ref) {
              final auth = ref.watch(authControllerProvider).session;
              return auth.onboardingComplete &&
                  workoutWritePolicy(config, auth.userId);
            }),
          nutritionFoodGatewayProvider.overrideWithValue(
            SupabaseNutritionFoodGateway(client),
          ),
          nutritionPendingStoreProvider.overrideWithValue(
            !kIsWeb && defaultTargetPlatform == TargetPlatform.android
                ? SqliteNutritionPendingStore()
                : UnsupportedNutritionPendingStore(),
          ),
          nutritionDiarySourceProvider.overrideWithValue(
            () => SupabaseNutritionDiarySource(client),
          ),
          onboardingPersistenceGatewayProvider.overrideWithValue(
            SupabaseOnboardingPersistenceGateway(client),
          ),
        ],
        child: const NouraApp(),
      ),
    );
  } catch (_) {
    runApp(
      ConfigurationRequiredPage(
        config: config,
        startupError:
            'Supabase could not be initialized with this configuration.',
      ),
    );
  }
}
