import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_intro_composition.dart';
import '../../../core/widgets/noura_mascot_stage.dart';
import '../../../core/widgets/noura_scene_background.dart';
import 'm6_1c_intro_card.dart';

class IntroCarouselPage extends StatefulWidget {
  const IntroCarouselPage({super.key});

  @override
  State<IntroCarouselPage> createState() => _IntroCarouselPageState();
}

class _IntroCarouselPageState extends State<IntroCarouselPage> {
  static const _pages = <_IntroPageData>[
    _IntroPageData(
      stepBadge: 'Bước 1/3 · Khởi đầu',
      title: 'Chào bạn đến với NOURA',
      description: 'Ghi bữa ăn, buổi tập và số đo ngay sau khi đặt mục tiêu.',
      cues: [
        M61cIntroCue(icon: Icons.flag_rounded, label: 'Mục tiêu'),
        M61cIntroCue(icon: Icons.restaurant_rounded, label: 'Bữa ăn'),
        M61cIntroCue(icon: Icons.fitness_center_rounded, label: 'Tập luyện'),
      ],
      backgroundAsset: NouraBackgroundAssets.introWelcome,
      mascotAsset: NouraMascotAssets.mainHero,
      mascotLabel: 'NOURA giơ tay khoe cơ bắp',
      bubbleLabel: 'Chào bạn!',
      composition: NouraIntroComposition.welcome,
    ),
    _IntroPageData(
      stepBadge: 'Bước 2/3 · Dinh dưỡng',
      title: 'Hiểu rõ bữa ăn',
      description: 'Xem rõ calo, đạm, tinh bột và chất béo trong từng món ăn.',
      cues: [
        M61cIntroCue(
          icon: Icons.local_fire_department_rounded,
          label: 'Năng lượng',
        ),
        M61cIntroCue(
          icon: Icons.pie_chart_outline_rounded,
          label: 'Dinh dưỡng',
        ),
        M61cIntroCue(icon: Icons.restaurant_menu_rounded, label: 'Khẩu phần'),
      ],
      backgroundAsset: NouraBackgroundAssets.introNutrition,
      mascotAsset: NouraMascotAssets.presentingNutrition,
      mascotLabel: 'NOURA giới thiệu bảng dinh dưỡng',
      bubbleLabel: 'Ăn ngon nhé!',
      composition: NouraIntroComposition.nutrition,
    ),
    _IntroPageData(
      stepBadge: 'Bước 3/3 · Giai đoạn',
      title: 'Nhìn lại tiến trình',
      description:
          'Xem lại buổi tập, số đo, ảnh và tổng kết giai đoạn cùng một chỗ.',
      cues: [
        M61cIntroCue(icon: Icons.show_chart_rounded, label: 'Số đo'),
        M61cIntroCue(icon: Icons.photo_library_outlined, label: 'Ảnh tiến độ'),
        M61cIntroCue(icon: Icons.insights_rounded, label: 'Tổng kết giai đoạn'),
      ],
      backgroundAsset: NouraBackgroundAssets.introProgress,
      mascotAsset: NouraMascotAssets.celebratingProgress,
      mascotLabel: 'NOURA giơ tay ăn mừng',
      bubbleLabel: 'Từng bước nhé!',
      composition: NouraIntroComposition.progress,
    ),
  ];

  final PageController _pageController = PageController();
  int _pageIndex = 0;
  bool _isAnimatingPage = false;
  bool _isLeaving = false;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skipStyle = TextButton.styleFrom(
      minimumSize: const Size(AppSizes.touchTarget, AppSizes.touchTarget),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs,
      ),
      foregroundColor: AppColors.of(context).textSecondary,
      backgroundColor: AppColors.of(
        context,
      ).surfacePrimary.withValues(alpha: 0.90),
      side: BorderSide(color: AppColors.of(context).divider),
      shape: const StadiumBorder(),
      textStyle: Theme.of(
        context,
      ).textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
    );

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
        onPageChanged: (index) {
          if (_pageIndex == index) return;
          if (!_isAnimatingPage) {
            HapticFeedback.selectionClick();
          }
          setState(() => _pageIndex = index);
        },
        itemBuilder: (context, index) {
          final page = _pages[index];
          final isLastPage = index == _pages.length - 1;
          return Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Giới thiệu, trang ${index + 1} trên ${_pages.length}',
            child: NouraIntroCompositionScaffold(
              backgroundAsset: page.backgroundAsset,
              composition: page.composition,
              mascotAsset: page.mascotAsset,
              mascotLabel: page.mascotLabel,
              bubbleLabel: page.bubbleLabel,
              topAction: TextButton(
                key: const Key('intro-skip'),
                style: skipStyle,
                onPressed: _isLeaving ? null : _skipToGateway,
                child: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text('Bỏ qua', maxLines: 1, softWrap: false),
                ),
              ),
              card: NouraIntroContentCard(
                key: Key('intro-card-$index'),
                child: M61cIntroCard(
                  pageIndex: index,
                  currentIndex: _pageIndex,
                  pageCount: _pages.length,
                  stepBadge: page.stepBadge,
                  title: page.title,
                  description: page.description,
                  cues:
                      MediaQuery.textScalerOf(context).scale(16) > 19 ||
                          MediaQuery.sizeOf(context).height < 700
                      ? const []
                      : page.cues,
                ),
              ),
              separatePrimaryAction: NouraPrimaryButton(
                key: const Key('intro-continue'),
                label: isLastPage ? 'Bắt đầu' : 'Tiếp tục',
                onPressed: _isLeaving ? null : _continue,
              ),
            ),
          );
        },
      ),
    );
  }

  void _continue() {
    if (_isLeaving || _isAnimatingPage) return;
    if (_pageIndex == _pages.length - 1) {
      _openGateway();
      return;
    }
    _showPage(_pageIndex + 1);
  }

  Future<void> _showPage(int index) async {
    if (_isLeaving || _isAnimatingPage || !_pageController.hasClients) return;
    HapticFeedback.selectionClick();
    if (MediaQuery.disableAnimationsOf(context)) {
      _pageController.jumpToPage(index);
      return;
    }
    _isAnimatingPage = true;
    try {
      await _pageController.animateToPage(
        index,
        duration: AppDurations.screen,
        curve: AppMotion.emphasizedCurve,
      );
    } finally {
      _isAnimatingPage = false;
    }
  }

  void _skipToGateway() {
    if (_isLeaving) return;
    HapticFeedback.selectionClick();
    _openGateway();
  }

  Future<void> _openGateway() async {
    if (_isLeaving) return;
    setState(() => _isLeaving = true);
    await context.pushNamed(AppRoutes.welcomeName);
    if (mounted) setState(() => _isLeaving = false);
  }
}

class _IntroPageData {
  const _IntroPageData({
    required this.stepBadge,
    required this.title,
    required this.description,
    required this.cues,
    required this.backgroundAsset,
    required this.mascotAsset,
    required this.mascotLabel,
    required this.bubbleLabel,
    required this.composition,
  });

  final String stepBadge;
  final String title;
  final String description;
  final List<M61cIntroCue> cues;
  final String backgroundAsset;
  final String mascotAsset;
  final String mascotLabel;
  final String bubbleLabel;
  final NouraIntroComposition composition;
}
