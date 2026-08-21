import 'onboarding_profile.dart';

abstract interface class OnboardingPersistenceGateway {
  Future<void> completeOnboarding(OnboardingProfile profile);
}
