import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/noura_theme.dart';
import '../features/onboarding/application/onboarding_controller.dart';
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

  @override
  void initState() {
    super.initState();
    _router =
        widget.router ??
        createAppRouter(
          readOnboarding: () => ref.read(onboardingControllerProvider),
        );
  }

  @override
  void dispose() {
    if (widget.router == null) _router.dispose();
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
