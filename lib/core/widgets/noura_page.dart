import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import '../theme/app_colors.dart';

class NouraPage extends StatelessWidget {
  const NouraPage({
    required this.title,
    required this.child,
    this.actions,
    this.bottomNavigationBar,
    this.showBackButton = false,
    this.scrollable = false,
    this.fitIconBarTitle = false,
    super.key,
  });

  final String title;
  final Widget child;
  final Widget? bottomNavigationBar;
  final List<Widget>? actions;
  final bool showBackButton;
  final bool scrollable;

  /// For pages whose toolbar actions are standard 48 dp icon buttons.
  final bool fitIconBarTitle;

  double _titleHeight(BuildContext context) {
    final theme = Theme.of(context);
    final bar = theme.appBarTheme;
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal -
        2 * (bar.titleSpacing ?? NavigationToolbar.kMiddleSpacing) -
        (showBackButton ? kToolbarHeight : 0) -
        (actions?.length ?? 0) * kMinInteractiveDimension;
    final painter = TextPainter(
      text: TextSpan(
        text: title,
        style: bar.titleTextStyle ?? theme.textTheme.titleLarge,
      ),
      textDirection: Directionality.of(context),
      // Match Material AppBar's title scaling and two-line limit.
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.34),
      maxLines: 2,
      ellipsis: '…',
    )..layout(maxWidth: width.clamp(1.0, double.infinity).toDouble());
    final height = painter.height.ceilToDouble() + AppSpacing.xs;
    painter.dispose();
    return height > kToolbarHeight ? height : kToolbarHeight;
  }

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
      backgroundColor: AppColors.of(context).background,
      bottomNavigationBar: bottomNavigationBar,

      appBar: AppBar(
        toolbarHeight: fitIconBarTitle ? _titleHeight(context) : null,
        automaticallyImplyLeading: false,
        leading: showBackButton
            ? IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: 'Quay lại',
                icon: const Icon(Icons.arrow_back_rounded),
              )
            : null,
        title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              maxWidth: AppSizes.readableContentWidth,
            ),
            child: scrollable ? SingleChildScrollView(child: content) : content,
          ),
        ),
      ),
    );
  }
}
