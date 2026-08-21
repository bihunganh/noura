import 'package:supabase_flutter/supabase_flutter.dart';

import '../../onboarding/domain/onboarding_persistence_gateway.dart';
import '../domain/onboarding_profile.dart';
import 'onboarding_rpc_payload.dart';

class SupabaseOnboardingPersistenceGateway
    implements OnboardingPersistenceGateway {
  SupabaseOnboardingPersistenceGateway(this._client);
  final SupabaseClient _client;

  @override
  Future<void> completeOnboarding(OnboardingProfile profile) async {
    await _client.rpc(
      'complete_nutrition_onboarding',
      params: OnboardingRpcPayload.fromProfile(profile),
    );
  }
}
