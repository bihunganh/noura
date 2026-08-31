import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/onboarding/domain/onboarding_profile.dart';
import '../../features/auth/application/auth_controller.dart';
import '../../features/auth/domain/auth_models.dart';
import '../../features/auth/presentation/otp_verification_page.dart';
import '../../features/onboarding/presentation/activity_level_page.dart';
import '../../features/onboarding/presentation/body_details_page.dart';
import '../../features/onboarding/presentation/daily_plan_page.dart';
import '../../features/onboarding/presentation/email_auth_pages.dart';
import '../../features/onboarding/presentation/goal_page.dart';
import '../../features/onboarding/presentation/welcome_page.dart';
import '../../features/shell/presentation/app_shell.dart';
import '../../features/shell/presentation/placeholder_page.dart';
import 'app_routes.dart';

GoRouter createAppRouter({
  String initialLocation = AppRoutes.welcomePath,
  OnboardingProfile Function()? readOnboarding,
  AuthViewState Function()? readAuth,
  Listenable? refreshListenable,
}) {
  GoRouter.optionURLReflectsImperativeAPIs = true;
  OnboardingProfile currentProfile() =>
      readOnboarding?.call() ?? OnboardingProfile();
  String? intendedProtectedLocation;
  const protectedLocations = <String>{
    AppRoutes.todayPath,
    AppRoutes.diaryPath,
    AppRoutes.addPath,
    AppRoutes.progressPath,
    AppRoutes.profilePath,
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
      if (status == AuthStatus.bootstrapping) {
        if (protectedLocations.contains(path)) {
          intendedProtectedLocation = path;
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
      final isPublicFlow =
          path == AppRoutes.welcomePath ||
          path.startsWith('/auth/') ||
          path.startsWith('/onboarding/');
      if (status == AuthStatus.signedOut) {
        intendedProtectedLocation = null;
        if (isProtected || path == AppRoutes.bootstrapPath) {
          return AppRoutes.welcomePath;
        }
        if (path == AppRoutes.otpPath && auth.session.pendingEmail == null) {
          return AppRoutes.signUpPath;
        }
        if (path == AppRoutes.signUpPath &&
            currentProfile().dailyPlan == null) {
          return _onboardingResumePath(currentProfile());
        }
        return null;
      }
      if (status == AuthStatus.signedInComplete) {
        if (path == AppRoutes.bootstrapPath) {
          final destination = intendedProtectedLocation;
          intendedProtectedLocation = null;
          return destination ?? AppRoutes.todayPath;
        }
        intendedProtectedLocation = null;
        return isPublicFlow ? AppRoutes.todayPath : null;
      }
      if (status == AuthStatus.signedInIncomplete) {
        intendedProtectedLocation = null;
        if (path == AppRoutes.otpPath && auth.session.pendingEmail != null) {
          return null;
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
        name: AppRoutes.bootstrapName,
        path: AppRoutes.bootstrapPath,
        builder: (context, state) => const _BootstrapPage(),
      ),
      GoRoute(
        name: AppRoutes.welcomeName,
        path: AppRoutes.welcomePath,
        builder: (context, state) => const WelcomePage(),
      ),
      GoRoute(
        name: AppRoutes.goalName,
        path: AppRoutes.goalPath,
        builder: (context, state) => const GoalPage(),
      ),
      GoRoute(
        name: AppRoutes.bodyName,
        path: AppRoutes.bodyPath,
        redirect: (context, state) =>
            !currentProfile().hasValidGoal ? AppRoutes.goalPath : null,
        builder: (context, state) => const BodyDetailsPage(),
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
        builder: (context, state) => const ActivityLevelPage(),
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
        builder: (context, state) => const DailyPlanPage(),
      ),
      GoRoute(
        name: AppRoutes.signUpName,
        path: AppRoutes.signUpPath,
        builder: (context, state) => const EmailSignUpPage(),
      ),
      GoRoute(
        name: AppRoutes.signInName,
        path: AppRoutes.signInPath,
        builder: (context, state) => const EmailSignInPage(),
      ),
      GoRoute(
        name: AppRoutes.otpName,
        path: AppRoutes.otpPath,
        builder: (context, state) => const OtpVerificationPage(),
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
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.today(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.diaryName,
                path: AppRoutes.diaryPath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.diary(),
                ),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                name: AppRoutes.progressName,
                path: AppRoutes.progressPath,
                pageBuilder: (context, state) => const NoTransitionPage(
                  child: PlaceholderDestinationPage.progress(),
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
        builder: (context, state) => const AddPlaceholderPage(),
      ),
    ],
  );
}

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

String _onboardingResumePath(OnboardingProfile profile) {
  if (profile.dailyPlan != null) return AppRoutes.planPath;
  return switch (profile.earliestIncompleteStep) {
    OnboardingStep.goal => AppRoutes.goalPath,
    OnboardingStep.body => AppRoutes.bodyPath,
    OnboardingStep.activity || OnboardingStep.plan => AppRoutes.activityPath,
  };
}

class _BootstrapPage extends ConsumerWidget {
  const _BootstrapPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    if (auth.session.status == AuthStatus.failure) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.cloud_off_rounded, size: 48),
                const SizedBox(height: 16),
                Text(
                  auth.session.message ?? 'Session restoration failed.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => ref
                      .read(authControllerProvider.notifier)
                      .retryBootstrap(),
                  child: const Text('Retry'),
                ),
                if (auth.session.userId != null) ...[
                  const SizedBox(height: 8),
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
      );
    }
    return const ColoredBox(
      color: Color(0xFF08111F),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}
