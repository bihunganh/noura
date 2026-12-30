import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/widgets/noura_surface.dart';
import '../../application/progress_controller.dart';
import '../../application/progress_photo_deletion_controller.dart';
import '../../application/progress_private_media_controller.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';
import 'progress_photo_grid.dart';

List<ProgressPhoto> _ready(
  ProgressController progress,
  ProgressPrivateMediaController media,
) {
  final snapshot = progress.state.snapshot;
  final state = media.state;
  if (snapshot == null ||
      state.phase == ProgressPrivateMediaPhase.unavailable ||
      state.phase == ProgressPrivateMediaPhase.locked) {
    return [];
  }
  final live = snapshot.photos.toSet();
  return state.choices
      .where(
        (p) =>
            live.contains(p) &&
            progress.occupiesPhotoSlot(p) &&
            !progress.photoTemporarilyHidden(p),
      )
      .toList();
}

// One explicit navigation intent, scoped to a revocable media binding.
// Neither frames nor image bytes pass between tabs.
final _galleryIntent = Expando<({ProgressPhoto? chosen})>();

void selectGalleryMilestones(
  ProgressController progress,
  ProgressPrivateMediaController media,
  ProgressPhoto? selected,
) {
  final state = progress.state;
  if (state.preview != null) return;
  final photos = _ready(progress, media);
  if (photos.isEmpty || selected != null && !photos.contains(selected)) return;
  _galleryIntent[media.bindingIdentity] = (chosen: selected);
  final first = selected ?? photos.first;
  final other = first.date == photos.last.date ? photos.first : photos.last;
  if (first.date != other.date) {
    progress.compareDates(
      first.date,
      other.date,
      firstPhotoId: first.id,
      secondPhotoId: other.id,
    );
  } else {
    final dates =
        state.snapshot!.metrics
            .where((m) => !m.deleted && m.date != first.date)
            .map((m) => m.date)
            .toList()
          ..sort();
    if (dates.isNotEmpty) progress.compareDates(first.date, dates.last);
  }
}

class ProgressMilestoneComparison extends StatelessWidget {
  const ProgressMilestoneComparison({
    required this.controller,
    required this.media,
    this.deletion,
    super.key,
  });
  final ProgressController controller;
  final ProgressPhotoDeletionController? deletion;
  final ProgressPrivateMediaController media;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, media, deletion]),
    builder: (context, _) {
      final snapshot = controller.state.snapshot;
      if (snapshot == null) return const SizedBox.shrink();
      final photos = _ready(controller, media);
      final gate = deletion;
      final needsCheck =
          gate != null &&
          gate.policy.privatePhotosOnly &&
          {
            ProgressPhotoDeletionPhase.needsCheck,
            ProgressPhotoDeletionPhase.failed,
          }.contains(gate.state.phase);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (needsCheck) ...[
            if (gate.state.message case final message?) Text(message),
            OutlinedButton.icon(
              key: const Key('progress-comparison-unlock'),
              icon: const Icon(Icons.lock_open_outlined),
              onPressed: gate.canCheck ? gate.inspectPending : null,
              label: Text(
                gate.state.isBusy
                    ? 'Đang kiểm tra ảnh…'
                    : 'Mở ảnh riêng tư để so sánh',
              ),
            ),
          ],
          _ComparisonCard(
            key: ValueKey((snapshot, media, media.bindingIdentity)),
            controller: controller,
            snapshot: snapshot,
            media: media,
            photos: needsCheck ? const [] : photos,
          ),
        ],
      );
    },
  );
}

class _ComparisonCard extends StatefulWidget {
  const _ComparisonCard({
    required this.controller,
    required this.snapshot,
    required this.media,
    required this.photos,
    super.key,
  });
  final ProgressController controller;
  final ProgressSnapshot snapshot;
  final ProgressPrivateMediaController media;
  final List<ProgressPhoto> photos;
  @override
  State<_ComparisonCard> createState() => _ComparisonCardState();
}

class _ComparisonCardState extends State<_ComparisonCard> {
  int? _editing;
  bool _show = false;
  final _choices = <ProgressDate, ProgressPhoto>{};

  bool _pickerGrid = false;
  @override
  void initState() {
    super.initState();
    final key = widget.media.bindingIdentity;
    final intent = _galleryIntent[key];
    _galleryIntent[key] = null;
    if (intent == null || widget.photos.isEmpty) return;
    final selected = intent.chosen;
    if (selected != null && widget.photos.contains(selected)) {
      _choices[selected.date] = selected;
      _show = true;
    } else if (selected == null) {
      _pickerGrid = true;
      _editing = 0;
    }
  }

  ProgressPhoto? _photo(ProgressDate date) {
    final picked = _choices[date];
    if (picked != null && widget.photos.contains(picked)) return picked;
    final pair = widget.controller.state.photoPair;
    final match = pair
        .where((p) => p.date == date && widget.photos.contains(p))
        .firstOrNull;
    if (match != null) return match;
    final available = widget.photos.where((p) => p.date == date);
    return available.length == 1 ? available.first : null;
  }

  Widget _photoSlot(ProgressDate date, NouraPalette colors) {
    final selected = _photo(date);
    final hasAny =
        selected != null || widget.photos.any((photo) => photo.date == date);
    final caption = !hasAny
        ? 'Không có ảnh'
        : selected == null
        ? 'Chọn ảnh'
        : 'Ảnh riêng tư';
    final icon = !hasAny
        ? Icons.hide_image_outlined
        : selected == null
        ? Icons.add_photo_alternate_outlined
        : Icons.lock_outline_rounded;
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: AspectRatio(
        aspectRatio: _show ? 0.8 : 1.85,
        child: _show && selected != null
            ? ProgressPhotoThumbnail(
                media: widget.media,
                photo: selected,
                width: 512,
                fit: BoxFit.contain,
              )
            : ColoredBox(
                color: Colors.white.withValues(alpha: .36),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 3,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 22, color: colors.onAccent),
                          const SizedBox(height: 4),
                          Text(
                            caption,
                            style: TextStyle(
                              color: colors.onAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }

  void _select(ProgressDate day, ProgressPhoto? photo, ProgressDate other) {
    if (!mounted ||
        !identical(widget.snapshot, widget.controller.state.snapshot) ||
        widget.controller.state.preview != null ||
        day == other ||
        photo != null &&
            !_ready(widget.controller, widget.media).contains(photo)) {
      return;
    }
    final second = _photo(other);
    if (widget.controller.compareDates(
      day,
      other,
      firstPhotoId: photo?.id,
      secondPhotoId: second?.id,
    )) {
      setState(() {
        _editing = null;
        _pickerGrid = false;
        if (photo != null) _choices[day] = photo;
        if (second != null) _choices[other] = second;
        _show = photo != null || second != null;
      });
    }
  }

  void _close() => setState(() {
    _editing = null;
    _pickerGrid = false;
  });

  @override
  Widget build(BuildContext context) {
    final state = widget.controller.state;
    final metrics = widget.snapshot.metrics
        .where((m) => !m.deleted)
        .map((m) => m.date)
        .toSet();
    final days = {...metrics, ...widget.photos.map((p) => p.date)}.toList()
      ..sort();
    final previous = state.comparison;
    final selection =
        previous != null &&
            days.contains(previous.start) &&
            days.contains(previous.end)
        ? previous
        : days.length < 2
        ? null
        : ProgressComparison.fromSnapshot(
            widget.snapshot,
            days.first,
            days.last,
          );
    final colors = AppColors.of(context);
    final canSelect = state.preview == null;
    final showingPhotos =
        selection != null &&
        widget.photos.any(
          (p) => p.date == selection.start || p.date == selection.end,
        );
    final active = _editing;
    final dates = selection == null
        ? <ProgressDate>[]
        : [selection.start, selection.end];
    return NouraSurface(
      key: const Key('progress-local-compare'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'So sánh hai mốc',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          if (selection == null)
            Text(
              days.isEmpty
                  ? 'Ghi số đo hoặc thêm ảnh ở hai ngày khác nhau để so sánh.'
                  : 'Bạn có một mốc ngày ${days.single.displayDay}. Hãy thêm ảnh hoặc số đo ở ngày khác.',
            ),
          if (selection != null) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, date) in dates.indexed) ...[
                  if (index == 1) const SizedBox(width: 8),
                  Expanded(
                    child: Material(
                      borderRadius: BorderRadius.circular(14),
                      color: index == 0 ? colors.lilac : colors.mint,
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: Key(
                          index == 0
                              ? 'progress-local-compare-first-date'
                              : 'progress-local-compare-second-date',
                        ),
                        onTap: canSelect
                            ? () => setState(() => _editing = index)
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 10,
                          ),
                          child: Column(
                            children: [
                              SizedBox(
                                height: MediaQuery.textScalerOf(
                                  context,
                                ).scale(22).clamp(22.0, 36.0),
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          index == 0 ? 'Mốc trước' : 'Mốc sau',
                                          style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            color: colors.onAccent,
                                          ),
                                        ),
                                        Icon(
                                          Icons.expand_more,
                                          size: 18,
                                          color: colors.onAccent,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  date.displayDay,
                                  style: TextStyle(
                                    color: colors.onAccent,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              if (showingPhotos) ...[
                                const SizedBox(height: 8),
                                _photoSlot(date, colors),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            if (showingPhotos && dates.any((date) => _photo(date) != null))
              TextButton.icon(
                key: const Key('progress-compare-reveal'),
                onPressed: () => setState(() => _show = !_show),
                icon: Icon(_show ? Icons.visibility_off : Icons.visibility),
                label: Text(_show ? 'Ẩn ảnh' : 'Hiện ảnh riêng tư'),
              ),
            const SizedBox(height: 16),
            _Readings(comparison: selection),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const Key('progress-compare-extremes'),
              onPressed: canSelect
                  ? () => _select(days.first, _photo(days.first), days.last)
                  : null,
              icon: const Icon(Icons.restart_alt_rounded),
              label: const Text(
                'Chọn ngày đầu và cuối',
                textAlign: TextAlign.center,
              ),
            ),
            if (active != null &&
                canSelect &&
                TickerMode.valuesOf(context).enabled)
              ProgressPhotoLayer(
                onClose: _close,
                body: _DayPicker(
                  initial: dates[active],
                  initialGrid: _pickerGrid,
                  excluded: dates[1 - active],
                  metrics: metrics,
                  media: widget.media,
                  photos: widget.photos,
                  title: active == 0 ? 'Chọn mốc trước' : 'Chọn mốc sau',
                  onClose: _close,
                  onPick: (d, p) => _select(d, p, dates[1 - active]),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Readings extends StatelessWidget {
  const _Readings({required this.comparison});
  final ProgressComparison comparison;
  @override
  Widget build(BuildContext context) {
    final a = comparison.startRecord, b = comparison.endRecord;
    String display(String? s) => s?.replaceAll('.', ',') ?? '—';
    DateTime day(ProgressDate d) => DateTime.parse('${d.value}T00:00:00Z');
    final interval = day(
      comparison.end,
    ).difference(day(comparison.start)).inDays;
    final colors = AppColors.of(context);
    final text = Theme.of(context).textTheme;
    final title = text.labelLarge!.copyWith(
      color: colors.textPrimary,
      fontWeight: FontWeight.w700,
      fontSize: 13,
    );
    final caption = text.labelMedium!.copyWith(
      color: colors.textSecondary,
      fontWeight: FontWeight.w600,
      fontSize: 12,
    );
    final number = title.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final data = [
      (
        label: 'Cân nặng (kg)',
        icon: Icons.monitor_weight_outlined,
        tint: colors.primary,
        before: display(a?.weight?.decimal),
        after: display(b?.weight?.decimal),
        delta: comparison.weightDelta,
      ),
      (
        label: 'Vòng eo (cm)',
        icon: Icons.straighten_rounded,
        tint: colors.accentViolet,
        before: display(a?.waist?.decimal),
        after: display(b?.waist?.decimal),
        delta: comparison.waistDelta,
      ),
    ];
    final changes = [
      for (final row in data)
        display(
          row.delta == null ? null : progressDecimal(row.delta!, signed: true),
        ),
    ];
    Widget metric(int i, bool icon) => Row(
      children: [
        if (icon) ...[
          Icon(data[i].icon, size: 18, color: data[i].tint),
          const SizedBox(width: 6),
        ],
        Flexible(child: Text(data[i].label, style: title)),
      ],
    );
    Widget change(int i) {
      final tint = data[i].delta == null ? colors.textSecondary : data[i].tint;
      return DecoratedBox(
        decoration: BoxDecoration(
          color: tint.withValues(alpha: colors.isDark ? .15 : .09),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          child: Text(
            changes[i],
            style: number.copyWith(color: tint, fontWeight: FontWeight.w800),
          ),
        ),
      );
    }

    Widget heading(String label, Color dot) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(shape: BoxShape.circle, color: dot),
          child: const SizedBox.square(dimension: 7),
        ),
        const SizedBox(width: 4),
        Text(label, style: caption),
      ],
    );
    Widget table(BuildContext context, BoxConstraints box) {
      // Measure actual values at the device's text scale. No clipped digits,
      // sideways scrolling or smaller text at accessibility sizes.
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      );
      double widest(List<String> labels, TextStyle style) {
        var width = 0.0;
        for (final label in labels) {
          painter.text = TextSpan(text: label, style: style);
          painter.layout();
          if (painter.width > width) width = painter.width;
        }
        return width.ceilToDouble();
      }

      final names = widest([for (final d in data) d.label], title);
      final measures = widest([
        for (final d in data) ...[d.before, d.after],
      ], number);
      final headers = widest(['Trước', 'Sau'], caption) + 11;
      final valueSize = (measures > headers ? measures : headers) + 8;
      final badge =
          widest(changes, number.copyWith(fontWeight: FontWeight.w800)) + 14;
      final label = widest(['Thay đổi'], caption);
      final changeSize = (badge > label ? badge : label) + 8;
      painter.dispose();
      final width = box.maxWidth - 24;
      final room = width - names - 2 * valueSize - changeSize;
      const borderRadius = BorderRadius.all(Radius.circular(16));
      final divider = Divider(height: 1, thickness: 1, color: colors.divider);
      final heads = [
        heading('Trước', colors.lilac),
        heading('Sau', colors.mint),
        Text('Thay đổi', style: caption),
      ];
      List<Widget> values(int i) => [
        Text(data[i].before, style: number),
        Text(data[i].after, style: number),
        change(i),
      ];
      if (room < 4) {
        final stacked =
            width < valueSize * 2 + changeSize + 16 ||
            MediaQuery.textScalerOf(context).scale(14) >= 21;
        return Column(
          key: const Key('progress-comparison-cards'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final i in [0, 1]) ...[
              if (i != 0) const SizedBox(height: 10),
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: borderRadius,
                  color: colors.surfacePrimary,
                  border: Border.all(color: colors.divider),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(11),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      metric(i, true),
                      const SizedBox(height: 10),
                      divider,
                      const SizedBox(height: 10),
                      if (stacked)
                        for (final (j, value) in values(i).indexed)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 6,
                              runSpacing: 4,
                              children: [heads[j], value],
                            ),
                          )
                      else
                        Row(
                          children: [
                            for (final (j, value) in values(i).indexed)
                              Expanded(
                                flex: ((j == 2 ? changeSize : valueSize) * 10)
                                    .ceil(),
                                child: Column(
                                  crossAxisAlignment: j == 0
                                      ? CrossAxisAlignment.start
                                      : j == 1
                                      ? CrossAxisAlignment.center
                                      : CrossAxisAlignment.end,
                                  children: [
                                    heads[j],
                                    const SizedBox(height: 5),
                                    SizedBox(
                                      height:
                                          MediaQuery.textScalerOf(
                                                context,
                                              ).scale(14) *
                                              1.6 +
                                          10,
                                      child: Align(
                                        alignment: j == 0
                                            ? Alignment.centerLeft
                                            : j == 1
                                            ? Alignment.center
                                            : Alignment.centerRight,
                                        child: value,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        );
      }
      final hasIcon = room >= 28;
      final spare = room - (hasIcon ? 24 : 0);
      Widget line(Widget name, List<Widget> cells) => Row(
        children: [
          Expanded(child: name),
          for (final (i, cell) in cells.indexed)
            SizedBox(
              width: (i == 2 ? changeSize : valueSize) + spare * .23,
              child: Align(
                alignment: i == 2 ? Alignment.centerRight : Alignment.center,
                child: cell,
              ),
            ),
        ],
      );
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          border: Border.all(color: colors.divider),
        ),
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: Column(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.surfaceInteractive,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(15),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 11,
                    horizontal: 11,
                  ),
                  child: line(Text('Chỉ số', style: caption), heads),
                ),
              ),
              for (final i in [0, 1]) ...[
                divider,
                Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 12,
                    horizontal: 11,
                  ),
                  child: line(metric(i, hasIcon), values(i)),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Icon(Icons.date_range_rounded, size: 19, color: colors.primary),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Cách nhau $interval ngày',
                style: title.copyWith(fontSize: 15),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          key: const Key('progress-local-comparison-result'),
          builder: table,
        ),
        if (comparison.weightDelta == null ||
            comparison.waistDelta == null) ...[
          const SizedBox(height: 8),
          Text('— Chưa đủ số đo ở hai mốc', style: caption),
        ],
      ],
    );
  }
}

class _DayPicker extends StatefulWidget {
  const _DayPicker({
    required this.initial,
    required this.initialGrid,
    required this.excluded,
    required this.metrics,
    required this.photos,
    required this.media,
    required this.onPick,
    required this.title,
    required this.onClose,
  });
  final ProgressDate initial, excluded;
  final bool initialGrid;
  final Set<ProgressDate> metrics;
  final List<ProgressPhoto> photos;
  final ProgressPrivateMediaController media;
  final String title;
  final VoidCallback onClose;
  final void Function(ProgressDate, ProgressPhoto?) onPick;
  @override
  State<_DayPicker> createState() => _DayPickerState();
}

class _DayPickerState extends State<_DayPicker> {
  late String _month = widget.initial.value.substring(0, 7);
  late bool _grid = widget.initialGrid;
  ProgressDate? _multiple;
  @override
  Widget build(BuildContext context) {
    final pictures = widget.photos.map((p) => p.date).toSet();
    final months = {
      ...widget.metrics,
      ...pictures,
    }.map((d) => d.value.substring(0, 7)).toSet().toList()..sort();
    final index = months.indexOf(_month);
    final first = DateTime.parse('$_month-01T00:00:00Z');
    final length = DateTime.utc(first.year, first.month + 1, 0).day;
    final colors = AppColors.of(context);
    Widget cell(int number) {
      if (number < 1) return const SizedBox.shrink();
      final date = ProgressDate.parse(
        '$_month-${number.toString().padLeft(2, '0')}',
      );
      final photo = pictures.contains(date);
      final metric = widget.metrics.contains(date);
      final enabled = (photo || metric) && date != widget.excluded;
      return Semantics(
        label:
            '${date.displayDay}${photo ? ', có ảnh' : ''}${metric ? ', có số đo' : ''}${date == widget.excluded ? ', đã chọn cho mốc còn lại' : ''}',
        child: Material(
          color: !enabled
              ? Colors.transparent
              : photo && metric
              ? colors.mint
              : photo
              ? colors.lilac
              : colors.surfaceSelected,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            key: ValueKey('progress-day:${date.value}'),
            onTap: !enabled
                ? null
                : () {
                    final matches = widget.photos.where((p) => p.date == date);
                    if (matches.length > 1) {
                      setState(() {
                        _multiple = date;
                        _grid = true;
                      });
                    } else {
                      widget.onPick(date, matches.firstOrNull);
                    }
                  },
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '$number',
                    style: TextStyle(
                      color: !enabled
                          ? colors.textDisabled
                          : photo
                          ? colors.onAccent
                          : colors.textPrimary,
                      fontWeight: enabled ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (photo)
                      Icon(
                        Icons.photo_outlined,
                        size: 13,
                        color: enabled ? colors.onAccent : colors.textDisabled,
                      ),
                    if (metric)
                      Icon(
                        Icons.straighten,
                        size: 13,
                        color: !enabled
                            ? colors.textDisabled
                            : photo
                            ? colors.onAccent
                            : colors.textPrimary,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  widget.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Đóng',
                onPressed: widget.onClose,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (widget.photos.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Lịch tháng'),
                  selected: !_grid,
                  onSelected: (_) => setState(() {
                    _grid = false;
                    _multiple = null;
                  }),
                ),
                ChoiceChip(
                  key: const Key('progress-use-photo-dates'),
                  label: const Text('Lưới ảnh'),
                  selected: _grid,
                  onSelected: (_) => setState(() {
                    _grid = true;
                    _multiple = null;
                  }),
                ),
              ],
            ),
          Expanded(
            child: _grid
                ? ProgressPhotoGrid(
                    photos: widget.photos
                        .where((p) => _multiple == null || p.date == _multiple)
                        .toList(),
                    media: widget.media,
                    excluded: widget.excluded,
                    onPick: (p, _) => widget.onPick(p.date, p),
                  )
                : SingleChildScrollView(
                    child: Column(
                      children: [
                        Row(
                          children: [
                            IconButton(
                              tooltip: 'Tháng trước có dữ liệu',
                              onPressed: index > 0
                                  ? () => setState(
                                      () => _month = months[index - 1],
                                    )
                                  : null,
                              icon: const Icon(Icons.chevron_left),
                            ),
                            Expanded(
                              child: Text(
                                'Tháng ${first.month}/${first.year}',
                                textAlign: TextAlign.center,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Tháng sau có dữ liệu',
                              onPressed: index < months.length - 1
                                  ? () => setState(
                                      () => _month = months[index + 1],
                                    )
                                  : null,
                              icon: const Icon(Icons.chevron_right),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            for (final name in [
                              'T2',
                              'T3',
                              'T4',
                              'T5',
                              'T6',
                              'T7',
                              'CN',
                            ])
                              Expanded(
                                child: Center(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(name),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        GridView.count(
                          primary: false,
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          crossAxisCount: 7,
                          mainAxisSpacing: 4,
                          crossAxisSpacing: 3,
                          mainAxisExtent:
                              40 + MediaQuery.textScalerOf(context).scale(16),
                          children: [
                            for (var n = 2 - first.weekday; n <= length; n++)
                              cell(n),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Wrap(
                          spacing: 6,
                          children: [
                            Icon(Icons.photo_outlined),
                            Text('Ảnh'),
                            Icon(Icons.straighten),
                            Text('Số đo'),
                          ],
                        ),
                        Text(
                          'Đã chọn ${widget.excluded.displayDay} cho mốc còn lại.',
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
