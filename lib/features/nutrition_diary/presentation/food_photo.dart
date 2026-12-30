import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/widgets/catalog_art.dart';
import '../../food_logging/presentation/retail_photo.dart';

/// Resolve only bundled, credited photos by FDC reference. Never send food
/// searches, diary entries or private names to an image service.
class FoodPhoto extends StatelessWidget {
  const FoodPhoto(this.name, this.reference, {this.size, super.key});
  final String name;
  final String? reference;
  final double? size;
  static final _catalog = rootBundle
      .loadString('data/food_catalog/m6/photos.json')
      .then((s) => jsonDecode(s) as Map<String, dynamic>);

  void _credits(BuildContext context, Map<String, dynamic> photo) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nguồn ảnh'),
        scrollable: true,
        content: SelectableText(
          [
            photo['title'],
            photo['author'],
            photo['license'],
            photo['licenseUrl'],
            photo['source'],
            'Ảnh minh họa nguyên liệu, có thể khác cách chế biến và khẩu phần. Ảnh hiển thị theo khung của ứng dụng.',
          ].whereType<String>().where((s) => s.isNotEmpty).join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đóng'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hero = size == null;
    final code = reference == null ? RetailPhoto.forName(name) : null;
    if (code != null) {
      return RetailPhoto(code, size: size ?? 136, expandable: hero);
    }
    Widget fallback() => ColoredBox(
      color: hero ? Colors.transparent : AppColors.of(context).paleMint,
      child: Center(child: FoodIllustration(name, size: size ?? 96)),
    );
    final pixels = ((size ?? 136) * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    final decodeWidth = hero ? pixels.clamp(160, 448) : pixels.clamp(64, 160);
    return SizedBox(
      width: size ?? double.infinity,
      height: size ?? 136,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(hero ? 68 : 12),
        child: reference == null
            ? fallback()
            : FutureBuilder<Map<String, dynamic>>(
                future: _catalog,
                builder: (context, state) {
                  final photo = state.data?[reference] as Map<String, dynamic>?;
                  if (photo == null) return fallback();
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(
                        photo['asset'] as String,
                        key: ValueKey('food-photo-$reference'),
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        cacheWidth: decodeWidth,
                        errorBuilder: (_, _, _) => fallback(),
                      ),
                      if (hero)
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: () => _credits(context, photo),
                            child: const Tooltip(
                              message: 'Nguồn ảnh',
                              child: Align(
                                alignment: Alignment(.65, .65),
                                child: CircleAvatar(
                                  radius: 14,
                                  backgroundColor: Colors.black87,
                                  child: Icon(
                                    Icons.photo_camera_outlined,
                                    size: 17,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
      ),
    );
  }
}
