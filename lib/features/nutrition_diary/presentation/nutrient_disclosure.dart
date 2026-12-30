import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../domain/detailed_nutrients.dart';

class NutrientDisclosure extends StatefulWidget {
  const NutrientDisclosure({
    required this.load,
    required this.basis,
    this.dark = false,
    this.showRatio = false,
    super.key,
  });
  final DetailedNutrients Function() load;
  final String basis;
  final bool dark;
  final bool showRatio;
  @override
  State<NutrientDisclosure> createState() => _NutrientDisclosureState();
}

class _NutrientDisclosureState extends State<NutrientDisclosure> {
  bool open = false;
  final expanded = <String>{};
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final ink = widget.dark ? Colors.white : AppColors.of(context).textPrimary;
    final accent = widget.dark
        ? const Color(0xffdafa87)
        : AppColors.of(context).primary;
    final muted = widget.dark
        ? const Color(0xffcce0dc)
        : AppColors.of(context).textSecondary;
    final detail = open ? widget.load() : null;
    final groups = <String, List<DetailedNutrient>>{};
    if (detail != null) {
      for (final row in detail.rows) {
        groups.putIfAbsent(row.group, () => []).add(row);
      }
    }
    Widget note(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: theme.bodySmall?.copyWith(color: muted, height: 1.4),
      ),
    );
    Widget line(DetailedNutrient row) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Text(
              row.label,
              style: theme.bodyMedium?.copyWith(color: ink),
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  row.value == null ? '—' : '${row.display} ${row.unit}',
                  textAlign: TextAlign.end,
                  style: theme.bodyMedium?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (row.partial && row.value != null)
                  Text(
                    '${row.knownCount}/${detail!.foodCount} món',
                    style: theme.labelSmall?.copyWith(color: muted),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          expanded: open,
          child: TextButton(
            key: const Key('nutrition-details-toggle'),
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: const EdgeInsets.symmetric(horizontal: 4),
            ),
            onPressed: () => setState(() => open = !open),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    open ? 'Thu gọn' : 'Xem dưỡng chất',
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(width: 6),
                Icon(
                  open
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                ),
              ],
            ),
          ),
        ),
        if (detail != null) ...[
          note(widget.basis),
          if (detail.foodCount == 0)
            note('Chưa có món nào được ghi trong ngày.')
          else ...[
            if (detail.matchedCount == 0)
              note(
                'Chỉ có năng lượng và các chất đã khai báo. Dấu — là chưa có số liệu.',
              )
            else
              note(
                'USDA FoodData Central · Dấu — là chưa có số liệu.${detail.foodCount > 1 ? ' Dòng có số món chỉ cộng những món có số liệu.' : ''}',
              ),
            if (!widget.dark && widget.showRatio)
              note(
                'Tỷ lệ trên vòng tính theo năng lượng từ tinh bột, đạm và chất béo (4, 4 và 9 kcal/g).',
              ),
            for (final entry in groups.entries) ...[
              Divider(color: muted.withValues(alpha: .25), height: 12),
              if (entry.key == groups.keys.first)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(
                    entry.key,
                    style: theme.titleSmall?.copyWith(
                      color: accent,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
              else
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: accent,
                    padding: EdgeInsets.zero,
                  ),
                  onPressed: () => setState(() {
                    if (!expanded.add(entry.key)) expanded.remove(entry.key);
                  }),
                  child: Row(
                    children: [
                      Expanded(child: Text(entry.key)),
                      Icon(
                        expanded.contains(entry.key)
                            ? Icons.expand_less
                            : Icons.expand_more,
                      ),
                    ],
                  ),
                ),
              if (entry.key == groups.keys.first ||
                  expanded.contains(entry.key))
                for (final row in entry.value) line(row),
            ],
            if (groups.length > 1)
              TextButton(
                onPressed: () => setState(() => open = false),
                style: TextButton.styleFrom(foregroundColor: accent),
                child: const Text('Thu gọn ↑'),
              ),
          ],
        ],
      ],
    );
  }
}
