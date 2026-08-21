import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/noura_app.dart';
import 'core/config/configuration_required_page.dart';
import 'core/config/supabase_config.dart';
import 'features/auth/application/auth_controller.dart';
import 'features/onboarding/data/supabase_onboarding_persistence_gateway.dart';

Future<void> main() async {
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
