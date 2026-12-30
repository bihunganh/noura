import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/noura_app.dart';
import 'features/assistant/data/diary_recovery.dart';
import 'features/assistant/data/food_preview_gateway.dart';
import 'features/progress/application/progress_host_providers.dart';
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

typedef ProgressCandidateBindings =
    List<Override> Function({
      required SupabaseConfig config,
      required SupabaseClient client,
    });

/// A candidate supplies the SDK override itself. Keep exactly one override for
/// that provider, sharing the caller-owned client with all other app services.
List<Override> nouraProgressBootstrapOverrides({
  required SupabaseConfig config,
  required SupabaseClient client,
  ProgressCandidateBindings? bindings,
}) =>
    bindings?.call(config: config, client: client) ??
    [supabaseClientProvider.overrideWithValue(client)];

/// The normal entry point supplies no write policy and keeps the gate closed.
Future<void> startNouraApp({
  bool Function(SupabaseConfig config, String? owner)? workoutWritePolicy,
  SupabaseConfig? configOverride,
  ProgressCandidateBindings? progressCandidateBindings,
  bool progressCandidateLanding = false,
  FlutterAuthClientOptions? authOptionsOverride,
  http.Client? progressCandidateHttp,
  PostgrestClientOptions? progressCandidateRestOptions,
  Widget Function(Widget app)? progressCandidateWrapper,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = configOverride ?? SupabaseConfig.fromEnvironment();
  if (!config.isValid) {
    runApp(ConfigurationRequiredPage(config: config));
    return;
  }
  try {
    await Supabase.initialize(
      url: config.normalizedUrl,
      publishableKey: config.normalizedPublishableKey,
      authOptions: authOptionsOverride ?? const FlutterAuthClientOptions(),
      httpClient: progressCandidateHttp,
      postgrestOptions:
          progressCandidateRestOptions ?? const PostgrestClientOptions(),
      debug: progressCandidateLanding || authOptionsOverride != null
          ? false
          : null,
    );
    final client = Supabase.instance.client;
    runApp(
      ProviderScope(
        overrides: [
          ...nouraProgressBootstrapOverrides(
            config: config,
            client: client,
            bindings: progressCandidateBindings,
          ),
          workoutRuntimeConfigProvider.overrideWithValue(config),
          // Opt in only for a deployment verified to serve full-read v1.
          if (progressCandidateBindings == null &&
              const bool.fromEnvironment('NOURA_REVIEW_FULL_READ_V1')) ...[
            progressRuntimeConfigProvider.overrideWithValue(config),
            progressReadEnabledProvider.overrideWithValue(true),
          ],
          if (workoutWritePolicy != null)
            workoutWriteEnabledProvider.overrideWith((ref) {
              final auth = ref.watch(authControllerProvider).session;
              return auth.onboardingComplete &&
                  workoutWritePolicy(config, auth.userId);
            }),
          if (!kIsWeb &&
              defaultTargetPlatform == TargetPlatform.android &&
              const bool.fromEnvironment('NOURA_M5_FOOD_RECOVERY') &&
              config.normalizedUrl ==
                  'https://wuhxwgbhioooibquvbrt.supabase.co')
            diaryRecoveryProvider.overrideWithValue(
              diaryRecovery(
                (owner, current) =>
                    SupabaseFoodProofGateway(client, owner, current),
              ),
            ),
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
        child:
            progressCandidateWrapper?.call(
              NouraApp(progressCandidateLanding: progressCandidateLanding),
            ) ??
            NouraApp(progressCandidateLanding: progressCandidateLanding),
      ),
    );
  } catch (_) {
    progressCandidateHttp?.close();
    runApp(
      ConfigurationRequiredPage(
        config: config,
        startupError:
            'Supabase could not be initialized with this configuration.',
      ),
    );
  }
}
