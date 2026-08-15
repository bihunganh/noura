import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../core/theme/noura_theme.dart';
import '../features/shell/presentation/noura_responsive_frame.dart';
import 'router/app_router.dart';

class NouraApp extends StatelessWidget {
  NouraApp({super.key, GoRouter? router})
    : router = router ?? createAppRouter();

  final GoRouter router;

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      debugShowCheckedModeBanner: false,
      title: 'NOURA',
      theme: NouraTheme.dark,
      themeMode: ThemeMode.dark,
      routerConfig: router,
      builder: (context, child) =>
          NouraResponsiveFrame(child: child ?? const SizedBox.shrink()),
    );
  }
}
