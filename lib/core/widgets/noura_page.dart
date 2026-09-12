import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'noura_scene_background.dart';

class NouraPage extends StatelessWidget {
  const NouraPage({
    required this.title,
    required this.child,
    this.actions,
    this.showBackButton = false,
    this.scrollable = false,
    super.key,
  });

  final String title;
  final Widget child;
  final List<Widget>? actions;
  final bool showBackButton;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.ml,
        AppSpacing.sm,
        AppSpacing.ml,
        AppSpacing.xl,
      ),
      child: child,
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: showBackButton
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: 'Back',
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : null,
        title: Text(title),
        actions: actions,
      ),
      body: Stack(
        children: [
          const Positioned.fill(
            child: NouraSceneBackground(variant: NouraSceneVariant.application),
          ),
          SafeArea(
            top: false,
            child: Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: AppSizes.readableContentWidth,
                ),
                child: scrollable
                    ? SingleChildScrollView(child: content)
                    : content,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
