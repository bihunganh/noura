import 'package:flutter/material.dart';

import '../domain/retail_photos.g.dart';
import '../../../core/widgets/noura_wrap_text.dart';

/// Never infer product identity from a partial match. Older diary entries
/// only store a display name, so allow the exact, unique catalog name there.
final _names = {
  'O’Star · Snack khoai tây gói xanh biển': '8936036021646',
  'Ritz · Bánh giòn khoai tây': '8934680011686',
  'Lonnie · Xúc xích bắp': '8936034879034',
  for (final e in retailPhotos.entries) e.value.name: e.key,
};

class RetailPhoto extends StatelessWidget {
  const RetailPhoto(
    this.code, {
    required this.size,
    this.expandable = false,
    super.key,
  });

  final String code;
  final double size;
  final bool expandable;

  static bool exact(String code) => retailPhotos[code]?.exact ?? false;
  static String? forName(String name) => _names[name];

  @override
  Widget build(BuildContext context) {
    final item = retailPhotos[code];
    if (item == null) return const SizedBox.shrink();
    Widget image(double extent) {
      final edge = (extent * MediaQuery.devicePixelRatioOf(context))
          .ceil()
          .clamp(64, 640);
      return ClipRRect(
        borderRadius: BorderRadius.circular(extent >= 80 ? 16 : 10),
        child: ColoredBox(
          color: Colors.white,
          child: Image(
            key: ValueKey('retail-photo-$code'),
            width: extent,
            height: extent,
            fit: BoxFit.contain,
            excludeFromSemantics: true,
            image: ResizeImage(
              AssetImage(item.asset),
              width: edge,
              height: edge,
              policy: ResizeImagePolicy.fit,
            ),
            errorBuilder: (_, _, _) => SizedBox.square(
              dimension: extent,
              child: const Icon(
                Icons.inventory_2_outlined,
                color: Colors.blueGrey,
              ),
            ),
          ),
        ),
      );
    }

    if (!expandable) return image(size);
    return Semantics(
      button: true,
      label: 'Xem ảnh ${item.name}',
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: NouraWrapText(item.name),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                image(280),
                const SizedBox(height: 12),
                Text(code, style: Theme.of(ctx).textTheme.titleMedium),
                if (!item.exact)
                  const Text('Ảnh minh họa · Bao bì có thể khác'),
                const SizedBox(height: 8),
                Text(
                  item.credit,
                  textAlign: TextAlign.center,
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Nguồn ảnh'),
                  children: [
                    SelectableText(
                      item.source,
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Đóng'),
              ),
            ],
          ),
        ),
        child: image(size),
      ),
    );
  }
}
