import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_tokens.dart';
import 'noura_mascot_stage.dart';
import 'noura_scene_background.dart';

class NouraSplashPage extends StatefulWidget {
  const NouraSplashPage({super.key});

  @override
  State<NouraSplashPage> createState() => _NouraSplashPageState();
}

class _NouraSplashPageState extends State<NouraSplashPage> {
  bool _didPrecacheIntro = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didPrecacheIntro) return;
    _didPrecacheIntro = true;
    precacheImage(
      const AssetImage(NouraBackgroundAssets.introWelcome),
      context,
    ).ignore();
    precacheImage(
      const AssetImage(NouraMascotAssets.thumbsUp),
      context,
    ).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      body: Stack(
        children: [
          const Positioned.fill(
            child: NouraSceneBackground(
              variant: NouraSceneVariant.completion,
              asset: NouraBackgroundAssets.splash,
            ),
          ),
          SafeArea(
            child: Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: reduceMotion ? 1 : 0.94, end: 1),
                duration: reduceMotion
                    ? Duration.zero
                    : AppDurations.illustration,
                curve: AppMotion.standardCurve,
                builder: (context, value, child) => Opacity(
                  opacity: ((value - 0.94) / 0.06).clamp(0, 1).toDouble(),
                  child: Transform.scale(scale: value, child: child),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'N O U R A',
                        key: const Key('splash-brand'),
                        style: Theme.of(context).textTheme.headlineSmall
                            ?.copyWith(
                              color: AppColors.of(context).primary,
                              letterSpacing: 4,
                            ),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text(
                        'ĂN ĐỦ  •  TẬP ĐỀU  •  SỐNG KHỎE',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          color: AppColors.of(context).secondary,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.md),
                      const NouraMascotStage(
                        asset: NouraMascotAssets.mainHero,
                        semanticLabel: 'Linh vật NOURA',
                        height: 300,
                        compactHeight: 210,
                        maxWidth: 290,
                      ),
                      const SizedBox(height: AppSpacing.md),
                      Semantics(
                        label: 'Đang mở NOURA',
                        value: 'Đang tải',
                        child: const ExcludeSemantics(
                          child: SizedBox(
                            width: 44,
                            child: LinearProgressIndicator(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
