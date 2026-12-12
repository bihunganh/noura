import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/domain/onboarding_profile.dart';
import '../../features/nutrition_diary/presentation/nutrition_diary_screen.dart';
import '../../features/nutrition_diary/presentation/nutrition_add_screen.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/auth/domain/auth_models.dart';
import '../../features/auth/presentation/otp_verification_page.dart';
import '../../features/onboarding/presentation/activity_level_page.dart';
import '../../features/onboarding/presentation/body_details_page.dart';
import '../../features/onboarding/presentation/daily_plan_page.dart';
import '../../features/onboarding/presentation/email_auth_pages.dart';
import '../../features/onboarding/presentation/goal_page.dart';
import '../../features/onboarding/presentation/intro_carousel_page.dart';
import '../../features/onboarding/presentation/welcome_page.dart';
import '../../features/profile/domain/nickname_validator.dart';
import '../../features/profile/presentation/nickname_setup_page.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/shell/presentation/placeholder_page.dart';
import '../../core/theme/app_tokens.dart';
import '../../core/widgets/noura_buttons.dart';
import '../../core/widgets/noura_empty_state.dart';
import '../../core/widgets/noura_splash_page.dart';
import 'app_routes.dart';
import '../../features/workout/presentation/workout_page.dart';
import '../../features/progress/presentation/progress_page.dart';
import '../../features/progress_review/presentation/review_route.dart';

GoRouter createAppRouter({
  String initialLocation = AppRoutes.introPath,
  bool progressCandidateLanding = false,
  OnboardingProfile Function()? readOnboarding,
  String Function()? readNicknameDraft,
  AuthViewState Function()? readAuth,
  Listenable? refreshListenable,
  ValueListenable<bool>? splashMinimumElapsed,
}) {
  GoRouter.optionURLReflectsImperativeAPIs = true;
  OnboardingProfile currentProfile() =>
      readOnboarding?.call() ?? OnboardingProfile();
  String currentNicknameDraft() => readNicknameDraft?.call() ?? '';
  String? intendedProtectedLocation;
  String? intendedPublicLocation;
  const protectedLocations = <String>{
    AppRoutes.todayPath,
    AppRoutes.diaryPath,
    AppRoutes.addPath,
    AppRoutes.progressPath,
    AppRoutes.reviewPath,
    AppRoutes.profilePath,
    AppRoutes.workoutPath,
    AppRoutes.workoutSettingsPath,
  };

  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: initialLocation,
    refreshListenable: refreshListenable,
    redirect: (context, routeState) {
      final auth = readAuth?.call();
      if (auth == null) return null;
      final path = routeState.uri.path;
      final status = auth.session.status;
      final isLegacyNicknameSetup = path == AppRoutes.nicknamePath;
      final isDraftNicknameSetup = path == AppRoutes.onboardingNicknamePath;
      if (status == AuthStatus.bootstrapping) {
        if (protectedLocations.contains(path)) {
          intendedProtectedLocation = path;
        }
        if (path == AppRoutes.introPath || path == AppRoutes.welcomePath) {
          intendedPublicLocation = path;
        }
        return path == AppRoutes.bootstrapPath ? null : AppRoutes.bootstrapPath;
      }
      if (status == AuthStatus.failure) {
        if (protectedLocations.contains(path)) {
          intendedProtectedLocation = path;
        }
        return path == AppRoutes.bootstrapPath ? null : AppRoutes.bootstrapPath;
      }
      final isProtected = protectedLocations.contains(path);
      final requiresAuthentication = isProtected || isLegacyNicknameSetup;
      final isPublicFlow =
          path == AppRoutes.introPath ||
          path == AppRoutes.welcomePath ||
          path.startsWith('/auth/') ||
          path.startsWith('/onboarding/');
      if (status == AuthStatus.signedOut) {
        intendedProtectedLocation = null;
        if (requiresAuthentication || path == AppRoutes.bootstrapPath) {
          final destination = intendedPublicLocation;
          intendedPublicLocation = null;
          return destination ?? AppRoutes.welcomePath;
        }
        if (path == AppRoutes.otpPath && auth.session.pendingEmail == null) {
          return AppRoutes.signUpPath;
        }
        if (path == AppRoutes.signUpPath &&
            currentProfile().dailyPlan == null) {
          return _onboardingResumePath(
            currentProfile(),
            currentNicknameDraft(),
          );
        }
        return null;
      }
      if (status == AuthStatus.signedInComplete) {
        intendedPublicLocation = null;
        if (path == AppRoutes.bootstrapPath) {
          final destination = intendedProtectedLocation;
          intendedProtectedLocation = null;
          return progressCandidateLanding
              ? AppRoutes.progressPath
              : destination ?? AppRoutes.todayPath;
        }
        intendedProtectedLocation = null;
        if (progressCandidateLanding &&
            isProtected &&
            path != AppRoutes.progressPath &&
            path != AppRoutes.profilePath) {
          return AppRoutes.progressPath;
        }
        return isPublicFlow || isLegacyNicknameSetup
            ? (progressCandidateLanding
                  ? AppRoutes.progressPath
                  : AppRoutes.todayPath)
            : null;
      }
      if (status == AuthStatus.signedInNeedsNickname) {
        intendedPublicLocation = null;
        intendedProtectedLocation = null;
        return isLegacyNicknameSetup ? null : AppRoutes.nicknamePath;
      }
      if (status == AuthStatus.signedInIncomplete) {
        intendedPublicLocation = null;
        intendedProtectedLocation = null;
        final needsNickname =
            !NicknameValidator.isValid(auth.session.nickname) &&
            !NicknameValidator.isValid(currentNicknameDraft());
        if (isLegacyNicknameSetup) {
          return needsNickname
              ? AppRoutes.onboardingNicknamePath
              : _onboardingResumePath(
                  currentProfile(),
                  NicknameValidator.isValid(auth.session.nickname)
                      ? auth.session.nickname!
                      : currentNicknameDraft(),
                );
        }
        if (path == AppRoutes.otpPath && auth.session.pendingEmail != null) {
          return null;
        }
        if (needsNickname && !isDraftNicknameSetup) {
          return AppRoutes.onboardingNicknamePath;
        }
        if (isProtected ||
            path == AppRoutes.bootstrapPath ||
            path.startsWith('/auth/')) {
          return AppRoutes.goalPath;
        }
      }
      return null;
    },
    routes: [
      GoRoute(
        name: AppRoutes.reviewName,
        path: AppRoutes.reviewPath,
        builder: (_, _) => const ReviewRoute(),
      ),
      GoRoute(
        name: AppRoutes.workoutName,
        path: AppRoutes.workoutPath,
        builder: (context, state) => const WorkoutPage(),
      ),
      GoRoute(
        name: AppRoutes.workoutSettingsName,
        path: AppRoutes.workoutSettingsPath,
        builder: (context, state) => const WorkoutSettingsPage(),
      ),
      GoRoute(
        name: AppRoutes.bootstrapName,
        path: AppRoutes.bootstrapPath,
        builder: (context, state) =>
            _BootstrapPage(splashMinimumElapsed: splashMinimumElapsed),
      ),
      GoRoute(
        name: AppRoutes.introName,
        path: AppRoutes.introPath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const IntroCarouselPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.welcomeName,
        path: AppRoutes.welcomePath,
        pageBuilder: (context, state) =>
            _brandedTransitionPage(state: state, child: const WelcomePage()),
      ),
      GoRoute(
        name: AppRoutes.onboardingNicknameName,
        path: AppRoutes.onboardingNicknamePath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const NicknameSetupPage(
            mode: NicknameSetupMode.onboardingDraft,
          ),
        ),
      ),
      GoRoute(
        name: AppRoutes.goalName,
        path: AppRoutes.goalPath,
        pageBuilder: (context, state) =>
            _brandedTransitionPage(state: state, child: const GoalPage()),
      ),
      GoRoute(
        name: AppRoutes.bodyName,
        path: AppRoutes.bodyPath,
        redirect: (context, state) =>
            !currentProfile().hasValidGoal ? AppRoutes.goalPath : null,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const BodyDetailsPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.activityName,
        path: AppRoutes.activityPath,
        redirect: (context, state) {
          final profile = currentProfile();
          if (!profile.hasValidGoal) return AppRoutes.goalPath;
          if (!profile.hasValidBodyDetails) return AppRoutes.bodyPath;
          return null;
        },
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const ActivityLevelPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.planName,
        path: AppRoutes.planPath,
        redirect: (context, state) {
          final profile = currentProfile();
          if (profile.dailyPlan == null) {
            return switch (profile.earliestIncompleteStep) {
              OnboardingStep.goal => AppRoutes.goalPath,
              OnboardingStep.body => AppRoutes.bodyPath,
              OnboardingStep.activity => AppRoutes.activityPath,
              OnboardingStep.plan => AppRoutes.activityPath,
            };
          }
          return null;
        },
        pageBuilder: (context, state) =>
            _brandedTransitionPage(state: state, child: const DailyPlanPage()),
      ),
      GoRoute(
        name: AppRoutes.signUpName,
        path: AppRoutes.signUpPath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const EmailSignUpPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.signInName,
        path: AppRoutes.signInPath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const EmailSignInPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.otpName,
        path: AppRoutes.otpPath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const OtpVerificationPage(),
        ),
      ),
      GoRoute(
        name: AppRoutes.nicknameName,
        path: AppRoutes.nicknamePath,
        pageBuilder: (context, state) => _brandedTransitionPage(
          state: state,
          child: const NicknameSetupPage(mode: NicknameSetupMode.legacyAccount),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) {
          return AppShell(navigationShell: navigationShell);
        },
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.todayName,
                path: AppRoutes.todayPath,
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: NutritionDiaryScreen.today()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.diaryName,
                path: AppRoutes.diaryPath,
                pageBuilder: (context, state) =>
                    const NoTransitionPage(child: NutritionDiaryScreen.diary()),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.progressName,
                path: AppRoutes.progressPath,
                pageBuilder: (context, state) => NoTransitionPage(
                  child: ProgressPage(showReview: !progressCandidateLanding),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.profileName,
                path: AppRoutes.profilePath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.profile(),
                ),
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        name: AppRoutes.addName,
        path: AppRoutes.addPath,
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const NutritionAddScreen(),
      ),
    ],
  );
}

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

CustomTransitionPage<void> _brandedTransitionPage({
  required GoRouterState state,
  required Widget child,
}) {
  return CustomTransitionPage<void>(
    key: state.pageKey,
    child: child,
    transitionDuration: AppDurations.screen,
    reverseTransitionDuration: AppDurations.screen,
    transitionsBuilder: (context, animation, secondaryAnimation, child) {
      if (MediaQuery.disableAnimationsOf(context)) return child;
      final curved = CurvedAnimation(
        parent: animation,
        curve: AppMotion.standardCurve,
        reverseCurve: AppMotion.emphasizedCurve,
      );
      final transition = FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0.018),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      );
      return AnimatedBuilder(
        animation: Listenable.merge([animation, secondaryAnimation]),
        builder: (context, _) => ExcludeSemantics(
          excluding: animation.value < 0.5 || secondaryAnimation.value > 0.5,
          child: transition,
        ),
      );
    },
  );
}

String _onboardingResumePath(OnboardingProfile profile, String nicknameDraft) {
  if (!NicknameValidator.isValid(nicknameDraft)) {
    return AppRoutes.onboardingNicknamePath;
  }
  if (profile.dailyPlan != null) return AppRoutes.planPath;
  return switch (profile.earliestIncompleteStep) {
    OnboardingStep.goal => AppRoutes.goalPath,
    OnboardingStep.body => AppRoutes.bodyPath,
    OnboardingStep.activity || OnboardingStep.plan => AppRoutes.activityPath,
  };
}

class _BootstrapPage extends ConsumerWidget {
  const _BootstrapPage({this.splashMinimumElapsed});

  final ValueListenable<bool>? splashMinimumElapsed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final minimumElapsed = splashMinimumElapsed;
    if (minimumElapsed != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: minimumElapsed,
        builder: (context, elapsed, child) =>
            !elapsed || auth.session.status == AuthStatus.bootstrapping
            ? const NouraSplashPage()
            : _buildReadyState(context, ref, auth),
      );
    }
    if (auth.session.status == AuthStatus.bootstrapping) {
      return const NouraSplashPage();
    }
    return _buildReadyState(context, ref, auth);
  }

  Widget _buildReadyState(
    BuildContext context,
    WidgetRef ref,
    AuthViewState auth,
  ) {
    if (auth.session.status == AuthStatus.failure) {
      return Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: NouraEmptyState(
              icon: Icons.cloud_off_rounded,
              title: 'Unable to restore your session',
              message: auth.session.message ?? 'Session restoration failed.',
              tone: NouraFeedbackTone.error,
              action: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  NouraPrimaryButton(
                    label: 'Retry',
                    onPressed: () => ref
                        .read(authControllerProvider.notifier)
                        .retryBootstrap(),
                  ),
                  if (auth.session.userId != null) ...[
                    const SizedBox(height: AppSpacing.xs),
                    TextButton(
                      onPressed: auth.isSubmitting
                          ? null
                          : () async {
                              final success = await ref
                                  .read(authControllerProvider.notifier)
                                  .signOut();
                              if (context.mounted && success) {
                                context.goNamed(AppRoutes.welcomeName);
                              }
                            },
                      child: const Text('Sign out'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    }
    return const NouraSplashPage();
  }
}
