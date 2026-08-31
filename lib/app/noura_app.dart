import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/noura_theme.dart';
import '../features/onboarding/application/onboarding_controller.dart';
import '../features/auth/application/auth_controller.dart';
import '../features/auth/domain/auth_models.dart';
import '../features/shell/presentation/noura_responsive_frame.dart';
import 'router/app_router.dart';

class NouraApp extends ConsumerStatefulWidget {
  const NouraApp({super.key, this.router});

  final GoRouter? router;

  @override
  ConsumerState<NouraApp> createState() => _NouraAppState();
}

class _NouraAppState extends ConsumerState<NouraApp> {
  late final GoRouter _router;
  late final ValueNotifier<int> _routerRefresh;

  @override
  void initState() {
    super.initState();
    _routerRefresh = ValueNotifier(0);
    ref.listenManual(authControllerProvider, (previous, next) {
      if (_navigationStateChanged(previous?.session, next.session)) {
        _routerRefresh.value++;
      }
    });
    _router =
        widget.router ??
        createAppRouter(
          readOnboarding: () => ref.read(onboardingControllerProvider),
          readAuth: () => ref.read(authControllerProvider),
          refreshListenable: _routerRefresh,
        );
  }

  @override
  void dispose() {
    if (widget.router == null) _router.dispose();
    _routerRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'NOURA',
      theme: NouraTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: _router,
      builder: (context, child) =>
          NouraResponsiveFrame(child: child ?? const SizedBox.shrink()),
    );
  }
}

bool _navigationStateChanged(
  AuthSessionState? previous,
  AuthSessionState next,
) =>
    previous == null ||
    previous.status != next.status ||
    previous.userId != next.userId ||
    previous.pendingEmail != next.pendingEmail;
