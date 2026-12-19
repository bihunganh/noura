import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/noura_theme.dart';
import '../core/theme/appearance.dart';
import '../features/onboarding/application/onboarding_controller.dart';
import '../features/auth/application/auth_controller.dart';
import '../features/auth/domain/auth_models.dart';
import '../features/profile/application/nickname_draft_controller.dart';
import '../features/shell/presentation/noura_responsive_frame.dart';
import 'router/app_router.dart';
import 'router/app_routes.dart';

class NouraApp extends ConsumerStatefulWidget {
  const NouraApp({
    super.key,
    this.router,
    this.progressCandidateLanding = false,
    this.minimumSplashDuration = const Duration(milliseconds: 800),
  });

  final GoRouter? router;
  final bool progressCandidateLanding;
  final Duration minimumSplashDuration;

  @override
  ConsumerState<NouraApp> createState() => _NouraAppState();
}

class _NouraAppState extends ConsumerState<NouraApp> {
  late final GoRouter _router;
  late final ValueNotifier<int> _routerRefresh;
  late final ValueNotifier<bool> _splashMinimumElapsed;
  Timer? _splashTimer;

  @override
  void initState() {
    super.initState();
    _routerRefresh = ValueNotifier(0);
    _splashMinimumElapsed = ValueNotifier(widget.router != null);
    ref.listenManual(authControllerProvider, (previous, next) {
      // A pushed auth page sits above the base route. Refreshing the base
      // alone can leave that page visible after successful authentication.
      // Re-enter the visible route so the normal profile guards decide where
      // to resume. Never save an onboarding draft on the user's behalf.
      if (widget.router == null &&
          _splashMinimumElapsed.value &&
          previous?.session.status == AuthStatus.signedOut &&
          next.session.status == AuthStatus.signedInIncomplete) {
        final config = _router.routerDelegate.currentConfiguration;
        if (config.isNotEmpty) {
          final path = config.last.matchedLocation;
          if (path == AppRoutes.signUpPath || path == AppRoutes.signInPath) {
            _router.go(path);
            return;
          }
        }
      }
      if (_navigationStateChanged(previous?.session, next.session)) {
        _routerRefresh.value++;
      }
    });
    _router =
        widget.router ??
        createAppRouter(
          progressCandidateLanding: widget.progressCandidateLanding,
          readOnboarding: () => ref.read(onboardingControllerProvider),
          readNicknameDraft: () => ref.read(nicknameDraftControllerProvider),
          readAuth: _readAuthForNavigation,
          refreshListenable: _routerRefresh,
          splashMinimumElapsed: _splashMinimumElapsed,
        );
    if (widget.router == null) {
      _splashTimer = Timer(widget.minimumSplashDuration, () {
        if (!mounted) return;
        _splashMinimumElapsed.value = true;
        _routerRefresh.value++;
      });
    }
  }

  AuthViewState _readAuthForNavigation() => _splashMinimumElapsed.value
      ? ref.read(authControllerProvider)
      : const AuthViewState();

  @override
  void dispose() {
    if (widget.router == null) _router.dispose();
    _splashTimer?.cancel();
    _splashMinimumElapsed.dispose();
    _routerRefresh.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'NOURA',
      locale: const Locale('vi', 'VN'),
      supportedLocales: const [Locale('vi', 'VN')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: NouraTheme.light,
      darkTheme: NouraTheme.dark,
      themeAnimationDuration: Duration.zero,
      themeMode: ref.watch(appearanceProvider),
      routerConfig: _router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: NouraResponsiveFrame(child: child ?? const SizedBox.shrink()),
      ),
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
    previous.pendingEmail != next.pendingEmail ||
    previous.nickname != next.nickname;
