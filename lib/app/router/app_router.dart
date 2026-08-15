import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../features/shell/presentation/app_shell.dart';
import '../../features/shell/presentation/placeholder_page.dart';
import 'app_routes.dart';

GoRouter createAppRouter({String initialLocation = AppRoutes.todayPath}) {
  return GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: initialLocation,
    routes: [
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
