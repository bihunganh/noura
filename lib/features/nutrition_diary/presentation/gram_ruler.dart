import 'package:flutter/material.dart';
import '../../../core/theme/app_colors.dart';

/// One gram per tick, with optional decimal precision via the number itself.
class GramRuler extends StatefulWidget {
  const GramRuler({
    required this.fieldKey,
    required this.controller,
    required this.invalid,
    this.showButtons = true,
    required this.onChanged,
    super.key,
  });
  final Key fieldKey;
  final TextEditingController controller;
  final bool invalid;
  final bool showButtons;
  final VoidCallback onChanged;
  @override
  State<GramRuler> createState() => _GramRulerState();
}

class _GramRulerState extends State<GramRuler> {
  static const step = 7.0;
  static const max = 5000;
  int get _grams {
    final value = double.tryParse(widget.controller.text.replaceAll(',', '.'));
    return value == null || !value.isFinite ? 100 : value.round().clamp(1, max);
  }

  late final _scroll = ScrollController(
    initialScrollOffset: (_grams - 1) * step,
    keepScrollOffset: false,
  )..addListener(_moved);
  bool syncing = false;
  late String lastValue;
  @override
  void initState() {
    super.initState();
    lastValue = widget.controller.text;
  }

  @override
  void didUpdateWidget(GramRuler oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (lastValue != widget.controller.text) _align();
  }

  void _align() {
    lastValue = widget.controller.text;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      syncing = true;
      _scroll.jumpTo((_grams - 1) * step);
      syncing = false;
    });
  }

  void _moved() {
    if (syncing) return;
    final next = (_scroll.offset / step).round() + 1;
    if (next != _grams) _choose(next, align: false);
  }

  void _choose(int amount, {bool align = true}) {
    FocusScope.of(context).unfocus();
    lastValue = amount.clamp(1, max).toString();
    widget.controller.text = lastValue;
    if (align) _align();
    widget.onChanged();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final palette = AppColors.of(context);
    final stepStyle = IconButton.styleFrom(
      backgroundColor: palette.surfaceSelected,
      foregroundColor: palette.textPrimary,
      minimumSize: const Size.square(48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
    final empty = widget.controller.text.isEmpty;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (widget.showButtons)
              IconButton.filledTonal(
                style: stepStyle,
                tooltip: 'Giảm 1 g',
                onPressed: _grams > 1 ? () => _choose(_grams - 1) : null,
                icon: const Icon(Icons.remove_rounded),
              ),
            Expanded(
              child: TextField(
                key: widget.fieldKey,
                controller: widget.controller,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                maxLength: 10,
                textAlign: TextAlign.center,
                style: theme.headlineMedium?.copyWith(
                  fontSize: MediaQuery.textScalerOf(context).scale(16) > 22
                      ? 24
                      : 34,
                  fontWeight: FontWeight.w800,
                  color: palette.textPrimary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: const InputDecoration.collapsed(hintText: '100')
                    .copyWith(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      counterText: '',
                      suffixText: 'g',
                      contentPadding: const EdgeInsets.symmetric(
                        vertical: 10,
                        horizontal: 8,
                      ),
                    ),
                onChanged: (_) => widget.onChanged(),
              ),
            ),
            if (widget.showButtons)
              IconButton.filledTonal(
                style: stepStyle,
                tooltip: 'Tăng 1 g',
                onPressed: _grams < max ? () => _choose(_grams + 1) : null,
                icon: const Icon(Icons.add_rounded),
              ),
          ],
        ),
        Semantics(
          label: 'Khối lượng ăn được',
          value: empty || widget.invalid
              ? 'Chưa chọn'
              : '${widget.controller.text} g',
          increasedValue: _grams < max ? '${_grams + 1} g' : null,
          decreasedValue: _grams > 1 ? '${_grams - 1} g' : null,
          onIncrease: _grams < max ? () => _choose(_grams + 1) : null,
          onDecrease: _grams > 1 ? () => _choose(_grams - 1) : null,
          child: LayoutBuilder(
            builder: (context, box) => GestureDetector(
              onTapUp: (details) => _choose(
                1 +
                    ((_scroll.offset +
                                details.localPosition.dx -
                                box.maxWidth / 2) /
                            step)
                        .round(),
              ),
              child: SizedBox(
                height: 48,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      child: RepaintBoundary(
                        child: CustomPaint(
                          painter: _Ticks(_scroll, step, max, palette),
                        ),
                      ),
                    ),
                    SingleChildScrollView(
                      key: const Key('gram-ruler'),
                      scrollDirection: Axis.horizontal,
                      controller: _scroll,
                      physics: const ClampingScrollPhysics(),
                      child: SizedBox(
                        width: box.maxWidth + step * (max - 1),
                        height: 48,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (empty)
          TextButton(
            onPressed: () => _choose(100),
            child: const Text('Kéo thước hoặc chọn 100 g'),
          ),
        if (widget.invalid)
          Text(
            'Nhập trên 0 đến 5.000 g, tối đa 4 chữ số lẻ.',
            style: theme.bodySmall?.copyWith(
              color: AppColors.of(context).error,
            ),
          ),
      ],
    );
  }
}

class _Ticks extends CustomPainter {
  _Ticks(this.scroll, this.step, this.limit, this.palette)
    : super(repaint: scroll);
  final ScrollController scroll;
  final double step;
  final int limit;
  final NouraPalette palette;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.width / 2;
    final origin =
        center -
        (scroll.hasClients ? scroll.offset : scroll.initialScrollOffset);
    final first = (-origin / step).ceil().clamp(0, limit - 1);
    final paint = Paint()
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    for (int i = first; i < limit; i++) {
      final x = origin + i * step;
      if (x > size.width) break;
      final grams = i + 1;
      final major = grams % 10 == 0;
      paint.color = major
          ? palette.primary
          : palette.textSecondary.withValues(alpha: .65);
      canvas.drawLine(
        Offset(x, 4),
        Offset(
          x,
          major
              ? 21
              : grams % 5 == 0
              ? 17
              : 12,
        ),
        paint,
      );
      if (major && grams % 20 == 0 && x > 18 && x < size.width - 18) {
        final label = TextPainter(
          text: TextSpan(
            text: '$grams',
            style: TextStyle(
              fontFamily: 'Roboto',
              color: palette.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        label.paint(canvas, Offset(x - label.width / 2, 26));
        label.dispose();
      }
    }
    paint
      ..color = palette.primary
      ..strokeWidth = 4;
    canvas.drawLine(Offset(center, 2), Offset(center, 22), paint);
  }

  @override
  bool shouldRepaint(_Ticks oldDelegate) =>
      oldDelegate.scroll != scroll ||
      oldDelegate.step != step ||
      oldDelegate.limit != limit ||
      oldDelegate.palette != palette;
}
