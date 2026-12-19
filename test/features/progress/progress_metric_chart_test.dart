import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:noura/core/theme/noura_theme.dart';
import 'package:noura/features/progress/domain/progress.dart';
import 'package:noura/features/progress/presentation/widgets/progress_metric_chart.dart';

ProgressDailyMetric _row(
  String day, {
  String? kg,
  String? cm,
  bool deleted = false,
}) => ProgressDailyMetric(
  id: day,
  ownerId: 'test',
  date: ProgressDate.parse(day),
  timezoneSnapshot: 'UTC',
  version: 1,
  weight: kg == null ? null : ProgressValue.parse(kg),
  waist: cm == null ? null : ProgressValue.parse(cm),
  deleted: deleted,
);

Widget _chart(List<ProgressDailyMetric> metrics, {double scale = 1}) =>
    MaterialApp(
      theme: NouraTheme.light,
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: SingleChildScrollView(
            child: SizedBox(
              width: 320,
              child: ProgressMetricChart(metrics: metrics),
            ),
          ),
        ),
      ),
    );

void main() {
  final plot = find.byKey(const Key('progress-chart-plot'));
  testWidgets('Deleted and missing observations are never charted as zero', (
    tester,
  ) async {
    await tester.pumpWidget(_chart([_row('2026-12-06', deleted: true)]));
    expect(find.text('Chưa có số đo trong khoảng này'), findsOneWidget);
    expect(find.textContaining('ở hai ngày khác nhau'), findsOneWidget);
    expect(plot, findsNothing);
    await tester.pumpWidget(_chart([_row('2026-12-06', cm: '77.2')]));
    expect(find.text('77,20 cm'), findsOneWidget);
    expect(find.text('Chưa ghi'), findsOneWidget);
    expect(find.textContaining('Mới có một lần đo'), findsOneWidget);
    expect(plot, findsNothing);
    await tester.tap(find.byKey(const Key('progress-chart-weight')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Chưa có số đo cân nặng'), findsOneWidget);
    expect(find.textContaining('0,00 kg'), findsNothing);
  });

  testWidgets('Chronological navigation keeps gaps and separate kg/cm series', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart([
        _row('2026-12-06', kg: '70.50'),
        _row('2026-12-02', cm: '78.5'),
        _row('2026-12-03', deleted: true),
        _row('2026-12-01', kg: '71.25', cm: '78.5'),
      ]),
    );
    expect(plot, findsOneWidget);
    expect(
      find.textContaining('Ngày thiếu số đo không được tính là 0.'),
      findsOneWidget,
    );
    expect(find.text('06/12/2026  ·  70,50 kg'), findsOneWidget);
    await tester.tap(find.byTooltip('Mốc trước'));
    await tester.pumpAndSettle();
    expect(find.text('01/12/2026  ·  71,25 kg'), findsOneWidget);
    await tester.tapAt(tester.getTopRight(plot) + const Offset(-8, 32));
    await tester.pumpAndSettle();
    expect(find.text('06/12/2026  ·  70,50 kg'), findsOneWidget);
    await tester.tap(find.byKey(const Key('progress-chart-waist')));
    await tester.pumpAndSettle();
    expect(find.text('02/12/2026  ·  78,50 cm'), findsOneWidget);
    expect(find.text('78,50'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Gap strokes join real measurements at their calendar positions',
    (tester) async {
      await tester.pumpWidget(
        _chart([
          _row('2027-01-05', kg: '69', cm: '78'),
          _row('2027-01-01', kg: '71'),
          _row('2027-01-02', deleted: true),
          _row('2027-01-03', cm: '79'),
          _row('2026-12-31', kg: '72', cm: '80'),
        ]),
      );
      for (final series in ['weight', 'waist']) {
        await tester.tap(find.byKey(Key('progress-chart-$series')));
        await tester.pumpAndSettle();
        expect(find.textContaining('Nét đứt'), findsOneWidget);
        final canvas = TestRecordingCanvas();
        tester
            .widget<CustomPaint>(plot)
            .painter!
            .paint(canvas, const Size(216, 116));
        List<List<dynamic>> calls(Symbol method) => [
          for (final call in canvas.invocations)
            if (call.invocation.memberName == method)
              call.invocation.positionalArguments,
        ];
        final markers = calls(#drawCircle)
            .where((args) => args[1] == 3.5)
            .map((args) => args.first as Offset)
            .toList();
        // 31 Dec to 5 Jan spans five days. Middle kg is day 1, cm is day 3.
        expect(markers.map((p) => p.dx), [
          8,
          series == 'weight' ? 48 : 128,
          208,
        ]);
        final strokes = calls(
          #drawLine,
        ).where((args) => (args.last as Paint).strokeWidth > 1).toList();
        expect(strokes.first.first, markers.first);
        expect(strokes.last[1], markers.last);
        expect(strokes.any((line) => line[1] == markers[1]), isTrue);
        final tail = strokes.where(
          (line) => (line.first as Offset).dx >= markers[1].dx,
        );
        expect(tail.length, greaterThan(1));
        expect(tail.first.first, markers[1]);
      }
    },
  );

  testWidgets('Large text keeps a flat chart and year boundaries readable', (
    tester,
  ) async {
    await tester.pumpWidget(
      _chart([
        _row('2026-12-31', kg: '70.50'),
        _row('2027-01-01', kg: '70.50'),
      ], scale: 1.5),
    );
    expect(plot, findsOneWidget);
    expect(find.text('31/12/2026'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
