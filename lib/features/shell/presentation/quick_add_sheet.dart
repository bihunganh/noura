import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

enum QuickAction {
  search('Tìm món', Icons.search_rounded),
  assistant('Trợ lý', Icons.auto_awesome_rounded),
  barcode('Quét mã', Icons.qr_code_scanner_rounded),
  owned('Của tôi', Icons.restaurant_menu_rounded),
  recipe('Công thức', Icons.soup_kitchen_outlined),
  recent('Gần đây', Icons.history_rounded),
  favorites('Yêu thích', Icons.favorite_outline_rounded),
  workout('Tập luyện', Icons.fitness_center_rounded),
  calendar('Lịch tập', Icons.calendar_month_outlined),
  plans('Giáo án', Icons.view_list_outlined),
  exercises('Bài tập', Icons.sports_gymnastics_rounded),
  daily('Số đo', Icons.monitor_weight_outlined),
  photos('Ảnh tiến trình', Icons.add_a_photo_outlined),
  phases('Giai đoạn', Icons.flag_outlined),
  comparison('So sánh', Icons.compare_arrows_rounded),
  review('Tổng kết', Icons.insights_rounded);

  const QuickAction(this.label, this.icon);
  final String label;
  final IconData icon;
}

Future<QuickAction?> showQuickAdd(
  BuildContext context, {
  required bool restricted,
  required bool android,
}) {
  FocusScope.of(context).unfocus();
  return showModalBottomSheet<QuickAction>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: AppColors.of(context).background,
    constraints: BoxConstraints(
      maxWidth: 480,
      maxHeight: MediaQuery.sizeOf(context).height * .9,
    ),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : null,
    builder: (context) => SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const Key('quick-add-sheet'),
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 44,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.of(context).borderStrong,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Thêm nhanh',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                IconButton(
                  tooltip: 'Đóng',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.pop(context),
                ),
              ],
            ),
            if (!restricted) ...[
              _Actions([
                QuickAction.search,
                QuickAction.assistant,
                if (android) QuickAction.barcode,
                if (!android) QuickAction.recipe,
              ], featured: true),
              if (android)
                _Actions(const [
                  QuickAction.recent,
                  QuickAction.favorites,
                  QuickAction.owned,
                  QuickAction.recipe,
                ]),
              _heading(context, 'Vận động'),
              _Actions(const [
                QuickAction.workout,
                QuickAction.exercises,
                QuickAction.calendar,
                QuickAction.plans,
              ]),
            ],
            _heading(context, 'Tiến trình'),
            _Actions([
              QuickAction.daily,
              QuickAction.photos,
              QuickAction.phases,
              QuickAction.comparison,
              if (!restricted) QuickAction.review,
            ]),
          ],
        ),
      ),
    ),
  );
}

Widget _heading(BuildContext context, String label) => Padding(
  padding: const EdgeInsets.only(top: 14, bottom: 7),
  child: Text(
    label,
    style: Theme.of(
      context,
    ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800),
  ),
);

class _Actions extends StatelessWidget {
  const _Actions(this.items, {this.featured = false});
  final List<QuickAction> items;
  final bool featured;
  @override
  Widget build(BuildContext context) {
    final large = MediaQuery.textScalerOf(context).scale(13) > 17;
    final columns = featured ? (large ? 2 : 3) : (large ? 1 : 2);
    final palette = AppColors.of(context);
    final colors = [palette.mint, palette.lilac, palette.yellow];
    return Column(
      children: [
        for (var start = 0; start < items.length; start += columns)
          Padding(
            padding: EdgeInsets.only(
              bottom: start + columns < items.length || featured ? 8 : 0,
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (
                    var i = start;
                    i < start + columns && i < items.length;
                    i++
                  ) ...[
                    if (i != start) const SizedBox(width: 8),
                    Expanded(
                      child: Material(
                        color: featured
                            ? colors[i % colors.length]
                            : AppColors.of(context).surfacePrimary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: featured
                              ? BorderSide.none
                              : BorderSide(
                                  color: AppColors.of(context).divider,
                                ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: Key('quick-add-${items[i].name}'),
                          onTap: () {
                            if (ModalRoute.of(context)?.isCurrent == true) {
                              Navigator.of(context).pop(items[i]);
                            }
                          },
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: featured ? 80 : 52,
                            ),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: featured ? 4 : 10,
                                vertical: 9,
                              ),
                              child: Flex(
                                direction: featured
                                    ? Axis.vertical
                                    : Axis.horizontal,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(
                                    items[i].icon,
                                    color: featured
                                        ? AppColors.of(context).onAccent
                                        : AppColors.of(context).primary,
                                    size: featured ? 26 : 21,
                                  ),
                                  const SizedBox(width: 7, height: 6),
                                  if (featured)
                                    _label(context, items[i])
                                  else
                                    Flexible(child: _label(context, items[i])),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _label(BuildContext context, QuickAction action) => Text(
    action.label,
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.labelLarge?.copyWith(
      fontWeight: FontWeight.w700,
      color: featured
          ? AppColors.of(context).onAccent
          : AppColors.of(context).primary,
    ),
  );
}
