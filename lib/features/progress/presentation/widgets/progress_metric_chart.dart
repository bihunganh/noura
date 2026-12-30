import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../domain/progress.dart';
import 'progress_display.dart';

/// One scale at a time: a kilogram must never be plotted against centimetres.
/// Only actual observations are selectable. Gaps span real calendar days.
class ProgressMetricChart extends StatefulWidget {
  const ProgressMetricChart({super.key, required this.metrics});
  final List<ProgressDailyMetric> metrics;

  @override
  State<ProgressMetricChart> createState() => _ProgressMetricChartState();
}

class _ProgressMetricChartState extends State<ProgressMetricChart> {
  ProgressMetricKind? _chosen;
  ProgressDate? _cursor;

  @override
  Widget build(BuildContext context) {
    final rows = widget.metrics.where((m) => !m.deleted).toList()
      ..sort((a, b) => a.date.compareTo(b.date));
    final theme = Theme.of(context).textTheme;
    final weights = _readings(rows, ProgressMetricKind.weight);
    final waists = _readings(rows, ProgressMetricKind.waist);
    final kind =
        _chosen ??
        (weights.isEmpty
            ? ProgressMetricKind.waist
            : ProgressMetricKind.weight);
    final points = kind == ProgressMetricKind.weight ? weights : waists;
    final index = points.indexWhere((p) => p.date == _cursor);
    final selected = index < 0 ? points.length - 1 : index;
    final unit = kind == ProgressMetricKind.weight ? 'kg' : 'cm';
    final large = MediaQuery.textScalerOf(context).scale(14) > 17;
    final palette = AppColors.of(context);
    void choose(int index) => setState(() => _cursor = points[index].date);
    Widget summary(ProgressMetricKind metric, List<_Reading> values) {
      final active = kind == metric;
      final weight = metric == ProgressMetricKind.weight;
      final value = values.isEmpty
          ? 'Chưa ghi'
          : '${values.last.label} ${weight ? 'kg' : 'cm'}';
      return Semantics(
        selected: active,
        child: TextButton(
          key: Key('progress-chart-${metric.name}'),
          style: TextButton.styleFrom(
            minimumSize: const Size(0, 48),
            foregroundColor: active ? palette.onAccent : palette.onHero,
            backgroundColor: active
                ? (weight ? palette.mint : palette.peach)
                : palette.onHero.withValues(alpha: 0.10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          onPressed: () => setState(() {
            _chosen = metric;
            _cursor = null;
          }),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      weight ? 'Cân nặng' : 'Vòng eo',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (active) const Icon(Icons.check_rounded, size: 18),
                ],
              ),
              Text(
                value,
                style: TextStyle(
                  fontSize: values.isEmpty ? 16 : 21,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (values.isNotEmpty)
                Text(
                  values.last.date.displayDay,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
            ],
          ),
        ),
      );
    }

    final weight = summary(ProgressMetricKind.weight, weights);
    final waist = summary(ProgressMetricKind.waist, waists);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
      decoration: BoxDecoration(
        color: palette.hero,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (rows.isEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 12),
              child: Text(
                'Chưa có số đo trong khoảng này',
                style: theme.titleMedium?.copyWith(color: palette.onHero),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(6, 0, 6, 12),
              child: Text(
                'Ghi cân nặng hoặc vòng eo ở hai ngày khác nhau để xem thay đổi.',
                style: theme.bodyMedium?.copyWith(color: palette.onHero),
              ),
            ),
          ] else ...[
            if (large) ...[
              weight,
              const SizedBox(height: 8),
              waist,
            ] else
              Row(
                children: [
                  Expanded(child: weight),
                  const SizedBox(width: 8),
                  Expanded(child: waist),
                ],
              ),
            const SizedBox(height: 14),
            if (points.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                child: Text(
                  'Chưa có số đo ${kind == ProgressMetricKind.weight ? 'cân nặng' : 'vòng eo'} trong khoảng này.',
                  style: theme.bodyMedium?.copyWith(color: palette.onHero),
                ),
              )
            else ...[
              if (points.length > 1) ...[
                Semantics(
                  header: true,
                  child: Text(
                    _changeLabel(points.first, points.last, unit),
                    key: const Key('progress-chart-change'),
                    style: theme.titleMedium?.copyWith(
                      color: palette.onHero,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _Plot(points: points, selected: selected, select: choose),
              ] else
                Text(
                  'Mới có một lần đo. Ghi thêm ngày khác để xem thay đổi.',
                  style: theme.bodyMedium?.copyWith(color: palette.onHero),
                ),
              if (points.length > 1 &&
                  points.last.day - points.first.day + 1 > points.length)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Nét đứt nối hai lần đo cách ngày. Ngày thiếu số đo không được tính là 0.',
                    style: theme.bodySmall?.copyWith(color: palette.onHero),
                  ),
                ),
              Row(
                children: [
                  if (points.length > 1)
                    IconButton(
                      tooltip: 'Mốc trước',
                      icon: const Icon(Icons.chevron_left_rounded),
                      color: palette.onHero,
                      disabledColor: palette.onHero.withValues(alpha: 0.42),
                      onPressed: selected > 0
                          ? () => choose(selected - 1)
                          : null,
                    ),
                  Expanded(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        '${points[selected].date.displayDay}  ·  ${points[selected].label} $unit',
                        textAlign: TextAlign.center,
                        style: theme.labelLarge?.copyWith(color: palette.lime),
                      ),
                    ),
                  ),
                  if (points.length > 1)
                    IconButton(
                      tooltip: 'Mốc sau',
                      icon: const Icon(Icons.chevron_right_rounded),
                      color: palette.onHero,
                      disabledColor: palette.onHero.withValues(alpha: 0.42),
                      onPressed: selected + 1 < points.length
                          ? () => choose(selected + 1)
                          : null,
                    ),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

// The caption describes the visible endpoints, not a trend or a health judgement.
String _changeLabel(_Reading start, _Reading end, String unit) {
  final delta = end.value - start.value;
  final from = start.date.displayDay;
  final to = end.date.displayDay;
  final sameYear = from.substring(6) == to.substring(6);
  final period = sameYear
      ? '${from.substring(0, 5)} – ${to.substring(0, 5)}'
      : '$from – $to';
  if (delta == 0) return 'Không đổi · $period';
  final value = progressDecimal(delta.abs())
      .replaceAll('.', ',')
      .replaceFirst(RegExp(r',00$'), '')
      .replaceFirst(RegExp(r'(?<=,\d)0$'), '');
  return '${delta > 0 ? 'Tăng' : 'Giảm'} $value $unit · $period';
}

class _Reading {
  _Reading(this.date, this.value)
    : day = DateTime.parse(
        '${date.value}T00:00:00Z',
      ).difference(DateTime.utc(1900)).inDays;
  final ProgressDate date;
  final int day;
  final int value;
  String get label => progressDecimal(value).replaceAll('.', ',');
}

List<_Reading> _readings(
  List<ProgressDailyMetric> rows,
  ProgressMetricKind kind,
) => [
  for (final row in rows)
    if ((kind == ProgressMetricKind.weight ? row.weight : row.waist)
        case final value?)
      _Reading(row.date, value.hundredths),
];

class _Plot extends StatelessWidget {
  const _Plot({
    required this.points,
    required this.selected,
    required this.select,
  });
  final List<_Reading> points;
  final int selected;
  final ValueChanged<int> select;

  @override
  Widget build(BuildContext context) {
    final low = points.reduce((a, b) => a.value < b.value ? a : b);
    final high = points.reduce((a, b) => a.value > b.value ? a : b);
    final same = low.value == high.value;
    final style = Theme.of(
      context,
    ).textTheme.labelSmall?.copyWith(color: AppColors.of(context).onHero);
    final sameYear =
        points.first.date.value.substring(0, 4) ==
        points.last.date.value.substring(0, 4);
    String date(_Reading p) =>
        sameYear ? p.date.displayDay.substring(0, 5) : p.date.displayDay;
    final days = points.last.day - points.first.day;
    final chart = [
      for (final p in points)
        Offset(
          days == 0 ? 0.5 : (p.day - points.first.day) / days,
          same ? 0.5 : (high.value - p.value) / (high.value - low.value),
        ),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 116,
          child: Column(
            mainAxisAlignment: same
                ? MainAxisAlignment.center
                : MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(high.label, style: style),
              if (!same) Text(low.label, style: style),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            children: [
              LayoutBuilder(
                builder: (context, constraints) => GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (e) {
                    final x = e.localPosition.dx;
                    var nearest = 0;
                    double distance(int i) =>
                        (_Trend.x(chart[i].dx, constraints.maxWidth) - x).abs();
                    for (var i = 1; i < chart.length; i++) {
                      if (distance(i) < distance(nearest)) nearest = i;
                    }
                    select(nearest);
                  },
                  child: CustomPaint(
                    key: const Key('progress-chart-plot'),
                    painter: _Trend(
                      chart,
                      selected,
                      points,
                      lineColor: AppColors.of(context).lime,
                      markerColor: AppColors.of(context).hero,
                      gridColor: AppColors.of(
                        context,
                      ).onHero.withValues(alpha: 0.24),
                    ),
                    size: Size(constraints.maxWidth, 116),
                  ),
                ),
              ),
              Row(
                children: [
                  Expanded(child: Text(date(points.first), style: style)),
                  Expanded(
                    child: Text(
                      date(points.last),
                      style: style,
                      textAlign: TextAlign.end,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Trend extends CustomPainter {
  _Trend(
    this.chart,
    this.selected,
    this.points, {
    required this.lineColor,
    required this.markerColor,
    required this.gridColor,
  });
  final Color lineColor;
  final Color markerColor;
  final Color gridColor;
  final List<Offset> chart;
  final int selected;
  final List<_Reading> points;
  static double x(double fraction, double width) => 8 + fraction * (width - 16);
  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final ink = Paint()
      ..color = lineColor
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final inner = Paint()..color = markerColor;
    final dots = [
      for (final p in chart)
        Offset(x(p.dx, size.width), 9 + p.dy * (size.height - 18)),
    ];
    for (final y in [9.0, size.height / 2, size.height - 9]) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (var i = 1; i < dots.length; i++) {
      final start = dots[i - 1];
      final end = dots[i];
      if (points[i].day - points[i - 1].day == 1) {
        canvas.drawLine(start, end, ink);
        continue;
      }
      // Dashes indicate a gap, not observations. Their spacing is in pixels,
      // independent of the number of missing days.
      final delta = end - start;
      final segments = (delta.distance / 12).ceil();
      final steps = segments * 2 - 1;
      for (var j = 0; j < steps; j += 2) {
        canvas.drawLine(
          start + delta * (j / steps),
          start + delta * ((j + 1) / steps),
          ink,
        );
      }
    }
    for (final dot in dots) {
      canvas.drawCircle(dot, 3.5, ink);
    }
    canvas.drawCircle(dots[selected], 7, ink);
    canvas.drawCircle(dots[selected], 4, inner);
  }

  @override
  bool shouldRepaint(_Trend oldDelegate) =>
      oldDelegate.lineColor != lineColor ||
      oldDelegate.markerColor != markerColor ||
      oldDelegate.gridColor != gridColor ||
      oldDelegate.chart != chart ||
      oldDelegate.selected != selected;
}
