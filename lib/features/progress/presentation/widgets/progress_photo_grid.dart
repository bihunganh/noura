import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;

import '../../../../core/theme/app_colors.dart';
import '../../application/progress_private_media_controller.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';

/// Bound to the panel, never an independent route surviving account changes.
class ProgressPhotoLayer extends StatefulWidget {
  const ProgressPhotoLayer({
    required this.onClose,
    required this.body,
    super.key,
  });
  final VoidCallback onClose;
  final Widget body;
  @override
  State<ProgressPhotoLayer> createState() => _ProgressPhotoLayerState();
}

class _ProgressPhotoLayerState extends State<ProgressPhotoLayer> {
  final _portal = OverlayPortalController()..show();
  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && mounted) widget.onClose();
    },
    child: OverlayPortal(
      controller: _portal,
      overlayLocation: OverlayChildLocation.rootOverlay,
      overlayChildBuilder: (_) => BlockSemantics(
        child: Material(child: SafeArea(child: widget.body)),
      ),
      child: const SizedBox.shrink(),
    ),
  );
}

/// No ImageCache. Retain only a resized raster during the server grant.
class ProgressPhotoThumbnail extends StatefulWidget {
  ProgressPhotoThumbnail({
    required this.media,
    required this.photo,
    this.width = 240,
    this.fit = BoxFit.cover,
  }) : binding = media.bindingIdentity,
       super(key: ValueKey((media, media.bindingIdentity, photo, width)));
  final ProgressPrivateMediaController media;
  final ProgressPhoto photo;
  final Object binding;
  final int width;
  final BoxFit fit;
  @override
  State<ProgressPhotoThumbnail> createState() => _ProgressPhotoThumbnailState();
}

class _ProgressPhotoThumbnailState extends State<ProgressPhotoThumbnail> {
  ui.Image? _raster;
  Timer? _deadline;
  bool _loading = true;
  bool get _valid =>
      mounted && widget.media.mayShowThumbnail(widget.binding, widget.photo);
  @override
  void initState() {
    super.initState();
    widget.media.addListener(_check);
    unawaited(_load());
  }

  Future<void> _load() async {
    ui.Image? decoded;
    final duration = await widget.media.decodeThumbnail(
      binding: widget.binding,
      photo: widget.photo,
      visible: () => mounted,
      decode: (bytes) async {
        final codec = await ui.instantiateImageCodec(
          bytes,
          targetWidth: widget.width,
          allowUpscaling: false,
        );
        try {
          decoded = (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      },
    );
    if (duration == null || duration <= Duration.zero || !_valid) {
      decoded?.dispose();
      if (mounted) setState(() => _loading = false);
      return;
    }
    _deadline = Timer(duration, _clear);
    setState(() {
      _raster = decoded;
      _loading = false;
    });
  }

  void _check() {
    if (!_valid && _raster != null) _clear();
  }

  void _clear() {
    _deadline?.cancel();
    _raster?.dispose();
    _raster = null;
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.media.removeListener(_check);
    _deadline?.cancel();
    _raster?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_valid && _raster != null) {
      return RawImage(image: _raster, fit: widget.fit);
    }
    return Center(
      child: _loading
          ? const SizedBox.square(
              dimension: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(
              Icons.hide_image_outlined,
              semanticLabel: 'Ảnh đã hết hạn hoặc không tải được',
            ),
    );
  }
}

class ProgressPhotoTile extends StatelessWidget {
  const ProgressPhotoTile({
    required this.photo,
    required this.label,
    required this.media,
    required this.onTap,
    super.key,
  });
  final ProgressPhoto photo;
  final String label;
  final ProgressPrivateMediaController? media;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Semantics(
      label: label,
      button: true,
      enabled: onTap != null,
      child: Material(
        color: colors.surfaceSelected,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ExcludeSemantics(
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (media != null)
                  ProgressPhotoThumbnail(media: media!, photo: photo)
                else
                  Center(
                    child: Icon(
                      onTap == null
                          ? Icons.block_rounded
                          : Icons.photo_outlined,
                      color: colors.textSecondary,
                    ),
                  ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 3,
                      vertical: 5,
                    ),
                    color: const Color(0xbd10292a),
                    // Preserve the same-day ordinal even on a small tile.
                    // The outer Semantics keeps the original spoken label.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label.replaceFirst(' · ', '\n'),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 12,
                          color: Colors.white,
                        ),
                      ),
                    ),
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

class ProgressPhotoGrid extends StatefulWidget {
  const ProgressPhotoGrid({
    required this.photos,
    required this.media,
    required this.onPick,
    this.excluded,
    super.key,
  });
  final List<ProgressPhoto> photos;
  final ProgressPrivateMediaController media;
  final ProgressDate? excluded;
  final void Function(ProgressPhoto, List<ProgressPhoto>)? onPick;
  @override
  State<ProgressPhotoGrid> createState() => _ProgressPhotoGridState();
}

class _ProgressPhotoGridState extends State<ProgressPhotoGrid> {
  String? _month;
  @override
  Widget build(BuildContext context) {
    final labels = deletionAlbumLabels(widget.photos);
    String month(ProgressPhoto p) => p.date.value.substring(0, 7);
    final months = widget.photos.reversed.map(month).toSet().toList();
    final shown = widget.photos.reversed
        .where((p) => _month == null || month(p) == _month)
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (months.length > 1)
          SizedBox(
            height: 58,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: months.length + 1,
              itemBuilder: (_, index) {
                final value = index == 0 ? null : months[index - 1];
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(
                      value == null
                          ? 'Tất cả'
                          : 'Tháng ${value.substring(5)}/${value.substring(0, 4)}',
                    ),
                    selected: value == _month,
                    onSelected: (_) => setState(() => _month = value),
                  ),
                );
              },
            ),
          ),
        Expanded(
          child: GridView.builder(
            key: ValueKey(('private-grid', _month)),
            primary: false,
            scrollCacheExtent: const ScrollCacheExtent.pixels(0),
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 172,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: 0.76,
            ),
            itemCount: shown.length,
            itemBuilder: (_, index) {
              final photo = shown[index];
              return ProgressPhotoTile(
                key: ValueKey('progress-grid-photo:${photo.id}'),
                photo: photo,
                label: labels[photo]!,
                media: photo.date == widget.excluded ? null : widget.media,
                onTap: photo.date == widget.excluded || widget.onPick == null
                    ? null
                    : () => widget.onPick!(photo, shown),
              );
            },
          ),
        ),
      ],
    );
  }
}
