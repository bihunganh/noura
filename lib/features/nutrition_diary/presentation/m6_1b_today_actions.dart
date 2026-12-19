import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../workout/planner/binding.dart';
import '../../workout/planner/calendar_engine.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/app_routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/noura_buttons.dart';
import '../../../core/widgets/noura_mascot_stage.dart';

class M61bQuickActions extends ConsumerWidget {
  const M61bQuickActions({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AppColors.of(context);
    final book = ref.watch(planBookProvider);
    final scan = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    Widget action(
      String id,
      String label,
      IconData icon,
      Color color, [
      String? extra,
    ]) => _QuickActionCard(
      actionKey: Key('today-$id'),
      title: label,
      icon: icon,
      background: color,
      onTap: () => id == 'workout'
          ? context.pushNamed<void>(AppRoutes.workoutName)
          : context.pushNamed<void>(AppRoutes.addName, extra: extra),
    );
    final buttons = [
      action('add', 'Tìm món', Icons.search_rounded, c.mint),
      action(
        'assistant',
        'Trợ lý',
        Icons.auto_awesome_rounded,
        c.lilac,
        'assistant',
      ),
      if (scan)
        action(
          'barcode',
          'Quét mã',
          Icons.qr_code_scanner_rounded,
          c.yellow,
          'barcode',
        ),
      action('workout', 'Tập luyện', Icons.fitness_center_rounded, c.peach),
    ];
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.18;
    return Column(
      children: [
        if (big)
          LayoutBuilder(
            builder: (context, box) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final b in buttons)
                  SizedBox(width: (box.maxWidth - 8) / 2, child: b),
              ],
            ),
          )
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [for (final b in buttons) Expanded(child: b)],
          ),
        if (book != null)
          ListenableBuilder(
            listenable: book,
            builder: (_, _) {
              if (!book.active || !book.ready) return const SizedBox.shrink();
              final slot = calendarDays(
                book.calendar,
                book.today,
                book.today,
              ).where((s) => s.planned).firstOrNull;
              if (slot == null) return const SizedBox.shrink();
              return ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule_rounded),
                title: Text('Hôm nay · ${slot.time}'),
                subtitle: Text(slot.title),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => context.pushNamed<void>(AppRoutes.workoutName),
              );
            },
          ),
      ],
    );
  }
}

class _QuickActionCard extends StatefulWidget {
  const _QuickActionCard({
    required this.actionKey,
    required this.title,

    required this.icon,
    required this.background,

    required this.onTap,
  });

  final Key actionKey;
  final String title;

  final IconData icon;
  final Color background;

  final Future<void> Function() onTap;

  @override
  State<_QuickActionCard> createState() => _QuickActionCardState();
}

class _QuickActionCardState extends State<_QuickActionCard>
    with SingleTickerProviderStateMixin {
  static const _pressedScale = 0.97;
  static const _releaseSpring = SpringDescription(
    mass: 1,
    stiffness: 520,
    damping: 34,
  );

  late final AnimationController _controller;
  bool _pressed = false;
  bool _dispatching = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 1,
      lowerBound: 0.94,
      upperBound: 1.04,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context) && _controller.value != 1) {
      _pressed = false;
      _controller.value = 1;
    }
  }

  void _pressDown() {
    if (_pressed) return;
    _pressed = true;
    HapticFeedback.lightImpact();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    _controller.animateTo(
      _pressedScale,
      duration: const Duration(milliseconds: 90),
      curve: AppMotion.standardCurve,
    );
  }

  void _release() {
    if (!_pressed && _controller.value == 1) return;
    _pressed = false;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    _controller.animateWith(
      SpringSimulation(_releaseSpring, _controller.value, 1, 0),
    );
  }

  Future<void> _handleTap() async {
    if (_dispatching) return;
    _dispatching = true;
    try {
      await widget.onTap();
    } finally {
      _dispatching = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _pressDown(),
      onPointerUp: (_) => _release(),
      onPointerCancel: (_) => _release(),
      child: ScaleTransition(
        scale: _controller,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: widget.actionKey,
            onTap: _handleTap,
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: widget.background,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    widget.icon,
                    color: AppColors.of(context).onAccent,
                    size: 25,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  widget.title,
                  textAlign: TextAlign.center,
                  style: theme.labelLarge?.copyWith(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class M61bShortcutHub extends StatelessWidget {
  const M61bShortcutHub({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    Widget iconBadge(IconData icon) => Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: switch (icon) {
          Icons.insights_rounded => AppColors.of(context).lilac,
          Icons.monitor_weight_outlined => AppColors.of(context).yellow,
          _ => AppColors.of(context).mint,
        },
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, size: 20, color: AppColors.of(context).onAccent),
    );

    return Material(
      color: AppColors.of(context).surfacePrimary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: AppColors.of(context).divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: iconBadge(Icons.menu_book_rounded),
            title: const Text('Xem nhật ký bữa ăn'),
            subtitle: count == 0
                ? const Text('Chưa ghi món nào trong ngày này.')
                : null,
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.goNamed(AppRoutes.diaryName),
          ),
          const Divider(height: 1, indent: 66, endIndent: 14),
          ListTile(
            key: const Key('today-progress'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: iconBadge(Icons.monitor_weight_outlined),
            title: const Text('Ghi cân nặng hoặc số đo'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.goNamed(AppRoutes.progressName),
          ),
          const Divider(height: 1, indent: 66, endIndent: 14),
          ListTile(
            key: const Key('today-review'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 4,
            ),
            leading: iconBadge(Icons.insights_rounded),
            title: const Text('Tổng kết giai đoạn'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => context.pushNamed(AppRoutes.reviewName),
          ),
        ],
      ),
    );
  }
}

class M61bDiaryEmptyCard extends StatelessWidget {
  const M61bDiaryEmptyCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.of(context).surfacePrimary,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.of(context).divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!big)
            Center(
              child: Container(
                width: 88,
                height: 88,
                margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: AppColors.of(context).paleMint,
                  shape: BoxShape.circle,
                ),
                child: const NouraMascotStage(
                  asset: NouraMascotAssets.encouraging,
                  placement: NouraMascotPlacement.fullBodyCenter,
                  maxWidth: 76,
                  height: 76,
                ),
              ),
            ),
          Text(
            'Chưa ghi món nào trong ngày này.',
            textAlign: TextAlign.center,
            style: theme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Bắt đầu từ một món đơn giản để theo dõi năng lượng trong ngày.',
            textAlign: TextAlign.center,
            style: theme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.md),
          NouraPrimaryButton(
            label: 'Ghi món ăn',
            leadingIcon: Icons.add_rounded,
            onPressed: () => context.pushNamed(AppRoutes.addName),
          ),
        ],
      ),
    );
  }
}

class M61bNutritionGuide extends StatefulWidget {
  const M61bNutritionGuide({super.key});

  @override
  State<M61bNutritionGuide> createState() => _M61bNutritionGuideState();
}

class _M61bNutritionGuideState extends State<M61bNutritionGuide> {
  final _guideKey = GlobalKey();
  bool _expanded = false;

  void _handleExpansionChanged(bool expanded) {
    setState(() => _expanded = expanded);
    if (!expanded) return;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_expanded) return;
      final target = _guideKey.currentContext;
      if (target != null && target.mounted) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.9,
          duration: reduceMotion ? Duration.zero : AppDurations.screen,
          curve: AppMotion.standardCurve,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Material(
      key: _guideKey,
      color: AppColors.of(context).surfacePrimary.withValues(alpha: 0.84),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.of(context).divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          expansionAnimationStyle: AnimationStyle.noAnimation,
          initiallyExpanded: _expanded,
          onExpansionChanged: _handleExpansionChanged,
          tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
          childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
          leading: Icon(
            Icons.help_outline_rounded,
            size: 20,
            color: AppColors.of(context).fitnessSuccess,
          ),
          title: Text(
            'Đọc các con số này thế nào?',
            style: theme.titleMedium?.copyWith(fontSize: 14.5),
          ),
          children: const [
            Text(
              'Calo (kcal) là năng lượng từ món đã ghi. Ngày còn trống chỉ có nghĩa là chưa có dữ liệu.\n\n'
              'Đạm có trong thịt, trứng, đậu. Cơm và khoai cung cấp tinh bột. Dầu và các loại hạt có chất béo. Số gam từng chất khác với khối lượng của cả món.\n\n'
              'Mục tiêu là mốc tham khảo cho cả ngày. Bạn có thể bắt đầu với một bữa và bổ sung dần.',
            ),
          ],
        ),
      ),
    );
  }
}

class M61bLoadingSkeleton extends StatelessWidget {
  const M61bLoadingSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    return Semantics(
      label: 'Đang tải nhật ký',
      value: 'Đang lấy dữ liệu cho ngày đã chọn.',
      child: Column(
        key: const Key('nutrition-loading'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.of(context).primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(color: AppColors.of(context).divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: AppColors.of(context).fitnessSuccess,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Đang tải nhật ký',
                        style: theme.titleMedium?.copyWith(
                          color: AppColors.of(context).primary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'Đang lấy dữ liệu cho ngày đã chọn.',
                  style: theme.bodyMedium,
                ),
                const SizedBox(height: AppSpacing.md),
                Row(
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: AppSpacing.xs),
                      Expanded(
                        child: Container(
                          height: 44,
                          decoration: BoxDecoration(
                            color: AppColors.of(
                              context,
                            ).surfacePrimary.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
