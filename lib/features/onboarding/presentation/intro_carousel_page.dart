import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_intro_composition.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';

class IntroCarouselPage extends StatefulWidget {
  const IntroCarouselPage({super.key});

  @override
  State<IntroCarouselPage> createState() => _IntroCarouselPageState();
}

class _IntroCarouselPageState extends State<IntroCarouselPage> {
  static const _pages = <_IntroPageData>[
    _IntroPageData(
      title: 'Welcome to NOURA',
      description:
          'Your friendly companion for smarter nutrition and steady progress.',
      backgroundAsset: NouraBackgroundAssets.introWelcome,
      mascotAsset: NouraMascotAssets.mainHero,
      mascotLabel: 'NOURA flexes to welcome you',
      bubbleLabel: "Let's grow stronger together!",
      composition: NouraIntroComposition.welcome,
    ),
    _IntroPageData(
      title: 'Eat smarter, every day',
      description: 'Track calories and macros with a plan built around you.',
      backgroundAsset: NouraBackgroundAssets.introNutrition,
      mascotAsset: NouraMascotAssets.presentingNutrition,
      mascotLabel: 'NOURA presents a balanced nutrition plan',
      bubbleLabel: 'Good fuel. Better you.',
      composition: NouraIntroComposition.nutrition,
    ),
    _IntroPageData(
      title: 'Build habits that last',
      description: 'Small steps, clear goals, and progress you can understand.',
      backgroundAsset: NouraBackgroundAssets.introProgress,
      mascotAsset: NouraMascotAssets.celebratingProgress,
      mascotLabel: 'NOURA celebrates steady progress',
      bubbleLabel: 'Small steps. Big progress!',
      composition: NouraIntroComposition.progress,
    ),
  ];

  final PageController _pageController = PageController();
  int _pageIndex = 0;
  bool _isLeaving = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<void>(
      canPop: _pageIndex == 0 && context.canPop(),
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && _pageIndex > 0) {
          _showPage(_pageIndex - 1);
        }
      },
      child: PageView.builder(
        key: const Key('intro-page-view'),
        controller: _pageController,
        itemCount: _pages.length,
        onPageChanged: (index) => setState(() => _pageIndex = index),
        itemBuilder: (context, index) {
          final page = _pages[index];
          return Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Introduction page ${index + 1} of ${_pages.length}',
            child: NouraIntroCompositionScaffold(
              backgroundAsset: page.backgroundAsset,
              composition: page.composition,
              mascotAsset: page.mascotAsset,
              mascotLabel: page.mascotLabel,
              bubbleLabel: page.bubbleLabel,
              topAction: TextButton(
                key: const Key('intro-skip'),
                onPressed: _isLeaving ? null : _openGateway,
                child: const Text('Skip'),
              ),
              card: NouraIntroContentCard(
                key: Key('intro-card-$index'),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      page.title,
                      key: Key('intro-title-$index'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      page.description,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    _PageIndicator(
                      currentIndex: _pageIndex,
                      pageCount: _pages.length,
                    ),
                  ],
                ),
              ),
              separatePrimaryAction: NouraPrimaryButton(
                key: const Key('intro-continue'),
                label: 'Continue',
                onPressed: _isLeaving ? null : _continue,
              ),
            ),
          );
        },
      ),
    );
  }

  void _continue() {
    if (_pageIndex == _pages.length - 1) {
      _openGateway();
      return;
    }
    _showPage(_pageIndex + 1);
  }

  void _showPage(int index) {
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
      return;
    }
    _pageController.animateToPage(
      index,
      duration: AppDurations.screen,
      curve: AppMotion.standardCurve,
    );
  }

  void _openGateway() {
    if (_isLeaving) return;
    setState(() => _isLeaving = true);
    context.pushNamed(AppRoutes.welcomeName);
  }
}

class _PageIndicator extends StatelessWidget {
  const _PageIndicator({required this.currentIndex, required this.pageCount});

  final int currentIndex;
  final int pageCount;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Page ${currentIndex + 1} of $pageCount',
    liveRegion: true,
    child: ExcludeSemantics(
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: List.generate(
          pageCount,
          (index) => AnimatedContainer(
            key: Key('intro-indicator-$index'),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppDurations.micro,
            margin: const EdgeInsets.symmetric(horizontal: AppSpacing.xxs),
            width: index == currentIndex ? 24 : 9,
            height: 9,
            decoration: BoxDecoration(
              color: index == currentIndex
                  ? AppColors.primary
                  : AppColors.secondaryContainer,
              borderRadius: BorderRadius.circular(AppRadii.pill),
            ),
          ),
        ),
      ),
    ),
  );
}

class _IntroPageData {
  const _IntroPageData({
    required this.title,
    required this.description,
    required this.backgroundAsset,
    required this.mascotAsset,
    required this.mascotLabel,
    required this.bubbleLabel,
    required this.composition,
  });

  final String title;
  final String description;
  final String backgroundAsset;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;
  final NouraIntroComposition composition;
}
